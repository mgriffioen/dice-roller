-- Beeps, through rb.beep_play: a square wave mixed into the headphone output.
-- The mini has no speaker, so these are only heard with headphones in.
--
-- Rockbox has one beep channel, and each beep cuts off the last, so the two
-- notes of the reveal are queued a few frames apart instead of overlapping
-- the way the Playdate's synth voices can.

local Sfx = { enabled = true }

local AMP = 5000            -- of 32767: present, not startling, over music
local queue = {}

local function beep(freq, ms, amp)
    if not Sfx.enabled or not rb.beep_play then return end
    rb.beep_play(freq, ms, amp or AMP)
end

-- Play `freq` after `frames` frames.
local function later(frames, freq, ms)
    queue[#queue + 1] = { frames = frames, freq = freq, ms = ms }
end

function Sfx.update()
    local i = 1
    while i <= #queue do
        local note = queue[i]
        note.frames = note.frames - 1
        if note.frames <= 0 then
            beep(note.freq, note.ms)
            table.remove(queue, i)
        else
            i = i + 1
        end
    end
end

function Sfx.move()   beep(660, 12, 3000) end
function Sfx.select() beep(880, 35) end
function Sfx.back()   beep(440, 35) end

-- A die hitting the table: a low click, pitched a little differently each time.
function Sfx.land()   beep(180 + math.random(0, 120), 25) end

-- Dice clattering while in the air.
function Sfx.tumble() beep(1600 + math.random(0, 800), 6, 2500) end

function Sfx.reveal()
    beep(523, 70)
    later(2, 784, 120)
end

return Sfx
