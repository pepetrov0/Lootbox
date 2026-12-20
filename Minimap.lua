-- The button on the minimap: click to open, drag to move.
local _, ns = ...

local function hideTip() GameTooltip:Hide() end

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
    b:SetScript("OnLeave", hideTip)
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
