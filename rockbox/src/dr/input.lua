-- The click wheel and the five buttons, read once per frame.
--
-- Rockbox delivers input as a queue of events rather than a state to poll:
-- a press, then repeats while held, then a release, each a button code with
-- flags OR-ed in. The wheel arrives as BUTTON_SCROLL_FWD / _BACK, one event
-- per step -- 24 to a turn on the mini (96 sensor clicks, 4 per step).
--
-- One wrinkle shapes this module: the wheel driver only posts a step when
-- the queue is empty, and drops it otherwise. So the queue is drained not
-- just once a frame but continuously while the frame waits out its time --
-- that is what lets a fast spin register every step instead of one per frame.

local Input = {}

-- Degrees of wheel per step: what lets the roll scene treat the wheel exactly
-- as the Playdate treats its crank.
Input.WHEEL_DEGREES = 15

local NAMES = {}            -- button code -> "select", "menu", ...
local REL, REPEAT = 0x02000000, 0x04000000
local SCROLL_FWD, SCROLL_BACK = 0x10, 0x20

-- Two records, swapped each frame: one being filled from the queue, one
-- being read by the scenes. Reused rather than rebuilt, to make no garbage.
local function fresh()
    return { pressed = {}, repeated = {}, wheel = 0, system = nil }
end

local function empty(record)
    for k in pairs(record.pressed) do record.pressed[k] = nil end
    for k in pairs(record.repeated) do record.repeated[k] = nil end
    record.wheel = 0
    record.system = nil
end

local pending, frame = fresh(), fresh()

function Input.init()
    local b = rb.buttons or {}
    REL = b.BUTTON_REL or REL
    REPEAT = b.BUTTON_REPEAT or REPEAT
    SCROLL_FWD = b.BUTTON_SCROLL_FWD or SCROLL_FWD
    SCROLL_BACK = b.BUTTON_SCROLL_BACK or SCROLL_BACK
    NAMES = {}
    if b.BUTTON_SELECT then NAMES[b.BUTTON_SELECT] = "select" end
    if b.BUTTON_MENU then NAMES[b.BUTTON_MENU] = "menu" end
    if b.BUTTON_PLAY then NAMES[b.BUTTON_PLAY] = "play" end
    if b.BUTTON_LEFT then NAMES[b.BUTTON_LEFT] = "left" end
    if b.BUTTON_RIGHT then NAMES[b.BUTTON_RIGHT] = "right" end
    pending, frame = fresh(), fresh()
end

-- Strip the flags off an event: bit tests without a bit library, using the
-- fact that every flag here is a single bit above the button codes.
local function split(code)
    local released, repeated = false, false
    if code >= REPEAT and (code / REPEAT) % 2 == 1 then
        repeated = true
        code = code - REPEAT
    end
    if code >= REL and (code / REL) % 2 == 1 then
        released = true
        code = code - REL
    end
    return code, released, repeated
end

-- Record one event into the frame being gathered.
function Input.feed(code)
    if code == nil or code == 0 then return end
    if code < 0 then
        -- A system event (USB plugged in, power off...): the high bit is set,
        -- which makes it negative in a 32-bit long.
        pending.system = code
        return
    end
    local base, released, repeated = split(code)
    if base == SCROLL_FWD then
        if not released then pending.wheel = pending.wheel + 1 end
        return
    elseif base == SCROLL_BACK then
        if not released then pending.wheel = pending.wheel - 1 end
        return
    end
    local name = NAMES[base]
    if name and not released then
        if repeated then
            pending.repeated[name] = true
        else
            pending.pressed[name] = true
        end
    end
end

-- Drain the queue for up to `ticks` ticks (1/100 s), returning early only
-- when the time is up. A timeout of 0 just empties what is waiting.
function Input.collect(ticks)
    local deadline = rb.current_tick() + ticks
    repeat
        local left = deadline - rb.current_tick()
        local code
        if left > 0 then
            code = rb.button_get_w_tmo(left)
        else
            code = rb.button_get(false)
        end
        Input.feed(code)
    until rb.current_tick() >= deadline and (code == nil or code == 0)
end

-- Start a frame: everything gathered since the last one becomes current.
function Input.beginFrame()
    frame, pending = pending, frame
    empty(pending)
end

-- Pressed this frame (the first press, not the auto-repeat).
function Input.pressed(name)
    return frame.pressed[name] == true
end

-- Pressed, or held long enough to repeat: for values you step through.
function Input.stepped(name)
    return frame.pressed[name] == true or frame.repeated[name] == true
end

-- Held long enough to repeat this frame.
function Input.held(name)
    return frame.repeated[name] == true
end

-- Net wheel steps this frame: positive clockwise.
function Input.wheel()
    return frame.wheel
end

function Input.system()
    return frame.system
end

return Input
