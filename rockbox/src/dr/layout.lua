-- Where to put N dice inside a rectangle: try every column count, keep the
-- one that gives the biggest dice. The rectangle is also the tray the dice
-- career around inside until they settle.

local Layout = {}

Layout.MAX_DIE = 40
Layout.MIN_DIE = 12

-- Cell size in percent of a die's size. A pair (d100, or advantage) sits side
-- by side, so its cell is wider.
local CELL_W_SINGLE = 118
local CELL_W_PAIR = 195
local CELL_H = 130

function Layout.arrange(groups, x, y, w, h)
    local n = #groups
    if n == 0 then return end

    local pair = #groups[1] == 2
    local cellW = pair and CELL_W_PAIR or CELL_W_SINGLE

    local best = { size = 0, cols = 1, rows = n }
    for cols = 1, n do
        local rows = (n + cols - 1) / cols
        local byW = w * 100 / (cols * cellW)
        local byH = h * 100 / (rows * CELL_H)
        local size = byW < byH and byW or byH
        if size > best.size then
            best = { size = size, cols = cols, rows = rows }
        end
    end

    local size = best.size
    if size > Layout.MAX_DIE then size = Layout.MAX_DIE end
    if size < Layout.MIN_DIE then size = Layout.MIN_DIE end

    local cw = size * cellW / 100
    local ch = size * CELL_H / 100
    local top = y + (h - ch * best.rows) / 2

    local index = 1
    for row = 0, best.rows - 1 do
        local inRow = n - row * best.cols
        if inRow > best.cols then inRow = best.cols end
        local left = x + (w - cw * inRow) / 2
        for col = 0, inRow - 1 do
            local group = groups[index]
            local cx = left + cw * col + cw / 2
            local cy = top + ch * row + ch / 2
            if pair then
                -- Side by side and a little smaller, so the two read as one
                -- result rather than two.
                local half = size * 86 / 100
                local offset = half * 56 / 100
                group[1].size = half
                group[1]:setHome(cx - offset, cy)
                group[2].size = half
                group[2]:setHome(cx + offset, cy)
            else
                group[1].size = size
                group[1]:setHome(cx, cy)
            end
            for _, die in ipairs(group) do
                die:setTray(x, y, w, h)
            end
            index = index + 1
        end
    end
end

return Layout
