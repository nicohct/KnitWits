-- Knit Wits: core. Saved data, helpers, event dispatch and slash commands.
-- Uses only the official addon API: it reads, displays and shares data with
-- the guild through the hidden addon channel. It never acts for the player.
local ADDON, ns = ...
local L = ns.L

ns.VERSION = "0.1.6"
ns.UI = {}

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

function ns.Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cffd39ef0Knit Wits|r: " .. tostring(msg))
end

-- Midnight-era clients can hand addons "secret" values; never read those.
function ns.IsSecret(v)
    return issecretvalue ~= nil and issecretvalue(v) or false
end

function ns.Realm()
    return (GetNormalizedRealmName and GetNormalizedRealmName()) or (GetRealmName() or ""):gsub("[%s%-]", "")
end

-- Character names. In WoW Forever names can have a surname with a space
-- ("Nico Mortis"), and each part of the game spells them differently:
-- "Nico Mortis", "Nico Mortis-", "NicoMortis-Realm". Every name becomes one
-- key: no realm, no spaces, lower case ("nicomortis"). The pretty name and
-- the name to whisper are kept apart, learned from the guild roster.
ns.display = {}   -- [key] = "Nico Mortis"
ns.whisper = {}   -- [key] = name as the guild roster gives it

function ns.Key(name)
    if not name or name == "" or ns.IsSecret(name) then
        return nil
    end
    local base = name:gsub("%-[^%-]*$", "")
    if base == "" then
        base = name
    end
    base = base:gsub("%s+", ""):lower()
    if base == "" then
        return nil
    end
    return base
end
ns.FullName = ns.Key

-- Remember how to show a name; names with their spaces win.
function ns.SetDisplay(key, name, isRoster)
    if not key or not name then
        return
    end
    local pretty = name:gsub("%-[^%-]*$", "")
    if pretty == "" then
        pretty = name
    end
    local old = ns.display[key]
    if isRoster or not old or (not old:find(" ") and pretty:find(" ")) then
        ns.display[key] = pretty
    end
    if isRoster then
        ns.whisper[key] = name
    end
end

-- Our own key. The guild roster tells us for sure (matching our GUID);
-- until then it is worked out from UnitFullName.
function ns.PlayerName()
    if ns.myKey then
        return ns.myKey
    end
    local name, realm = UnitFullName("player")
    if not name then
        return nil
    end
    if realm and realm ~= "" and realm ~= ns.Realm() and realm ~= GetRealmName() then
        name = name .. " " .. realm -- some clients split the surname off
    end
    local key = ns.Key(name)
    ns.SetDisplay(key, name)
    return key
end

function ns.ShortName(key)
    if not key then
        return "?"
    end
    return ns.display[key] or key
end

-- Item names, remembered once known. The game drops names from its cache
-- now and then, which made them flicker to "#1234"; saved names stay.
function ns.ItemName(itemID)
    if not itemID or itemID <= 0 then
        return nil
    end
    local cache = ns.db and ns.db.itemNames
    local name = cache and cache[itemID]
    if name then
        return name
    end
    name = (C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID))
        or (C_Item.GetItemInfo and C_Item.GetItemInfo(itemID))
    if name and not ns.IsSecret(name) then
        if cache then
            cache[itemID] = name
        end
        return name
    end
    if C_Item.RequestLoadItemDataByID then
        C_Item.RequestLoadItemDataByID(itemID)
    end
    return nil
end

-- Quality, item level and required level of an item, remembered once known
-- (saved as "quality,ilvl,req"). Returns nil while the game loads it.
function ns.ItemInfo(itemID)
    if not itemID or itemID <= 0 then
        return nil
    end
    local cache = ns.db and ns.db.itemInfo
    local s = cache and cache[itemID]
    if s then
        local q, lvl, req = s:match("^(%d+),(%d+),(%d+)$")
        if q then
            return tonumber(q), tonumber(lvl), tonumber(req)
        end
    end
    if C_Item.GetItemInfo then
        local name, _, q, lvl, req = C_Item.GetItemInfo(itemID)
        if name and q and lvl and not ns.IsSecret(lvl) then
            req = req or 0
            if cache then
                cache[itemID] = q .. "," .. lvl .. "," .. req
            end
            return q, lvl, req
        end
    end
    if C_Item.RequestLoadItemDataByID then
        C_Item.RequestLoadItemDataByID(itemID)
    end
    return nil
end

function ns.QualityColor(q)
    local c = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    if c then
        return c.hex or ("|cff%02x%02x%02x"):format(c.r * 255, c.g * 255, c.b * 255)
    end
    return "|cffffffff"
end

-- Profession of a recipe according to the bundled catalog (nil = unknown).
local baseSkill
function ns.RecipeSkill(rid)
    if not baseSkill then
        baseSkill = {}
        for skill, list in pairs(ns.BaseCatalog or {}) do
            for id in pairs(list) do
                baseSkill[id] = skill
            end
        end
    end
    return baseSkill[rid]
end

-- True when a recipe filed under a profession belongs to another one (the
-- game once handed Blacksmithing recipes to the Mining window).
function ns.WrongSkill(rid, skill)
    local s = ns.RecipeSkill(rid)
    return s ~= nil and s ~= skill
end

function ns.ClassColor(classFile)
    local colors = CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS
    local c = classFile and colors and colors[classFile]
    if c then
        return c.colorStr and ("|c" .. c.colorStr) or ("|cff%02x%02x%02x"):format(c.r * 255, c.g * 255, c.b * 255)
    end
    return "|cffffffff"
end

function ns.ProfName(skill)
    return L.PROF[skill] or ("#" .. tostring(skill))
end

function ns.FormatAgo(seconds)
    seconds = math.max(0, math.floor(seconds or 0))
    if seconds < 90 then
        return seconds .. "s"
    elseif seconds < 5400 then
        return math.floor(seconds / 60) .. " min"
    elseif seconds < 172800 then
        return math.floor(seconds / 3600) .. " h"
    end
    return math.floor(seconds / 86400) .. " d"
end

---------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------

local function NewAccountId()
    local t = {}
    for i = 1, 10 do
        t[i] = string.char(97 + math.random(0, 25))
    end
    return table.concat(t)
end

local function InitDB()
    KnitWitsDB = KnitWitsDB or {}
    local db = KnitWitsDB
    if (db.version or 0) < 2 then
        -- 0.1.1 changed how names are stored; old test data is dropped.
        db.guilds = {}
        db.own = {}
    end
    db.version = 2
    -- Random id that groups this account's characters as one player. It says
    -- nothing about the account itself (no BattleTag or names are shared).
    db.accountId = db.accountId or NewAccountId()
    db.ui = db.ui or {}
    db.ui.minimapAngle = db.ui.minimapAngle or 225
    db.opts = db.opts or {}
    if db.opts.tooltip == nil then
        db.opts.tooltip = true
    end
    db.guilds = db.guilds or {}
    db.own = db.own or {}
    db.itemNames = db.itemNames or {}
    db.itemInfo = db.itemInfo or {}
    -- Materials per recipe: { {itemID, qty}, ... }. The game only gives them
    -- while a profession window is open, so they are kept here.
    db.reagents = db.reagents or {}
    if db.itemNamesLocale ~= GetLocale() then
        wipe(db.itemNames) -- names are in the client's language
        db.itemNamesLocale = GetLocale()
    end
    ns.db = db
end

-- The guild this character is in, as "Guild Name-Realm"; nil when guildless.
function ns.GuildKey()
    if not IsInGuild() then
        return nil
    end
    local name = GetGuildInfo("player")
    if not name or name == "" then
        return nil
    end
    return name .. "-" .. ns.Realm()
end

-- Data of the current guild, created on first use.
function ns.Guild()
    local key = ns.GuildKey()
    if not key or not ns.db then
        return nil
    end
    local g = ns.db.guilds[key]
    if not g then
        g = { members = {}, roster = {}, lastSync = 0 }
        ns.db.guilds[key] = g
    end
    g.members = g.members or {}
    g.roster = g.roster or {}
    g.names = g.names or {}
    g.catalog = g.catalog or {} -- ["#164"] = record with every recipe of a profession
    -- Pretty names saved from earlier sessions (for offline members).
    for key, name in pairs(g.names) do
        if not ns.display[key] then
            ns.display[key] = name
        end
    end
    return g
end

---------------------------------------------------------------------------
-- Events and change notifications
---------------------------------------------------------------------------

local frame = CreateFrame("Frame")
local handlers = {}

function ns.On(event, fn)
    if not handlers[event] then
        handlers[event] = {}
        frame:RegisterEvent(event)
    end
    table.insert(handlers[event], fn)
end

frame:SetScript("OnEvent", function(_, event, ...)
    for _, fn in ipairs(handlers[event] or {}) do
        local ok, err = pcall(fn, ...)
        if not ok then
            geterrorhandler()(err)
        end
    end
end)

-- Data changed: rebuild the directory index and refresh the window, at most
-- once per short burst (many messages can arrive together).
local changedPending = false
function ns.Changed()
    if changedPending then
        return
    end
    changedPending = true
    C_Timer.After(0.5, function()
        changedPending = false
        if ns.Directory then
            ns.Directory.Rebuild()
        end
        if ns.UI.Refresh then
            ns.UI.Refresh()
        end
    end)
end

---------------------------------------------------------------------------
-- Startup and slash commands
---------------------------------------------------------------------------

ns.On("ADDON_LOADED", function(name)
    if name ~= ADDON then
        return
    end
    InitDB()
end)

ns.On("PLAYER_LOGIN", function()
    if ns.UI.CreateMinimapButton then
        ns.UI.CreateMinimapButton()
    end
    ns.Print(L.LOADED)
end)

local function Help()
    ns.Print(L.HELP_HEADER)
    for _, k in ipairs({ "HELP_TOGGLE", "HELP_SCAN", "HELP_SYNC", "HELP_STATUS", "HELP_RESET" }) do
        DEFAULT_CHAT_FRAME:AddMessage("  " .. L[k])
    end
end

SLASH_KNITWITS1 = "/kn"
SLASH_KNITWITS2 = "/knitwits"
SlashCmdList.KNITWITS = function(msg)
    local cmd = strtrim(msg or ""):lower()
    if cmd == "" then
        ns.UI.ToggleWindow()
    elseif cmd == "scan" then
        ns.Professions.ScanRanks()
        if not ns.Professions.ScanOpenWindow(true) then
            ns.Print(L.SCAN_NOTHING)
        end
    elseif cmd == "sync" then
        if not ns.GuildKey() then
            ns.Print(L.NO_GUILD)
            return
        end
        ns.Roster.Request()
        ns.Comm.RequestSync()
        ns.Print(L.SYNC_ASKED)
    elseif cmd == "status" then
        local s = ns.Directory.Stats()
        ns.Print(L.STATUS:format(s.members, s.withAddon, s.recipes, ns.Comm.QueueSize()))
    elseif cmd == "resetpos" then
        ns.UI.ResetPosition()
        ns.Print(L.POS_RESET)
    else
        Help()
    end
end
