-- Saving: settings and the last 20 rolls, and surviving bad files.
local H = dofile(arg[2] .. "/harness.lua")
H.wipeSaves()
local Dice = require("dr.dice")
local Game = require("dr.game")
local Gfx = require("dr.gfx")
local History = require("dr.history")
local Input = require("dr.input")
local Settings = require("dr.settings")
local Storage = require("dr.storage")
local HistoryScene = require("dr.scenes.history")

local function roll(key, count, modifier, mode, total)
    local c = { spec = Dice.typeByKey(key), count = count, modifier = modifier, mode = mode }
    History.record(c, { notation = Dice.notation(c), total = total, parts = { tostring(total) } })
    return c
end

local function writeFile(name, text)
    local f = io.open(H.TMP .. "/" .. name, "w") f:write(text) f:close()
end

H.test("newest first, capped at 20, and it survives a reload", function()
    History.clear()
    for i = 1, 25 do roll("d6", 1, 0, "normal", i) end
    H.eq(#History.entries, 20)
    H.eq(History.latest().total, 25)
    History.entries = {}
    History.load()
    H.eq(#History.entries, 20, "reloaded")
    H.eq(History.entries[1].total, 25) H.eq(History.entries[20].total, 6)
end)

H.test("an entry rebuilds its throw exactly", function()
    History.clear()
    roll("d20", 2, 3, "disadvantage", 15)
    History.load()
    local c = History.configOf(History.latest())
    H.eq(c.spec.key, "d20") H.eq(c.count, 2) H.eq(c.modifier, 3) H.eq(c.mode, "disadvantage")
    H.eq(History.latest().notation, "2d20+3 dis")
end)

H.test("stale values are clamped; unknown die types refuse to load", function()
    local c = History.configOf({ typeKey = "d100", count = 12, modifier = 99, mode = "advantage" })
    H.eq(c.count, 4) H.eq(c.modifier, 20) H.eq(c.mode, "normal")
    c = History.configOf({ typeKey = "d6", count = -3, modifier = -99, mode = "sideways" })
    H.eq(c.count, 1) H.eq(c.modifier, -20) H.eq(c.mode, "normal")
    H.eq(History.configOf({ typeKey = "d7", count = 1, modifier = 0 }), nil)
end)

H.test("a corrupt or future-version file is discarded, not half-read", function()
    writeFile("dice_roller.log", "v2\n1d6\t4\t4\td6\t1\t0\tnormal\n")
    History.load()
    H.eq(#History.entries, 0, "future version")
    writeFile("dice_roller.log", "garbage\x00\x01\n")
    History.load()
    H.eq(#History.entries, 0, "garbage")
    writeFile("dice_roller.log", "v1\n1d6\tfour\t4\td6\t1\t0\tnormal\n2d6\t7\t3+4\td6\t2\t0\tnormal\n")
    History.load()
    H.eq(#History.entries, 1, "the bad line is skipped, the good one kept")
    H.eq(History.entries[1].total, 7)
end)

H.test("Storage.int refuses anything that isn't a whole number", function()
    H.eq(Storage.int("12"), 12) H.eq(Storage.int("-7"), -7)
    H.eq(Storage.int("12abc"), nil) H.eq(Storage.int("1.5"), nil)
    H.eq(Storage.int(""), nil) H.eq(Storage.int(nil), nil)
end)

H.test("tabs in a field cannot break the file", function()
    History.clear()
    local c = { spec = Dice.typeByKey("d6"), count = 1, modifier = 0, mode = "normal" }
    History.record(c, { notation = "1d6\tx", total = 3, parts = { "3" } })
    History.load()
    H.eq(#History.entries, 1)
    H.eq(History.entries[1].typeKey, "d6")
end)

H.test("settings survive a reload and ignore a history write", function()
    Settings.set("rollStyle", "in place")
    Settings.set("sound", "off")
    roll("d6", 1, 0, "normal", 3)
    Settings.values = {}
    Settings.load()
    H.eq(Settings.get("rollStyle"), "in place")
    H.eq(Settings.get("sound"), "off")
    writeFile("dice_roller.cfg", "v9\nsound\ton\n")
    Settings.load()
    H.eq(Settings.get("sound", "fallback"), "fallback", "future version discarded")
end)

-- The page itself.
Game.register("history", HistoryScene)
local rolled = nil
Game.register("roll", { enter = function(_, c) rolled = c end, update = function() end })
Game.register("setup", { enter = function() end, update = function() end, adopt = function() end })

local function frame()
    H.frameInput()
    H.clearDrawn()
    Game.scene:update()
end

H.test("an empty history is navigable rather than a crash", function()
    Gfx.init() Input.init()
    History.clear()
    Game.switchTo("history")
    H.wheel(3) frame()
    H.press("select") frame()
    H.check(H.sawText("No rolls yet."), "empty message")
end)

H.test("browsing wraps and scrolls, and SELECT rolls the entry again", function()
    Gfx.init() Input.init()
    History.clear()
    for i = 1, 12 do roll("d8", 2, i - 6, "normal", i) end
    Game.switchTo("history")
    H.wheel(-1) frame()
    H.eq(HistoryScene.selected, 12, "wrapped to the oldest")
    H.eq(HistoryScene.offset, 12 - HistoryScene.ROWS, "scrolled to show it")
    H.check(H.sawText("12/12"), "position shown")
    H.wheel(1) frame()
    H.eq(HistoryScene.selected, 1) H.eq(HistoryScene.offset, 0)
    H.wheel(2) frame()
    H.press("select") frame()
    H.check(rolled ~= nil, "rolled again")
    H.eq(rolled.modifier, 4, "the third-newest roll had +4")
end)

H.test("every row fits, with the longest notations and totals", function()
    Gfx.init() Input.init()
    History.clear()
    for _ = 1, 20 do roll("d100", 4, -20, "normal", 380) end
    roll("d20", 8, 20, "disadvantage", 180)
    Game.switchTo("history")
    for _ = 1, 21 do H.wheel(1) frame() end
end)

H.done("history")
