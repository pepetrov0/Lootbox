-- Self-check outside the game, not in the TOC: lua5.1 test.lua
local frames, noop = {}, function() end
function CreateFrame()
    local f = { shown = true, scripts = {} }
    function f:SetScript(k, v) self.scripts[k] = v end
    function f:Hide() self.shown = false end
    function f:Show() self.shown = true end
    function f:IsShown() return self.shown end
    setmetatable(f, { __index = function() return noop end })
    frames[#frames + 1] = f
    return f
end
local hooks = {}
hooksecurefunc = function(name, fn) hooks[name] = fn end
GetAddOnMetadata, SlashCmdList = noop, {}
DEFAULT_CHAT_FRAME = { AddMessage = noop }
wipe = function(t) for k in pairs(t) do t[k] = nil end end
date = os.date
local ns = { Refresh = noop }
assert(loadfile("Lootbox.lua"))("Lootbox", ns)
assert(loadfile("Share.lua"))("Lootbox", ns)

-- export and import
local s = ns.export({ filters = { { note = "a,b;c%", quality = { [4] = true }, items = { [9] = true }, boe = true } } })
local r = assert(ns.import(s)).filters[1]
assert(r.note == "a,b;c%" and r.quality[4] and r.items[9] and r.boe)
assert(not ns.import("garbage!") and not ns.import(s:sub(1, -9)))

-- what happens to each item
local loot, candidates -- loot: { id, quality, family }
function GetMasterLootCandidate(i) return candidates[i] end
function UnitName(unit) if unit == "player" then return "Me" end return "Bob" end
function GetLootThreshold() return 2 end
function GetNumLootItems() return #loot end
function LootSlotIsItem() return true end
function GetLootSlotInfo(slot) return nil, "x", 1, loot[slot][2] end
function GetLootSlotLink(slot) return "item:" .. loot[slot][1] end
function GetItemFamily(link) for _, l in ipairs(loot) do if "item:" .. l[1] == link then return l[3] or 0 end end end
function GetItemCount() return 0 end
WorldFrame = {}
local make = CreateFrame
function CreateFrame(...) local f = make(...); f.NumLines = function() return 0 end; return f end

LootboxDB = { filters = { { quality = {}, items = { [1] = true }, to = "Bob" } }, fallback = "Bob" }
LootboxCharDB = { history = { "old" } }
local events = frames[#frames]
local function fire(...) events.scripts.OnEvent(events, ...) end
fire("ADDON_LOADED", "Lootbox")

local function plan(items, who)
    loot, candidates = items, who
    local out = {}
    for i, e in ipairs(ns.plan()) do out[i] = e.take and "take" or e.index and "give" or "leave" end
    return table.concat(out, " ")
end
-- listed for Bob, unlisted epic, unlisted grey, emblem
local items = { { 1, 4 }, { 2, 4 }, { 3, 0 }, { 4, 4, 8192 } }
assert(plan(items, { "Me", "Bob" }) == "give give take take")
assert(plan(items, { "Me" }) == "leave leave take take") -- Bob not eligible
assert(plan(items, {}) == "leave take take take") -- chest or skinning
assert(plan({ { 1, 0 } }, { "Me", "Bob" }) == "leave") -- listed, below threshold
LootboxDB.fallback = false
assert(plan({ { 3, 0 } }, {}) == "leave")

-- history outlives the group and starts over with the next; leavers are released
local roster = frames[2] -- the delayed roster check
local party = 1
function GetNumRaidMembers() return 0 end
function GetNumPartyMembers() return party end
local function settle() fire("PARTY_MEMBERS_CHANGED"); roster.scripts.OnUpdate(roster, 6) end
settle()
party = 0; settle()
assert(#LootboxCharDB.history == 1 and LootboxDB.filters[1].to == nil)
party = 1; settle()
assert(#LootboxCharDB.history == 0)
-- my leaving releases even names never seen in the group; an alt that was never grouped releases nothing
LootboxDB.filters[1].to, LootboxDB.fallback = "Zed", "Zed"
party = 0; settle()
assert(LootboxDB.filters[1].to == nil and LootboxDB.fallback == nil)
LootboxDB.filters[1].to, LootboxCharDB = "Zed", nil
fire("ADDON_LOADED", "Lootbox"); settle()
assert(LootboxDB.filters[1].to == "Zed")
-- history keeps only the newest 200
function GetLootMethod() return "master", 0 end
loot = { { 1, 4 } }
for _ = 1, 201 do hooks.LootSlot(1); fire("LOOT_SLOT_CLEARED", 1) end
assert(#ns.history == 200)
print("ok")
