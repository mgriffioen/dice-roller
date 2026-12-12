-- Dice types, scoring a throw, and the Die that tumbles across the tray.
--
-- The rules half of this file is the Playdate version's, line for line: it was
-- integer arithmetic all along. The physics half is the same model -- dice
-- that fly, bounce off the walls and each other, and slow on the table -- but
-- rebuilt in fixed point, because this Lua has no fractions at all.
--
-- Units, everywhere below:
--   positions, speeds, heights     1/64 px        (F.ONE)
--   angles, spin                   whole degrees
--   unit shapes, trig              1/1024         (F.TRIG)
--   energy                         1/256 of the Playdate version's energy
--   ratios like drag               n/256
--   die size and radius            whole px

local F = require("dr.fixed")
local Gfx = require("dr.gfx")
local Numerals = require("dr.numerals")

local Dice = {}

-- ---------------------------------------------------------------------------
-- Dice types
-- ---------------------------------------------------------------------------
-- `percentile` dice (d100) are a pair of d10s, one reading 00..90 and one
-- 0..9, added together, where 00 + 0 is 100.
--
-- The counts are lower than on the Playdate: twelve dice on a 138x110 screen
-- are each about the size of a fingernail clipping.
Dice.TYPES = {
    { key = "d2",   sides = 2,   shape = "coin",     maxCount = 8 },
    { key = "d4",   sides = 4,   shape = "tri",      maxCount = 8 },
    { key = "d6",   sides = 6,   shape = "square",   maxCount = 8 },
    { key = "d8",   sides = 8,   shape = "diamond",  maxCount = 8 },
    { key = "d10",  sides = 10,  shape = "kite",     maxCount = 8 },
    { key = "d12",  sides = 12,  shape = "pentagon", maxCount = 8 },
    { key = "d20",  sides = 20,  shape = "hexagon",  maxCount = 8, allowAdvantage = true },
    { key = "d100", sides = 100, shape = "kite",     maxCount = 4, percentile = true },
}

function Dice.typeByKey(key)
    for _, spec in ipairs(Dice.TYPES) do
        if spec.key == key then return spec end
    end
    return nil
end

-- ---------------------------------------------------------------------------
-- Shapes
-- ---------------------------------------------------------------------------
-- Unit-circle points times 1024. Whole-degree corners mean every regular
-- polygon comes straight out of the sine table.
local function regularPolygon(sides, start)
    local pts = {}
    for i = 0, sides - 1 do
        local a = start + i * 360 / sides
        pts[#pts + 1] = { F.cos(a), F.sin(a) }
    end
    return pts
end

local SHAPES = {
    tri      = regularPolygon(3, -90),   -- d4
    square   = regularPolygon(4, -45),   -- d6
    diamond  = regularPolygon(4, -90),   -- d8
    pentagon = regularPolygon(5, -90),   -- d12
    hexagon  = regularPolygon(6, -90),   -- d20
    -- The pentagonal-trapezohedron silhouette of a d10.
    kite     = { {0, -1024}, {758, -143}, {461, 963}, {-461, 963}, {-758, -143} },
}
Dice.SHAPES = SHAPES

-- Facets: an inset face with spokes to the corners. Drawn light grey -- the
-- Playdate has to use thin black lines for this, which crowd the number.
-- Only the inset face is stored; the spokes join its corners to the
-- silhouette's at draw time.
local FACET_INSET = 635    -- of 1024

local FACETS = {}
for name, pts in pairs(SHAPES) do
    local face = {}
    for i, p in ipairs(pts) do
        face[i] = { p[1] * FACET_INSET / 1024, p[2] * FACET_INSET / 1024 }
    end
    FACETS[name] = { face = face }
end

do
    -- The d20 gets its real face-on look: a central triangle whose corners
    -- point at alternate corners of the hexagon.
    local face = {}
    for i, a in ipairs({ -90, 30, 150 }) do
        face[i] = { F.cos(a) * FACET_INSET / 1024, F.sin(a) * FACET_INSET / 1024 }
    end
    FACETS.hexagon = { face = face }
end
Dice.FACETS = FACETS

-- Rotating a regular polygon by this many degrees leaves it looking the same,
-- so a landing die seats itself on the nearest one.
local SYMMETRY = {
    tri = 120, square = 90, diamond = 90, pentagon = 72, hexagon = 60,
    kite = 360, coin = 360,
}

-- ---------------------------------------------------------------------------
-- Two ways to throw
-- ---------------------------------------------------------------------------
Dice.SCATTER = "scatter"
Dice.IN_PLACE = "in place"
Dice.STYLES = { Dice.SCATTER, Dice.IN_PLACE }
Dice.style = Dice.SCATTER

function Dice.setStyle(style)
    for _, known in ipairs(Dice.STYLES) do
        if style == known then
            Dice.style = style
            break
        end
    end
    return Dice.style
end

-- ---------------------------------------------------------------------------
-- Physics constants
-- ---------------------------------------------------------------------------
-- Converted from the Playdate's, which were tuned by eye at 30fps on a 400px
-- screen. Here it is 20fps on a 138px screen, so a distance scales by about
-- 0.35 and a speed per frame by 0.35 * 1.5 = 0.52, then times 64 for the
-- fixed point. Drags per frame are raised to the 1.5th power. The comment on
-- each is the Playdate value it came from.
local GRAVITY = 50            -- 1.0 px/frame^2
local FLOOR_BOUNCE = 133      -- 0.52
local FLOOR_MIN = 40          -- 1.2
local WALL_BOUNCE = 169       -- 0.66
local DIE_BOUNCE = 218        -- 0.85
local GROUND_DRAG = 230       -- 0.93
local AIR_DRAG = 254          -- 0.995
local MAX_SPEED = 366         -- 11
local MAX_RISE = 233          -- 7
local KICK_TURN = 26          -- +/- degrees; 0.9 rad end to end
local WALL_TURN = 29          -- +/- degrees; 1.0 rad end to end
local MAX_SPIN = 63           -- 42 degrees/frame
local REACH = 29              -- 0.45 of a die's size, in 1/64 px per px

local GLIDE_SPEED = 512       -- 16 px/frame
local GLIDE_MIN = 3           -- 5 frames
local GLIDE_MAX = 11          -- 16 frames
local LAND_FRAMES = 5         -- 8 frames

Dice.ENERGY_ONE = 256

-- ---------------------------------------------------------------------------
-- Die
-- ---------------------------------------------------------------------------
-- `role` is "normal", or "tens"/"units" for the two halves of a d100.
local Die = {}
Die.__index = Die
Dice.Die = Die

function Die.new(spec, role)
    local self = setmetatable({}, Die)
    self.spec = spec
    self.role = role or "normal"
    self.size = 30
    self.x, self.y = 69 * F.ONE, 55 * F.ONE
    self.homeX, self.homeY = self.x, self.y
    self.trayL, self.trayT = 2 * F.ONE, 12 * F.ONE
    self.trayR, self.trayB = 136 * F.ONE, 90 * F.ONE
    self.value = self:randomValue()
    self:rest()
    return self
end

function Die:setHome(x, y)
    self.homeX, self.homeY = x * F.ONE, y * F.ONE
    self.x, self.y = self.homeX, self.homeY
end

function Die:setTray(x, y, w, h)
    self.trayL, self.trayT = x * F.ONE, y * F.ONE
    self.trayR, self.trayB = (x + w) * F.ONE, (y + h) * F.ONE
end

-- Back to the reading position with nothing left over, ready to throw again.
function Die:rest()
    self.x, self.y = self.homeX, self.homeY
    self.vx, self.vy, self.z, self.zv = 0, 0, 0, 0
    self.spin = 0
    self.spinBias = F.random(0, 1) == 0 and -1 or 1
    self.hopPhase = F.random(0, 359)
    self.hopRate = F.random(0, 15)
    self.lastEnergy = 0
    self.impacts = 0
    self.settled = false
    self.glideFrames = 0
    self.glideTotal = 1
    self.landFrames = 0
    self.dropped = false
    self.angle = F.random(0, 359)
end

-- 1..sides normally, 0/10/../90 for a tens die, 0..9 for a units die.
function Die:randomValue()
    if self.role == "tens" then
        return F.random(0, 9) * 10
    elseif self.role == "units" then
        return F.random(0, 9)
    end
    return F.random(1, self.spec.sides)
end

function Die:label()
    if self.role == "tens" then
        return string.format("%02d", self.value)
    end
    return tostring(self.value)
end

function Die:speed()
    return F.length(self.vx, self.vy)
end

function Die:capSpeed()
    local s = self:speed()
    if s > MAX_SPEED then
        self.vx, self.vy = F.resize(self.vx, self.vy, s, MAX_SPEED)
    end
end

-- Half the die's footprint, in 1/64 px: how close its centre may get to a
-- wall, and half of how close two dice may get to each other.
function Die:radius()
    return self.size * REACH
end

-- One shove from the throw: faster, and pointed near but never exactly where
-- the die was going. It has to turn the velocity rather than only add to it,
-- or every shove gets capped back onto the same line and the die runs on
-- rails between two walls.
function Die:kick(strength)
    local speed = self:speed()
    if speed > 38 then
        self.vx, self.vy = F.rotate(self.vx, self.vy, F.random(-KICK_TURN, KICK_TURN))
    else
        -- Too slow to have a heading worth keeping: pick a fresh one, from
        -- rest. The vector is a direction only; its length is set below.
        local heading = F.random(0, 359)
        self.vx, self.vy = F.cos(heading), F.sin(heading)
        speed = 0
    end

    local target = speed + strength
    if target > MAX_SPEED then target = MAX_SPEED end
    self.vx, self.vy = F.resize(self.vx, self.vy, F.length(self.vx, self.vy), target)

    self.spin = self.spin + F.random(-strength, strength) / 5
    if self.z <= 0 then
        -- Only a die on the table is lifted; one in the air keeps its arc.
        local lift = strength * 22 / 10 + F.random(0, 66)
        if self.zv > lift then lift = self.zv end
        if lift > MAX_RISE then lift = MAX_RISE end
        self.zv = lift
    end
end

-- The tray's walls. Every edge clipped knocks the die off its line, which is
-- most of what keeps a long throw unpredictable.
function Die:bounceWalls()
    local r = self:radius()
    local left, top = self.trayL + r, self.trayT + r
    local right, bottom = self.trayR - r, self.trayB - r
    local awayX, awayY = 0, 0

    if self.x < left then
        self.x, awayX = left, 1
        self.vx = -self.vx * WALL_BOUNCE / 256
    elseif self.x > right then
        self.x, awayX = right, -1
        self.vx = -self.vx * WALL_BOUNCE / 256
    end
    if self.y < top then
        self.y, awayY = top, 1
        self.vy = -self.vy * WALL_BOUNCE / 256
    elseif self.y > bottom then
        self.y, awayY = bottom, -1
        self.vy = -self.vy * WALL_BOUNCE / 256
    end

    if awayX == 0 and awayY == 0 then return end

    -- A tumbling die hits corner-first and comes off at an angle; whichever
    -- component must point away from the wall is then put back.
    self.vx, self.vy = F.rotate(self.vx, self.vy, F.random(-WALL_TURN, WALL_TURN))
    if awayX ~= 0 then self.vx = F.abs(self.vx) * awayX end
    if awayY ~= 0 then self.vy = F.abs(self.vy) * awayY end

    self.spin = -self.spin * 7 / 10
    self.spinBias = -self.spinBias
    if self.z <= 0 then
        local lift = F.random(0, 73)
        if lift > self.zv then self.zv = lift end
    end
    self.impacts = self.impacts + 1
end

-- Back inside the tray without a bounce: separating a pile can push a die
-- through a wall, and a die that is merely misplaced should be moved, not
-- fired off the other way.
function Die:clampToTray()
    local r = self:radius()
    self.x = F.clamp(self.x, self.trayL + r, self.trayR - r)
    self.y = F.clamp(self.y, self.trayT + r, self.trayB - r)
end

-- One frame of falling, sliding and tumbling.
function Die:integrate()
    self.zv = self.zv - GRAVITY
    self.z = self.z + self.zv

    if self.z <= 0 then
        self.z = 0
        if self.zv < -FLOOR_MIN then
            self.zv = -self.zv * FLOOR_BOUNCE / 256
            self.spin = self.spin + F.random(-self.zv, self.zv) / 7
            self.impacts = self.impacts + 1
        else
            self.zv = 0
        end
        self.vx = self.vx * GROUND_DRAG / 256
        self.vy = self.vy * GROUND_DRAG / 256
        self.spin = self.spin * GROUND_DRAG / 256
    else
        self.vx = self.vx * AIR_DRAG / 256
        self.vy = self.vy * AIR_DRAG / 256
        self.spin = self.spin * AIR_DRAG / 256
    end

    self.x = self.x + self.vx
    self.y = self.y + self.vy
    self:bounceWalls()

    -- A die crossing the tray fast is tumbling fast, so the spin never lags
    -- behind the travel however the last few hits left it.
    local rolling = self:speed() * 7 / 64
    if F.abs(self.spin) < rolling then
        self.spin = rolling * self.spinBias
    end
    self.spin = F.clamp(self.spin, -MAX_SPIN, MAX_SPIN)
    self.angle = F.wrap(self.angle + self.spin, 360)
end

-- The thrown style. Only the energy that is new this frame becomes a shove,
-- so winding keeps feeding the dice, and the moment you stop they coast.
function Die:throwAround(energy)
    local gained = energy - self.lastEnergy
    self.lastEnergy = energy
    if gained > 13 then
        self:kick(gained * 73 / 256 + 13)
    elseif energy > Dice.ENERGY_ONE and self.z <= 0 and self:speed() < 17 then
        -- Nothing sits dead still while the rest of the handful is live.
        self:kick(30)
    end
    self:integrate()
end

-- The "in place" style: hold the reading position, spin on the spot, hop on a
-- sine. Everything reads off the shared energy, so the handful moves as one.
function Die:spinInPlace(energy)
    self.spin = energy * (24 + self.hopRate) * 15 / 25600
    self.angle = F.wrap(self.angle + self.spin, 360)

    local was = self.hopPhase
    self.hopPhase = self.hopPhase + 29

    local height = energy * 49 / 256
    if height > 493 then height = 493 end
    self.z = F.abs(F.sin(self.hopPhase)) * height / F.TRIG

    -- Touching down is when the sine crosses zero: an impact, for the clatter.
    if energy > Dice.ENERGY_ONE and was / 180 ~= self.hopPhase / 180 then
        self.impacts = self.impacts + 1
    end
    if self.hopPhase >= 3600 then self.hopPhase = self.hopPhase - 3600 end
end

function Die:update(energy)
    if self.settled then
        self:updateLanding()
        return
    end

    if Dice.style == Dice.IN_PLACE then
        self:spinInPlace(energy)
    else
        self:throwAround(energy)
    end

    -- Re-roll the face every other frame or so, so the numbers blur in motion.
    if energy > 154 and F.random(0, 1) == 0 then
        self.value = self:randomValue()
    end
end

-- The nearest angle at which the silhouette looks square-on.
function Die:restAngle()
    local step = SYMMETRY[self.spec.shape] or 360
    return (self.angle + step / 2) / step * step
end

function Die:settle(value)
    self.value = value
    self.settled = true
    self.vx, self.vy, self.zv = 0, 0, 0
    self.spin = 0
    self.fromX, self.fromY, self.fromZ = self.x, self.y, self.z
    self.fromAngle, self.toAngle = self.angle, self:restAngle()

    local away = F.length(self.homeX - self.x, self.homeY - self.y)
    self.glideFrames = F.clamp((away + GLIDE_SPEED - 1) / GLIDE_SPEED, GLIDE_MIN, GLIDE_MAX)
    self.glideTotal = self.glideFrames
    self.landFrames = 0
end

-- A landed die takes one short eased slide back to its slot, then squashes as
-- it arrives. Left where the physics dropped them, eight dice are a pile.
function Die:updateLanding()
    if self.glideFrames > 0 then
        self.glideFrames = self.glideFrames - 1
        local u = self.glideFrames * 256 / self.glideTotal   -- 256 -> 0
        local e = 256 - u * u * u / 65536                     -- ease-out cubic
        self.x = self.fromX + (self.homeX - self.fromX) * e / 256
        self.y = self.fromY + (self.homeY - self.fromY) * e / 256
        self.z = self.fromZ * (256 - e) / 256
        self.angle = F.wrap(self.fromAngle + (self.toAngle - self.fromAngle) * e / 256, 360)
        if self.glideFrames == 0 then
            self.x, self.y, self.z = self.homeX, self.homeY, 0
            self.angle = F.wrap(self.toAngle, 360)
            self.landFrames = LAND_FRAMES
        end
    elseif self.landFrames > 0 then
        self.landFrames = self.landFrames - 1
    end
end

-- Done moving: back in its slot, flat on the table, not squashing.
function Die:atRest()
    return self.settled and self.glideFrames == 0 and self.landFrames == 0
end

-- ---------------------------------------------------------------------------
-- Drawing
-- ---------------------------------------------------------------------------
-- `dim` draws the die faded back, for behind the result panel: the Playdate
-- lays a dither over the whole tray, but two bits of grey can't be blended, so
-- the die is simply drawn in lighter shades instead.

-- Vertical lift in px, and a squash factor out of 256 for the landing.
function Die:visualOffsets()
    local squash = 256
    if self.landFrames > 0 then
        squash = 256 - self.landFrames * 64 / LAND_FRAMES
    end
    return -self.z / F.ONE, squash
end

function Die:draw(dim)
    local dy, squash = self:visualOffsets()
    local cx, cy = self.x / F.ONE, self.y / F.ONE + dy
    local r = self.size / 2

    self:drawShadow(r, dy)
    if self.spec.shape == "coin" then
        self:drawCoin(cx, cy, r, squash, dim)
    else
        self:drawPolygonDie(cx, cy, r, squash, dim)
    end

    -- The discarded die of an advantage/disadvantage pair is crossed out.
    if self.dropped then
        Gfx.setColor(dim and Gfx.DARK or Gfx.BLACK)
        local k = r * 85 / 100
        Gfx.thickLine(cx - k, cy - k, cx + k, cy + k, 2)
    end
end

-- A grey ellipse that stays on the table while the die hops above it, and
-- shrinks as it rises: that is what makes the hop read as height.
function Die:drawShadow(r, dy)
    if r < 4 then return end
    local lift = -dy * 256 * 10 / (r * 9)
    if lift > 256 then lift = 256 end
    local w = r * (384 - lift / 2) / 256
    local h = r * (87 - lift * 35 / 256) / 256
    Gfx.setColor(Gfx.LIGHT)
    Gfx.fillEllipse(self.x / F.ONE, self.y / F.ONE + r * 86 / 100, w / 2, h / 2 + 1)
end

-- A d2 flips instead of tumbling: its width is squeezed by the cosine of the
-- spin, so at 90 degrees it is edge-on.
function Die:drawCoin(cx, cy, r, squash, dim)
    local flip = 1024
    if not self.settled then flip = F.abs(F.cos(self.angle)) end
    local rx = r * flip / 1024
    if rx < 1 then rx = 1 end
    local ry = r * squash / 256

    Gfx.setColor(Gfx.WHITE)
    Gfx.fillEllipse(cx, cy, rx, ry)
    Gfx.setColor(dim and Gfx.LIGHT or Gfx.BLACK)
    Gfx.drawEllipse(cx, cy, rx, ry)
    if flip > 410 and r >= 8 and not dim then
        Gfx.setColor(Gfx.LIGHT)
        Gfx.drawEllipse(cx, cy, rx * 78 / 100, ry * 78 / 100)
    end
    if flip > 563 then
        self:drawFace(cx, cy, dim)
    end
end

-- Scratch buffers for the transformed points. Building fresh tables for each
-- die every frame was most of the garbage the game made, and on a 512 KB heap
-- garbage is what runs you out: the collector lets the heap grow well past
-- what is live before it catches up.
local BODY, INSET, FACE = {}, {}, {}

-- Rotate, squash, scale and place unit points into `out`, which is reused.
-- Returns `out` and the number of coordinates written.
local function placeInto(out, pts, radius, cx, cy, c, s, squash)
    local n = 0
    for i = 1, #pts do
        local px = pts[i][1] * radius
        local py = pts[i][2] * radius * squash / 256
        out[n + 1] = cx + F.div(px * c - py * s, 1048576)
        out[n + 2] = cy + F.div(px * s + py * c, 1048576)
        n = n + 2
    end
    return out, n
end

function Die:drawPolygonDie(cx, cy, r, squash, dim)
    local c, s = F.cos(self.angle), F.sin(self.angle)
    local shape = SHAPES[self.spec.shape]

    -- One transform for silhouette and facets alike, so the detail tumbles
    -- with the body instead of sliding around on it.
    local body, n = placeInto(BODY, shape, r, cx, cy, c, s, squash)
    Gfx.setColor(Gfx.WHITE)
    Gfx.fillPolygon(body, n)

    -- Facets in the lightest grey: the mini's greys sit closer together on
    -- the real LCD than in the simulator, and anything darker competes with
    -- the number for the same few pixels.
    if r >= 7 and not dim then
        local facets = FACETS[self.spec.shape]
        Gfx.setColor(Gfx.LIGHT)
        local face, fn = placeInto(FACE, facets.face, r, cx, cy, c, s, squash)
        Gfx.drawPolygon(face, fn)
        -- Each spoke runs from a corner of the inset face to the silhouette.
        -- For every shape but the d20 that is corner i to corner i; the d20's
        -- triangle meets alternate corners of its hexagon.
        local step = #shape / #facets.face
        for i = 1, #facets.face do
            local j = (i - 1) * step + 1
            Gfx.line(face[i * 2 - 1], face[i * 2], body[j * 2 - 1], body[j * 2])
        end
    end

    -- Silhouette last and strongest: it holds the shape together at the
    -- sizes a crowded roll uses. A second, inset outline thickens it.
    Gfx.setColor(dim and Gfx.LIGHT or Gfx.BLACK)
    Gfx.drawPolygon(body, n)
    if r >= 12 and not dim then
        local inset, m = placeInto(INSET, shape, r - 1, cx, cy, c, s, squash)
        Gfx.drawPolygon(inset, m)
    end

    self:drawFace(cx, cy, dim)
end

-- How much of the die the number takes up, in percent of its size.
local FACE_HEIGHT = 40
local FACE_WIDTH = 56

function Die:faceHeight(text)
    return Numerals.fit(text, self.size * FACE_WIDTH / 100, self.size * FACE_HEIGHT / 100)
end

function Die:drawFace(cx, cy, dim)
    local text = self:label()
    Gfx.setColor(dim and Gfx.DARK or Gfx.BLACK)
    Numerals.draw(text, cx, cy, self:faceHeight(text))
end

-- ---------------------------------------------------------------------------
-- A handful at once
-- ---------------------------------------------------------------------------
-- Push overlapping dice apart, then swap the part of their velocity along the
-- line between them: an elastic bounce between equal masses. Returns impacts
-- this frame, walls included, so the clatter follows what you can see.
function Dice.collide(dice)
    local impacts = 0
    for i = 1, #dice do
        impacts = impacts + dice[i].impacts
        dice[i].impacts = 0
    end

    if Dice.style == Dice.IN_PLACE then
        return impacts
    end

    for i = 1, #dice - 1 do
        local a = dice[i]
        if not a.settled then
            for j = i + 1, #dice do
                local b = dice[j]
                if not b.settled then
                    local dx, dy = b.x - a.x, b.y - a.y
                    local reach = a:radius() + b:radius()
                    -- A cheap box test first: both deltas can then be squared
                    -- without any risk of passing 2^31.
                    if F.abs(dx) < reach and F.abs(dy) < reach and
                       dx * dx + dy * dy < reach * reach then
                        local dist = F.length(dx, dy)
                        if dist < 1 then
                            dx, dy, dist = 1, 0, 1
                        end
                        -- Unit normal, times 1024.
                        local nx, ny = dx * 1024 / dist, dy * 1024 / dist
                        local push = (reach - dist) / 2
                        a.x = a.x - nx * push / 1024
                        a.y = a.y - ny * push / 1024
                        b.x = b.x + nx * push / 1024
                        b.y = b.y + ny * push / 1024
                        a:clampToTray()
                        b:clampToTray()

                        -- Only dice that are closing bounce; ones already
                        -- separating just needed the shove above.
                        local closing = ((b.vx - a.vx) * nx + (b.vy - a.vy) * ny) / 1024
                        if closing < 0 then
                            local p = closing * DIE_BOUNCE / 256
                            a.vx = a.vx + p * nx / 1024
                            a.vy = a.vy + p * ny / 1024
                            b.vx = b.vx - p * nx / 1024
                            b.vy = b.vy - p * ny / 1024
                            a.spin = -a.spin * 6 / 10 + closing * 7 / 64
                            b.spin = -b.spin * 6 / 10 - closing * 7 / 64
                            local lift = -closing * 90 / 256
                            if a.z <= 0 and lift > a.zv then a.zv = lift end
                            if b.z <= 0 and lift > b.zv then b.zv = lift end
                            a:capSpeed()
                            b:capSpeed()
                            impacts = impacts + 1
                        end
                    end
                end
            end
        end
    end

    return impacts
end

-- ---------------------------------------------------------------------------
-- Building and scoring a throw
-- ---------------------------------------------------------------------------
-- A throw is described by one table:
--   { spec = <entry of Dice.TYPES>, count = 3, modifier = 2, mode = "normal" }
-- `mode` is "normal", "advantage" or "disadvantage", and only counts for a
-- die type flagged allowAdvantage (the d20).
Dice.MOD_MIN = -20
Dice.MOD_MAX = 20
Dice.MODES = { "normal", "advantage", "disadvantage" }

function Dice.newConfig()
    return { spec = Dice.TYPES[3], count = 1, modifier = 0, mode = "normal" }
end

function Dice.usesAdvantage(config)
    return config.spec.allowAdvantage == true and config.mode ~= "normal"
end

-- How many physical dice make one result: two for a percentile pair, and two
-- for advantage/disadvantage, which is why both share the same code.
function Dice.groupSize(config)
    if config.spec.percentile or Dice.usesAdvantage(config) then
        return 2
    end
    return 1
end

function Dice.build(config)
    local all, groups = {}, {}
    for _ = 1, config.count do
        local group = {}
        if config.spec.percentile then
            group[1] = Die.new(config.spec, "tens")
            group[2] = Die.new(config.spec, "units")
        else
            for i = 1, Dice.groupSize(config) do
                group[i] = Die.new(config.spec)
            end
        end
        for _, die in ipairs(group) do all[#all + 1] = die end
        groups[#groups + 1] = group
    end
    return all, groups
end

-- Which die of an advantage pair counts. Ties keep the first.
local function keptIndex(config, group)
    local a, b = group[1].value, group[2].value
    if config.mode == "advantage" then
        return b > a and 2 or 1
    end
    return b < a and 2 or 1
end

function Dice.groupValue(config, group)
    if config.spec.percentile then
        local tens, units = group[1].value, group[2].value
        if tens == 0 and units == 0 then return 100 end
        return tens + units
    end
    if Dice.usesAdvantage(config) then
        return group[keptIndex(config, group)].value
    end
    return group[1].value
end

function Dice.groupLabel(config, group)
    if config.spec.percentile then
        return string.format("%02d+%d=%d", group[1].value, group[2].value,
            Dice.groupValue(config, group))
    end
    if Dice.usesAdvantage(config) then
        local kept = keptIndex(config, group)
        return group[kept].value .. "(" .. group[3 - kept].value .. ")"
    end
    return tostring(group[1].value)
end

-- Cross out each pair's discarded die as soon as both have landed.
function Dice.markDropped(config, groups)
    if not Dice.usesAdvantage(config) then return end
    for _, group in ipairs(groups) do
        if not group.marked and group[1].settled and group[2].settled then
            group.marked = true
            group[3 - keptIndex(config, group)].dropped = true
        end
    end
end

-- Total with the modifier, and the dice-only subtotal: a natural 20 is about
-- the die, not the total.
function Dice.total(config, groups)
    local diceTotal = 0
    for _, group in ipairs(groups) do
        diceTotal = diceTotal + Dice.groupValue(config, group)
    end
    return diceTotal + config.modifier, diceTotal
end

function Dice.notation(config)
    local text = config.count .. config.spec.key
    if config.modifier > 0 then
        text = text .. "+" .. config.modifier
    elseif config.modifier < 0 then
        text = text .. "-" .. -config.modifier
    end
    if Dice.usesAdvantage(config) then
        text = text .. (config.mode == "advantage" and " adv" or " dis")
    end
    return text
end

-- Advantage changes which results are likely, not which are possible.
function Dice.range(config)
    return config.count + config.modifier,
           config.count * config.spec.sides + config.modifier
end

function Dice.separator(config)
    if config.spec.percentile or Dice.usesAdvantage(config) then
        return ", "
    end
    return "+"
end

-- "4+2+6" on its own, or "(4+2+6)+3" once a modifier is involved. Tighter
-- than the Playdate's, which has three times the width to spend.
function Dice.breakdownText(config, parts)
    local dice = table.concat(parts, Dice.separator(config))
    if config.modifier == 0 then
        return dice
    end
    if #parts > 1 then
        dice = "(" .. dice .. ")"
    end
    return dice .. (config.modifier > 0 and "+" or "-") .. F.abs(config.modifier)
end

return Dice
