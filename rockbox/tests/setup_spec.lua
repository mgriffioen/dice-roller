-- The setup screen: wrapping, clamping, the d20-only row, the options menu.
local H = dofile(arg[2] .. "/harness.lua")
H.wipeSaves()
local Dice = require("dr.dice")
local Game = require("dr.game")
local Gfx = require("dr.gfx")
local History = require("dr.history")
local Input = require("dr.input")
local Settings = require("dr.settings")
local Sfx = require("dr.sfx")
local Setup = require("dr.scenes.setup")

local entered = {}
Game.register("setup", Setup)
Game.register("roll", { enter = function(_, c) entered.roll = c end, update = function() end })
Game.register("history", { enter = function() entered.history = true end, update = function() end })

local function fresh()
    Gfx.init() Input.init()
    Setup.config, Setup.typeIndex, Setup.selected = nil, nil, nil
    Game.switchTo("setup")
end

local function frame()
    H.frameInput()
    H.clearDrawn()
    Game.scene:update()
end

local function selectRow(id)
    for i, f in ipairs(Setup:fields()) do
        if f.id == id then Setup.selected = i return end
    end
    error("no row " .. id)
end

H.test("stepping back from the first die type wraps to the last", function()
    fresh()
    selectRow("type")
    Setup.typeIndex = 1 Setup:refresh()
    H.press("left") frame()
    H.eq(Setup.config.spec.key, "d100", "wrapped backwards")
    H.press("right") frame()
    H.eq(Setup.config.spec.key, "d2", "wrapped forwards")
end)

H.test("count wraps both ways; the modifier clamps at +/-20", function()
    fresh()
    selectRow("count")
    H.press("left") frame()
    H.eq(Setup.config.count, Setup.config.spec.maxCount, "count wrapped back from 1")
    H.press("right") frame()
    H.eq(Setup.config.count, 1)
    selectRow("mod")
    for _ = 1, 30 do H.hold("right") frame() end
    H.eq(Setup.config.modifier, 20, "held >> stops at +20")
    for _ = 1, 50 do H.hold("left") frame() end
    H.eq(Setup.config.modifier, -20, "held << stops at -20")
end)

H.test("the wheel walks the rows and wraps", function()
    fresh()
    local n = #Setup:fields()
    H.eq(Setup.selected, 1)
    H.wheel(-1) frame()
    H.eq(Setup.selected, n, "wheel back from the top row")
    H.wheel(1) frame()
    H.eq(Setup.selected, 1)
    H.wheel(2) frame()
    H.eq(Setup.selected, 3)
end)

H.test("leaving the d20 drops advantage and never strands the cursor", function()
    fresh()
    Setup.typeIndex = 7 Setup:refresh()
    H.eq(Setup.config.spec.key, "d20")
    selectRow("adv")
    H.press("right") frame()
    H.eq(Setup.config.mode, "advantage")
    H.press("left") frame() H.press("left") frame()
    H.eq(Setup.config.mode, "disadvantage", "mode wrapped backwards")
    -- Wheel back up to the die row and step to the d100.
    selectRow("type")
    H.press("right") frame()
    H.eq(Setup.config.spec.key, "d100")
    H.eq(Setup.config.mode, "normal", "advantage dropped")
    H.check(Setup.selected <= #Setup:fields(), "cursor on a row that no longer exists")
end)

H.test("switching to a die with a lower limit clamps the count", function()
    fresh()
    selectRow("count")
    for _ = 1, 7 do H.press("right") frame() end
    H.eq(Setup.config.count, 8)
    Setup.typeIndex = 8 Setup:refresh()
    H.eq(Setup.config.count, 4, "d100 allows four")
end)

H.test("SELECT rolls the current throw; PLAY opens past rolls", function()
    fresh()
    entered = {}
    H.press("select") frame()
    H.check(entered.roll == Setup.config, "roll scene got the config")
    Game.switchTo("setup")
    H.press("play") frame()
    H.check(entered.history, "history opened")
end)

H.test("every die type and value fits on the setup screen", function()
    fresh()
    for t = 1, #Dice.TYPES do
        Setup.typeIndex = t
        for _, mod in ipairs({ -20, 0, 20 }) do
            for _, mode in ipairs(Dice.MODES) do
                Setup.config.count = 8
                Setup.config.modifier = mod
                Setup.config.mode = mode
                Setup:refresh()
                for row = 1, #Setup:fields() do
                    Setup.selected = row
                    -- 240 frames: every hint in the rotation gets drawn.
                    for _ = 1, 4 do
                        Setup.frame = Setup.frame + 59
                        frame()
                    end
                end
            end
        end
    end
end)

H.test("the options menu toggles sound and style, saves them, and quits", function()
    fresh()
    Sfx.enabled = true
    Dice.setStyle(Dice.SCATTER)
    H.menuAnswers = { 0, 1, -2 }     -- sound, style, then back out
    H.press("menu") frame()
    H.eq(Sfx.enabled, false)
    H.eq(Dice.style, Dice.IN_PLACE)
    H.eq(#H.menusShown, 3, "menu stays open until backed out of")
    H.eq(H.menusShown[3][1], "Sound: off", "label follows the setting")
    Settings.load()
    H.eq(Settings.get("sound"), "off")
    H.eq(Settings.get("rollStyle"), "in place")

    Game.running = true
    H.menuAnswers = { 3 }
    H.press("menu") frame()
    H.eq(Game.running, false, "Quit")
    Game.running = true
    Dice.setStyle(Dice.SCATTER)
    Sfx.enabled = true
end)

H.test("clear history from the menu", function()
    fresh()
    History.entries = { { notation = "1d6", total = 4, breakdown = "4", typeKey = "d6",
        count = 1, modifier = 0, mode = "normal" } }
    H.menuAnswers = { 2, -2 }
    H.press("menu") frame()
    H.eq(#History.entries, 0)
end)

H.done("setup")
