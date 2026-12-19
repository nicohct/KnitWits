-- Knit Wits: directory window. Professions on the left, members or matching
-- recipes on the right. Rows are pooled, so long lists stay fast.
local _, ns = ...
local L = ns.L
local UI = ns.UI

local ROW_H = 20
local ROWS = 18          -- recalculated from the window height
local WIDTH, HEIGHT = 800, 500
local MIN_W, MIN_H, MAX_W, MAX_H = 700, 380, 1300, 1100
local PANE_W = 260
local MAX_MATS = 8
local SIDE_W = 160

local win
local selectedSkill   -- nil = all professions
local searchText = ""
local offset = 0
local data = {}       -- current list (names or recipe entries)
local mode = "members"
local sortKey, sortDesc  -- recipe lists: nil (default), "name", "ilvl", "req"
local LVL_W = 44         -- width of the level columns
local FitRows            -- defined further down
local detailKey       -- member whose recipes are shown (nil = directory)
local selectedRid     -- recipe shown in the detail pane
local catalogMode = true  -- main view: every recipe of the game; false = members
local filter = {}         -- catalog filter: classID, subID, known
local FILTER_H = 28

local function ShowFilter()
    return catalogMode and not detailKey
end

local function ListTop()
    return ShowFilter() and (24 + FILTER_H) or 24
end

local PROF_ICONS = {
    [164] = "Interface\\Icons\\Trade_BlackSmithing",
    [165] = "Interface\\Icons\\Trade_LeatherWorking",
    [171] = "Interface\\Icons\\Trade_Alchemy",
    [182] = "Interface\\Icons\\Trade_Herbalism",
    [185] = "Interface\\Icons\\INV_Misc_Food_15",
    [186] = "Interface\\Icons\\Trade_Mining",
    [197] = "Interface\\Icons\\Trade_Tailoring",
    [202] = "Interface\\Icons\\Trade_Engineering",
    [333] = "Interface\\Icons\\Trade_Engraving",
    [393] = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01",
    [129] = "Interface\\Icons\\Spell_Holy_SealOfSacrifice",
    [356] = "Interface\\Icons\\Trade_Fishing",
    [755] = "Interface\\Icons\\INV_Misc_Gem_01",
    [773] = "Interface\\Icons\\INV_Inscription_Tradeskill01",
}
UI.PROF_ICONS = PROF_ICONS
local ADDON_ICON = "Interface\\Icons\\INV_Fabric_Wool_02"
UI.ADDON_ICON = ADDON_ICON

local function Backdrop(f, alpha)
    f:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 14,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    f:SetBackdropColor(0.06, 0.05, 0.08, alpha or 0.95)
    f:SetBackdropBorderColor(0.55, 0.45, 0.65, 1)
end

local function Whisper(full)
    local name = ns.whisper[full] or ns.ShortName(full)
    if ChatFrame_SendTell then
        ChatFrame_SendTell(name)
    elseif ChatFrameUtil and ChatFrameUtil.SendTell then
        ChatFrameUtil.SendTell(name)
    end
end

-- Shift-click on an item, like in your bags: the game (or Auctionator)
-- puts it in the auction house search when it is open, else in the chat.
local function ItemClick(itemID)
    local _, link = C_Item.GetItemInfo(itemID)
    if not link then
        if C_Item.RequestLoadItemDataByID then
            C_Item.RequestLoadItemDataByID(itemID)
        end
        return
    end
    -- Ctrl-click: preview the item on the character (dressing room).
    if IsControlKeyDown() and not IsShiftKeyDown() then
        if DressUpItemLink then
            DressUpItemLink(link)
        elseif DressUpLink then
            DressUpLink(link)
        end
        return
    end
    if HandleModifiedItemClick and HandleModifiedItemClick(link) then
        return
    end
    if ChatEdit_InsertLink then
        ChatEdit_InsertLink(link)
    end
end
UI.ItemClick = ItemClick

local ahOpen = false
ns.On("AUCTION_HOUSE_SHOW", function()
    ahOpen = true
    if UI.RefreshPane then
        UI.RefreshPane()
    end
end)
ns.On("AUCTION_HOUSE_CLOSED", function()
    ahOpen = false
    if UI.RefreshPane then
        UI.RefreshPane()
    end
end)

local function AuctionatorSearch()
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    return api and (api.MultiSearchExact or api.MultiSearch)
end

local function ColoredName(full)
    return ns.ClassColor(ns.classOf[full] or (ns.Directory.Person(full) or {}).class) .. ns.ShortName(full) .. "|r"
end

---------------------------------------------------------------------------
-- Profession buttons (left)
---------------------------------------------------------------------------

local sideButtons = {}

local function SideButton(i)
    local b = sideButtons[i]
    if b then
        return b
    end
    b = CreateFrame("Button", nil, win.side)
    b:SetSize(SIDE_W - 12, 24)
    b:SetPoint("TOPLEFT", 6, -6 - (i - 1) * 26)
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    b.sel = b:CreateTexture(nil, "BACKGROUND")
    b.sel:SetAllPoints()
    b.sel:SetColorTexture(0.6, 0.4, 0.8, 0.25)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(20, 20)
    b.icon:SetPoint("LEFT", 2, 0)
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.text:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
    b.text:SetPoint("RIGHT", -4, 0)
    b.text:SetJustifyH("LEFT")
    b.text:SetWordWrap(false)
    b:SetScript("OnClick", function(self)
        selectedSkill = self.skill
        offset = 0
        UI.Refresh()
    end)
    sideButtons[i] = b
    return b
end

local function RefreshSide()
    local skills = ns.Directory.Skills()
    local list = { false }
    for _, s in ipairs(skills) do
        table.insert(list, s)
    end
    for i, skill in ipairs(list) do
        local b = SideButton(i)
        b.skill = skill or nil
        b.icon:SetTexture(skill and PROF_ICONS[skill] or ADDON_ICON)
        b.text:SetText(skill and ns.ProfName(skill) or L.ALL_PROFS)
        b.sel:SetShown(selectedSkill == b.skill)
        b:Show()
    end
    for i = #list + 1, #sideButtons do
        sideButtons[i]:Hide()
    end
end

---------------------------------------------------------------------------
-- Rows (right)
---------------------------------------------------------------------------

local rows = {}

local function RowTooltipMember(row)
    local full = row.full
    local e = ns.Directory.Person(full)
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(ColoredName(full))
    GameTooltip:AddLine(ns.online[full] and ("|cff20ff20" .. L.ONLINE .. "|r") or ("|cff888888" .. L.OFFLINE .. "|r"))
    if e then
        local skills = {}
        for skill in pairs(e.profs) do
            table.insert(skills, skill)
        end
        table.sort(skills)
        for _, skill in ipairs(skills) do
            local p = e.profs[skill]
            local right = (p.rank or 0) > 0 and tostring(p.rank) or ("|cff888888" .. L.LEVEL_UNKNOWN .. "|r")
            if p.count and p.count > 0 then
                right = right .. "  |cffbbbbbb(" .. p.count .. " " .. L.COL_RECIPES:lower() .. ")|r"
            end
            GameTooltip:AddDoubleLine(ns.ProfName(skill), right, 1, 0.82, 0, 1, 1, 1)
        end
        if e.viewed then
            GameTooltip:AddLine("|cff888888" .. L.NO_ADDON .. ", " .. L.VIEWED_TAG .. "|r", 1, 1, 1, true)
        elseif not e.hasAddon then
            GameTooltip:AddLine("|cff888888" .. L.NO_ADDON .. "|r")
        end
        local alts = ns.Directory.Alts(full)
        if #alts > 0 then
            local t = {}
            for i, n in ipairs(alts) do
                t[i] = ColoredName(n)
            end
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Alts: " .. table.concat(t, ", "), 1, 1, 1, true)
        end
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(L.CLICK_OPEN, 0.6, 0.6, 0.6)
    if e and e.hasAddon then
        GameTooltip:AddLine(L.RIGHT_WHISPER, 0.6, 0.6, 0.6)
    else
        GameTooltip:AddLine(ns.Professions.GuildViewEnabled() and L.CLICK_VIEW or L.CLICK_ASK, 0.6, 0.6, 0.6)
    end
    GameTooltip:Show()
end

local function RowTooltipRecipe(row)
    local r = row.recipe
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    if r.iid and r.iid > 0 then
        GameTooltip:SetItemByID(r.iid) -- the tooltip hook adds the crafters
    else
        if GameTooltip.SetSpellByID then
            GameTooltip:SetSpellByID(r.rid)
        else
            GameTooltip:AddLine(ns.Directory.RecipeName(r))
        end
        local t = {}
        for i, n in ipairs(ns.Directory.SortNames(r.crafters)) do
            t[i] = ColoredName(n)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("|cffd39ef0" .. L.TT_CRAFTERS .. "|r")
        GameTooltip:AddLine(table.concat(t, ", "), 1, 1, 1, true)
        ns.Directory.AddReagentLines(GameTooltip, r.rid, L)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(L.CLICK_DETAIL, 0.6, 0.6, 0.6)
    if r.iid and r.iid > 0 then
        GameTooltip:AddLine(L.CLICK_LINK, 0.6, 0.6, 0.6)
        GameTooltip:AddLine(L.CTRL_PREVIEW, 0.6, 0.6, 0.6)
    end
    GameTooltip:Show()
end

local function Row(i)
    local row = rows[i]
    if row then
        return row
    end
    row = CreateFrame("Button", nil, win.list)
    row:SetHeight(ROW_H)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.sel = row:CreateTexture(nil, "BACKGROUND")
    row.sel:SetAllPoints()
    row.sel:SetColorTexture(0.6, 0.4, 0.8, 0.3)
    row.sel:Hide()
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(ROW_H - 4, ROW_H - 4)
    row.icon:SetPoint("LEFT", 2, 0)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.c1 = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.c1:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.c1:SetWidth(170)
    row.c1:SetJustifyH("LEFT")
    row.c1:SetWordWrap(false)
    row.c3 = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.c3:SetPoint("LEFT", row.c1, "RIGHT", 6, 0)
    row.c3:SetWidth(LVL_W)
    row.c3:SetJustifyH("CENTER")
    row.c4 = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.c4:SetPoint("LEFT", row.c3, "RIGHT", 0, 0)
    row.c4:SetWidth(LVL_W)
    row.c4:SetJustifyH("CENTER")
    row.c2 = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.c2:SetPoint("LEFT", row.c1, "RIGHT", 6, 0)
    row.c2:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    row.c2:SetJustifyH("LEFT")
    row.c2:SetWordWrap(false)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnEnter", function(self)
        if self.full then
            RowTooltipMember(self)
        elseif self.recipe then
            RowTooltipRecipe(self)
        end
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            local who = self.full or (self.recipe and detailKey)
            local pe = who and ns.Directory.Person(who)
            if who and pe and pe.hasAddon then
                Whisper(who)
                return
            end
            if self.full then
                local e = ns.Directory.Person(self.full)
                local skill = selectedSkill
                if not skill and e then
                    for s in pairs(e.profs) do
                        if ns.Directory.HasRecipes(s) then
                            skill = s
                            break
                        end
                    end
                end
                if ns.Professions.GuildViewEnabled() then
                    if not skill or not (e and e.profs[skill]) or not ns.Professions.ViewMember(self.full, skill) then
                        ns.Print(L.VIEW_NONE)
                    end
                else
                    -- The server does not open other members' recipes: write
                    -- a whisper asking for their profession link. The player
                    -- reads it and presses Enter to send it.
                    local text = skill and L.ASK_LINK:format(ns.ProfName(skill)) or L.ASK_LINK_ANY
                    local name = ns.whisper[self.full] or ns.ShortName(self.full)
                    if ChatFrame_OpenChat then
                        ChatFrame_OpenChat("/w " .. name .. " " .. text)
                    end
                end
            end
            return
        end
        if self.recipe then
            if (IsShiftKeyDown() or IsControlKeyDown()) and self.recipe.iid > 0 then
                ItemClick(self.recipe.iid)
                return
            end
            selectedRid = self.recipe.rid
            UI.RefreshPane()
            RefreshRows()
        elseif self.full then
            detailKey = self.full
            offset = 0
            UI.Refresh()
        end
    end)
    rows[i] = row
    return row
end

local function MemberText(full)
    local e = ns.Directory.Person(full)
    local parts = {}
    if e then
        if selectedSkill then
            local p = e.profs[selectedSkill]
            if p then
                local t = (p.rank or 0) > 0 and tostring(p.rank) or ("|cff888888" .. L.LEVEL_UNKNOWN .. "|r")
                if p.count and p.count > 0 then
                    t = t .. "  |cffbbbbbb" .. p.count .. " " .. L.COL_RECIPES:lower() .. "|r"
                end
                table.insert(parts, t)
            end
        else
            local skills = {}
            for skill in pairs(e.profs) do
                table.insert(skills, skill)
            end
            table.sort(skills)
            for _, skill in ipairs(skills) do
                local icon = PROF_ICONS[skill]
                local label = icon and ("|T" .. icon .. ":14:14:0:0:64:64:5:59:5:59|t") or ns.ProfName(skill)
                local rank = e.profs[skill].rank or 0
                table.insert(parts, rank > 0 and (label .. " " .. rank) or label)
            end
        end
        if not e.hasAddon then
            table.insert(parts, "|cff777777(" .. L.NO_ADDON .. ")|r")
        end
    end
    return table.concat(parts, selectedSkill and ", " or "   ")
end

local function RecipeCrafters(r)
    local list = ns.Directory.SortNames(r.crafters)
    local t = {}
    for i = 1, math.min(4, #list) do
        local n = list[i]
        t[i] = ColoredName(n) .. (ns.online[n] and " |cff20ff20•|r" or "")
    end
    local s = table.concat(t, ", ")
    if #list == 0 then
        s = "|cff777777" .. L.NOBODY .. "|r"
    end
    if #list > 4 then
        s = s .. " " .. L.MORE:format(#list - 4)
    end
    return s
end

local function RefreshRows()
    local maxOffset = math.max(0, #data - ROWS)
    offset = math.max(0, math.min(offset, maxOffset))
    win.scroll:SetMinMaxValues(0, maxOffset)
    win.scroll:SetValue(offset)
    win.scroll:SetShown(maxOffset > 0)
    for i = ROWS + 1, #rows do
        rows[i]:Hide()
    end
    for i = 1, ROWS do
        local row = Row(i)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 4, -ListTop() - (i - 1) * ROW_H)
        row:SetPoint("RIGHT", win.list, "RIGHT", -22, 0)
        row.c2:ClearAllPoints()
        row.c2:SetPoint("LEFT", mode == "recipes" and row.c4 or row.c1, "RIGHT", 6, 0)
        row.c2:SetPoint("RIGHT", row, "RIGHT", -4, 0)
        row.c3:SetShown(mode == "recipes")
        row.c4:SetShown(mode == "recipes")
        local item = data[offset + i]
        row.full, row.recipe = nil, nil
        row.sel:SetShown(mode == "recipes" and item ~= nil and item.rid ~= nil and item.rid == selectedRid)
        if not item then
            row:Hide()
        else
            if mode == "members" then
                row.full = item
                local online = ns.online[item]
                row.icon:SetTexture(online and "Interface\\FriendsFrame\\StatusIcon-Online"
                    or "Interface\\FriendsFrame\\StatusIcon-Offline")
                row.icon:SetTexCoord(0, 1, 0, 1)
                row.c1:SetText(ColoredName(item))
                row.c2:SetText(MemberText(item))
            else
                row.recipe = item
                local icon = item.iid > 0 and C_Item.GetItemIconByID and C_Item.GetItemIconByID(item.iid)
                row.icon:SetTexture(icon or PROF_ICONS[item.skill] or ADDON_ICON)
                row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
                local q, lvl, req = ns.ItemInfo(item.iid)
                row.c1:SetText((q and ns.QualityColor(q) or "") .. ns.Directory.RecipeName(item) .. (q and "|r" or ""))
                row.c3:SetText(lvl and lvl > 0 and tostring(lvl) or "|cff666666-|r")
                row.c4:SetText(req and req > 0 and tostring(req) or "|cff666666-|r")
                if detailKey then
                    local icon2 = PROF_ICONS[item.skill]
                    row.c2:SetText((icon2 and ("|T" .. icon2 .. ":14:14:0:0:64:64:5:59:5:59|t ") or "")
                        .. ns.ProfName(item.skill))
                else
                    row.c2:SetText(RecipeCrafters(item))
                end
            end
            row:Show()
        end
    end
end

---------------------------------------------------------------------------
-- Refresh
---------------------------------------------------------------------------

function UI.Refresh()
    if not win or not win:IsShown() then
        return
    end
    RefreshSide()
    win.meBtn:SetText(detailKey and ("< " .. L.BACK) or L.MY_RECIPES)
    win.catBtn:SetText(catalogMode and L.MEMBERS_BTN or L.CATALOG)
    win.catBtn:SetShown(not detailKey)
    if detailKey then
        mode = "recipes"
        data = ns.Directory.RecipesOf(detailKey, selectedSkill, searchText)
        win.h1:SetText(L.COL_ITEM)
        win.h2:SetText(L.COL_PROF)
        win.count:SetText(L.RECIPES_OF:format(ColoredName(detailKey), #data))
        win.empty:SetText(L.EMPTY_DETAIL)
    elseif searchText ~= "" or catalogMode then
        mode = "recipes"
        data = ns.Directory.Search(searchText, selectedSkill, catalogMode and filter or nil)
        win.h1:SetText(L.COL_ITEM)
        win.h2:SetText(L.COL_CRAFTERS)
        local known = 0
        for _, r in ipairs(data) do
            if #r.crafters > 0 then
                known = known + 1
            end
        end
        win.count:SetText(L.RESULTS_CATALOG:format(#data, known))
        win.empty:SetText(L.EMPTY_RECIPES)
    else
        mode = "members"
        data = ns.Directory.Members(selectedSkill)
        win.h1:SetText(L.COL_MEMBER)
        win.h2:SetText(selectedSkill and L.COL_SKILL or L.COL_PROF)
        win.count:SetText(L.RESULTS_MEMBERS:format(#data))
        win.empty:SetText(L.EMPTY_MEMBERS)
    end
    if mode == "recipes" and sortKey then
        local function val(r)
            if sortKey == "name" then
                return ns.Directory.RecipeName(r):lower()
            end
            local _, lvl, req = ns.ItemInfo(r.iid)
            return (sortKey == "ilvl" and lvl or req) or -1
        end
        local keyed = {}
        for i, r in ipairs(data) do
            keyed[i] = { r = r, v = val(r), n = i }
        end
        table.sort(keyed, function(a, b)
            if a.v ~= b.v then
                if sortDesc then
                    return a.v > b.v
                end
                return a.v < b.v
            end
            return a.n < b.n
        end)
        data = {}
        for i, k in ipairs(keyed) do
            data[i] = k.r
        end
    end
    win.empty:SetShown(#data == 0)
    -- Filter bar (catalog only) and the column titles under it.
    win.filterBar:SetShown(ShowFilter())
    if ShowFilter() then
        win.typeDrop:SetText(filter.classID and ns.Directory.ClassName(filter.classID) or L.FILTER_TYPE_ALL)
        win.subDrop:SetText(filter.subID and ns.Directory.ClassName(filter.classID, filter.subID) or L.FILTER_SUB_ALL)
        win.subDrop:SetEnabled(filter.classID ~= nil and filter.classID ~= -1)
        win.knownCheck:SetChecked(filter.known == true)
    end
    local top = -ListTop() + 17
    local rec = mode == "recipes"
    local arrow = function(k) return sortKey == k and (sortDesc and " v" or " ^") or "" end
    win.h1:SetText(win.h1:GetText() .. (rec and arrow("name") or ""))
    win.h3:SetText(L.COL_ILVL .. arrow("ilvl"))
    win.h4:SetText(L.COL_REQ .. arrow("req"))
    win.h1:SetPoint("TOPLEFT", 28, top)
    win.h3:SetPoint("TOPLEFT", 28 + 176, top)
    win.h4:SetPoint("TOPLEFT", 28 + 176 + LVL_W, top)
    win.h2:SetPoint("TOPLEFT", 28 + 176 + (rec and 2 * LVL_W + 6 or 0), top)
    win.h3:SetShown(rec)
    win.h4:SetShown(rec)
    for _, b in ipairs(win.sortBtns) do
        b:SetShown(rec)
    end
    FitRows()
    UI.RefreshPane()
    local g = ns.Guild()
    local last = g and g.lastSync or 0
    win.sync:SetText(last > 0 and L.LAST_SYNC:format(ns.FormatAgo(time() - last)) or L.NEVER_SYNC)
    RefreshRows()
end

---------------------------------------------------------------------------
-- Detail pane (right): one recipe with its materials and crafters
---------------------------------------------------------------------------

local function PlaceList(withPane)
    local list = win.list
    list:ClearAllPoints()
    list:SetPoint("TOPLEFT", win.side, "TOPRIGHT", 6, 0)
    if withPane then
        list:SetPoint("BOTTOMRIGHT", win.pane, "BOTTOMLEFT", -6, 0)
    else
        list:SetPoint("BOTTOMRIGHT", -10, 34)
    end
end

local function PaneCrafter(r)
    if detailKey then
        return detailKey
    end
    return ns.Directory.SortNames(r.crafters)[1]
end

function UI.RefreshPane()
    local pane = win and win.pane
    if not pane then
        return
    end
    local r = mode == "recipes" and selectedRid and ns.Directory.RecipeById(selectedRid)
    if not r then
        pane:Hide()
        PlaceList(false)
        return
    end
    pane:Show()
    PlaceList(true)
    pane.recipe = r
    local icon = r.iid > 0 and C_Item.GetItemIconByID and C_Item.GetItemIconByID(r.iid)
    pane.icon:SetTexture(icon or PROF_ICONS[r.skill] or ADDON_ICON)
    pane.name:SetText(ns.Directory.RecipeName(r))
    local _, lvl, req = ns.ItemInfo(r.iid)
    pane.prof:SetText(ns.ProfName(r.skill)
        .. (lvl and lvl > 0 and ("\n" .. L.ITEM_LEVEL_LINE:format(lvl, req or 0)) or ""))

    local list = ns.Directory.SortNames(r.crafters)
    local t = {}
    for i, n in ipairs(list) do
        t[i] = ColoredName(n) .. (ns.online[n] and " |cff20ff20(" .. L.ONLINE .. ")|r" or "")
    end
    pane.crafters:SetText(#t > 0 and table.concat(t, ", ") or ("|cff777777" .. L.NOBODY .. "|r"))

    local mats = ns.Directory.Reagents(r.rid) or {}
    for i = 1, MAX_MATS do
        local line = pane.mats[i]
        local m = mats[i]
        if m then
            local name = ns.ItemName(m.itemID)
            local have = C_Item.GetItemCount and C_Item.GetItemCount(m.itemID, true) or 0
            line.itemID = m.itemID
            line.icon:SetTexture(C_Item.GetItemIconByID and C_Item.GetItemIconByID(m.itemID) or nil)
            line.text:SetText(("%dx %s"):format(m.qty, name or "..."))
            line.have:SetText((have >= m.qty and "|cff20ff20" or "|cffff6060") .. have .. "/" .. m.qty .. "|r")
            line:Show()
        else
            line:Hide()
        end
    end
    pane.noMats:SetShown(#mats == 0)

    local who = PaneCrafter(r)
    pane.whisperBtn:SetEnabled(who ~= nil and who ~= ns.PlayerName())
    pane.linkBtn:SetEnabled(r.iid > 0)
    pane.ahBtn:SetShown(ahOpen and AuctionatorSearch() ~= nil and #mats > 0)
end

local function CreatePane()
    local pane = CreateFrame("Frame", nil, win, "BackdropTemplate")
    pane:SetPoint("TOPRIGHT", -10, -52)
    pane:SetPoint("BOTTOMRIGHT", -10, 34)
    pane:SetWidth(PANE_W)
    Backdrop(pane, 0.6)
    pane:Hide()
    win.pane = pane

    local iconBtn = CreateFrame("Button", nil, pane)
    iconBtn:SetSize(36, 36)
    iconBtn:SetPoint("TOPLEFT", 10, -10)
    pane.icon = iconBtn:CreateTexture(nil, "ARTWORK")
    pane.icon:SetAllPoints()
    pane.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    iconBtn:SetScript("OnEnter", function(self)
        local r = pane.recipe
        if r and r.iid > 0 then
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetItemByID(r.iid)
            GameTooltip:Show()
        end
    end)
    iconBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    iconBtn:SetScript("OnClick", function()
        local r = pane.recipe
        if r and r.iid > 0 and (IsShiftKeyDown() or IsControlKeyDown()) then
            ItemClick(r.iid)
        end
    end)

    pane.name = pane:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    pane.name:SetPoint("TOPLEFT", iconBtn, "TOPRIGHT", 8, -1)
    pane.name:SetWidth(PANE_W - 64)
    pane.name:SetJustifyH("LEFT")
    pane.prof = pane:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    pane.prof:SetPoint("TOPLEFT", pane.name, "BOTTOMLEFT", 0, -2)

    local who = pane:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    who:SetPoint("TOPLEFT", 10, -60)
    who:SetText(L.WHO_MAKES)
    pane.crafters = pane:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    pane.crafters:SetPoint("TOPLEFT", who, "BOTTOMLEFT", 0, -4)
    pane.crafters:SetWidth(PANE_W - 20)
    pane.crafters:SetJustifyH("LEFT")

    local matTitle = pane:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    matTitle:SetPoint("TOPLEFT", pane.crafters, "BOTTOMLEFT", 0, -12)
    matTitle:SetText(L.REAGENTS)
    pane.noMats = pane:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    pane.noMats:SetPoint("TOPLEFT", matTitle, "BOTTOMLEFT", 0, -4)
    pane.noMats:SetWidth(PANE_W - 20)
    pane.noMats:SetJustifyH("LEFT")
    pane.noMats:SetText(L.NO_MATERIALS)
    pane.mats = {}
    for i = 1, MAX_MATS do
        local line = CreateFrame("Button", nil, pane)
        line:SetSize(PANE_W - 20, 20)
        line:SetPoint("TOPLEFT", matTitle, "BOTTOMLEFT", 0, -4 - (i - 1) * 22)
        line.icon = line:CreateTexture(nil, "ARTWORK")
        line.icon:SetSize(18, 18)
        line.icon:SetPoint("LEFT")
        line.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        line.have = line:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        line.have:SetPoint("RIGHT")
        line.text = line:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        line.text:SetPoint("LEFT", line.icon, "RIGHT", 6, 0)
        line.text:SetPoint("RIGHT", line.have, "LEFT", -6, 0)
        line.text:SetJustifyH("LEFT")
        line.text:SetWordWrap(false)
        line:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        line:SetScript("OnEnter", function(self)
            if self.itemID then
                GameTooltip:SetOwner(self, "ANCHOR_LEFT")
                GameTooltip:SetItemByID(self.itemID)
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(L.SHIFT_SEARCH, 0.6, 0.6, 0.6, true)
                GameTooltip:Show()
            end
        end)
        line:SetScript("OnClick", function(self)
            if self.itemID and (IsShiftKeyDown() or IsControlKeyDown()) then
                ItemClick(self.itemID)
            end
        end)
        line:SetScript("OnLeave", function() GameTooltip:Hide() end)
        line:Hide()
        pane.mats[i] = line
    end

    local whisperBtn = CreateFrame("Button", nil, pane, "UIPanelButtonTemplate")
    whisperBtn:SetSize((PANE_W - 30) / 2, 22)
    whisperBtn:SetPoint("BOTTOMLEFT", 10, 10)
    whisperBtn:SetText(L.BTN_WHISPER)
    whisperBtn:SetScript("OnClick", function()
        local r = pane.recipe
        local who = r and PaneCrafter(r)
        if who then
            Whisper(who)
        end
    end)
    pane.whisperBtn = whisperBtn
    local linkBtn = CreateFrame("Button", nil, pane, "UIPanelButtonTemplate")
    linkBtn:SetSize((PANE_W - 30) / 2, 22)
    linkBtn:SetPoint("BOTTOMRIGHT", -10, 10)
    linkBtn:SetText(L.BTN_LINK)
    linkBtn:SetScript("OnClick", function()
        local r = pane.recipe
        if r and r.iid > 0 then
            local _, link = C_Item.GetItemInfo(r.iid)
            if link and ChatEdit_InsertLink then
                ChatEdit_InsertLink(link)
            end
        end
    end)
    pane.linkBtn = linkBtn

    -- With Auctionator and the auction house open: search every missing
    -- material at once (Auctionator's own shopping search).
    local ahBtn = CreateFrame("Button", nil, pane, "UIPanelButtonTemplate")
    ahBtn:SetSize(PANE_W - 20, 22)
    ahBtn:SetPoint("BOTTOMLEFT", whisperBtn, "TOPLEFT", 0, 6)
    ahBtn:SetText(L.BTN_AH_MISSING)
    ahBtn:SetScript("OnClick", function()
        local r = pane.recipe
        local search = AuctionatorSearch()
        if not r or not search then
            return
        end
        local names = {}
        for _, m in ipairs(ns.Directory.Reagents(r.rid) or {}) do
            local have = C_Item.GetItemCount and C_Item.GetItemCount(m.itemID, true) or 0
            local name = ns.ItemName(m.itemID)
            if name and have < m.qty then
                table.insert(names, name)
            end
        end
        if #names == 0 then
            ns.Print(L.AH_NOTHING)
            return
        end
        pcall(search, "Knit Wits", names)
    end)
    ahBtn:Hide()
    pane.ahBtn = ahBtn
end

function UI.SelectRecipe(rid)
    selectedRid = rid
    UI.Refresh()
end

local refreshPending = false
function UI.RefreshSoon()
    if refreshPending then
        return
    end
    refreshPending = true
    C_Timer.After(0.3, function()
        refreshPending = false
        UI.Refresh()
    end)
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- Small dropdown: a button that opens a list of options under it
---------------------------------------------------------------------------

local openMenu
function UI.Dropdown(parent, width, getOptions, onSelect)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(width, 22)
    Backdrop(b, 0.9)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.text:SetPoint("LEFT", 8, 0)
    b.text:SetPoint("RIGHT", -18, 0)
    b.text:SetJustifyH("LEFT")
    b.text:SetWordWrap(false)
    local arrow = b:CreateTexture(nil, "ARTWORK")
    arrow:SetSize(12, 12)
    arrow:SetPoint("RIGHT", -5, 0)
    arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
    arrow:SetRotation(-math.pi / 2)
    function b:SetText(t)
        self.text:SetText(t)
    end
    local menu = CreateFrame("Frame", nil, b, "BackdropTemplate")
    menu:SetFrameStrata("DIALOG")
    menu:SetPoint("TOPLEFT", b, "BOTTOMLEFT", 0, -2)
    menu:SetWidth(width + 40)
    Backdrop(menu, 0.98)
    menu:Hide()
    menu.items = {}
    b:SetScript("OnClick", function()
        if menu:IsShown() then
            menu:Hide()
            return
        end
        if openMenu and openMenu ~= menu then
            openMenu:Hide()
        end
        local opts = getOptions()
        for i, o in ipairs(opts) do
            local it = menu.items[i]
            if not it then
                it = CreateFrame("Button", nil, menu)
                it:SetHeight(18)
                it:SetPoint("TOPLEFT", 6, -6 - (i - 1) * 18)
                it:SetPoint("RIGHT", menu, "RIGHT", -6, 0)
                it:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
                it.text = it:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                it.text:SetPoint("LEFT", 4, 0)
                it.text:SetPoint("RIGHT", -4, 0)
                it.text:SetJustifyH("LEFT")
                it:SetScript("OnClick", function(self)
                    menu:Hide()
                    onSelect(self.id)
                end)
                menu.items[i] = it
            end
            it.id = o.id
            it.text:SetText(o.name)
            it:Show()
        end
        for i = #opts + 1, #menu.items do
            menu.items[i]:Hide()
        end
        menu:SetHeight(12 + #opts * 18)
        menu:Show()
        openMenu = menu
    end)
    b:HookScript("OnHide", function() menu:Hide() end)
    return b
end

local function SavePosition()
    local point, _, rel, x, y = win:GetPoint()
    ns.db.ui.pos = { point, rel, x, y }
end

-- Rows that fit in the list for the current height.
function FitRows()
    if not win or not win.list then
        return
    end
    local h = win.list:GetHeight() or 0
    ROWS = math.max(5, math.floor((h - 8 - ListTop()) / ROW_H))
end

local function Create()
    win = CreateFrame("Frame", "KnitWitsWindow", UIParent, "BackdropTemplate")
    local size = ns.db.ui.size
    if size and (size[1] < MIN_W or size[2] < MIN_H) then
        size = nil -- saved by an older version with a smaller minimum
        ns.db.ui.size = nil
    end
    win:SetSize(size and size[1] or WIDTH, size and size[2] or HEIGHT)
    win:SetResizable(true)
    if win.SetResizeBounds then
        win:SetResizeBounds(MIN_W, MIN_H, MAX_W, MAX_H)
    elseif win.SetMinResize then
        win:SetMinResize(MIN_W, MIN_H)
        win:SetMaxResize(MAX_W, MAX_H)
    end
    win:SetFrameStrata("HIGH")
    win:SetClampedToScreen(true)
    win:SetMovable(true)
    win:EnableMouse(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", win.StartMoving)
    win:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePosition()
    end)
    Backdrop(win)
    table.insert(UISpecialFrames, "KnitWitsWindow") -- Escape closes it

    local pos = ns.db.ui.pos
    if pos then
        win:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else
        win:SetPoint("CENTER")
    end

    local logo = win:CreateTexture(nil, "ARTWORK")
    logo:SetSize(32, 32)
    logo:SetPoint("TOPLEFT", 12, -10)
    logo:SetTexture(ADDON_ICON)
    logo:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local title = win:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", logo, "TOPRIGHT", 8, -1)
    title:SetText(L.TITLE)
    title:SetTextColor(0.83, 0.62, 0.94)
    local sub = win:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -2)
    sub:SetText(L.SUBTITLE)

    local close = CreateFrame("Button", nil, win, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -4)

    local search = CreateFrame("EditBox", nil, win, "SearchBoxTemplate")
    search:SetSize(220, 22)
    search:SetPoint("TOPRIGHT", -40, -16)
    search:SetAutoFocus(false)
    if search.Instructions then
        search.Instructions:SetText(L.SEARCH)
    end
    search:HookScript("OnTextChanged", function(self)
        searchText = strtrim(self:GetText() or "")
        offset = 0
        UI.Refresh()
    end)
    win.search = search

    -- "My recipes" opens your own list; inside a member's list it goes back.
    local meBtn = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
    meBtn:SetSize(110, 22)
    meBtn:SetPoint("RIGHT", search, "LEFT", -12, 0)
    meBtn:SetScript("OnClick", function()
        if detailKey then
            detailKey = nil
        else
            detailKey = ns.PlayerName()
        end
        offset = 0
        UI.Refresh()
    end)
    win.meBtn = meBtn

    local catBtn = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
    catBtn:SetSize(130, 22)
    catBtn:SetPoint("RIGHT", meBtn, "LEFT", -6, 0)
    catBtn:SetScript("OnClick", function()
        catalogMode = not catalogMode
        selectedRid = nil
        offset = 0
        UI.Refresh()
    end)
    win.catBtn = catBtn

    local side = CreateFrame("Frame", nil, win, "BackdropTemplate")
    side:SetPoint("TOPLEFT", 10, -52)
    side:SetPoint("BOTTOMLEFT", 10, 34)
    side:SetWidth(SIDE_W)
    Backdrop(side, 0.6)
    win.side = side

    local list = CreateFrame("Frame", nil, win, "BackdropTemplate")
    list:SetPoint("TOPLEFT", side, "TOPRIGHT", 6, 0)
    list:SetPoint("BOTTOMRIGHT", -10, 34)
    Backdrop(list, 0.6)
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, delta)
        offset = offset - delta * 3
        RefreshRows()
    end)
    win.list = list
    CreatePane()

    -- Catalog filter, like the auction house: type, subtype, known only.
    local bar = CreateFrame("Frame", nil, list)
    bar:SetPoint("TOPLEFT", 8, -6)
    bar:SetPoint("RIGHT", list, "RIGHT", -8, 0)
    bar:SetHeight(24)
    bar:Hide()
    win.filterBar = bar
    win.typeDrop = UI.Dropdown(bar, 170, function()
        local opts = { { id = false, name = L.FILTER_TYPE_ALL } }
        for _, c in ipairs(ns.Directory.Classes(selectedSkill)) do
            table.insert(opts, c)
        end
        return opts
    end, function(id)
        filter.classID = id or nil
        filter.subID = nil
        offset = 0
        UI.Refresh()
    end)
    win.typeDrop:SetPoint("LEFT", 0, 0)
    win.subDrop = UI.Dropdown(bar, 170, function()
        local opts = { { id = false, name = L.FILTER_SUB_ALL } }
        if filter.classID then
            for _, c in ipairs(ns.Directory.Classes(selectedSkill, filter.classID)) do
                table.insert(opts, c)
            end
        end
        return opts
    end, function(id)
        filter.subID = id or nil
        offset = 0
        UI.Refresh()
    end)
    win.subDrop:SetPoint("LEFT", win.typeDrop, "RIGHT", 8, 0)
    local check = CreateFrame("CheckButton", nil, bar, "UICheckButtonTemplate")
    check:SetSize(22, 22)
    check:SetPoint("LEFT", win.subDrop, "RIGHT", 10, 0)
    check:SetScript("OnClick", function(self)
        filter.known = self:GetChecked() and true or nil
        offset = 0
        UI.Refresh()
    end)
    local checkText = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    checkText:SetPoint("LEFT", check, "RIGHT", 2, 0)
    checkText:SetText(L.KNOWN_ONLY)
    win.knownCheck = check

    win.h1 = list:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    win.h1:SetPoint("TOPLEFT", 28, -7)
    win.h2 = list:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    win.h2:SetPoint("TOPLEFT", 28 + 176, -7)
    win.h3 = list:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    win.h3:SetWidth(LVL_W)
    win.h3:SetJustifyH("CENTER")
    win.h4 = list:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    win.h4:SetWidth(LVL_W)
    win.h4:SetJustifyH("CENTER")
    -- Clickable column titles sort recipe lists, like the auction house:
    -- first click ascending, second descending, third back to default.
    win.sortBtns = {}
    for _, spec in ipairs({ { win.h1, "name" }, { win.h3, "ilvl" }, { win.h4, "req" } }) do
        local b = CreateFrame("Button", nil, list)
        b:SetPoint("TOPLEFT", spec[1], "TOPLEFT", -2, 2)
        b:SetSize(spec[2] == "name" and 170 or LVL_W, 16)
        b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        b:SetScript("OnClick", function()
            if sortKey ~= spec[2] then
                sortKey, sortDesc = spec[2], spec[2] ~= "name"
            elseif sortDesc ~= (spec[2] == "name") then
                sortDesc = not sortDesc
            else
                sortKey, sortDesc = nil, nil
            end
            offset = 0
            UI.Refresh()
        end)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(L.SORT_HINT, 1, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        b:Hide()
        table.insert(win.sortBtns, b)
    end

    local scroll = CreateFrame("Slider", nil, list)
    scroll:SetOrientation("VERTICAL")
    scroll:SetPoint("TOPRIGHT", -6, -24)
    scroll:SetPoint("BOTTOMRIGHT", -6, 8)
    scroll:SetWidth(12)
    local track = scroll:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints()
    track:SetColorTexture(1, 1, 1, 0.06)
    scroll:SetThumbTexture("Interface\\Buttons\\WHITE8x8")
    local thumb = scroll:GetThumbTexture()
    thumb:SetSize(12, 36)
    thumb:SetVertexColor(0.6, 0.45, 0.75, 0.9)
    scroll:SetValueStep(1)
    scroll:SetObeyStepOnDrag(true)
    scroll:SetScript("OnValueChanged", function(_, value)
        value = math.floor(value + 0.5)
        if value ~= offset then
            offset = value
            RefreshRows()
        end
    end)
    win.scroll = scroll

    win.empty = list:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    win.empty:SetPoint("CENTER")
    win.empty:SetWidth(360)

    win.count = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    win.count:SetPoint("BOTTOMLEFT", 14, 13)
    win.sync = win:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    win.sync:SetPoint("BOTTOMRIGHT", -26, 13)

    -- Corner grip: drag to resize; more rows appear when it grows.
    local grip = CreateFrame("Button", nil, win)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -4, 4)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function() win:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function()
        win:StopMovingOrSizing()
        ns.db.ui.size = { math.floor(win:GetWidth() + 0.5), math.floor(win:GetHeight() + 0.5) }
        SavePosition()
        FitRows()
        RefreshRows()
    end)
    grip:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L.RESIZE)
        GameTooltip:Show()
    end)
    grip:SetScript("OnLeave", function() GameTooltip:Hide() end)
    win:SetScript("OnSizeChanged", function()
        FitRows()
        if win:IsShown() then
            RefreshRows()
        end
    end)

    win:SetScript("OnShow", function()
        FitRows()
        ns.Roster.Request()
        UI.Refresh()
    end)
    win:Hide()
end

function UI.ToggleWindow()
    if not ns.db then
        return
    end
    if not win then
        Create()
    end
    if win:IsShown() then
        win:Hide()
    else
        if not ns.GuildKey() then
            ns.Print(L.NO_GUILD)
        end
        ns.Directory.Rebuild()
        win:Show()
    end
end

function UI.ResetPosition()
    ns.db.ui.pos = nil
    ns.db.ui.size = nil
    if win then
        win:ClearAllPoints()
        win:SetPoint("CENTER")
        win:SetSize(WIDTH, HEIGHT)
    end
end
