-- The throw is really a throw: dice travel, bounce, stay in the tray and
-- end up flat in their slots -- in fixed point, on 32-bit integers.
local H = dofile(arg[2] .. "/harness.lua")
local Dice = require("dr.dice")
local F = require("dr.fixed")
local Game = require("dr.game")
local Gfx = require("dr.gfx")
local Input = require("dr.input")

local Roll = require("dr.scenes.roll")
Game.register("roll", Roll)
Game.register("setup", { enter = function() end, update = function() end })

H.wipeSaves()

local function config(key, count, mode)
    return { spec = Dice.typeByKey(key), count = count, modifier = 0, mode = mode or "normal" }
end

-- Spin the wheel `steps` per frame for `frames` frames, then let go, and run
-- until the result is up. Calls `watch(frame)` after every frame.
local function throw(c, steps, frames, watch)
    Gfx.init()
    Input.init()
    Game.switchTo("roll", c)
    local n = 0
    while Roll.state ~= "result" do
        n = n + 1
        H.check(n < 800, "the throw never finished (state " .. Roll.state .. ")")
        if n <= frames then H.wheel(steps) end
        H.frameInput()
        H.clearDrawn()
        Roll:update()
        if watch then watch(n) end
    end
    return n
end

local function inTray(die)
    local r = die:radius()
    return die.x >= die.trayL + r and die.x <= die.trayR - r and
           die.y >= die.trayT + r and die.y <= die.trayB - r
end

for _, style in ipairs(Dice.STYLES) do
    H.test(style .. ": a full throw reaches a valid total in reasonable time", function()
        Dice.setStyle(style)
        for _, key in ipairs({ "d6", "d20", "d100", "d2" }) do
            local c = config(key, key == "d100" and 4 or 8)
            local frames = throw(c, 2, 30)
            H.check(frames < 300, key .. " took " .. frames .. " frames")
            local low, high = Dice.range(c)
            H.check(Roll.result.total >= low and Roll.result.total <= high, "total")
        end
    end)
end

H.test("scatter: every die travels, none in lockstep, none leaves the tray", function()
    Dice.setStyle(Dice.SCATTER)
    local c = config("d6", 8)
    local far, prev, same = {}, {}, {}
    throw(c, 3, 25, function(frame)
        for i, die in ipairs(Roll.dice) do
            if not die.settled then
                H.check(inTray(die), "die " .. i .. " left the tray at frame " .. frame)
                H.check(die.z >= 0, "die " .. i .. " sank below the table")
            end
            local d = F.length(die.x - die.homeX, die.y - die.homeY) / F.ONE
            if d > (far[i] or 0) then far[i] = d end
        end
        -- Lockstep: two dice with identical velocity frame after frame.
        for i = 1, #Roll.dice - 1 do
            local a, b = Roll.dice[i], Roll.dice[i + 1]
            if a.vx ~= 0 and a.vx == b.vx and a.vy == b.vy then
                same[i] = (same[i] or 0) + 1
            end
        end
    end)
    for i = 1, #Roll.dice do
        -- The tray is 134x78; a die that never got 15px from its slot was not thrown.
        H.check((far[i] or 0) >= 15, "die " .. i .. " only travelled " .. tostring(far[i]))
        H.check((same[i] or 0) < 5, "dice " .. i .. " and " .. (i + 1) .. " moved in lockstep")
    end
end)

H.test("both styles end with every die flat, still and home", function()
    for _, style in ipairs(Dice.STYLES) do
        Dice.setStyle(style)
        throw(config("d12", 6), 2, 30)
        for _ = 1, 20 do H.frameInput() Roll:update() end
        for i, die in ipairs(Roll.dice) do
            H.check(die:atRest(), style .. ": die " .. i .. " still moving")
            H.eq(die.x, die.homeX, style .. ": die " .. i .. " x")
            H.eq(die.y, die.homeY, style .. ": die " .. i .. " y")
            H.eq(die.z, 0, style .. ": die " .. i .. " height")
        end
    end
end)

H.test("in place: dice hold their slots while hopping and spinning", function()
    Dice.setStyle(Dice.IN_PLACE)
    local hopped, spun, clatter = false, false, 0
    throw(config("d8", 4), 3, 25, function()
        for _, die in ipairs(Roll.dice) do
            if not die.settled then
                H.eq(die.x, die.homeX, "in place x") H.eq(die.y, die.homeY, "in place y")
                if die.z > 0 then hopped = true end
                if die.spin ~= 0 then spun = true end
            end
        end
        clatter = clatter + #H.beeps
        H.beeps = {}
    end)
    H.check(hopped, "never hopped") H.check(spun, "never spun")
    H.check(clatter > 0, "never clattered")
    Dice.setStyle(Dice.SCATTER)
end)

H.test("overlapping dice are pushed apart; head-on dice bounce apart", function()
    Dice.setStyle(Dice.SCATTER)
    local spec = Dice.typeByKey("d6")
    local a, b = Dice.Die.new(spec), Dice.Die.new(spec)
    for _, d in ipairs({ a, b }) do d.size = 24 d:setTray(2, 12, 134, 78) end
    a.x, a.y, b.x, b.y = 60 * F.ONE, 50 * F.ONE, 66 * F.ONE, 50 * F.ONE
    a.vx, b.vx = 200, -200
    local impacts = Dice.collide({ a, b })
    H.check(b.x - a.x > 6 * F.ONE, "not pushed apart")
    H.check(a.vx < 0 and b.vx > 0, "did not bounce: " .. a.vx .. ", " .. b.vx)
    H.check(impacts > 0, "no impact reported")

    -- Already separating: shoved apart, but not bounced a second time.
    a.x, b.x = 60 * F.ONE, 66 * F.ONE
    a.vx, b.vx = -100, 100
    Dice.collide({ a, b })
    H.eq(a.vx, -100, "separating die bounced") H.eq(b.vx, 100, "separating die bounced")

    -- A landed die does not shove the ones still in the air.
    a.x, b.x = 60 * F.ONE, 62 * F.ONE
    a.settled = true
    local ax = a.x
    Dice.collide({ a, b })
    H.eq(a.x, ax, "a settled die was moved")
end)

H.test("a violent throw stays on screen and inside 32 bits", function()
    Dice.setStyle(Dice.SCATTER)
    throw(config("d20", 8), 24, 40, function(frame)
        for i, die in ipairs(Roll.dice) do
            H.check(F.abs(die.vx) <= 400 and F.abs(die.vy) <= 400,
                "die " .. i .. " speed ran away at frame " .. frame)
            H.check(die.z / F.ONE < 15, "die " .. i .. " flew off the top: z=" .. die.z)
        end
    end)
end)

H.done("physics")
