-- The popups: adding items and notes, confirming, sharing filters.
local _, ns = ...

local focusBox -- where a shift-clicked link goes

local function dialog(name, d)
    d.timeout, d.whileDead, d.hideOnEscape = 0, 1, 1
    StaticPopupDialogs[name] = d
end

local function editBox(popupFrame) return _G[popupFrame:GetName() .. "EditBox"] end

local function popup(name, prompt, accept, extra)
    local d = {
        text = prompt,
        button1 = ACCEPT,
        button2 = CANCEL,
        hasEditBox = true,
        OnAccept = function(self, data) accept(strtrim(editBox(self):GetText()), data) end,
        EditBoxOnEnterPressed = function(self)
            local parent = self:GetParent()
            StaticPopupDialogs[name].OnAccept(parent, parent.data)
            parent:Hide()
        end,
        EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
        maxLetters = 40,
    }
    for k, v in pairs(extra or {}) do d[k] = v end
    dialog(name, d)
end

popup("LOOTBOX_ITEM", "Shift-click an item, or type its ID:", function(str, filter)
    if str == "" then return end
    local id = ns.itemID(str) or tonumber(str:match("^%d+$"))
    if not id then
        local _, link = GetItemInfo(str)
        id = link and ns.itemID(link)
    end
    if not id then return ns.say("unknown item. Shift-click it, drag it in or type its item ID.") end
    filter.items[id] = true
    ns.Refresh()
end, {
    OnShow = function(self) focusBox = editBox(self); focusBox:SetMaxLetters(0); focusBox:SetText("") end,
    OnHide = function() focusBox = nil end,
})

popup("LOOTBOX_NOTE", "What is this filter for?", function(note)
    if note == "" then return ns.say("a filter needs a note, so you can tell it apart later.") end
    table.insert(ns.db.filters, { note = note, quality = {}, items = {} })
    ns.Refresh()
end, {
    OnShow = function(self) editBox(self):SetText("") end,
})

popup("LOOTBOX_EXPORT", "Press Ctrl+C to copy your filters:", function() end, {
    button1 = OKAY,
    button2 = false,
    OnShow = function(self)
        local box = editBox(self)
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

dialog("LOOTBOX_REPLACE", {
    text = "Replace your %d filters with the %d imported ones? Everything will go to the master looter.",
    button1 = YES,
    button2 = NO,
    OnAccept = function(_, new) replaceSettings(new) end,
})

dialog("LOOTBOX_REMOVE", {
    text = "Are you sure you want to remove the filter \"%s\"?",
    button1 = YES,
    button2 = NO,
    OnAccept = function(_, filter)
        for i, f in ipairs(ns.db.filters) do -- by identity: the list may have changed meanwhile
            if f == filter then table.remove(ns.db.filters, i); break end
        end
        ns.Refresh()
    end,
})

popup("LOOTBOX_IMPORT", "Paste the filters (Ctrl+V):", function(str)
    local new = ns.import(str)
    if not new then return ns.say("that is not a complete Lootbox export.") end
    if #ns.db.filters == 0 then return replaceSettings(new) end
    local shown = StaticPopup_Show("LOOTBOX_REPLACE", #ns.db.filters, #new.filters)
    if shown then shown.data = new end
end, {
    OnShow = function(self)
        local box = editBox(self)
        box:SetMaxLetters(0)
        box:SetText("")
    end,
})

hooksecurefunc("ChatEdit_InsertLink", function(link)
    if focusBox and focusBox:IsVisible() then focusBox:SetText(link) end
end)
