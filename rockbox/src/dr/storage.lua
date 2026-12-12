-- Saving small things to the iPod's disk.
--
-- The Playdate has playdate.datastore, which serialises a table in one call.
-- Rockbox gives Lua's own io library instead, so the files here are plain
-- text: a version line, then one record per line, fields separated by tabs.
-- Readable, and easy to repair by hand on a computer if it ever comes to that.
--
-- Two rules carried over from the Playdate version, because a save file
-- outlives the code that wrote it: every file starts with a version, so a
-- format change is recognised and discarded rather than half-read; and the
-- reader is never trusted -- callers re-validate everything they get back.

local Storage = {}

-- Where files go. Rockbox's games data folder exists on every install; tests
-- point this somewhere disposable.
Storage.dir = nil

function Storage.path(name)
    local dir = Storage.dir or (rb and rb.PLUGIN_GAMES_DATA_DIR) or "."
    return dir .. "/" .. name
end

-- Returns the list of records (each a list of string fields) if the file
-- exists and carries `version`, or nil otherwise.
function Storage.read(name, version)
    local file = io.open(Storage.path(name), "r")
    if not file then return nil end
    -- Slurp, close, then parse: the file stays open for one call and no
    -- garbage is made while it is (the simulator has hung when a collection
    -- ran with a file open, so the device gets the same caution).
    local text = file:read("*a")
    file:close()
    if not text then return nil end
    local records, first = {}, true
    for line in string.gmatch(text, "([^\n]*)\n?") do
        line = string.gsub(line, "\r$", "")
        if first then
            if line ~= "v" .. version then return nil end
            first = false
        elseif #line > 0 then
            local fields = {}
            for field in string.gmatch(line .. "\t", "([^\t]*)\t") do
                fields[#fields + 1] = field
            end
            records[#records + 1] = fields
        end
    end
    if first then return nil end
    return records
end

-- Tabs and newlines would split a field, so they are flattened to spaces.
local function clean(value)
    return (string.gsub(tostring(value), "[\t\r\n]", " "))
end

function Storage.write(name, version, records)
    local lines = { "v" .. version }
    for _, record in ipairs(records) do
        local fields = {}
        for i, value in ipairs(record) do fields[i] = clean(value) end
        lines[#lines + 1] = table.concat(fields, "\t")
    end
    local text = table.concat(lines, "\n") .. "\n"
    local file = io.open(Storage.path(name), "w")
    if not file then return false end
    file:write(text)
    file:close()
    return true
end

-- A whole number from a saved field, or nil if it is not one. tonumber here
-- is strtol, which would happily read "12abc" as 12, so the shape is checked
-- first.
function Storage.int(field)
    if type(field) ~= "string" or not string.find(field, "^%-?%d+$") then
        return nil
    end
    return tonumber(field)
end

return Storage
