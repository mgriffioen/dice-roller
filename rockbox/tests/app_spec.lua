-- The bundled file, end to end: boot it, spin, read the result, browse it,
-- and leave cleanly when the iPod is plugged into a computer.
local H = dofile(arg[2] .. "/harness.lua")
H.wipeSaves()

-- Load the bundle exactly as the iPod would, minus the main loop.
DICE_ROLLER_NO_RUN = true
local chunk = assert(loadfile(H.TMP .. "/dice_roller.lua"))
local App = chunk()
H.check(type(App) == "table" and App.boot, "the bundle returns App")

local Game = require("dr.game")
local History = require("dr.history")

local function frames(n, fn)
    for i = 1, n do
        if fn then fn(i) end
        require("dr.input").collect(0)
        H.clearDrawn()
        App.frame()
    end
end

H.test("boot lands on the setup screen", function()
    App.boot()
    frames(1)
    H.eq(Game.scene, Game.scenes.setup)
    H.check(H.sawText("DICE ROLLER"), "title drawn")
    H.check(H.sawText("1d6"), "default throw")
end)

H.test("spin the wheel, the dice land, the total is shown and remembered", function()
    App.boot()
    History.clear()
    -- One tap per frame: two taps inside 50ms read as one, as they should.
    frames(2, function() H.press("right") end)     -- d6 -> d10 on the die row
    H.wheel(1)                                     -- down to HOW MANY
    frames(1)
    frames(2, function() H.press("right") end)     -- three dice
    H.check(H.sawText("3d10"), "set up 3d10")
    H.press("select")
    frames(2)                              -- one to switch, one to draw
    H.eq(Game.scene, Game.scenes.roll)
    H.check(H.sawText("spin the wheel"), "roll prompt")

    frames(30, function() H.wheel(2) end)
    local n = 0
    while Game.scenes.roll.state ~= "result" do
        frames(1)
        n = n + 1
        H.check(n < 300, "never landed")
    end
    frames(10)
    H.check(H.sawText("3d10"), "notation on the result")
    H.check(H.sawText("SELECT again"), "result hints")
    H.eq(#History.entries, 1)
    H.eq(History.latest().notation, "3d10")
    local total = History.latest().total
    H.check(total >= 3 and total <= 30, "total " .. total)

    -- Over to past rolls, where it is waiting.
    H.press("menu") frames(1)
    H.press("play") frames(2)
    H.eq(Game.scene, Game.scenes.history)
    H.check(H.sawText("3d10"), "listed in past rolls")
end)

H.test("plugging into a computer ends the app", function()
    App.boot()
    App.exitCode = nil
    H.raw(rb.SYS_USB_CONNECTED)
    frames(1)
    H.eq(Game.running, false)
    H.eq(App.exitCode, rb.PLUGIN_USB_CONNECTED)
end)

H.test("the main loop runs at 20fps and stops on Quit", function()
    App.boot()
    local start = rb.current_tick()
    local count = 0
    local realFrame = App.frame
    App.frame = function()
        realFrame()
        count = count + 1
        if count == 40 then Game.quit() end
    end
    App.run()
    App.frame = realFrame
    H.eq(count, 40)
    H.eq(rb.current_tick() - start, 40 * App.FRAME_TICKS, "ticks for 40 frames")
end)

H.done("app")
