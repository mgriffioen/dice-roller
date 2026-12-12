-- Preferences that outlive a launch, in a file of their own: a corrupt or
-- cleared history should not cost you your settings.
--
-- Deliberately dumb: values are stored as strings and this module knows
-- nothing about what they mean. Whatever owns a setting decides what is legal.

local Storage = require("dr.storage")

local Settings = {}

local FILE = "dice_roller.cfg"
local VERSION = 1

Settings.values = {}

function Settings.load()
    Settings.values = {}
    local records = Storage.read(FILE, VERSION)
    if not records then return end
    for _, record in ipairs(records) do
        if record[1] and record[2] then
            Settings.values[record[1]] = record[2]
        end
    end
end

function Settings.save()
    local records = {}
    for key, value in pairs(Settings.values) do
        records[#records + 1] = { key, value }
    end
    table.sort(records, function(a, b) return a[1] < b[1] end)
    Storage.write(FILE, VERSION, records)
end

function Settings.get(key, fallback)
    local value = Settings.values[key]
    if value == nil then return fallback end
    return value
end

-- Written through on every change: a lost preference is worse than a write
-- that was not strictly needed.
function Settings.set(key, value)
    Settings.values[key] = tostring(value)
    Settings.save()
end

return Settings
