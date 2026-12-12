-- Scene 1: describe the throw -- die type, how many, modifier, and for a d20
-- advantage or disadvantage.
--
-- On the Playdate, up/down chooses a field and left/right or the crank changes
-- it. On an iPod the wheel is how you move through anything, so here the wheel
-- chooses the field and << / >> change it (hold to run through values).

local Dice = require("dr.dice")
local F = require("dr.fixed")
local Game = require("dr.game")
local Gfx = require("dr.gfx")
local History = require("dr.history")
local Input = require("dr.input")
local Settings = require("dr.settings")
local Sfx = require("dr.sfx")

local SetupScene = {}

local ROW_X, ROW_W, ROW_H = 45, 92, 13
local ROW_TOP, ROW_GAP = 12, 2
local PREVIEW_X, PREVIEW_Y, PREVIEW_SIZE = 22, 40, 34

-- The hint strip has room for one short line, so it takes turns.
local HINTS = {
    "SELECT roll  PLAY past",
    "wheel: choose a row",
    "<< >> change the value",
    "MENU: options, quit",
}
local HINT_FRAMES = 60      -- three seconds at 20fps

local function indexOf(list, value)
    for i, v in ipairs(list) do
        if v == value then return i end
    end
    return 1
end

function SetupScene:enter()
    self.config = self.config or Dice.newConfig()
    self.typeIndex = self.typeIndex or indexOf(Dice.TYPES, self.config.spec)
    self.selected = self.selected or 1
    self.frame = 0
    self:refresh()
end

-- Take on a throw described elsewhere -- the history page handing back a past
-- roll -- so backing out of it lands on a setup screen that matches.
function SetupScene:adopt(config)
    self.config = config
    self.typeIndex = indexOf(Dice.TYPES, config.spec)
    self.selected = 1
    self:refresh()
end

-- The advantage row only exists for die types that allow it.
function SetupScene:fields()
    local fields = {
        { id = "type",  label = "DIE" },
        { id = "count", label = "HOW MANY" },
        { id = "mod",   label = "MODIFIER" },
    }
    if self.config.spec.allowAdvantage then
        fields[#fields + 1] = { id = "adv", label = "D20" }
    end
    return fields
end

function SetupScene:refresh()
    local config = self.config
    config.spec = Dice.TYPES[self.typeIndex]
    config.count = F.clamp(config.count, 1, config.spec.maxCount)
    config.modifier = F.clamp(config.modifier, Dice.MOD_MIN, Dice.MOD_MAX)
    if not config.spec.allowAdvantage then
        config.mode = "normal"
    end
    self.selected = F.clamp(self.selected, 1, #self:fields())

    -- A single still die, drawn by the same code the roll scene uses.
    local die = Dice.Die.new(config.spec, config.spec.percentile and "tens" or "normal")
    die.size = PREVIEW_SIZE
    die:setHome(PREVIEW_X, PREVIEW_Y)
    die.settled = true
    die.angle = 0
    die.value = config.spec.percentile and 20 or config.spec.sides
    self.previewDie = die
end

function SetupScene:valueText(id)
    local config = self.config
    if id == "type" then
        return config.spec.key
    elseif id == "count" then
        return tostring(config.count)
    elseif id == "mod" then
        if config.modifier > 0 then return "+" .. config.modifier end
        return tostring(config.modifier)
    end
    return config.mode
end

-- Type, count and mode wrap; the modifier clamps, because sliding from +20
-- straight to -20 is never what anyone meant. F.cycle rather than `%`: on
-- this Lua, (1 - 2) % 8 is -1, and the list would wrap to item 0.
function SetupScene:adjust(id, delta)
    local config = self.config
    if id == "type" then
        self.typeIndex = F.cycle(self.typeIndex, delta, #Dice.TYPES)
    elseif id == "count" then
        config.count = F.cycle(config.count, delta, config.spec.maxCount)
    elseif id == "mod" then
        config.modifier = F.clamp(config.modifier + delta, Dice.MOD_MIN, Dice.MOD_MAX)
    elseif id == "adv" then
        config.mode = Dice.MODES[F.cycle(indexOf(Dice.MODES, config.mode), delta, #Dice.MODES)]
    end
    self:refresh()
end

function SetupScene:update()
    self.frame = self.frame + 1
    local fields = self:fields()

    -- The wheel walks the rows, a step at a time, wrapping like an iPod menu.
    local steps = Input.wheel()
    if steps ~= 0 then
        self.selected = F.cycle(self.selected, steps, #fields)
        Sfx.move()
    end

    local field = fields[self.selected]
    if Input.stepped("left") then
        self:adjust(field.id, -1)
        Sfx.move()
    elseif Input.stepped("right") then
        self:adjust(field.id, 1)
        Sfx.move()
    end

    if Input.pressed("select") then
        Sfx.select()
        Game.switchTo("roll", self.config)
        return
    end
    if Input.pressed("play") then
        Sfx.select()
        Game.switchTo("history")
        return
    end
    if Input.pressed("menu") then
        self:options()
        return
    end

    -- Idle wobble on the preview die, so the screen isn't completely still.
    self.previewDie.angle = F.wrap(F.sin(self.frame * 6) * 7 / F.TRIG, 360)

    self:draw()
end

-- ---------------------------------------------------------------------------
-- Options: the Playdate's system menu, as a native Rockbox menu
-- ---------------------------------------------------------------------------
function SetupScene:options()
    local choice = 0
    while true do
        local items = {
            "Sound: " .. (Sfx.enabled and "on" or "off"),
            "Roll: " .. Dice.style,
            "Clear history",
            "Quit",
        }
        choice = rb.do_menu("Dice Roller", items, choice, false)
        if choice == 0 then
            Sfx.enabled = not Sfx.enabled
            Settings.set("sound", Sfx.enabled and "on" or "off")
        elseif choice == 1 then
            local next = F.cycle(indexOf(Dice.STYLES, Dice.style), 1, #Dice.STYLES)
            Settings.set("rollStyle", Dice.setStyle(Dice.STYLES[next]))
        elseif choice == 2 then
            History.clear()
            if rb.splash then rb.splash(rb.HZ, "History cleared") end
        elseif choice == 3 then
            Game.quit()
            break
        else
            break       -- backed out of the menu
        end
    end
    -- The menu draws with its own font, mode and colours; take ours back.
    Gfx.init()
end

-- ---------------------------------------------------------------------------
-- Draw
-- ---------------------------------------------------------------------------
function SetupScene:draw()
    local config = self.config
    Gfx.clear(Gfx.WHITE)

    Gfx.bar(0, 10)
    Gfx.text("DICE ROLLER", 2, 1)
    local last = History.latest()
    if last then
        Gfx.text("last " .. last.total, Gfx.W - 2, 1, "right")
    end

    self.previewDie:draw()

    for i, field in ipairs(self:fields()) do
        self:drawRow(field, ROW_TOP + (i - 1) * (ROW_H + ROW_GAP), i == self.selected)
    end

    -- The throw as notation, and the range it can produce.
    Gfx.setColor(Gfx.BLACK)
    Gfx.fillRect(2, 74, Gfx.W - 4, 11)
    Gfx.setColor(Gfx.WHITE)
    Gfx.text(Dice.notation(config), Gfx.W / 2, 76, "center")
    local low, high = Dice.range(config)
    Gfx.setColor(Gfx.BLACK)
    Gfx.text(low .. " to " .. high, Gfx.W / 2, 88, "center")

    Gfx.bar(Gfx.H - 10, 10)
    local hint = HINTS[(self.frame / HINT_FRAMES) % #HINTS + 1]
    Gfx.text(hint, Gfx.W / 2, Gfx.H - 9, "center")
end

function SetupScene:drawRow(field, y, selected)
    local value = self:valueText(field.id)
    local right = ROW_X + ROW_W - 3
    -- A long value ("disadvantage") crowds out its label rather than
    -- overlapping it.
    local roomForLabel = Gfx.textWidth(field.label) + Gfx.fontWidth() + Gfx.textWidth(value)
        <= ROW_W - 6

    if selected then
        Gfx.setColor(Gfx.BLACK)
        Gfx.fillRect(ROW_X, y, ROW_W, ROW_H)
        Gfx.setColor(Gfx.WHITE)
    else
        Gfx.setColor(Gfx.DARK)
        Gfx.drawRect(ROW_X, y, ROW_W, ROW_H)
        Gfx.setColor(Gfx.BLACK)
    end
    if roomForLabel then
        Gfx.text(field.label, ROW_X + 3, y + 3)
    end
    Gfx.text(value, right, y + 3, "right")
end

return SetupScene
