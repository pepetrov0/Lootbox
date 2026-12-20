-- One window dressed as the spellbook and docked like the game's own panels,
-- with a side tab for the group's loot history and one for the filters.
local _, ns = ...

-- ElvUI's spellbook backdrop starts 8 lower than the art and is 12 shorter
local DROP = ElvUI and 8 or 0
local WIDTH, HEIGHT = 432, ElvUI and 424 or 436
-- cards fill the parchment with equal margins, and give up SCROLLBAR only while there is one
local LEFT, FULL, SCROLLBAR = 26, 386, 22
local INNER = FULL - SCROLLBAR -- what every card layout must fit in
local TOP, BOTTOM = 76 - DROP, ElvUI and 12 or 16 -- the parchment
local FOOTER = 34
local LOOT_ROW, PER_PAGE, SLOT, STEP, PER_LINE = 44, 7, 28, 36, 9
local QUALITIES = { 2, 3, 4, 5 }
local STATUS = "Interface\\FriendsFrame\\StatusIcon-"

local win, tab, focusBox
local lootPage = 1 -- the newest
local editing = false -- the filters tab: a short list, or the full rules
local pages, tabs, lootRows, cards, summaries = {}, {}, {}, {}, {}

local function Skin(kind, frame) if ns.Skin then ns.Skin(kind, frame) end end

local function text(parent, font, str)
    local t = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    t:SetText(str or "")
    return t
end

local function oneLine(t, width)
    t:SetWidth(width); t:SetHeight(12)
    t:SetJustifyH("LEFT")
end

local function card(parent, width, height)
    local f = CreateFrame("Frame", nil, parent)
    f:SetWidth(width); f:SetHeight(height)
    f:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    f:SetBackdropColor(0.08, 0.06, 0.04, 0.85)
    f:SetBackdropBorderColor(0.45, 0.38, 0.25, 1)
    Skin("card", f)
    return f
end

local function button(parent, str, width, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetWidth(width); b:SetHeight(22)
    b:SetText(str)
    b:SetScript("OnClick", onClick)
    Skin("button", b)
    return b
end

---------------------------------------------------------------- recipients

local function roster()
    local groups = {}
    local function add(group, name, class)
        if not name then return end
        groups[group] = groups[group] or {}
        table.insert(groups[group], { name = ns.short(name), class = class })
    end
    if GetNumRaidMembers() > 0 then
        for i = 1, GetNumRaidMembers() do
            local name, _, group, _, _, class = GetRaidRosterInfo(i)
            add(group, name, class)
        end
    else
        add(1, UnitName("player"), select(2, UnitClass("player")))
        for i = 1, GetNumPartyMembers() do
            add(1, UnitName("party" .. i), select(2, UnitClass("party" .. i)))
        end
    end
    return groups
end

local function colored(name, class)
    local c = class and RAID_CLASS_COLORS[class]
    if not c then return name end
    return ("|cff%02x%02x%02x%s|r"):format(c.r * 255, c.g * 255, c.b * 255, name)
end

local function label(to)
    if to == nil then return "Me" end
    if to == false then return "|cff999999Leave on corpse|r" end
    for _, members in pairs(roster()) do
        for _, m in ipairs(members) do
            if m.name == to then return colored(to, m.class) end
        end
    end
    return to
end

local function popup(name, prompt, accept, extra)
    local d = {
        text = prompt,
        button1 = ACCEPT,
        button2 = CANCEL,
        hasEditBox = true,
        OnAccept = function(self, data) accept(strtrim(_G[self:GetName() .. "EditBox"]:GetText()), data) end,
        EditBoxOnEnterPressed = function(self)
            local parent = self:GetParent()
            StaticPopupDialogs[name].OnAccept(parent, parent.data)
            parent:Hide()
        end,
        EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
        maxLetters = 40,
        timeout = 0,
        whileDead = 1,
        hideOnEscape = 1,
    }
    for k, v in pairs(extra or {}) do d[k] = v end
    StaticPopupDialogs[name] = d
end

popup("LOOTBOX_NAME", "Player name:", function(name, pick)
    if name ~= "" then pick(name:sub(1, 1):upper() .. name:sub(2):lower()) end
end)

popup("LOOTBOX_ITEM", "Shift-click an item, or type its ID:", function(str, filter)
    if str == "" then return end
    local id = tonumber(str:match("item:(%d+)") or str:match("^%d+$"))
    if not id then
        local _, link = GetItemInfo(str)
        id = link and tonumber(link:match("item:(%d+)"))
    end
    if not id then return ns.say("unknown item. Shift-click it, drag it in or type its item ID.") end
    filter.items[id] = true
    ns.Refresh()
end, {
    OnShow = function(self) focusBox = _G[self:GetName() .. "EditBox"]; focusBox:SetMaxLetters(0); focusBox:SetText("") end,
    OnHide = function() focusBox = nil end,
})

popup("LOOTBOX_NOTE", "What is this filter for?", function(note)
    if note == "" then return ns.say("a filter needs a note, so you can tell it apart later.") end
    table.insert(ns.db.filters, { note = note, quality = {}, items = {} })
    ns.Refresh()
end, {
    OnShow = function(self) _G[self:GetName() .. "EditBox"]:SetText("") end,
})

popup("LOOTBOX_EXPORT", "Press Ctrl+C to copy your filters:", function() end, {
    button1 = OKAY,
    button2 = false,
    OnShow = function(self)
        local box = _G[self:GetName() .. "EditBox"]
        box:SetMaxLetters(0)
        box:SetText(ns.export(ns.db))
        box:HighlightText()
        box:SetFocus()
    end,
})

local function replaceSettings(new)
    ns.db.filters, ns.db.fallback = new.filters, new.fallback
    ns.say("imported " .. #new.filters .. " filters. Everything goes to the master looter until you pick recipients.")
    ns.Refresh()
end

StaticPopupDialogs.LOOTBOX_REPLACE = {
    text = "Replace your %d filters with the %d imported ones? Everything will go to the master looter.",
    button1 = YES,
    button2 = NO,
    OnAccept = function(_, new) replaceSettings(new) end,
    timeout = 0,
    whileDead = 1,
    hideOnEscape = 1,
}

StaticPopupDialogs.LOOTBOX_REMOVE = {
    text = "Are you sure you want to remove the filter \"%s\"?",
    button1 = YES,
    button2 = NO,
    OnAccept = function(_, filter)
        for i, f in ipairs(ns.db.filters) do -- by identity: the list may have changed meanwhile
            if f == filter then table.remove(ns.db.filters, i); break end
        end
        ns.Refresh()
    end,
    timeout = 0,
    whileDead = 1,
    hideOnEscape = 1,
}

popup("LOOTBOX_IMPORT", "Paste the filters (Ctrl+V):", function(str)
    local new = ns.import(str)
    if not new then return ns.say("that is not a complete Lootbox export.") end
    if #ns.db.filters == 0 then return replaceSettings(new) end
    local shown = StaticPopup_Show("LOOTBOX_REPLACE", #ns.db.filters, #new.filters)
    if shown then shown.data = new end
end, {
    OnShow = function(self)
        local box = _G[self:GetName() .. "EditBox"]
        box:SetMaxLetters(0)
        box:SetText("")
    end,
})

hooksecurefunc("ChatEdit_InsertLink", function(link)
    if focusBox and focusBox:IsVisible() then focusBox:SetText(link) end
end)

local function addEntry(str, level, func)
    local info = UIDropDownMenu_CreateInfo()
    info.text, info.notCheckable = str, 1
    info.func = function() func(); CloseDropDownMenus() end
    UIDropDownMenu_AddButton(info, level)
end

local function fillMenu(level, pick)
    local groups, raid = roster(), GetNumRaidMembers() > 0
    local function members(g)
        for _, m in ipairs(groups[g] or {}) do
            addEntry(colored(m.name, m.class), level, function() pick(m.name) end)
        end
    end
    if level == 2 then return members(UIDROPDOWNMENU_MENU_VALUE) end
    addEntry("Me (master looter)", level, function() pick(nil) end)
    addEntry("Leave on corpse", level, function() pick(false) end)
    addEntry("Type a name...", level, function()
        local shown = StaticPopup_Show("LOOTBOX_NAME")
        if shown then shown.data = pick end
    end)
    if not raid then return members(1) end
    for g = 1, 8 do
        if groups[g] then
            local info = UIDropDownMenu_CreateInfo()
            info.text, info.value, info.hasArrow, info.notCheckable = "Group " .. g, g, true, 1
            UIDropDownMenu_AddButton(info, level)
        end
    end
end

local dropdowns = 0
local function dropdown(parent, width, pick)
    dropdowns = dropdowns + 1
    local dd = CreateFrame("Frame", "LootboxDropDown" .. dropdowns, parent, "UIDropDownMenuTemplate")
    UIDropDownMenu_SetWidth(dd, width)
    UIDropDownMenu_Initialize(dd, function(_, level) fillMenu(level or 1, pick) end)
    dd.width = width + 40 -- for the ElvUI skin, which sizes the whole frame
    Skin("dropdown", dd)
    return dd
end

-- an item icon in the game's spell button border
local function itemIcon(parent, size, tooltip)
    local b = CreateFrame("Button", nil, parent)
    b:SetWidth(size); b:SetHeight(size)
    b.icon = b:CreateTexture(nil, "BORDER")
    b.icon:SetAllPoints()
    b.border = b:CreateTexture(nil, "ARTWORK")
    b.border:SetTexture("Interface\\Buttons\\UI-Quickslot2")
    b.border:SetWidth(size * 64 / 37); b.border:SetHeight(size * 64 / 37)
    b.border:SetPoint("CENTER")
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        tooltip(self)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    Skin("item", b)
    return b
end

---------------------------------------------------------------- loot tab

local function fit(page, cards, height)
    local scrolls = height > HEIGHT - TOP - BOTTOM - 4 - FOOTER
    local width = scrolls and INNER or FULL
    page.scroll:SetPoint("BOTTOMRIGHT", -(WIDTH - LEFT - width), FOOTER)
    page.body:SetWidth(width)
    page.body:SetHeight(math.max(1, height))
    for _, c in ipairs(cards) do c:SetWidth(width) end
end

-- a mailbox row: the item in the mail window's slot, who and what beside it, a rule underneath
local function lootRow(i)
    local row = CreateFrame("Button", nil, pages.loot)
    row:SetWidth(FULL); row:SetHeight(LOOT_ROW)
    row:SetPoint("TOPLEFT", LEFT, (ElvUI and 3 or -4) - (i - 1) * LOOT_ROW) -- level with ElvUI's inbox
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    local rule = row:CreateTexture(nil, "ARTWORK")
    row.rule = rule
    rule:SetTexture(0.35, 0.2, 0.05, 0.4)
    rule:SetHeight(1)
    rule:SetPoint("BOTTOMLEFT")
    rule:SetPoint("BOTTOMRIGHT")
    local function tooltip()
        GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink(row.link:match("item:[%-%d:]+"))
        GameTooltip:Show()
    end
    row:SetScript("OnEnter", tooltip)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local slot = row:CreateTexture(nil, "BACKGROUND")
    slot:SetTexture("Interface\\Buttons\\UI-EmptySlot")
    slot:SetWidth(64); slot:SetHeight(64)
    slot:SetPoint("CENTER", row, "LEFT", 23, 0)
    slot:SetVertexColor(1, 0.82, 0) -- gold, as around a mail
    Skin("slot", slot)
    row.item = itemIcon(row, 36, function() GameTooltip:SetHyperlink(row.link:match("item:[%-%d:]+")) end)
    row.item:SetPoint("LEFT", 5, 0)
    row.count = text(row.item, "NumberFontNormal")
    row.count:SetPoint("BOTTOMRIGHT", -2, 2)

    row.who = text(row, "GameFontNormal")
    oneLine(row.who, 260)
    row.who:SetPoint("TOPLEFT", 50, -9)
    row.who:SetTextColor(0.8, 0.55, 0) -- darker gold, readable on parchment; class colours override it
    row.name = text(row)
    oneLine(row.name, FULL - 58)
    row.name:SetPoint("TOPLEFT", 50, -24)
    row.time = text(row, "GameFontNormalSmall")
    row.time:SetPoint("TOPRIGHT", -8, -10)
    row.time:SetTextColor(GREEN_FONT_COLOR.r, GREEN_FONT_COLOR.g, GREEN_FONT_COLOR.b)
    Skin("row", row)
    return row
end

local function refreshLoot()
    local page, history = pages.loot, ns.history
    local last = math.max(1, math.ceil(#history / PER_PAGE))
    lootPage = math.max(1, math.min(lootPage, last))
    for i = 1, PER_PAGE do
        lootRows[i] = lootRows[i] or lootRow(i)
        local row = lootRows[i]
        local e = history[#history - (lootPage - 1) * PER_PAGE - i + 1] -- newest first
        if e then
            row.link = e.link
            row.item.link = e.link
            Skin("quality", row.item)
            row.item.icon:SetTexture(GetItemIcon(e.link) or "Interface\\Icons\\INV_Misc_QuestionMark")
            row.count:SetText(e.count > 1 and e.count or "")
            row.name:SetText(e.link)
            row.who:SetText(label(e.who))
            row.time:SetText(e.time)
            row:Show()
        else
            row:Hide()
        end
    end
    if lootPage > 1 then page.prev:Enable() else page.prev:Disable() end
    if lootPage < last then page.next:Enable() else page.next:Disable() end
    if #history == 0 then page.empty:Show() else page.empty:Hide() end
    win.subtitle:SetText("Handed out: " .. #history)
end

local function turn(step)
    lootPage = lootPage + step
    ns.Refresh()
end

-- the mailbox's Prev and Next
local function pageButton(page, dir, str, step)
    local b = CreateFrame("Button", nil, page)
    b:SetWidth(32); b:SetHeight(32)
    local path = "Interface\\Buttons\\UI-SpellbookIcon-" .. dir .. "Page-"
    b:SetNormalTexture(path .. "Up")
    b:SetPushedTexture(path .. "Down")
    b:SetDisabledTexture(path .. "Disabled")
    b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    b:SetScript("OnClick", function() PlaySound("igMainMenuOptionCheckBoxOn"); turn(step) end)
    local t = text(b, "GameFontNormal", str)
    if step < 0 then
        b:SetPoint("BOTTOMLEFT", LEFT, 1)
        t:SetPoint("LEFT", b, "RIGHT", 2, 0)
    else
        b:SetPoint("BOTTOMRIGHT", -(WIDTH - LEFT - FULL), 1)
        t:SetPoint("RIGHT", b, "LEFT", -2, 0)
    end
    Skin(dir == "Prev" and "prev" or "next", b)
    return b
end

local function createInbox()
    local page = CreateFrame("Frame", nil, win)
    page:SetPoint("TOPLEFT", 0, -TOP)
    page:SetPoint("BOTTOMRIGHT", 0, BOTTOM)
    page.prev = pageButton(page, "Prev", "Prev", -1)
    page.next = pageButton(page, "Next", "Next", 1)
    page:EnableMouseWheel(true)
    page:SetScript("OnMouseWheel", function(_, delta) turn(-delta) end)
    page:Hide()
    return page
end

---------------------------------------------------------------- filters tab

local function arrow(parent, dir, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetWidth(22); b:SetHeight(22)
    local path = "Interface\\Buttons\\UI-ScrollBar-Scroll" .. dir .. "Button-"
    b:SetNormalTexture(path .. "Up")
    b:SetPushedTexture(path .. "Down")
    b:SetDisabledTexture(path .. "Disabled")
    b:SetHighlightTexture(path .. "Highlight", "ADD")
    b:SetScript("OnClick", onClick)
    Skin(dir:lower(), b)
    return b
end

-- a note box keeps the keyboard until told otherwise, and its card is about to change
local function blur()
    for _, c in ipairs(cards) do c.note:ClearFocus() end
end

local function move(i, step)
    blur()
    CloseDropDownMenus() -- an open one would now belong to another filter
    local list = ns.db.filters
    if list[i + step] then
        list[i], list[i + step] = list[i + step], list[i]
        ns.Refresh()
    end
end

local function itemSlot(c, n)
    local b = itemIcon(c, SLOT, function(self)
        if self.id then
            GameTooltip:SetHyperlink("item:" .. self.id)
            GameTooltip:AddLine("Click to remove.", 0.5, 0.7, 1)
        else
            GameTooltip:SetText("Add an item", 1, 1, 1)
            GameTooltip:AddLine("Drag it here, or click to shift-click or type it.", 0.8, 0.8, 0.8, true)
        end
    end)
    b:SetPoint("TOPLEFT", 12 + (n - 1) % PER_LINE * STEP, -170 - math.floor((n - 1) / PER_LINE) * STEP)
    b.plus = text(b, "GameFontNormalLarge", "+")
    b.plus:SetPoint("CENTER")
    local function click(self)
        local filter = ns.db.filters[c.index]
        local kind, id = GetCursorInfo()
        if kind == "item" then
            ClearCursor()
            filter.items[id] = true
        elseif self.id then
            filter.items[self.id] = nil
            GameTooltip:Hide()
        else
            local shown = StaticPopup_Show("LOOTBOX_ITEM")
            if shown then shown.data = filter end
            return
        end
        ns.Refresh()
    end
    b:SetScript("OnClick", click)
    b:SetScript("OnReceiveDrag", click)
    return b
end

-- a standard checkbox with its label
local function checkbox(parent, str, x, y, onClick)
    local b = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    b:SetWidth(24); b:SetHeight(24)
    b:SetPoint("TOPLEFT", x, y)
    local t = text(b, nil, str)
    t:SetPoint("LEFT", b, "RIGHT", 2, 0)
    b:SetHitRectInsets(0, -t:GetStringWidth() - 4, 0, 0) -- the label is clickable too
    b:SetScript("OnClick", onClick)
    Skin("check", b)
    return b, 26 + t:GetStringWidth() -- and how wide the two are together
end

local function filterCard(i)
    local c = card(pages.filters.body, INNER, 230)
    c.index = i
    local function filter() return ns.db.filters[i] end

    local number = text(c, "GameFontNormalLarge", tostring(i))
    number:SetPoint("TOPLEFT", 12, -12)
    c.note = CreateFrame("EditBox", "LootboxNote" .. i, c, "InputBoxTemplate")
    c.note:SetWidth(230); c.note:SetHeight(20)
    c.note:SetPoint("TOPLEFT", 38, -10)
    c.note:SetAutoFocus(false)
    c.note:SetMaxLetters(40)
    c.note:SetScript("OnEnterPressed", c.note.ClearFocus)
    c.note:SetScript("OnEscapePressed", c.note.ClearFocus)
    c.note:SetScript("OnEditFocusGained", function(self) self.typing = true end)
    c.note:SetScript("OnEditFocusLost", function(self) self.typing = false end)
    c.note:SetScript("OnTextChanged", function(self)
        local f, note = filter(), strtrim(self:GetText())
        if f then f.note = note ~= "" and note or nil end
    end)
    Skin("edit", c.note)
    text(c, "GameFontNormalSmall", "Give to"):SetPoint("TOPLEFT", 14, -43)
    c.to = dropdown(c, 140, function(to) filter().to = to; ns.Refresh() end)
    c.to:SetPoint("TOPLEFT", 46, -34)
    -- the three header buttons are placed by their centres: their art has uneven padding

    local remove = CreateFrame("Button", nil, c, "UIPanelCloseButton")
    remove:SetWidth(26); remove:SetHeight(26)
    remove:SetPoint("CENTER", c, "TOPRIGHT", -18, -20)
    remove:SetScript("OnClick", function()
        blur()
        CloseDropDownMenus()
        local shown = StaticPopup_Show("LOOTBOX_REMOVE", filter().note or "Filter " .. i)
        if shown then shown.data = filter() end
    end)
    Skin("close", remove)
    c.down = arrow(c, "Down", function() move(i, 1) end)
    c.down:SetPoint("CENTER", c, "TOPRIGHT", -40, -20)
    c.up = arrow(c, "Up", function() move(i, -1) end)
    c.up:SetPoint("CENTER", c, "TOPRIGHT", -60, -20)

    text(c, "GameFontNormalSmall", "Any item of this quality"):SetPoint("TOPLEFT", 12, -72)
    c.checks = {}
    local function check(key, str, x, y, onClick)
        local b, width = checkbox(c, str, x, y, function() onClick(filter()); ns.Refresh() end)
        c.checks[key] = b
        return width
    end
    local x = 8
    for _, q in ipairs(QUALITIES) do -- the same gap after each label, however long it is
        local str = ITEM_QUALITY_COLORS[q].hex .. _G["ITEM_QUALITY" .. q .. "_DESC"] .. "|r"
        x = x + 18 + check(q, str, x, -86, function(f) f.quality[q] = not f.quality[q] or nil end)
    end
    local boe = check("boe", "Only if bind on equip", 8, -106, function(f) f.boe = not f.boe or nil end)
    check("unique", "Only if unique", 26 + boe, -106, function(f) f.unique = not f.unique or nil end)

    local divider = c:CreateTexture(nil, "ARTWORK")
    divider:SetTexture(1, 0.82, 0, 0.2)
    divider:SetHeight(1)
    divider:SetPoint("TOPLEFT", 10, -138)
    divider:SetPoint("TOPRIGHT", -10, -138)
    text(c, "GameFontNormalSmall", "Or any of these items"):SetPoint("TOPLEFT", 12, -148)

    c.summary = text(c)
    c.summary:SetPoint("BOTTOMLEFT", 14, 9)
    c.summary:SetTextColor(0.65, 0.65, 0.65)
    c.slots = {}
    return c
end

-- the rule in plain words
local function describe(f)
    local names = {}
    for _, q in ipairs(QUALITIES) do
        if f.quality[q] then names[#names + 1] = _G["ITEM_QUALITY" .. q .. "_DESC"] end
    end
    local rule
    local kind = (f.unique and "unique " or "") .. (f.boe and "BoE " or "")
    if #names > 0 then
        rule = "every " .. kind .. table.concat(names, " or ") .. " item"
    elseif kind ~= "" then
        rule = "every " .. kind .. "item"
    end
    local listed = next(f.items) and "the items above"
    if rule and listed then return "Matches " .. rule .. ", plus " .. listed .. "." end
    if rule or listed then return "Matches " .. (rule or listed) .. "." end
    return "Nothing chosen yet: matches nothing."
end

-- lays out the item slots and returns how many lines they take
local function showItems(c, f)
    local ids = {}
    for id in pairs(f.items) do ids[#ids + 1] = id end
    table.sort(ids)
    ids[#ids + 1] = false -- the "+" slot
    for n, id in ipairs(ids) do
        c.slots[n] = c.slots[n] or itemSlot(c, n)
        local b = c.slots[n]
        b.id = id or nil
        if id then
            b.icon:SetTexture(GetItemIcon(id) or "Interface\\Icons\\INV_Misc_QuestionMark")
            b.icon:Show(); b.plus:Hide()
        else
            b.icon:Hide(); b.plus:Show()
        end
        b:Show()
    end
    for n = #ids + 1, #c.slots do c.slots[n]:Hide() end
    return math.ceil(#ids / PER_LINE)
end

-- An item the client hasn't seen has no name until the server sends it: ask once, by tooltip.
local query, asked = nil, {}
local function itemLink(id)
    local _, link = GetItemInfo(id)
    if not link and not asked[id] then
        asked[id] = true
        query = query or CreateFrame("GameTooltip", "LootboxQueryTooltip", nil, "GameTooltipTemplate")
        query:SetOwner(WorldFrame, "ANCHOR_NONE")
        query:SetHyperlink("item:" .. id)
    end
    return link
end

-- one line of the short list: the note, and who receives
local function summaryRow(i)
    local row = card(pages.filters.body, INNER, 36)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * 40)
    local number = text(row, "GameFontNormalLarge", tostring(i))
    number:SetPoint("LEFT", 12, 0)
    row.note = text(row, "GameFontHighlight")
    oneLine(row.note, 180)
    row.note:SetPoint("LEFT", 32, 0)
    row.to = dropdown(row, 120, function(to) ns.db.filters[i].to = to; ns.Refresh() end)
    row.to:SetPoint("RIGHT", ElvUI and 2 or 10, -2)
    row:EnableMouse(true) -- hovering says what the rule does
    local function tooltip(self)
        self.waiting = nil
        local f = ns.db.filters[i]
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(f.note or "Filter " .. i, 1, 1, 1)
        GameTooltip:AddLine(describe(f):gsub("the items above%.", "these items:"), 0.8, 0.8, 0.8, true)
        for id in pairs(f.items) do
            local link = itemLink(id)
            if not link then self.waiting = true end
            GameTooltip:AddLine("- " .. (link or "loading..."))
        end
        GameTooltip:Show()
    end
    row:SetScript("OnEnter", tooltip)
    row:SetScript("OnUpdate", function(self) if self.waiting then tooltip(self) end end) -- names arriving
    row:SetScript("OnLeave", function(self) self.waiting = nil; GameTooltip:Hide() end)
    row:SetScript("OnHide", function(self) self.waiting = nil end)
    return row
end

local function refreshCard(i, f, y)
    cards[i] = cards[i] or filterCard(i)
    local c, filters = cards[i], ns.db.filters
    UIDropDownMenu_SetText(c.to, label(f.to))
    if not c.note.typing then
        c.note:SetText(f.note or "")
        c.note:SetCursorPosition(0) -- or 3.3.5 can leave the box looking empty
    end
    for key, b in pairs(c.checks) do
        if type(key) == "number" then b:SetChecked(f.quality[key]) else b:SetChecked(f[key]) end
    end
    if i == 1 then c.up:Disable() else c.up:Enable() end
    if i == #filters then c.down:Disable() else c.down:Enable() end

    local lines = showItems(c, f)
    c.summary:SetText(describe(f))
    local height = 194 + lines * STEP
    c:SetHeight(height)
    c:ClearAllPoints()
    c:SetPoint("TOPLEFT", 0, -y)
    c:Show()
    return height + 4
end

local function refreshFilters()
    local page, filters = pages.filters, ns.db.filters
    local y = 0
    for i, f in ipairs(filters) do
        if editing then
            y = y + refreshCard(i, f, y)
        else
            summaries[i] = summaries[i] or summaryRow(i)
            local row = summaries[i]
            row.note:SetText(f.note or "Filter " .. i)
            UIDropDownMenu_SetText(row.to, label(f.to))
            row:Show()
            y = y + 40
        end
    end
    for i = editing and #filters + 1 or 1, #cards do cards[i]:Hide() end
    for i = editing and 1 or #filters + 1, #summaries do summaries[i]:Hide() end

    page.rest:ClearAllPoints()
    page.rest:SetPoint("TOPLEFT", 0, -y)
    UIDropDownMenu_SetText(page.rest.to, label(ns.db.fallback))
    fit(page, editing and cards or summaries, y + 40)
    page.rest:SetWidth(page.body:GetWidth())
    if editing then
        page.edit:Hide(); page.export:Hide(); page.import:Hide(); page.add:Show(); page.done:Show()
        win.subtitle:SetText("Top to bottom, first match wins")
    else
        page.edit:Show(); page.export:Show(); page.import:Show(); page.add:Hide(); page.done:Hide()
        win.subtitle:SetText(#filters == 0 and "No filters yet: click Edit to add one" or "Who receives what")
    end
end

---------------------------------------------------------------- window

-- the spellbook's art, cut so its straight parts stretch to our size
-- columns: file side, texture pixels from and to, file width, width on screen
local COLUMNS = { { "Left", 7, 80, 256, 73 }, { "Left", 80, 256, 256, WIDTH - 73 - 96 }, { "Right", 0, 96, 128, 96 } }
-- rows: file side, texture pixels from and to, height on screen
local STRETCH = (436 - 84 - 40) / (168 + 144)
local ROWS = { { "Top", 4, 88, 84 }, { "Top", 88, 256, 168 * STRETCH }, { "Bot", 0, 144, 144 * STRETCH },
    { "Bot", 144, 184, 40 } }

local function createWindow()
    local f = CreateFrame("Frame", "LootboxFrame", UIParent)
    f:SetWidth(WIDTH); f:SetHeight(HEIGHT)
    f.art, f.left = {}, {} -- left: the pieces that differ between the spellbook and the mailbox
    local y = 0
    for _, r in ipairs(ROWS) do
        local x = 0
        for _, c in ipairs(COLUMNS) do
            local t = f:CreateTexture(nil, "BORDER")
            t:SetTexture("Interface\\Spellbook\\UI-SpellbookPanel-" .. r[1] .. c[1])
            t:SetTexCoord(c[2] / c[4], c[3] / c[4], r[2] / 256, r[3] / 256)
            t:SetWidth(c[5]); t:SetHeight(r[4])
            t:SetPoint("TOPLEFT", x, -y)
            f.art[#f.art + 1] = t
            if c[1] == "Left" then f.left[t] = r[1] end
            x = x + c[5]
        end
        y = y + r[4]
    end
    local portrait = f:CreateTexture("LootboxFramePortrait", "BACKGROUND") -- shows through the ring
    SetPortraitToTexture("LootboxFramePortrait", "Interface\\Icons\\INV_Misc_Bag_10")
    portrait:SetWidth(58); portrait:SetHeight(58)
    portrait:SetPoint("TOPLEFT", 3, -4)
    f.art[#f.art + 1] = portrait

    f:EnableMouse(true)
    f:SetToplevel(true)
    f:Hide()
    Skin("window", f)

    f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 23, -108 - DROP) -- until the panel manager places it
    UIPanelWindows.LootboxFrame = { area = "left", pushable = 5, whileDead = 1,
        width = WIDTH + 32, xoffset = 7, yoffset = -4 - DROP }
    tinsert(UISpecialFrames, "LootboxFrame") -- Escape also closes one opened in combat

    local shift = ElvUI and 0 or 20 -- centred right of the ring
    f.title = text(f, "GameFontNormal", "Lootbox")
    f.title:SetPoint("TOP", shift, ElvUI and -7 or -14)
    -- on or off, shown like the friends list's status: an icon and a word in a small dropdown
    local auto = dropdown(f, 52) -- just fits the icon, "Off" and the arrow
    auto:SetPoint("TOPLEFT", ElvUI and -8 or 48, ElvUI and -30 or -34) -- ElvUI: box level with the subtitle
    UIDropDownMenu_Initialize(auto, function(_, level)
        for _, on in ipairs({ true, false }) do
            addEntry("|T" .. STATUS .. (on and "Online" or "DnD") .. ":14|t Auto loot " .. (on and "on" or "off"),
                level, function() ns.setAuto(on) end)
        end
    end)
    -- its own texture, as the friends list does: inside the text it can get cut off
    auto.icon = auto:CreateTexture(nil, "OVERLAY")
    auto.icon:SetWidth(16); auto.icon:SetHeight(16)
    if auto.backdrop then -- ElvUI moves the box
        auto.icon:SetPoint("LEFT", auto.backdrop, "LEFT", 4, 0)
    else
        auto.icon:SetPoint("LEFT", 23, 2)
    end
    local word = _G[auto:GetName() .. "Text"]
    word:ClearAllPoints()
    word:SetPoint("LEFT", auto.icon, "RIGHT", 2, 0)
    word:SetWidth(24)
    word:SetJustifyH("LEFT")
    local arrow = _G[auto:GetName() .. "Button"]
    arrow:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Auto loot is " .. (ns.db.off and "off" or "on"), 1, 1, 1)
        GameTooltip:Show()
    end)
    arrow:HookScript("OnLeave", function() GameTooltip:Hide() end)
    f.auto = auto
    f.subtitle = text(f)
    f.subtitle:SetPoint("TOP", shift, DROP - 46)
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("CENTER", f, "TOPRIGHT", ElvUI and -14 or -12, ElvUI and -13 or -20)
    close:SetScript("OnClick", function() ns.Close() end)
    Skin("close", close)

    f:SetScript("OnShow", function() ns.Refresh() end)
    f:SetScript("OnHide", function()
        editing = false
        GameTooltip:Hide(); CloseDropDownMenus()
    end)
    return f
end

local function createPage(name)
    local page = CreateFrame("Frame", nil, win)
    page:SetPoint("TOPLEFT", 0, -TOP)
    page:SetPoint("BOTTOMRIGHT", 0, BOTTOM)
    local scroll = CreateFrame("ScrollFrame", "LootboxScroll" .. name, page, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", LEFT, -4)
    scroll:SetPoint("BOTTOMRIGHT", -(WIDTH - LEFT - FULL), FOOTER)
    page.scroll = scroll
    scroll.scrollBarHideable = true
    local bar = _G["LootboxScroll" .. name .. "ScrollBar"]
    if bar then bar:Hide(); Skin("scroll", bar) end
    page.body = CreateFrame("Frame", nil, scroll)
    page.body:SetWidth(INNER); page.body:SetHeight(1)
    scroll:SetScrollChild(page.body)
    page:Hide()
    return page
end

local function sideTab(key, title, icon, i)
    local b = CreateFrame("CheckButton", nil, win)
    b:SetWidth(32); b:SetHeight(32)
    b:SetPoint("TOPLEFT", win, "TOPRIGHT", 0, -(61 - DROP + (i - 1) * 49)) -- level with the spellbook's
    b.back = b:CreateTexture(nil, "BACKGROUND")
    b.back:SetTexture("Interface\\SpellBook\\SpellBook-SkillLineTab")
    b.back:SetWidth(64); b.back:SetHeight(64)
    b.back:SetPoint("TOPLEFT", -3, 11)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexture("Interface\\Icons\\" .. icon)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:SetCheckedTexture("Interface\\Buttons\\CheckButtonHilight")
    b:GetCheckedTexture():SetBlendMode("ADD")
    b:SetScript("OnClick", function()
        PlaySound("igCharacterInfoTab")
        CloseDropDownMenus()
        tab = key
        ns.Refresh() -- also puts the tick back on a tab clicked twice
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(title)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    Skin("tab", b)
    return b
end

local function build()
    win = createWindow()

    pages.loot = createInbox()
    pages.loot.empty = text(pages.loot, "GameFontNormal",
        "Items you hand out as\nmaster looter show up here.")
    pages.loot.empty:SetPoint("CENTER", 3, 16)

    pages.filters = createPage("Filters")
    local rest = card(pages.filters.body, INNER, 38)
    text(rest, "GameFontNormalSmall", "Everything else goes to"):SetPoint("LEFT", 12, 0)
    rest.to = dropdown(rest, 120, function(to) ns.db.fallback = to; ns.Refresh() end)
    rest.to:SetPoint("RIGHT", ElvUI and 2 or 10, -2)
    pages.filters.rest = rest
    local page = pages.filters
    page.edit = button(page, "Edit", 120, function() editing = true; ns.Refresh() end)
    page.edit:SetPoint("BOTTOM", -121, 6)
    page.export = button(page, "Export", 120, function() StaticPopup_Show("LOOTBOX_EXPORT") end)
    page.export:SetPoint("BOTTOM", 3, 6)
    page.import = button(page, "Import", 120, function() StaticPopup_Show("LOOTBOX_IMPORT") end)
    page.import:SetPoint("BOTTOM", 127, 6)
    page.add = button(page, "Add", 120, function() StaticPopup_Show("LOOTBOX_NOTE") end)
    page.add:SetPoint("BOTTOM", -62, 6)
    page.done = button(page, "Done", 120, function()
        blur()
        CloseDropDownMenus()
        editing = false
        ns.Refresh()
    end)
    page.done:SetPoint("BOTTOM", 68, 6)

    tabs.loot = sideTab("loot", "Loot", "INV_Misc_Bag_10", 1)
    tabs.filters = sideTab("filters", "Filters", "INV_Misc_Gear_01", 2)
end

function ns.Refresh()
    if not win or not win:IsShown() then return end
    for key, page in pairs(pages) do
        if key == tab then page:Show() else page:Hide() end
        tabs[key]:SetChecked(key == tab)
    end
    win.auto.icon:SetTexture(STATUS .. (ns.db.off and "DnD" or "Online"))
    UIDropDownMenu_SetText(win.auto, ns.db.off and "Off" or "On")
    -- the loot tab is an inbox, so it gets the mail window's parchment
    local art = tab == "loot" and "ItemTextFrame\\UI-ItemText-" or "Spellbook\\UI-SpellbookPanel-"
    for t, half in pairs(win.left) do t:SetTexture("Interface\\" .. art .. half .. "Left") end
    if tab == "loot" then refreshLoot() else refreshFilters() end
end

-- the panel manager moves other panels, which addon code may not do in combat
local function open()
    if not win then build() end
    if InCombatLockdown() then win:Show() else ShowUIPanel(win) end
    ns.Refresh()
end

function ns.Close()
    if not win then return end
    if InCombatLockdown() then win:Hide() else HideUIPanel(win) end
end

function ns.Toggle()
    if not ns.db then return end
    if win and win:IsShown() then return ns.Close() end
    tab = "loot"
    open()
end

---------------------------------------------------------------- minimap button

local mini

local function placeMinimap()
    local angle = math.rad(ns.db.minimap.angle or 200)
    mini:SetPoint("CENTER", Minimap, "CENTER", 80 * math.cos(angle), 80 * math.sin(angle))
end

local function followCursor()
    local x, y = GetCursorPosition()
    local mx, my = Minimap:GetCenter()
    local scale = Minimap:GetEffectiveScale()
    ns.db.minimap.angle = math.deg(math.atan2(y / scale - my, x / scale - mx))
    placeMinimap()
end

local function createMinimapButton()
    local b = CreateFrame("Button", "LootboxMinimapButton", Minimap)
    b:SetWidth(31); b:SetHeight(31)
    b:SetFrameStrata("MEDIUM"); b:SetFrameLevel(8)
    local icon = b:CreateTexture(nil, "BACKGROUND")
    icon:SetTexture("Interface\\Icons\\INV_Misc_Bag_10")
    icon:SetWidth(20); icon:SetHeight(20)
    icon:SetPoint("TOPLEFT", 7, -5)
    local ring = b:CreateTexture(nil, "OVERLAY")
    ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    ring:SetWidth(53); ring:SetHeight(53)
    ring:SetPoint("TOPLEFT")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    b:RegisterForClicks("LeftButtonUp", "MiddleButtonUp")
    b:SetScript("OnClick", function(self, click)
        if click ~= "MiddleButton" then return ns.Toggle() end
        ns.db.minimap.hide = true
        self:Hide()
        ns.say("minimap button hidden. /lb minimap shows it again.")
    end)
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnDragStart", function(self) GameTooltip:Hide(); self:SetScript("OnUpdate", followCursor) end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("Lootbox")
        GameTooltip:AddLine("Click to open. Drag to move.", 0.8, 0.8, 0.8)
        GameTooltip:AddLine("Middle-click to hide.", 0.8, 0.8, 0.8)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

local function showMinimapButton()
    if ns.db.minimap.hide then return end
    mini = mini or createMinimapButton()
    placeMinimap()
    mini:Show()
end

function ns.ShowMinimapButton()
    ns.db.minimap.hide = nil
    showMinimapButton()
end

local login = CreateFrame("Frame")
login:RegisterEvent("PLAYER_LOGIN")
login:SetScript("OnEvent", showMinimapButton)
