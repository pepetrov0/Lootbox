-- ElvUI skin. Does nothing without ElvUI.
local _, ns = ...
if not ElvUI then return end

local E = unpack(ElvUI)
local S = E and E:GetModule("Skins", true)
if not S then return end

-- ElvUI draws its boxes on a child frame, which here covers the text and arrow: paint on the frame itself
local function box(f, anchor, left, color)
    local fill = f:CreateTexture(nil, "BACKGROUND")
    fill:SetTexture(unpack(color or E.media.backdropcolor))
    fill:SetPoint("TOPLEFT", anchor, left or 0, 0)
    fill:SetPoint("BOTTOMRIGHT", anchor)
    local function edge(from, to, size) -- four lines, so a see-through fill stays see-through
        local t = f:CreateTexture(nil, "BORDER")
        t:SetTexture(unpack(E.media.bordercolor))
        t:SetPoint(from, fill)
        t:SetPoint(to, fill)
        t[size](t, E.mult)
    end
    edge("TOPLEFT", "TOPRIGHT", "SetHeight")
    edge("BOTTOMLEFT", "BOTTOMRIGHT", "SetHeight")
    edge("TOPLEFT", "BOTTOMLEFT", "SetWidth")
    edge("TOPRIGHT", "BOTTOMRIGHT", "SetWidth")
end

local skins = {}
function skins.window(f)
    for _, t in ipairs(f.art) do t:Hide() end -- the spellbook
    f:SetTemplate("Transparent")
end
function skins.tab(b)
    b.back:Hide()
    b:SetTemplate("Default")
    b:StyleButton()
    b.icon:ClearAllPoints()
    b.icon:SetInside(b)
    b.icon:SetTexCoord(unpack(E.TexCoords))
end
function skins.card(f) f:SetTemplate("Transparent") end
function skins.slot(t) t:SetTexture(nil) end -- the mailbox's square; ElvUI frames the icon itself
-- the mail window's: bare arrows
function skins.prev(b) S:HandleNextPrevButton(b, "left", nil, true); b:SetWidth(32); b:SetHeight(32) end
function skins.next(b) S:HandleNextPrevButton(b, "right", nil, true); b:SetWidth(32); b:SetHeight(32) end
function skins.row(row) -- ElvUI's inbox: a small icon beside a box holding the text, no rules
    row.rule:Hide()
    row.who:SetTextColor(1, 0.82, 0) -- the parchment's darker gold is dim here
    row.item:SetWidth(32); row.item:SetHeight(32)
    row.item:SetPoint("LEFT", 6, 0)
    local area = CreateFrame("Frame", nil, row) -- only marks out the box
    area:SetPoint("TOPLEFT", 42, -5)
    area:SetPoint("BOTTOMRIGHT", 0, 5)
    box(row, area, 0, E.media.backdropfadecolor)
    local hover = row:GetHighlightTexture()
    hover:SetTexture(1, 1, 1, 0.1)
    hover:ClearAllPoints()
    hover:SetAllPoints(area)
end
function skins.quality(b) -- the icon's border, as on a mail's package
    local quality = select(3, GetItemInfo(b.link))
    if quality then
        b:SetBackdropBorderColor(GetItemQualityColor(quality))
    else
        b:SetBackdropBorderColor(unpack(E.media.bordercolor))
    end
end
function skins.close(b) S:HandleCloseButton(b) end
function skins.button(b) S:HandleButton(b) end
function skins.scroll(bar) S:HandleScrollBar(bar) end
function skins.dropdown(dd)
    S:HandleDropDownBox(dd, dd.width)
    dd.backdrop:Hide()
    box(dd, dd.backdrop)
end
function skins.edit(e)
    for _, side in ipairs({ "Left", "Middle", "Right" }) do _G[e:GetName() .. side]:Hide() end
    box(e, e, -4)
end
function skins.up(b) S:HandleNextPrevButton(b, "up") end
function skins.down(b) S:HandleNextPrevButton(b, "down") end
function skins.check(b) S:HandleCheckBox(b, true) end -- no backdrop frame: it can cover the tick in a scroll frame
function skins.item(b) -- the border ElvUI puts on spells and the castbar icon
    b.border:Hide()
    b:SetTemplate("Default")
    b:StyleButton()
    b.icon:ClearAllPoints()
    b.icon:SetInside(b)
    b.icon:SetTexCoord(unpack(E.TexCoords))
end

-- a skin that breaks on a modified ElvUI must not break the addon
function ns.Skin(kind, frame)
    if not E.initialized then return end
    local ok, err = pcall(skins[kind], frame)
    if not ok then geterrorhandler()(err) end
end
