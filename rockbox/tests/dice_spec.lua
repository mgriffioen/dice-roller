-- The rules: faces, percentile, advantage, ranges, naturals, notation.
local H = dofile(arg[2] .. "/harness.lua")
local Dice = require("dr.dice")

local function config(key, count, modifier, mode)
    return { spec = Dice.typeByKey(key), count = count or 1, modifier = modifier or 0,
             mode = mode or "normal" }
end

H.test("every die produces every face and nothing else", function()
    for _, spec in ipairs(Dice.TYPES) do
        if not spec.percentile then
            local seen = {}
            local die = Dice.Die.new(spec)
            for _ = 1, spec.sides * 60 do
                local v = die:randomValue()
                H.check(v >= 1 and v <= spec.sides, spec.key .. " rolled " .. v)
                seen[v] = true
            end
            for v = 1, spec.sides do
                H.check(seen[v], spec.key .. " never rolled " .. v)
            end
        end
    end
end)

H.test("percentile: tens and units, and 00 + 0 is 100", function()
    local c = config("d100")
    local _, groups = Dice.build(c)
    local g = groups[1]
    H.eq(g[1].role, "tens") H.eq(g[2].role, "units")
    g[1].value, g[2].value = 0, 0
    H.eq(Dice.groupValue(c, g), 100)
    H.eq(Dice.groupLabel(c, g), "00+0=100")
    g[1].value, g[2].value = 70, 3
    H.eq(Dice.groupValue(c, g), 73)
    H.eq(Dice.groupLabel(c, g), "70+3=73")
    for _ = 1, 500 do
        local t, u = g[1]:randomValue(), g[2]:randomValue()
        H.check(t % 10 == 0 and t >= 0 and t <= 90, "tens " .. t)
        H.check(u >= 0 and u <= 9, "units " .. u)
    end
end)

H.test("advantage keeps the higher, disadvantage the lower, one crossed out", function()
    for _, mode in ipairs({ "advantage", "disadvantage" }) do
        local c = config("d20", 1, 0, mode)
        local _, groups = Dice.build(c)
        local g = groups[1]
        H.eq(#g, 2, "a pair")
        g[1].value, g[2].value = 4, 17
        g[1].settled, g[2].settled = true, true
        H.eq(Dice.groupValue(c, g), mode == "advantage" and 17 or 4)
        Dice.markDropped(c, groups)
        H.check(g[1].dropped ~= g[2].dropped, "exactly one die is crossed out")
        H.eq(g[mode == "advantage" and 1 or 2].dropped, true)
    end
end)

H.test("over many rolls, disadvantage < normal < advantage", function()
    local function mean(mode)
        local c = config("d20", 1, 0, mode)
        local sum = 0
        for _ = 1, 3000 do
            local _, groups = Dice.build(c)
            sum = sum + Dice.total(c, groups)
        end
        return sum / 3000
    end
    local dis, normal, adv = mean("disadvantage"), mean("normal"), mean("advantage")
    H.check(dis < normal and normal < adv, dis .. " / " .. normal .. " / " .. adv)
end)

H.test("totals stay inside the advertised range for every combination", function()
    for _, spec in ipairs(Dice.TYPES) do
        for _, count in ipairs({ 1, 2, spec.maxCount }) do
            for _, mod in ipairs({ Dice.MOD_MIN, -3, 0, 5, Dice.MOD_MAX }) do
                local modes = spec.allowAdvantage and Dice.MODES or { "normal" }
                for _, mode in ipairs(modes) do
                    local c = { spec = spec, count = count, modifier = mod, mode = mode }
                    local low, high = Dice.range(c)
                    for _ = 1, 25 do
                        local _, groups = Dice.build(c)
                        local total = Dice.total(c, groups)
                        H.check(total >= low and total <= high,
                            Dice.notation(c) .. " gave " .. total)
                    end
                end
            end
        end
    end
end)

H.test("a natural 20 is about the die, not the total", function()
    local c = config("d20", 1, 7)
    local _, groups = Dice.build(c)
    groups[1][1].value = 13
    local total, diceTotal = Dice.total(c, groups)
    H.eq(total, 20) H.eq(diceTotal, 13)
    c = config("d20", 1, -2)
    _, groups = Dice.build(c)
    groups[1][1].value = 20
    total, diceTotal = Dice.total(c, groups)
    H.eq(total, 18) H.eq(diceTotal, 20)
end)

H.test("notation and breakdown read the way they should", function()
    H.eq(Dice.notation(config("d6", 3, 2)), "3d6+2")
    H.eq(Dice.notation(config("d8", 1, -4)), "1d8-4")
    H.eq(Dice.notation(config("d20", 2, 0, "advantage")), "2d20 adv")
    H.eq(Dice.notation(config("d6", 1, 0, "advantage")), "1d6", "no advantage off the d20")
    H.eq(Dice.breakdownText(config("d6", 3, 0), { "4", "2", "6" }), "4+2+6")
    H.eq(Dice.breakdownText(config("d6", 3, 3), { "4", "2", "6" }), "(4+2+6)+3")
    H.eq(Dice.breakdownText(config("d6", 1, -2), { "4" }), "4-2")
    H.eq(Dice.breakdownText(config("d20", 2, 0, "advantage"), { "17(4)", "9(2)" }), "17(4), 9(2)")
    local low, high = Dice.range(config("d6", 3, 2))
    H.eq(low, 5) H.eq(high, 20)
end)

H.test("an unknown style is ignored", function()
    H.eq(Dice.setStyle("in place"), "in place")
    H.eq(Dice.setStyle("sideways"), "in place")
    H.eq(Dice.setStyle("scatter"), "scatter")
end)

H.done("dice")
