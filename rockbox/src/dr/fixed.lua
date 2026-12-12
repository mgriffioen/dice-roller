-- Integer maths for an integer-only Lua.
--
-- Rockbox builds its Lua with `long` as the number type. That changes more
-- than it looks like it should:
--
--   * `7 / 2` is 3, and `-7 / 2` is -3: division truncates toward zero.
--   * `-1 % 8` is -1, not 7: `%` is C's remainder, so wrapping an index
--     backwards past 1 with `(i - 2) % n + 1` lands on 0 rather than n.
--   * `0.5` is a syntax error. A file containing one does not load at all.
--   * There is no math.sin, math.cos, math.sqrt, math.atan or math.floor
--     (floor and ceil exist, but return their argument unchanged).
--   * `long` is 32 bits on the iPod, so anything past 2^31 wraps negative.
--
-- So everything that moves is kept in fixed point: positions and speeds in
-- 1/64ths of a pixel, trig values in 1/1024ths, and angles as whole degrees.
-- This module is the handful of helpers that makes that bearable.

local M = {}

-- Sub-pixel precision for anything that moves. 64 rather than 256 keeps the
-- squares that collision tests need comfortably inside 32 bits: the far corner
-- of a 138px screen is 8832 units away, and 8832^2 + 7040^2 is about 1.3e8.
M.ONE = 64

-- Trig results are scaled by this, so sin(90) == TRIG.
M.TRIG = 1024

-- A quarter wave, sampled every degree. Generated once with
--   floor(sin(d * pi / 180) * 1024 + 0.5)
-- on a machine that has floats; the rest of the circle is folded onto it.
local QUARTER = {
    [0] = 0, 18, 36, 54, 71, 89, 107, 125, 143, 160,
    178, 195, 213, 230, 248, 265, 282, 299, 316, 333,
    350, 367, 384, 400, 416, 433, 449, 465, 481, 496,
    512, 527, 543, 558, 573, 587, 602, 616, 630, 644,
    658, 672, 685, 698, 711, 724, 737, 749, 761, 773,
    784, 796, 807, 818, 828, 839, 849, 859, 868, 878,
    887, 896, 904, 912, 920, 928, 935, 943, 949, 956,
    962, 968, 974, 979, 984, 989, 994, 998, 1002, 1005,
    1008, 1011, 1014, 1016, 1018, 1020, 1022, 1023, 1023, 1024,
    1024,
}

-- A true modulo: the result always has the sign of `n`, so wrapping an index
-- backwards works the way it does in standard Lua.
function M.wrap(v, n)
    local r = v % n
    if r < 0 then r = r + n end
    return r
end

-- Step a 1-based index by `delta`, wrapping at both ends.
function M.cycle(index, delta, n)
    return M.wrap(index - 1 + delta, n) + 1
end

function M.clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

function M.abs(v)
    if v < 0 then return -v end
    return v
end

function M.sign(v)
    if v < 0 then return -1 end
    return 1
end

-- Division that rounds to nearest instead of truncating toward zero, so that
-- scaling a negative value down is not biased toward the origin.
function M.div(a, b)
    if b < 0 then a, b = -a, -b end
    if a >= 0 then
        return (a + b / 2) / b
    end
    return -((-a + b / 2) / b)
end

-- sin and cos of a whole number of degrees, times TRIG.
function M.sin(deg)
    deg = M.wrap(deg, 360)
    if deg <= 90 then return QUARTER[deg] end
    if deg <= 180 then return QUARTER[180 - deg] end
    if deg <= 270 then return -QUARTER[deg - 180] end
    return -QUARTER[360 - deg]
end

function M.cos(deg)
    return M.sin(deg + 90)
end

-- Largest integer whose square does not exceed n. Newton's method from above:
-- every step is an integer division, and it settles in a handful of steps for
-- anything this game asks it.
function M.isqrt(n)
    if n < 2 then
        if n < 0 then return 0 end
        return n
    end
    local x = n
    local y = (x + 1) / 2
    while y < x do
        x = y
        y = (x + n / x) / 2
    end
    return x
end

-- Length of a vector, for the speed of a die. Both components are in 1/64 px
-- and stay under a few thousand, so the squares are safe.
function M.length(x, y)
    return M.isqrt(x * x + y * y)
end

-- Rotate (x, y) by a whole number of degrees.
function M.rotate(x, y, deg)
    local c, s = M.cos(deg), M.sin(deg)
    return M.div(x * c - y * s, M.TRIG), M.div(x * s + y * c, M.TRIG)
end

-- Scale a vector to a new length without needing its direction as an angle.
function M.resize(x, y, length, newLength)
    if length <= 0 then return 0, 0 end
    return M.div(x * newLength, length), M.div(y * newLength, length)
end

-- A uniformly random integer in [lo, hi]. math.random(lo, hi) on Rockbox is
-- rand() % (hi - lo + 1) + lo, which is fine: rand() there is xoroshiro64**,
-- whose low bits are as good as its high ones.
function M.random(lo, hi)
    return math.random(lo, hi)
end

-- Scale `v` by num/den, rounding to nearest.
function M.scale(v, num, den)
    return M.div(v * num, den)
end

return M
