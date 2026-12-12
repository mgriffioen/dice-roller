-- The last 20 rolls, kept across launches, each with enough to throw it again.

local Dice = require("dr.dice")
local F = require("dr.fixed")
local Storage = require("dr.storage")

local History = {}

History.MAX = 20

local FILE = "dice_roller.log"
local VERSION = 1

History.entries = {}

-- Field order in the file. Adding one means bumping VERSION.
local function toRecord(e)
    return { e.notation, e.total, e.breakdown, e.typeKey, e.count, e.modifier, e.mode }
end

local function fromRecord(r)
    local total = Storage.int(r[2])
    if not (r[1] and total and r[3] and r[4]) then return nil end
    return {
        notation = r[1],
        total = total,
        breakdown = r[3],
        typeKey = r[4],
        count = Storage.int(r[5]),
        modifier = Storage.int(r[6]),
        mode = r[7],
    }
end

function History.load()
    History.entries = {}
    local records = Storage.read(FILE, VERSION)
    if not records then return end
    for _, record in ipairs(records) do
        local entry = fromRecord(record)
        if entry and #History.entries < History.MAX then
            History.entries[#History.entries + 1] = entry
        end
    end
end

function History.save()
    local records = {}
    for i, entry in ipairs(History.entries) do records[i] = toRecord(entry) end
    Storage.write(FILE, VERSION, records)
end

-- Saved on every roll: a history that loses the last few to a flat battery is
-- not much of a history.
function History.record(config, result)
    table.insert(History.entries, 1, {
        notation = result.notation,
        total = result.total,
        breakdown = Dice.breakdownText(config, result.parts),
        typeKey = config.spec.key,
        count = config.count,
        modifier = config.modifier,
        mode = config.mode,
    })
    while #History.entries > History.MAX do
        table.remove(History.entries)
    end
    History.save()
end

function History.latest()
    return History.entries[1]
end

function History.clear()
    History.entries = {}
    History.save()
end

-- Rebuild a throw from an entry, or nil if it can't be honoured: the file
-- outlived whichever version wrote it, so a die type that no longer exists,
-- or a count above today's limit, is a real possibility.
local VALID_MODES = { normal = true, advantage = true, disadvantage = true }

function History.configOf(entry)
    local spec = Dice.typeByKey(entry.typeKey)
    if not spec then return nil end
    local mode = "normal"
    if spec.allowAdvantage and VALID_MODES[entry.mode] then
        mode = entry.mode
    end
    return {
        spec = spec,
        count = F.clamp(entry.count or 1, 1, spec.maxCount),
        modifier = F.clamp(entry.modifier or 0, Dice.MOD_MIN, Dice.MOD_MAX),
        mode = mode,
    }
end

return History
