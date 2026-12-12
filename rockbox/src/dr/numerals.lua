-- Numbers drawn as strokes, so the total and the larger dice faces can be any
-- height rather than the system font's one size.
--
-- The same chamfered digits as the Playdate version, but on an integer grid:
-- a digit is 62 units wide and 100 tall, and a point at (31, 50) is scaled by
-- height / 100 at draw time. Below MIN_STROKE pixels the strokes run into each
-- other on a screen this coarse, so small faces use the system font instead,
-- which was drawn for exactly that size.

local F = require("dr.fixed")
local Gfx = require("dr.gfx")

local Numerals = {}

local WIDTH = 62
local GAP = 18          -- between digits
local C = 20            -- corner chamfer
local UNIT = 100        -- glyph height

Numerals.MIN_STROKE = 10

local W = WIDTH
local GLYPHS = {
    ["0"] = { { C,0, W-C,0, W,C, W,UNIT-C, W-C,UNIT, C,UNIT, 0,UNIT-C, 0,C, C,0 } },
    ["1"] = { { 4,26, 31,0 }, { 31,0, 31,UNIT }, { 9,UNIT, 53,UNIT } },
    ["2"] = { { 0,C, C,0, W-C,0, W,C, W,36, 2,UNIT, W,UNIT } },
    ["3"] = { { 0,C, C,0, W-C,0, W,C, W,36, W-C,50, W,64, W,UNIT-C, W-C,UNIT, C,UNIT, 0,UNIT-C },
              { 20,50, W-C,50 } },
    ["4"] = { { 46,0, 0,68, W,68 }, { 46,0, 46,UNIT } },
    ["5"] = { { W,0, 0,0, 0,40, W-C,40, W,60, W,UNIT-C, W-C,UNIT, C,UNIT, 0,UNIT-C } },
    ["6"] = { { W,18, W-C,0, C,0, 0,C, 0,UNIT-C, C,UNIT, W-C,UNIT, W,UNIT-C, W,60,
                W-C,46, C,46, 0,58 } },
    ["7"] = { { 0,0, W,0, 19,UNIT } },
    ["8"] = { { C,0, W-C,0, W,C, W,38, W-C,50, W,62, W,UNIT-C, W-C,UNIT, C,UNIT,
                0,UNIT-C, 0,62, C,50, 0,38, 0,C, C,0 },
              { C,50, W-C,50 } },
    ["9"] = { { 0,UNIT-18, C,UNIT, W-C,UNIT, W,UNIT-C, W,C, W-C,0, C,0, 0,C, 0,40,
                C,54, W-C,54, W,42 } },
}
Numerals.GLYPHS = GLYPHS

-- Width in pixels of `text` drawn `height` tall.
function Numerals.width(text, height)
    local n = #text
    if n == 0 then return 0 end
    if height < Numerals.MIN_STROKE then
        return Gfx.textWidth(text)
    end
    return F.div((n * WIDTH + (n - 1) * GAP) * height, UNIT)
end

-- The largest height, up to maxHeight, at which `text` fits maxWidth.
function Numerals.fit(text, maxWidth, maxHeight)
    local n = #text
    if n == 0 then return maxHeight end
    local perUnit = n * WIDTH + (n - 1) * GAP
    local h = maxHeight
    if F.div(perUnit * h, UNIT) > maxWidth then
        h = maxWidth * UNIT / perUnit
    end
    if h < 1 then h = 1 end
    return h
end

local function strokeWeight(height)
    local w = height * 17 / 100
    if w < 1 then w = 1 end
    if w > 3 then w = 3 end
    return w
end

-- Centred on (cx, cy), in the current colour.
function Numerals.draw(text, cx, cy, height)
    if #text == 0 then return end
    if height < Numerals.MIN_STROKE then
        Gfx.text(text, cx + 1, cy - Gfx.fontHeight() / 2, "center")
        return
    end
    local weight = strokeWeight(height)
    local x0 = cx - Numerals.width(text, height) / 2
    local y0 = cy - height / 2
    for i = 1, #text do
        local glyph = GLYPHS[string.sub(text, i, i)]
        if glyph then
            for _, stroke in ipairs(glyph) do
                local px = x0 + F.div(stroke[1] * height, UNIT)
                local py = y0 + F.div(stroke[2] * height, UNIT)
                for p = 3, #stroke - 1, 2 do
                    local qx = x0 + F.div(stroke[p] * height, UNIT)
                    local qy = y0 + F.div(stroke[p + 1] * height, UNIT)
                    Gfx.thickLine(px, py, qx, qy, weight)
                    px, py = qx, qy
                end
            end
        end
        x0 = x0 + F.div((WIDTH + GAP) * height, UNIT)
    end
end

return Numerals
