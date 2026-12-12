-- Shared setup for the specs: a fake `rb` and a few assertions.
--
-- Runs under rblua, the Rockbox Lua core built for the desktop (see
-- tools/hostlua), so every spec executes with the iPod's integer-only
-- semantics. That is the point: a stray 0.5 is a syntax error here exactly
-- as it is on the device, and -1 % 8 is -1 here as it is there.
--
-- The fake rb records what gets drawn rather than drawing it. Two things are
-- checked on every call, because on a 138x110 screen they are the easiest
-- mistakes to make and the hardest to spot without the device:
--   * every argument is a number (a nil coordinate is a crash on the iPod)
--   * every string drawn fits inside the screen

local SRC, TESTS, TMP = arg[1], arg[2], arg[3]
package.path = SRC .. "/?.lua;" .. TESTS .. "/?.lua"

local H = {}
H.SRC, H.TESTS, H.TMP = SRC, TESTS, TMP

-- ---------------------------------------------------------------------------
-- Assertions
-- ---------------------------------------------------------------------------
H.failures = 0

function H.check(cond, message)
    if not cond then
        error(message or "check failed", 2)
    end
end

function H.eq(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected)
            .. ", got " .. tostring(actual), 2)
    end
end

local current = "?"
function H.test(name, fn)
    current = name
    H.resetRb()
    local ok, err = pcall(fn)
    if not ok then
        H.failures = H.failures + 1
        host_print("FAIL  " .. name .. "\n      " .. tostring(err))
    end
end

function H.done(suite)
    if H.failures > 0 then
        error(H.failures .. " " .. suite .. " check(s) failed", 0)
    end
    host_print("all " .. suite .. " checks passed")
end

-- ---------------------------------------------------------------------------
-- Fake rb
-- ---------------------------------------------------------------------------
local W, HT = 138, 110
local FONT_W, FONT_H = 6, 8

H.drawn = {}        -- per-frame record of text drawn: { text, x, y }
H.calls = 0
H.beeps = {}
H.menuAnswers = {}  -- what rb.do_menu returns, in order; -2 when exhausted
H.menusShown = {}

local queue = {}    -- pending button codes
local tick = 0

local function num(v, what)
    if type(v) ~= "number" then
        error(what .. " got " .. type(v) .. " instead of a number", 3)
    end
end

local function textFits(x, y, text)
    num(x, "lcd_putsxy x")
    num(y, "lcd_putsxy y")
    H.check(type(text) == "string", "lcd_putsxy text is " .. type(text))
    local w = #text * FONT_W
    if x < 0 or x + w > W or y < 0 or y + FONT_H > HT then
        error(string.format("text %q at (%d,%d) is %dpx wide and runs off the %dx%d screen",
            text, x, y, w, W, HT), 3)
    end
    H.drawn[#H.drawn + 1] = { text = text, x = x, y = y }
end

local buttons = {
    BUTTON_NONE = 0,
    BUTTON_SELECT = 1, BUTTON_MENU = 2, BUTTON_LEFT = 4, BUTTON_RIGHT = 8,
    BUTTON_SCROLL_FWD = 16, BUTTON_SCROLL_BACK = 32, BUTTON_PLAY = 64,
    BUTTON_REL = 33554432, BUTTON_REPEAT = 67108864,
}
H.buttons = buttons

function H.resetRb()
    queue = {}
    H.drawn = {}
    H.calls = 0
    H.beeps = {}
    H.menuAnswers = {}
    H.menusShown = {}
    rb = {
        LCD_WIDTH = W, LCD_HEIGHT = HT, LCD_DEPTH = 2, HZ = 100,
        FONT_SYSFIXED = -1, FONT_UI = 0,
        LCD_DEFAULT_FG = 0, LCD_DEFAULT_BG = 3,
        PLUGIN_GAMES_DATA_DIR = TMP,
        SYS_USB_CONNECTED = -1879048192,
        PLUGIN_OK = 0, PLUGIN_USB_CONNECTED = 256,
        buttons = buttons,
    }
    local function counted(name, check)
        rb[name] = function(...)
            H.calls = H.calls + 1
            if check then check(...) end
        end
    end
    local function ints(n, name)
        return function(...)
            local args = { ... }
            for i = 1, n do num(args[i], name .. " arg " .. i) end
        end
    end
    counted("lcd_clear_display")
    counted("lcd_update")
    counted("lcd_setfont", ints(1, "lcd_setfont"))
    counted("lcd_set_drawmode", ints(1, "lcd_set_drawmode"))
    counted("lcd_set_foreground", function(c)
        num(c, "lcd_set_foreground")
        H.check(c >= 0 and c <= 3, "grey level " .. c .. " out of 0..3")
    end)
    counted("lcd_set_background", ints(1, "lcd_set_background"))
    counted("lcd_fillrect", ints(4, "lcd_fillrect"))
    counted("lcd_drawrect", ints(4, "lcd_drawrect"))
    counted("lcd_drawline", ints(4, "lcd_drawline"))
    counted("lcd_hline", ints(3, "lcd_hline"))
    counted("lcd_vline", ints(3, "lcd_vline"))
    counted("lcd_drawpixel", ints(2, "lcd_drawpixel"))
    rb.lcd_putsxy = function(x, y, text)
        H.calls = H.calls + 1
        textFits(x, y, text)
    end
    rb.font_getstringsize = function(text)
        return 0, #text * FONT_W, FONT_H
    end
    rb.beep_play = function(freq, ms, amp)
        num(freq, "beep freq") num(ms, "beep ms") num(amp, "beep amp")
        H.beeps[#H.beeps + 1] = freq
    end
    rb.splash = function() end
    rb.do_menu = function(title, items, selected)
        H.check(type(items) == "table", "do_menu items")
        H.menusShown[#H.menusShown + 1] = items
        local answer = table.remove(H.menuAnswers, 1)
        if answer == nil then return -2 end
        return answer
    end

    -- Input: a queue of codes, and a clock that only moves when something
    -- waits on it, so frame timing is deterministic.
    rb.current_tick = function() return tick end
    rb.button_get = function(block)
        local code = table.remove(queue, 1)
        return code or 0
    end
    rb.button_get_w_tmo = function(ticks)
        local code = table.remove(queue, 1)
        if code then return code end
        tick = tick + ticks
        return 0
    end
end

-- Queue a press of a named button, with its release: what a tap produces.
local NAMES = {
    select = buttons.BUTTON_SELECT, menu = buttons.BUTTON_MENU,
    play = buttons.BUTTON_PLAY, left = buttons.BUTTON_LEFT,
    right = buttons.BUTTON_RIGHT,
}
function H.press(name)
    local code = NAMES[name]
    queue[#queue + 1] = code
    queue[#queue + 1] = code + buttons.BUTTON_REL
end

function H.hold(name)
    queue[#queue + 1] = NAMES[name] + buttons.BUTTON_REPEAT
end

-- Wheel steps: positive is clockwise. The driver posts the first step plain
-- and the rest with the repeat flag.
function H.wheel(steps)
    local code = steps > 0 and buttons.BUTTON_SCROLL_FWD or buttons.BUTTON_SCROLL_BACK
    for i = 1, (steps > 0 and steps or -steps) do
        queue[#queue + 1] = i == 1 and code or code + buttons.BUTTON_REPEAT
    end
end

function H.raw(code)
    queue[#queue + 1] = code
end

-- Feed everything queued into Input and start a frame with it.
function H.frameInput()
    local Input = require("dr.input")
    Input.collect(0)
    Input.beginFrame()
end

-- Whether any text drawn since the last clear contains `needle`.
function H.sawText(needle)
    for _, t in ipairs(H.drawn) do
        if string.find(t.text, needle, 1, true) then return true end
    end
    return false
end

function H.clearDrawn()
    H.drawn = {}
end

-- Throw away any saved files, so a spec starts from a fresh install.
function H.wipeSaves()
    os.remove(TMP .. "/dice_roller.cfg")
    os.remove(TMP .. "/dice_roller.log")
end

-- Forget loaded modules, for specs that need a fresh copy of module state.
function H.reload()
    for name in pairs(package.loaded) do
        if string.sub(name, 1, 3) == "dr." then package.loaded[name] = nil end
    end
end

H.resetRb()
return H
