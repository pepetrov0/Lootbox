-- Filters as a string to paste to someone else, and back.
local _, ns = ...

-- Sharing format, base64 of: ML1;<note>,<qualities>,<boe><unique>,<id.id>;...;END
-- Recipients are left out: they belong to the exporter's raid.
-- Pasted strings come from other people: parsed by hand, never run as Lua.
local function encode(str) return (str:gsub("[%c%p]", function(c) return ("%%%02X"):format(c:byte()) end)) end
local function decode(str) -- "|" starts WoW's colour and link codes, so it is dropped
    return (str:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end):gsub("[%c|]", ""))
end

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

local function toBase64(str)
    return (str:gsub("..?.?", function(chunk)
        local a, b, c = chunk:byte(1, 3)
        local n, out = a * 65536 + (b or 0) * 256 + (c or 0), {}
        for i = 1, 4 do
            local d = math.floor(n / 64 ^ (4 - i)) % 64 + 1
            out[i] = i <= #chunk + 1 and B64:sub(d, d) or "="
        end
        return table.concat(out)
    end))
end

local function fromBase64(str)
    str = str:gsub("%s", "")
    local body = str:match("^([%w+/]*)=?=?$")
    if not body or #str % 4 ~= 0 then return nil end
    return (body:gsub("..?.?.?", function(chunk)
        local n = 0
        for i = 1, 4 do n = n * 64 + (i <= #chunk and B64:find(chunk:sub(i, i), 1, true) - 1 or 0) end
        return string.char(math.floor(n / 65536), math.floor(n / 256) % 256, n % 256):sub(1, #chunk - 1)
    end))
end

function ns.export(settings)
    local parts, ids = { "ML1" }, {}
    for _, f in ipairs(settings.filters) do
        local qualities = ""
        for q = 2, 5 do if f.quality[q] then qualities = qualities .. q end end
        parts[#parts + 1] = table.concat({ encode(f.note or ""), qualities,
            (f.boe and "1" or "0") .. (f.unique and "1" or "0"), table.concat(ns.sortedIds(f.items, ids), ".") }, ",")
    end
    parts[#parts + 1] = "END" -- tells a cut-off paste from a whole one
    return toBase64(table.concat(parts, ";"))
end

-- returns { filters = ... } with everything going to the master looter, or nil if not a whole export
function ns.import(str)
    local plain = fromBase64(str)
    if not plain then return nil end
    local parts = {}
    for part in (plain .. ";"):gmatch("([^;]*);") do parts[#parts + 1] = part end
    if #parts < 2 or parts[1] ~= "ML1" or parts[#parts] ~= "END" then return nil end
    local settings = { filters = {} }
    for i = 2, #parts - 1 do
        local note, qualities, boe, unique, ids = parts[i]:match("^([^,]*),([2-5]*),([01])([01]?),([%d%.]*)$")
        if not note then return nil end
        note = decode(note)
        local f = { note = note ~= "" and note or nil, quality = {}, items = {},
            boe = boe == "1" or nil, unique = unique == "1" or nil }
        for q in qualities:gmatch("%d") do f.quality[tonumber(q)] = true end
        for id in ids:gmatch("%d+") do f.items[tonumber(id)] = true end
        settings.filters[#settings.filters + 1] = f
    end
    return settings
end
