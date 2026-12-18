-- Knit Wits: minimap button (drag it around the minimap) and the addon compartment entry.
local _, ns = ...
local L = ns.L
local UI = ns.UI

local button

local function Position()
    local angle = math.rad(ns.db.ui.minimapAngle or 225)
    local radius = (Minimap:GetWidth() / 2) + 6
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function OnUpdateDrag()
    local mx, my = Minimap:GetCenter()
    local cx, cy = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    cx, cy = cx / scale, cy / scale
    ns.db.ui.minimapAngle = math.deg(math.atan2(cy - my, cx - mx)) % 360
    Position()
end

function UI.CreateMinimapButton()
    if not Minimap or button then
        return
    end
    button = CreateFrame("Button", "KnitWitsMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("LeftButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local bg = button:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(20, 20)
    bg:SetPoint("CENTER")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetPoint("CENTER")
    icon:SetTexture(UI.ADDON_ICON)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    button:SetScript("OnClick", function() UI.ToggleWindow() end)
    button:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", OnUpdateDrag) end)
    button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine(L.ADDON, 0.83, 0.62, 0.94)
        local s = ns.Directory.Stats()
        GameTooltip:AddLine(L.STATUS:format(s.members, s.withAddon, s.recipes, ns.Comm.QueueSize()), 1, 1, 1, true)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L.MINIMAP_LEFT, 0.6, 0.6, 0.6)
        GameTooltip:AddLine(L.MINIMAP_DRAG, 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    Position()
end

-- Addon compartment (the puzzle-piece menu by the minimap, if the client has it).
function KnitWits_OnAddonCompartmentClick()
    UI.ToggleWindow()
end
