-- Scene 2: spin the click wheel to throw the dice, then show the total.
--
-- The wheel stands in for the Playdate's crank, almost exactly: each step is
-- 15 degrees of turn, so the same 540-degree throw is a turn and a half of
-- the wheel, and either direction winds the dice up.

local Dice = require("dr.dice")
local F = require("dr.fixed")
local Game = require("dr.game")
local Gfx = require("dr.gfx")
local History = require("dr.history")
local Input = require("dr.input")
local Layout = require("dr.layout")
local Numerals = require("dr.numerals")
local Sfx = require("dr.sfx")

local RollScene = {}

-- Frame counts are the Playdate's scaled from 30fps to 20.
RollScene.CRANK_TARGET = 540     -- degrees of wheel before the dice may land
local SETTLE_GAP = 3             -- frames between one die landing and the next
local REVEAL_DELAY = 9           -- frames from the last die to the panel
local OVERLAY_FRAMES = 7
local CLATTER_GAP = 2

local ENERGY_MAX = 14 * Dice.ENERGY_ONE
local ENERGY_DECAY = 230         -- of 256 per frame: 0.93 at 30fps
local SETTLE_BELOW = 384         -- 1.5: slow enough to let the dice land
local SETTLE_ENERGY = 410        -- 1.6: what keeps landing dice in the air

-- Holding SELECT winds the throw too, at this many degrees per repeat, for a
-- quick roll without spinning -- the Playdate's hold-A fallback.
local SELECT_DEGREES = 30

local TRAY_X, TRAY_Y, TRAY_W, TRAY_H = 2, 12, 134, 78

local PANEL_X, PANEL_W = 4, 130
local PANEL_Y, PANEL_H = 12, 86

function RollScene:enter(config)
    self.config = config
    self.dice, self.groups = Dice.build(config)
    Layout.arrange(self.groups, TRAY_X, TRAY_Y, TRAY_W, TRAY_H)
    self:reset()
end

function RollScene:reset()
    self.state = "ready"        -- ready -> tumbling -> settling -> result
    self.energy = 0
    self.cranked = 0
    self.frame = 0
    self.settleIndex = 0
    self.settleTimer = 0
    self.revealTimer = 0
    self.overlayFrames = 0
    self.result = nil
    self.hintAngle = 0
    self.clatterFrame = -CLATTER_GAP
    for _, die in ipairs(self.dice) do
        die:rest()
    end
    for _, group in ipairs(self.groups) do
        group.marked = false
    end
end

-- ---------------------------------------------------------------------------
-- Update
-- ---------------------------------------------------------------------------
function RollScene:update()
    self.frame = self.frame + 1

    if Input.pressed("menu") then
        Sfx.back()
        Game.boost(false)
        Game.switchTo("setup")
        return
    end

    if self.state == "ready" or self.state == "tumbling" then
        self:updateThrow()
    elseif self.state == "settling" then
        self:updateSettle()
    else
        self:updateResult()
    end

    Game.boost(self.state == "tumbling" or self.state == "settling")

    for _, die in ipairs(self.dice) do
        die:update(self.energy)
    end

    -- The clatter follows real impacts, not a timer.
    local impacts = Dice.collide(self.dice)
    if impacts > 0 and self.frame - self.clatterFrame >= CLATTER_GAP then
        self.clatterFrame = self.frame
        Sfx.tumble()
    end

    self:draw()
end

-- Degrees of "crank" this frame, from the wheel (either way round) and the
-- SELECT fallback.
function RollScene:windThisFrame()
    local degrees = F.abs(Input.wheel()) * Input.WHEEL_DEGREES
    if Input.stepped("select") then
        degrees = degrees + SELECT_DEGREES
    end
    return degrees
end

function RollScene:updateThrow()
    local degrees = self:windThisFrame()
    if degrees > 0 then
        self.cranked = self.cranked + degrees
        -- 0.05 energy per degree, as on the Playdate.
        self.energy = self.energy + degrees * Dice.ENERGY_ONE / 20
        if self.energy > ENERGY_MAX then self.energy = ENERGY_MAX end
        if self.state == "ready" then
            self.state = "tumbling"
        end
    end

    -- Energy bleeds away every frame, so the dice slow the moment you stop.
    self.energy = self.energy * ENERGY_DECAY / 256

    if self.state == "tumbling" and self.cranked >= RollScene.CRANK_TARGET
            and self.energy < SETTLE_BELOW then
        self.state = "settling"
        self.settleTimer = SETTLE_GAP
    end
end

function RollScene:updateSettle()
    self.energy = SETTLE_ENERGY

    if self.settleIndex < #self.dice then
        self.settleTimer = self.settleTimer + 1
        if self.settleTimer >= SETTLE_GAP then
            self.settleTimer = 0
            self.settleIndex = self.settleIndex + 1
            local die = self.dice[self.settleIndex]
            die:settle(die:randomValue())
            Sfx.land()
            Dice.markDropped(self.config, self.groups)
        end
        return
    end

    self.energy = 0
    self.revealTimer = self.revealTimer + 1
    if self.revealTimer >= REVEAL_DELAY then
        self:computeResult()
        Sfx.reveal()
        self.state = "result"
    end
end

function RollScene:updateResult()
    self.energy = 0
    if self.overlayFrames < OVERLAY_FRAMES then
        self.overlayFrames = self.overlayFrames + 1
    end
    if Input.pressed("select") then
        Sfx.select()
        self:reset()
    end
end

function RollScene:computeResult()
    local config = self.config
    local parts = {}
    local high, low = nil, nil

    for _, group in ipairs(self.groups) do
        local value = Dice.groupValue(config, group)
        parts[#parts + 1] = Dice.groupLabel(config, group)
        if high == nil or value > high then high = value end
        if low == nil or value < low then low = value end
    end

    local total, diceTotal = Dice.total(config, self.groups)

    -- A natural 20 is about the die, not the total, so this reads the dice
    -- subtotal and ignores the modifier. Under advantage it is the kept die.
    local banner = nil
    if config.spec.key == "d20" and config.count == 1 then
        if diceTotal == 20 then banner = "NATURAL 20!"
        elseif diceTotal == 1 then banner = "NATURAL 1" end
    end

    self.result = {
        notation = Dice.notation(config),
        total = total,
        diceTotal = diceTotal,
        modifier = config.modifier,
        parts = parts,
        high = high,
        low = low,
        banner = banner,
    }
    History.record(config, self.result)
end

-- ---------------------------------------------------------------------------
-- Draw
-- ---------------------------------------------------------------------------
-- Dice first, chrome over them: a die hopping high at the back of the tray
-- passes behind the header instead of over it, without needing a clip rect.
function RollScene:draw()
    Gfx.clear(Gfx.WHITE)

    local dim = self.state == "result"
    for _, die in ipairs(self.dice) do
        die:draw(dim)
    end

    Gfx.bar(0, 10)
    Gfx.text(Gfx.fit(Dice.notation(self.config), 76), 2, 1)
    Gfx.text("MENU back", Gfx.W - 2, 1, "right")

    if self.state == "result" then
        self:drawOverlay()
    else
        self:drawThrowUI()
    end
end

function RollScene:drawThrowUI()
    -- Progress toward a throw that is allowed to land.
    local x, y, w, h = 22, 92, 110, 6
    local progress = self.cranked * (w - 2) / RollScene.CRANK_TARGET
    if progress > w - 2 then progress = w - 2 end

    Gfx.setColor(Gfx.WHITE)
    Gfx.fillRect(0, y - 1, Gfx.W, h + 2)
    Gfx.setColor(Gfx.BLACK)
    Gfx.drawRect(x, y, w, h)
    if progress > 0 then
        Gfx.setColor(Gfx.DARK)
        Gfx.fillRect(x + 1, y + 1, progress, h - 2)
    end

    self:drawWheelHint(10, y + 3)

    Gfx.bar(Gfx.H - 10, 10)
    local message
    if self.state == "ready" then
        message = "spin the wheel to roll"
    elseif self.cranked < RollScene.CRANK_TARGET then
        message = "keep spinning..."
    else
        message = "let go - landing"
    end
    Gfx.text(message, Gfx.W / 2, Gfx.H - 9, "center")
end

-- A tiny click wheel with a dot going round it, faster as the throw builds.
function RollScene:drawWheelHint(cx, cy)
    self.hintAngle = F.wrap(self.hintAngle + 12 + self.energy * 18 / Dice.ENERGY_ONE, 360)
    Gfx.setColor(Gfx.BLACK)
    Gfx.drawEllipse(cx, cy, 5, 5)
    local hx = cx + F.cos(self.hintAngle) * 4 / F.TRIG
    local hy = cy + F.sin(self.hintAngle) * 4 / F.TRIG
    Gfx.fillRect(hx - 1, hy - 1, 2, 2)
end

function RollScene:drawOverlay()
    local r = self.result

    -- Slide up from below the screen, easing out.
    local u = (OVERLAY_FRAMES - self.overlayFrames) * 256 / OVERLAY_FRAMES
    local y = PANEL_Y + (Gfx.H - PANEL_Y) * (u * u * u / 65536) / 256
    Gfx.panel(PANEL_X, y, PANEL_W, PANEL_H)

    local cx = PANEL_X + PANEL_W / 2
    local inner = PANEL_W - 8
    -- While the panel is still sliding up, its lower lines are below the
    -- screen; only lines that are on it are drawn.
    local bottom = Gfx.H - 10
    local function line(text, ly)
        if ly + Gfx.fontHeight() <= bottom then
            Gfx.text(text, cx, ly, "center")
        end
    end

    Gfx.setColor(Gfx.BLACK)
    line(Gfx.fit(r.notation, inner), y + 4)

    -- Big, shrunk to fit once a total runs to several digits.
    local total = tostring(r.total)
    local height = Numerals.fit(total, inner, 30)
    if y + 28 + height / 2 <= bottom then
        Numerals.draw(total, cx, y + 28, height)
    end

    -- Whatever is most worth saying about this roll.
    local aside = r.banner
    if aside == nil and self.config.count > 1 then
        aside = "high " .. r.high .. "  low " .. r.low
    end
    local lineY = y + 46
    if aside then
        Gfx.setColor(Gfx.DARK)
        line(Gfx.fit(aside, inner), lineY)
        lineY = lineY + 11
    else
        lineY = lineY + 4
    end

    Gfx.setColor(Gfx.BLACK)
    local lines = Gfx.wrap(Dice.breakdownText(self.config, r.parts), inner,
        (PANEL_Y + PANEL_H - 4 - (lineY - y + PANEL_Y)) / 9)
    for i, text in ipairs(lines) do
        line(text, lineY + (i - 1) * 9)
    end

    Gfx.bar(Gfx.H - 10, 10)
    Gfx.text("SELECT again MENU back", Gfx.W / 2, Gfx.H - 9, "center")
end

return RollScene
