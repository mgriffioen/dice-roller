-- Drawing on the iPod's screen.
--
-- The Rockbox Lua API gives rectangles, lines, horizontal/vertical lines,
-- pixels and text, and nothing else: no polygons, no ellipses, no line width.
-- A die is a convex polygon and a coin is an ellipse, so this module fills
-- both a scanline at a time with lcd_hline -- one C call per row, which is
-- about as cheap as drawing gets from Lua.
--
-- Colour is the other thing that differs. The mini's LCD is 2 bits deep: four
-- shades, where 0 is black and 3 is white. The Playdate version is 1-bit and
-- fakes grey with dither patterns; here the two middle shades are real, so the
-- facets are drawn dark grey and the shadows light grey instead.

local F = require("dr.fixed")

local Gfx = {}

local DRMODE_FG = 2       -- only the set pixels of text are drawn
local FONT_W, FONT_H = 6, 8

Gfx.W, Gfx.H = 138, 110

-- Filled in by Gfx.init once the screen's depth is known.
Gfx.BLACK, Gfx.DARK, Gfx.LIGHT, Gfx.WHITE = 0, 1, 2, 3

local current = nil

function Gfx.init()
    Gfx.W, Gfx.H = rb.LCD_WIDTH, rb.LCD_HEIGHT
    local depth = rb.LCD_DEPTH or 2
    if rb.lcd_rgbpack then
        -- A colour screen (a nano or a video, say): pack the same four greys.
        Gfx.BLACK = rb.lcd_rgbpack(0, 0, 0)
        Gfx.DARK = rb.lcd_rgbpack(85, 85, 85)
        Gfx.LIGHT = rb.lcd_rgbpack(170, 170, 170)
        Gfx.WHITE = rb.lcd_rgbpack(255, 255, 255)
    elseif depth >= 2 then
        -- Greyscale: levels 0..max, black at 0. The mini is 0..3.
        local max = 1
        for _ = 1, depth do max = max * 2 end
        max = max - 1
        Gfx.BLACK, Gfx.WHITE = 0, max
        Gfx.DARK, Gfx.LIGHT = F.div(max, 3), F.div(max * 2, 3)
    else
        -- 1-bit: there is no grey, so detail falls back to black.
        Gfx.BLACK, Gfx.DARK, Gfx.LIGHT, Gfx.WHITE = 1, 1, 0, 0
    end

    if rb.lcd_setfont and rb.FONT_SYSFIXED then
        rb.lcd_setfont(rb.FONT_SYSFIXED)
    end
    if rb.font_getstringsize and rb.FONT_SYSFIXED then
        local _, w, h = rb.font_getstringsize("0", rb.FONT_SYSFIXED)
        if w and w > 0 then FONT_W, FONT_H = w, h end
    end
    if rb.lcd_set_drawmode then rb.lcd_set_drawmode(DRMODE_FG) end
    rb.lcd_set_background(Gfx.WHITE)
    current = nil
end

function Gfx.fontWidth() return FONT_W end
function Gfx.fontHeight() return FONT_H end

function Gfx.setColor(c)
    if c ~= current then
        rb.lcd_set_foreground(c)
        current = c
    end
end

function Gfx.clear(c)
    Gfx.setColor(c or Gfx.WHITE)
    rb.lcd_fillrect(0, 0, Gfx.W, Gfx.H)
end

function Gfx.update()
    rb.lcd_update()
end

function Gfx.fillRect(x, y, w, h)
    if w > 0 and h > 0 then rb.lcd_fillrect(x, y, w, h) end
end

function Gfx.drawRect(x, y, w, h)
    if w > 0 and h > 0 then rb.lcd_drawrect(x, y, w, h) end
end

function Gfx.line(x1, y1, x2, y2)
    rb.lcd_drawline(x1, y1, x2, y2)
end

-- Lines thicker than one pixel, as parallel copies offset across the line's
-- minor axis. Crude, but at the sizes this screen allows a 2px stroke is the
-- thickest anything gets.
function Gfx.thickLine(x1, y1, x2, y2, weight)
    rb.lcd_drawline(x1, y1, x2, y2)
    if weight <= 1 then return end
    local steep = F.abs(y2 - y1) > F.abs(x2 - x1)
    for k = 1, weight - 1 do
        local o = (k + 1) / 2
        if k % 2 == 0 then o = -o end
        if steep then
            rb.lcd_drawline(x1 + o, y1, x2 + o, y2)
        else
            rb.lcd_drawline(x1, y1 + o, x2, y2 + o)
        end
    end
end

-- A closed outline through a flat list of points {x1, y1, x2, y2, ...}.
-- `n`, the number of coordinates to use, lets a scratch buffer be reused.
function Gfx.drawPolygon(pts, n)
    n = n or #pts
    for i = 1, n - 1, 2 do
        local j = i + 2
        if j > n then j = 1 end
        rb.lcd_drawline(pts[i], pts[i + 1], pts[j], pts[j + 1])
    end
end

-- Fill a convex polygon: for each row, the leftmost and rightmost crossing
-- among its edges is the whole span, because a convex shape is never more
-- than one span wide.
function Gfx.fillPolygon(pts, n)
    n = n or #pts
    if n < 6 then return end
    local top, bottom = pts[2], pts[2]
    for i = 4, n, 2 do
        local y = pts[i]
        if y < top then top = y end
        if y > bottom then bottom = y end
    end
    if top < 0 then top = 0 end
    if bottom > Gfx.H - 1 then bottom = Gfx.H - 1 end

    for y = top, bottom do
        local left, right = nil, nil
        for i = 1, n - 1, 2 do
            local j = i + 2
            if j > n then j = 1 end
            local x1, y1, x2, y2 = pts[i], pts[i + 1], pts[j], pts[j + 1]
            if y1 > y2 then x1, y1, x2, y2 = x2, y2, x1, y1 end
            if y >= y1 and y <= y2 then
                local x
                if y2 == y1 then
                    x = x1
                    if left == nil or x2 < left then left = x2 end
                    if right == nil or x2 > right then right = x2 end
                else
                    x = x1 + F.div((y - y1) * (x2 - x1), y2 - y1)
                end
                if left == nil or x < left then left = x end
                if right == nil or x > right then right = x end
            end
        end
        if left then rb.lcd_hline(left, right, y) end
    end
end

-- Half-width of an ellipse row `dy` away from the centre.
local function halfWidth(rx, ry, dy)
    if ry <= 0 then return rx end
    return F.div(rx * F.isqrt(ry * ry - dy * dy), ry)
end

function Gfx.fillEllipse(cx, cy, rx, ry)
    if rx < 1 or ry < 1 then
        rb.lcd_hline(cx - rx, cx + rx, cy)
        return
    end
    for dy = -ry, ry do
        local hw = halfWidth(rx, ry, dy)
        rb.lcd_hline(cx - hw, cx + hw, cy + dy)
    end
end

-- The outline, by drawing each row's two edge pixels and joining them to the
-- row above so the steep ends of the ellipse do not break up into dots.
function Gfx.drawEllipse(cx, cy, rx, ry)
    if rx < 1 or ry < 1 then
        rb.lcd_hline(cx - rx, cx + rx, cy)
        return
    end
    local prev = nil
    for dy = -ry, ry do
        local hw = halfWidth(rx, ry, dy)
        local y = cy + dy
        if prev == nil or dy == ry then
            rb.lcd_hline(cx - hw, cx + hw, y)
        end
        if prev ~= nil then
            local inner = prev
            if hw < inner then inner = hw end
            local outer = prev
            if hw > outer then outer = hw end
            rb.lcd_hline(cx - outer, cx - inner, y)
            rb.lcd_hline(cx + inner, cx + outer, y)
        end
        prev = hw
    end
end

-- ---------------------------------------------------------------------------
-- Text
-- ---------------------------------------------------------------------------
-- The fixed system font: every glyph is FONT_W wide, so a string's width is
-- arithmetic rather than a call into the firmware.

function Gfx.textWidth(text)
    return #text * FONT_W
end

-- align: "left" (default), "center" or "right"; x is that edge or the centre.
function Gfx.text(text, x, y, align)
    if align == "center" then
        x = x - Gfx.textWidth(text) / 2
    elseif align == "right" then
        x = x - Gfx.textWidth(text)
    end
    rb.lcd_putsxy(x, y, text)
end

-- Cut text to fit `width` pixels, ending in ".." if anything was dropped.
function Gfx.fit(text, width)
    local max = width / FONT_W
    if #text <= max then return text end
    if max <= 2 then return string.sub(text, 1, max) end
    return string.sub(text, 1, max - 2) .. ".."
end

-- Break text into lines no wider than `width`, preferring to break at
-- spaces. Returns at most `maxLines`, the last ending ".." if cut short.
function Gfx.wrap(text, width, maxLines)
    local perLine = width / FONT_W
    local lines = {}
    local rest = text
    while #rest > 0 do
        if #lines == maxLines - 1 and #rest > perLine then
            lines[#lines + 1] = Gfx.fit(rest, width)
            return lines
        end
        if #rest <= perLine then
            lines[#lines + 1] = rest
            break
        end
        local cut = perLine
        for i = perLine + 1, 2, -1 do
            if string.sub(rest, i, i) == " " then
                cut = i - 1
                break
            end
        end
        lines[#lines + 1] = string.gsub(string.sub(rest, 1, cut), "%s+$", "")
        rest = string.gsub(string.sub(rest, cut + 1), "^%s+", "")
    end
    return lines
end

-- ---------------------------------------------------------------------------
-- The app's chrome
-- ---------------------------------------------------------------------------

-- Black bar with white text, for the header and the hint strip.
function Gfx.bar(y, h)
    Gfx.setColor(Gfx.BLACK)
    Gfx.fillRect(0, y, Gfx.W, h)
    Gfx.setColor(Gfx.WHITE)
end

-- A white card with a black border.
function Gfx.panel(x, y, w, h)
    Gfx.setColor(Gfx.WHITE)
    Gfx.fillRect(x, y, w, h)
    Gfx.setColor(Gfx.BLACK)
    Gfx.drawRect(x, y, w, h)
    Gfx.drawRect(x + 1, y + 1, w - 2, h - 2)
end

return Gfx
