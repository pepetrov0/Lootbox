-- ElvUI skin. Does nothing without ElvUI.
local _, ns = ...
if not ElvUI then return end

local E = unpack(ElvUI)
local S = E and E:GetModule("Skins", true)
if not S then return end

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
function skins.prev(b) S:HandleNextPrevButton(b, "left") end
function skins.next(b) S:HandleNextPrevButton(b, "right") end
function skins.close(b) S:HandleCloseButton(b) end
function skins.button(b) S:HandleButton(b) end
function skins.scroll(bar) S:HandleScrollBar(bar) end
function skins.dropdown(dd) S:HandleDropDownBox(dd, dd.width) end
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
