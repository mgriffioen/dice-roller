-- Scene 3: the last 20 rolls, newest first. Pick one and throw it again.

local F = require("dr.fixed")
local Game = require("dr.game")
local Gfx = require("dr.gfx")
local History = require("dr.history")
local Input = require("dr.input")
local Sfx = require("dr.sfx")

local HistoryScene = {}

local LIST_Y = 11
local ROW_H = 11
HistoryScene.ROWS = 8           -- between the header and the hint strip
local SCROLL_W = 4

function HistoryScene:enter()
    self.selected = 1
    self.offset = 0
end

function HistoryScene:move(delta)
    local n = #History.entries
    if n == 0 then return end
    self.selected = F.cycle(self.selected, delta, n)
    -- Scroll only as far as it takes to bring the selection into view.
    if self.selected <= self.offset then
        self.offset = self.selected - 1
    elseif self.selected > self.offset + HistoryScene.ROWS then
        self.offset = self.selected - HistoryScene.ROWS
    end
    Sfx.move()
end

function HistoryScene:update()
    if Input.pressed("menu") then
        Sfx.back()
        Game.switchTo("setup")
        return
    end

    local steps = Input.wheel()
    if steps ~= 0 then self:move(steps) end

    if Input.pressed("select") then
        local entry = History.entries[self.selected]
        local config = entry and History.configOf(entry)
        if config then
            Sfx.select()
            -- Leave setup showing this throw, so backing out of the roll lands
            -- somewhere that matches what was just rolled.
            Game.scenes.setup:adopt(config)
            Game.switchTo("roll", config)
            return
        end
    end

    self:draw()
end

-- ---------------------------------------------------------------------------
-- Draw
-- ---------------------------------------------------------------------------
function HistoryScene:draw()
    local n = #History.entries
    Gfx.clear(Gfx.WHITE)

    Gfx.bar(0, 10)
    Gfx.text("PAST ROLLS", 2, 1)
    if n > 0 then
        Gfx.text(self.selected .. "/" .. n, Gfx.W - 2, 1, "right")
    end

    if n == 0 then
        Gfx.setColor(Gfx.BLACK)
        Gfx.text("No rolls yet.", Gfx.W / 2, 38, "center")
        Gfx.setColor(Gfx.DARK)
        Gfx.text("Roll some dice and", Gfx.W / 2, 54, "center")
        Gfx.text("they turn up here.", Gfx.W / 2, 63, "center")
    else
        local scroll = n > HistoryScene.ROWS
        local width = Gfx.W - (scroll and SCROLL_W + 2 or 0)
        local last = self.offset + HistoryScene.ROWS
        if last > n then last = n end
        for i = self.offset + 1, last do
            self:drawRow(History.entries[i], LIST_Y + (i - self.offset - 1) * ROW_H,
                width, i == self.selected)
        end
        if scroll then self:drawScrollbar(n) end
    end

    Gfx.bar(Gfx.H - 10, 10)
    if n > 0 then
        Gfx.text("SELECT reroll MENU back", Gfx.W / 2, Gfx.H - 9, "center")
    else
        Gfx.text("MENU back", Gfx.W / 2, Gfx.H - 9, "center")
    end
end

function HistoryScene:drawRow(entry, y, width, selected)
    local total = tostring(entry.total)
    if selected then
        Gfx.setColor(Gfx.BLACK)
        Gfx.fillRect(0, y, width, ROW_H - 1)
        Gfx.setColor(Gfx.WHITE)
    else
        Gfx.setColor(Gfx.LIGHT)
        Gfx.line(2, y + ROW_H - 1, width - 3, y + ROW_H - 1)
        Gfx.setColor(Gfx.BLACK)
    end

    Gfx.text(entry.notation, 2, y + 1)
    Gfx.text(total, width - 2, y + 1, "right")

    -- Whatever room is left between them goes to the dice themselves.
    local x = 2 + Gfx.textWidth(entry.notation) + Gfx.fontWidth()
    local room = width - 2 - Gfx.textWidth(total) - Gfx.fontWidth() - x
    if room >= Gfx.fontWidth() * 4 then
        if not selected then Gfx.setColor(Gfx.DARK) end
        Gfx.text(Gfx.fit(entry.breakdown, room), x, y + 1)
    end
end

function HistoryScene:drawScrollbar(n)
    local x = Gfx.W - SCROLL_W
    local trackH = HistoryScene.ROWS * ROW_H - 1
    Gfx.setColor(Gfx.LIGHT)
    Gfx.fillRect(x, LIST_Y, SCROLL_W, trackH)

    local thumbH = trackH * HistoryScene.ROWS / n
    if thumbH < 6 then thumbH = 6 end
    local maxOffset = n - HistoryScene.ROWS
    local top = LIST_Y
    if maxOffset > 0 then
        top = LIST_Y + (trackH - thumbH) * self.offset / maxOffset
    end
    Gfx.setColor(Gfx.BLACK)
    Gfx.fillRect(x, top, SCROLL_W, thumbH)
end

return HistoryScene
