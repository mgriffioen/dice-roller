-- The integer helpers everything else stands on.
local H = dofile(arg[2] .. "/harness.lua")
local F = require("dr.fixed")

H.test("this really is the device's Lua: integers, C-style % and /", function()
    H.eq(7 / 2, 3, "7/2")
    H.eq(-7 / 2, -3, "-7/2 truncates toward zero")
    H.eq(-1 % 8, -1, "-1 % 8 is C's remainder")
    H.eq(math.sin, nil, "no math.sin")
    H.check(loadstring("return 0.5") == nil, "a decimal literal must not even compile")
end)

H.test("wrap and cycle go backwards past the start", function()
    H.eq(F.wrap(-1, 8), 7)
    H.eq(F.wrap(-9, 8), 7)
    H.eq(F.wrap(8, 8), 0)
    H.eq(F.cycle(1, -1, 8), 8, "stepping back from the first item")
    H.eq(F.cycle(8, 1, 8), 1, "stepping on from the last item")
    H.eq(F.cycle(1, -3, 3), 1)
end)

H.test("div rounds to nearest in both directions", function()
    H.eq(F.div(7, 2), 4)
    H.eq(F.div(-7, 2), -4)
    H.eq(F.div(5, 3), 2)
    H.eq(F.div(-5, 3), -2)
    H.eq(F.div(10, -4), -3)
end)

H.test("sin and cos are symmetric all the way round", function()
    for d = -720, 720 do
        local s, c = F.sin(d), F.cos(d)
        H.eq(F.sin(-d), -s, "odd at " .. d)
        H.eq(F.sin(d + 360), s, "periodic at " .. d)
        local len = s * s + c * c
        H.check(len > 1024 * 1024 - 3000 and len < 1024 * 1024 + 3000,
            "unit length at " .. d .. ": " .. len)
    end
    H.eq(F.sin(90), 1024) H.eq(F.cos(0), 1024) H.eq(F.cos(180), -1024)
end)

H.test("isqrt is exact", function()
    for n = 0, 5000 do
        local r = F.isqrt(n)
        H.check(r * r <= n and (r + 1) * (r + 1) > n, "isqrt(" .. n .. ")")
    end
    -- (r + 1)^2 would itself overflow 32 bits at the top of the range, so
    -- the upper bound is checked as n - r^2 <= 2r instead.
    for _, n in ipairs({ 65535, 65536, 1000000, 123456789, 2147395600 }) do
        local r = F.isqrt(n)
        H.check(r * r <= n and n - r * r <= 2 * r, "isqrt(" .. n .. ")")
    end
end)

H.test("rotate keeps a vector's length", function()
    for deg = -180, 180, 7 do
        local x, y = F.rotate(300, -120, deg)
        local before, after = F.length(300, -120), F.length(x, y)
        H.check(F.abs(before - after) <= 2, "length after " .. deg .. ": " .. after)
    end
    local x, y = F.rotate(256, 0, 90)
    H.eq(x, 0) H.eq(y, 256)
end)

H.test("resize sets a length and keeps the direction", function()
    local x, y = F.resize(300, 400, 500, 50)
    H.eq(x, 30) H.eq(y, 40)
    x, y = F.resize(0, 0, 0, 50)
    H.eq(x, 0) H.eq(y, 0)
end)

H.done("fixed-point")
