local ADDON, ns = ...

-- A recipient ("to") is nil = me (the master looter), false = leave on corpse, or a player name.
local db
local overrides = {} -- [slot] = { to = recipient }, for the open corpse only

function ns.say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff69c0ffMasterLooter:|r " .. msg) end
function ns.short(name) return name and (name:match("^([^%-]+)") or name) end

-- First filter that matches wins. A filter matches its quality/BoE/unique rule or any item on its list.
local function matches(f, item)
    if item.id and f.items[item.id] then return true end
    local anyQuality = next(f.quality) ~= nil
    return (anyQuality or f.boe or f.unique)
        and (not anyQuality or f.quality[item.quality])
        and (not f.boe or item.boe)
        and (not f.unique or item.unique)
end

function ns.route(item, filters, fallback)
    for i, f in ipairs(filters) do
        if matches(f, item) then return f.to, i end
    end
    return fallback
end

-- Filters used to be one kind or the other; drop the hidden half so it doesn't start matching.
local function upgrade(filters)
    for _, f in ipairs(filters) do
        if f.kind == "items" then f.quality, f.boe = {}, nil
        elseif f.kind == "quality" then f.items = {} end
        f.kind = nil
    end
end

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
    local parts = { "ML1" }
    for _, f in ipairs(settings.filters) do
        local qualities, ids = "", {}
        for q = 2, 5 do if f.quality[q] then qualities = qualities .. q end end
        for id in pairs(f.items) do ids[#ids + 1] = id end
        table.sort(ids)
        parts[#parts + 1] = table.concat({ encode(f.note or ""), qualities,
            (f.boe and "1" or "0") .. (f.unique and "1" or "0"), table.concat(ids, ".") }, ",")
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

function ns.isMasterLooter()
    local method, party, raid = GetLootMethod()
    if method ~= "master" then return false end
    if GetNumRaidMembers() > 0 then return raid and UnitIsUnit("raid" .. raid, "player") end
    return party == 0
end

-- "Unique" or "Unique (20)" gives how many one player may own. Unique-Equipped doesn't limit that.
local function uniqueLimit(line)
    if line == ITEM_UNIQUE then return 1 end
    local pattern = ITEM_UNIQUE_MULTIPLE:gsub("[%(%)]", "%%%0"):gsub("%%d", "(%%d+)")
    return tonumber(line:match("^" .. pattern .. "$"))
end

-- what only the tooltip knows: bind on equip, and the unique limit
local scan
local function scanSlot(slot)
    scan = scan or CreateFrame("GameTooltip", "MasterLooterScanTooltip", nil, "GameTooltipTemplate")
    scan:SetOwner(WorldFrame, "ANCHOR_NONE")
    scan:ClearLines()
    scan:SetLootItem(slot)
    local boe, unique = false, nil
    for i = 2, scan:NumLines() do
        local line = _G["MasterLooterScanTooltipTextLeft" .. i]
        line = line and line:GetText()
        if line == ITEM_BIND_ON_EQUIP then boe = true
        elseif line then unique = unique or uniqueLimit(line) end
    end
    return boe, unique
end

-- What "Loot All" would do right now. The preview shows exactly this.
function ns.plan()
    local candidates = {}
    for i = 1, 40 do
        local name = ns.short(GetMasterLootCandidate(i))
        if name then candidates[name] = i end
    end
    local me, threshold = UnitName("player"), GetLootThreshold()
    local list, mine = {}, {} -- mine: copies this corpse already gives me, by id
    for slot = 1, GetNumLootItems() do
        if LootSlotIsItem(slot) then -- skips coins and already looted slots
            local texture, name, _, quality = GetLootSlotInfo(slot)
            quality = quality or 0
            local link = GetLootSlotLink(slot)
            local boe, unique = scanSlot(slot)
            local id = link and tonumber(link:match("item:(%d+)"))
            local item = { id = id, quality = quality, boe = boe, unique = unique }
            local to, filter
            if overrides[slot] then to = overrides[slot].to
            else to, filter = ns.route(item, db.filters, db.fallback) end
            local e = { slot = slot, link = link or name or "?", to = to, rare = quality >= threshold,
                texture = texture, quality = quality, filter = filter, changed = overrides[slot] ~= nil, unique = unique }
            local who = to == nil and me or to
            if who == false then
                e.why = "set to stay"
            elseif who == me and unique and id and GetItemCount(id, true) + (mine[id] or 0) >= unique then
                e.why = "you already have " .. (unique == 1 and "one" or unique) -- only my own bags can be checked
            elseif quality < threshold then
                -- Master loot cannot hand these out; the looter can only take them.
                if who == me then e.take = true else e.why = "below loot threshold" end
            elseif candidates[who] then
                e.index = candidates[who]
            else
                e.why = who .. " can't receive it"
            end
            if who == me and id and (e.take or e.index) then mine[id] = (mine[id] or 0) + 1 end
            list[#list + 1] = e
        end
    end
    return list
end

local timer = CreateFrame("Frame")
timer:Hide()
timer:SetScript("OnUpdate", function(self, elapsed)
    self.left = self.left - elapsed
    if self.left > 0 then return end
    self:Hide()
    for _, e in ipairs(self.tried) do
        if LootSlotIsItem(e.slot) then
            ns.say(e.link .. " is still on the corpse: " .. (e.unique
                and "it is unique, so they may already have it, or their bags are full."
                or "their bags may be full."))
        end
    end
end)

function ns.lootAll()
    if not ns.isMasterLooter() then return ns.say("you are not the master looter.") end
    if GetNumLootItems() == 0 then return ns.say("open a corpse first.") end
    local tried = {}
    for _, e in ipairs(ns.plan()) do
        if e.index then
            GiveMasterLoot(e.slot, e.index)
            tried[#tried + 1] = e
        elseif e.take then
            LootSlot(e.slot)
            tried[#tried + 1] = e
        else
            ns.say("left " .. e.link .. ": " .. e.why)
        end
    end
    timer.tried, timer.left = tried, 1.5
    timer:Show()
end

function ns.override(slot, to)
    overrides[slot] = { to = to }
    ns.Refresh()
end

local events = CreateFrame("Frame")
for _, e in ipairs({ "ADDON_LOADED", "LOOT_OPENED", "LOOT_SLOT_CLEARED", "LOOT_CLOSED",
    "UPDATE_MASTER_LOOT_LIST", "RAID_ROSTER_UPDATE", "PARTY_MEMBERS_CHANGED" }) do
    events:RegisterEvent(e)
end
events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        MasterLooterDB = MasterLooterDB or { filters = {} }
        db = MasterLooterDB
        upgrade(db.filters)
        ns.db = db
    elseif event == "LOOT_OPENED" then
        overrides = {}
        -- only pop up when there is something to hand out, not on herbs, skinning or junk
        if ns.isMasterLooter() then
            for _, e in ipairs(ns.plan()) do
                if e.rare then return ns.OpenForLoot() end
            end
        end
        ns.Refresh()
    elseif event == "LOOT_CLOSED" then
        overrides = {}
        timer:Hide()
        ns.LootClosed()
    else
        ns.Refresh()
    end
end)

SLASH_MASTERLOOTER1 = "/mloot"
SLASH_MASTERLOOTER2 = "/masterlooter"
SlashCmdList.MASTERLOOTER = function(arg)
    if strtrim(arg):lower() == "loot" then ns.lootAll() else ns.Toggle() end
end
