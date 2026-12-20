local ADDON, ns = ...

-- A recipient ("to") is nil = me (the master looter), false = leave on corpse, or a player name.
local db, char -- settings are account-wide; char holds this character's group and history
ns.history = {} -- what I handed out to my last group, oldest first; saved, so it survives /reload

local HISTORY_MAX = 200 -- the oldest hand-outs are dropped past this
local TAG = "|cff33ff99Lootbox|r"
local ADDON_VERSION = GetAddOnMetadata("Lootbox", "Version") or "?"
function ns.say(msg) DEFAULT_CHAT_FRAME:AddMessage(TAG .. " " .. msg) end
function ns.short(name) return name and (name:match("^([^%-]+)") or name) end
function ns.itemID(link) return tonumber(link:match("item:(%d+)")) end
function ns.filterName(f, i) return f.note or "Filter " .. i end
function ns.sortedIds(set, out)
    wipe(out)
    for id in pairs(set) do out[#out + 1] = id end
    table.sort(out)
    return out
end
local function isEmblem(link) return GetItemFamily(link) == 8192 end -- currency: everyone gets their own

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

function ns.isMasterLooter()
    local method, party, raid = GetLootMethod()
    if method ~= "master" then return false end
    if GetNumRaidMembers() > 0 then return raid and UnitIsUnit("raid" .. raid, "player") end
    return party == 0
end

-- "Unique" or "Unique (20)" gives how many one player may own. Unique-Equipped doesn't limit that.
local uniquePattern
local function uniqueLimit(line)
    if line == ITEM_UNIQUE then return 1 end
    uniquePattern = uniquePattern or "^" .. ITEM_UNIQUE_MULTIPLE:gsub("[%(%)]", "%%%0"):gsub("%%d", "(%%d+)") .. "$"
    return tonumber(line:match(uniquePattern))
end

-- what only the tooltip knows: bind on equip, and the unique limit
local scan
local scanLines = {} -- the tooltip's left column, looked up once
local function scanSlot(slot)
    scan = scan or CreateFrame("GameTooltip", "LootboxScanTooltip", nil, "GameTooltipTemplate")
    scan:SetOwner(WorldFrame, "ANCHOR_NONE")
    scan:ClearLines()
    scan:SetLootItem(slot)
    local boe, unique = false, nil
    for i = 2, scan:NumLines() do
        local line = scanLines[i]
        if not line then
            line = _G["LootboxScanTooltipTextLeft" .. i]
            scanLines[i] = line
        end
        line = line and line:GetText()
        if line == ITEM_BIND_ON_EQUIP then boe = true
        elseif line then unique = unique or uniqueLimit(line) end
    end
    return boe, unique
end

-- What to do with each item on the open corpse.
-- reused from corpse to corpse; mine: copies this corpse already gives me, by id
local candidates, mine, list = {}, {}, {}
function ns.plan()
    wipe(candidates)
    wipe(mine)
    for i = 1, 40 do
        local name = ns.short(GetMasterLootCandidate(i))
        if name then candidates[name] = i end
    end
    local me, threshold = UnitName("player"), GetLootThreshold()
    local count = 0
    for slot = 1, GetNumLootItems() do
        if LootSlotIsItem(slot) then -- skips coins and already looted slots
            local _, name, _, quality = GetLootSlotInfo(slot)
            quality = quality or 0
            local link = GetLootSlotLink(slot)
            local boe, unique = scanSlot(slot)
            local id = link and ns.itemID(link)
            count = count + 1
            local e = list[count] or {}
            list[count] = e
            e.slot, e.link, e.id, e.quality, e.boe, e.unique = slot, link or name or "?", id, quality, boe, unique
            e.index, e.take, e.why = nil, nil, nil
            local to, match = ns.route(e, db.filters, db.fallback)
            e.to = to
            local who = to == nil and me or to
            -- Master loot cannot hand these out: below the threshold, or nobody to pick (chest, skinning...).
            -- The looter takes them, unless a filter gives them to someone else.
            local direct = quality < threshold or not next(candidates)
            if link and isEmblem(link) then
                e.take = true -- emblems: everyone loots their own
            elseif who == false then
                e.why = "set to stay"
            elseif (who == me or (direct and not match)) and unique and id and GetItemCount(id, true) + (mine[id] or 0) >= unique then
                e.why = "you already have " .. (unique == 1 and "one" or unique) -- only my own bags can be checked
            elseif direct and (who == me or not match) then
                e.take = true
            elseif not direct and candidates[who] then
                e.index = candidates[who]
            else
                e.why = who .. (quality < threshold and " can't get it: below loot threshold" or " can't receive it")
            end
            if id and (e.take or (e.index and who == me)) then mine[id] = (mine[id] or 0) + 1 end
        end
    end
    for i = #list, count + 1, -1 do list[i] = nil end
    return list
end

-- a hidden frame that calls fn once, when its .left seconds have run out after Show()
local function countdown(fn)
    local frame = CreateFrame("Frame")
    frame:Hide()
    frame:SetScript("OnUpdate", function(self, elapsed)
        self.left = self.left - elapsed
        if self.left > 0 then return end
        self:Hide()
        fn(self)
    end)
    return frame
end

local timer = countdown(function(self)
    for _, e in ipairs(self.plan) do
        if (e.index or e.take) and LootSlotIsItem(e.slot) then
            ns.say(e.link .. " is still on the corpse: " .. (e.unique
                and "it is unique, so they may already have it, or their bags are full."
                or "their bags may be full."))
        end
    end
end)

function ns.lootAll()
    if not ns.isMasterLooter() then return ns.say("you are not the master looter.") end
    if GetNumLootItems() == 0 then return ns.say("open a corpse first.") end
    for slot = 1, GetNumLootItems() do
        if LootSlotIsCoin(slot) then LootSlot(slot) end
    end
    local plan = ns.plan()
    for _, e in ipairs(plan) do
        if e.index then
            GiveMasterLoot(e.slot, e.index)
        elseif e.take then
            LootSlot(e.slot)
        elseif e.to ~= false then -- "Leave on corpse" is expected, not worth a line
            ns.say("left " .. e.link .. ": " .. e.why)
        end
    end
    timer.plan, timer.left = plan, 1.5
    timer:Show()
end

-- Every hand-out is logged once the slot empties, so a refused one is not; the hooks also see manual ones.
local given = {} -- by loot slot
local function giving(slot, who)
    if not (ns.isMasterLooter() and LootSlotIsItem(slot)) then return end
    local link = GetLootSlotLink(slot)
    if not link or isEmblem(link) then return end
    local _, _, count = GetLootSlotInfo(slot)
    given[slot] = { link = link, who = ns.short(who), count = count or 1 }
end
hooksecurefunc("GiveMasterLoot", function(slot, index) giving(slot, GetMasterLootCandidate(index)) end)
hooksecurefunc("LootSlot", function(slot) giving(slot, UnitName("player")) end)

local function logGiven(slot)
    local g = given[slot]
    if not g then return end
    given[slot] = nil
    if not g.who then return end
    ns.say(g.link .. " given to " .. g.who .. ".")
    g.time = date("%H:%M")
    table.insert(ns.history, g)
    while #ns.history > HISTORY_MAX do table.remove(ns.history, 1) end
    ns.Refresh()
end

function ns.setAuto(on)
    db.off = not on or nil
    ns.say("auto loot " .. (on and "on." or "off. /lb loot still hands out the open corpse."))
    ns.Refresh()
end

local function inGroup() return GetNumRaidMembers() > 0 or GetNumPartyMembers() > 0 end

local function groupNames()
    local names, raid = {}, GetNumRaidMembers()
    for i = 1, raid > 0 and raid or GetNumPartyMembers() do
        local name
        if raid > 0 then name = GetRaidRosterInfo(i) else name = UnitName("party" .. i) end
        if name and name ~= UnitName("player") then names[ns.short(name)] = true end
    end
    return names
end

-- Whatever was assigned to someone who has left goes back to the master looter; all of it if I left.
-- char.members is saved, so this also catches those who left while I was away.
local function release(iLeft)
    local here, before = groupNames(), char.members or {}
    char.members = here
    local function gone(to) return to and (iLeft or before[to] and not here[to]) end
    local function warn(to, what)
        ns.say((iLeft and "you" or to) .. " left the group: " .. what .. " to the master looter again.")
    end
    for i, f in ipairs(db.filters) do
        if gone(f.to) then
            warn(f.to, '"' .. ns.filterName(f, i) .. '" goes')
            f.to = nil
        end
    end
    if gone(db.fallback) then
        warn(db.fallback, "everything else goes")
        db.fallback = nil
    end
end

-- The roster can read empty for a moment while logging in, so wait before acting on who is missing.
local leaving = countdown(function()
    -- history stays after the group ends, and starts over with the next one
    local grouped = inGroup()
    if grouped and char.grouped == false then wipe(ns.history) end
    local iLeft = char.grouped and not grouped -- only a real departure, not an alt that was never in it
    char.grouped = grouped and true or false
    release(iLeft)
    ns.Refresh()
end)

local events = CreateFrame("Frame")
for _, e in ipairs({ "ADDON_LOADED", "LOOT_OPENED", "LOOT_CLOSED",
    "LOOT_SLOT_CLEARED", "PLAYER_ENTERING_WORLD",
    "RAID_ROSTER_UPDATE", "PARTY_MEMBERS_CHANGED" }) do
    events:RegisterEvent(e)
end
events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        LootboxDB = LootboxDB or { filters = {} }
        db = LootboxDB
        db.minimap = db.minimap or {}
        LootboxCharDB = LootboxCharDB or {}
        char = LootboxCharDB
        char.history = char.history or {}
        ns.history = char.history
        ns.db = db
        ns.say("v" .. ADDON_VERSION .. " loaded. /lootbox to open it.")
    elseif event == "LOOT_OPENED" then
        wipe(given)
        if not db.off and ns.isMasterLooter() then ns.lootAll() end
    elseif event == "LOOT_SLOT_CLEARED" then
        logGiven(arg1)
    elseif event == "LOOT_CLOSED" then
        timer:Hide()
        wipe(given)
    else
        -- not restarted while running, or a busy raid's roster events would put it off forever
        if not leaving:IsShown() then leaving.left = 5; leaving:Show() end
        ns.Refresh()
    end
end)

SLASH_LOOTBOX1 = "/lootbox"
SLASH_LOOTBOX2 = "/lb"
SlashCmdList.LOOTBOX = function(arg)
    arg = strtrim(arg):lower()
    if arg == "loot" then ns.lootAll()
    elseif arg == "on" or arg == "off" then ns.setAuto(arg == "on")
    elseif arg == "minimap" then ns.ShowMinimapButton()
    else ns.Toggle() end
end
