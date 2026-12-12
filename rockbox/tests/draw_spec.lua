-- Drawing and layout: every shape at every size, numerals, the solver.
local H = dofile(arg[2] .. "/harness.lua")
local Dice = require("dr.dice")
local Gfx = require("dr.gfx")
local Layout = require("dr.layout")
local Numerals = require("dr.numerals")
local F = require("dr.fixed")

H.test("every die type draws at every size and angle, in every state", function()
    Gfx.init()
    for _, spec in ipairs(Dice.TYPES) do
        local roles = spec.percentile and { "tens", "units" } or { "normal" }
        for _, role in ipairs(roles) do
            local die = Dice.Die.new(spec, role)
            for size = Layout.MIN_DIE, Layout.MAX_DIE, 2 do
                die.size = size
                die:setHome(69, 50)
                for angle = 0, 359, 23 do
                    die.angle = angle
                    die.z = (angle % 3) * 200
                    die.settled = angle % 2 == 0
                    die.landFrames = angle % 6
                    die.dropped = angle % 5 == 0
                    die.value = die:randomValue()
                    die:draw(false)
                    die:draw(true)
                end
            end
        end
    end
    -- And the facet geometry exists for every shape the types name.
    for _, spec in ipairs(Dice.TYPES) do
        if spec.shape ~= "coin" then
            H.check(Dice.SHAPES[spec.shape], "no silhouette for " .. spec.shape)
            H.check(Dice.FACETS[spec.shape], "no facets for " .. spec.shape)
        end
    end
end)

H.test("every digit has a glyph that actually draws strokes", function()
    Gfx.init()
    for d = 0, 9 do
        H.check(Numerals.GLYPHS[tostring(d)], "no glyph for " .. d)
        H.calls = 0
        Numerals.draw(tostring(d), 60, 50, 24)
        H.check(H.calls > 0, "digit " .. d .. " drew nothing")
    end
end)

H.test("numerals: widths scale, too-wide numbers shrink to fit", function()
    H.check(Numerals.width("8", 40) > Numerals.width("8", 20), "width scales with height")
    H.check(Numerals.width("88", 20) > Numerals.width("8", 20), "and with digits")
    for _, text in ipairs({ "7", "42", "380", "-20" }) do
        local h = Numerals.fit(text, 50, 30)
        H.check(Numerals.width(text, h) <= 51, text .. " does not fit at " .. h)
    end
end)

H.test("a die's number never outgrows the die, and bigger dice get bigger numbers", function()
    for _, spec in ipairs(Dice.TYPES) do
        local die = Dice.Die.new(spec)
        local last = 0
        for size = Layout.MIN_DIE, Layout.MAX_DIE do
            die.size = size
            local label = spec.percentile and "90" or tostring(spec.sides)
            local h = die:faceHeight(label)
            H.check(Numerals.width(label, h) <= size, spec.key .. " face wider than die at " .. size)
            H.check(h >= last, spec.key .. " face shrank as the die grew")
            last = h
        end
    end
end)

H.test("the layout keeps every die inside the tray at every count", function()
    local x, y, w, h = 2, 12, 134, 78
    for _, spec in ipairs(Dice.TYPES) do
        local modes = spec.allowAdvantage and Dice.MODES or { "normal" }
        for _, mode in ipairs(modes) do
            for count = 1, spec.maxCount do
                local c = { spec = spec, count = count, modifier = 0, mode = mode }
                local dice, groups = Dice.build(c)
                Layout.arrange(groups, x, y, w, h)
                for i, die in ipairs(dice) do
                    local r = die.size / 2
                    local cx, cy = die.homeX / F.ONE, die.homeY / F.ONE
                    H.check(cx - r >= x and cx + r <= x + w and cy - r >= y and cy + r <= y + h,
                        Dice.notation(c) .. ": die " .. i .. " off the tray at " .. cx .. "," .. cy
                        .. " size " .. die.size)
                    H.check(die.size >= 10, Dice.notation(c) .. ": dice too small to read")
                end
            end
        end
    end
end)

H.test("polygon and ellipse fills stay on screen and survive degenerate input", function()
    Gfx.init()
    Gfx.fillPolygon({ 10, 10, 10, 10, 10, 10 })
    Gfx.fillPolygon({ 0, -20, 30, 200, -10, 50 })
    Gfx.fillEllipse(5, 5, 0, 0)
    Gfx.drawEllipse(60, 60, 1, 0)
    Gfx.fillEllipse(60, 60, 20, 8)
end)

H.test("text wraps on spaces and fits", function()
    local lines = Gfx.wrap("(17+3+12+9+20+1+4+18)+20", 120, 2)
    for _, l in ipairs(lines) do H.check(Gfx.textWidth(l) <= 120, l) end
    lines = Gfx.wrap("17(4), 9(2), 20(13), 11(8), 3(3), 19(1), 7(5), 16(2)", 120, 3)
    H.check(#lines <= 3, "too many lines")
    for _, l in ipairs(lines) do H.check(Gfx.textWidth(l) <= 120, l) end
    H.eq(Gfx.fit("abcdefghij", 36), "abcd..")
end)

H.done("drawing")
