-- Knit Wits: reads your own professions, skill levels and learned recipes.
-- Recipes can only be read while a profession window is open, so they are
-- saved every time you open one. Skill levels are read at any time.
local _, ns = ...
local L = ns.L

local P = {}
ns.Professions = P

-- Your own characters' records live account-wide in KnitWitsDB.own, so alts
-- in other guilds keep their data too. The record of the character you are
-- playing is mirrored into the current guild's member list.
local function OwnRecord()
    local me = ns.PlayerName()
    if not me or not ns.db then
        return nil
    end
    ns.db.own = ns.db.own or {}
    local rec = ns.db.own[me]
    if not rec then
        rec = { profs = {}, stamp = 0 }
        ns.db.own[me] = rec
    end
    rec.account = ns.db.accountId
    rec.class = select(2, UnitClass("player"))
    rec.profs = rec.profs or {}
    return rec, me
end
P.OwnRecord = OwnRecord

-- The roster told us our real key: move what was saved under a guessed one.
function ns.SetMyKey(key)
    local old = ns.PlayerName()
    ns.myKey = key
    if not old or old == key or not ns.db then
        return
    end
    if ns.db.own[old] then
        ns.db.own[key] = ns.db.own[key] or ns.db.own[old]
        ns.db.own[old] = nil
    end
    local g = ns.Guild()
    if g then
        g.members[old] = nil
        if ns.db.own[key] then
            g.members[key] = ns.db.own[key]
        end
    end
    ns.Changed()
end

-- Copy our record into the guild data and tell the guild when it changed.
local function Publish(rec, me)
    local g = ns.Guild()
    local sig = ns.Comm.Serialize(rec, true)
    if sig ~= rec.sig then
        rec.sig = sig
        rec.stamp = time()
    end
    if g then
        g.members[me] = rec
        ns.Comm.AnnounceSelf()
    end
    ns.Changed()
end

---------------------------------------------------------------------------
-- Catalog: every recipe of a profession (learned or not), as the game lists
-- it in your own profession window. Shared with the guild, so everyone can
-- browse all recipes and see who (if anyone) can make each one.
---------------------------------------------------------------------------

-- Joins recipes into the guild catalog. Returns true when something was new.
function P.MergeCatalog(skill, recipes, stamp)
    local g = ns.Guild()
    if not g then
        return false
    end
    local key = "#" .. skill
    local cat = g.catalog[key]
    if not cat then
        cat = { account = "#", class = "", stamp = 0, profs = { [skill] = { rank = 0, max = 0, recipes = {} } } }
        g.catalog[key] = cat
    end
    local list = cat.profs[skill].recipes
    local added = false
    for rid, iid in pairs(recipes) do
        if ns.WrongSkill(rid, skill) then
            -- belongs to another profession: skip it
        elseif list[rid] == nil or (list[rid] == 0 and iid > 0) then
            list[rid] = iid
            added = true
        end
    end
    if stamp and stamp > cat.stamp then
        cat.stamp = stamp
    end
    return added, key, cat
end

function P.AddCatalog(skill, recipes, newMats)
    local added, key, cat = P.MergeCatalog(skill, recipes)
    if added or newMats then
        cat.stamp = time()
        ns.Comm.Announce(key, cat.stamp)
        ns.Changed()
    end
end

---------------------------------------------------------------------------
-- Skill levels (no window needed)
---------------------------------------------------------------------------

function P.ScanRanks()
    local rec, me = OwnRecord()
    if not rec or not GetProfessions or not GetProfessionInfo then
        return
    end
    local seen = {}
    local list = { GetProfessions() }
    for i = 1, 6 do
        local index = list[i]
        if index then
            local _, _, rank, maxRank, _, _, skill = GetProfessionInfo(index)
            if skill and not ns.IsSecret(skill) then
                local p = rec.profs[skill] or { recipes = {} }
                p.rank, p.max = rank or 0, maxRank or 0
                rec.profs[skill] = p
                seen[skill] = true
            end
        end
    end
    -- A profession that was unlearned disappears with its recipes.
    for skill in pairs(rec.profs) do
        if not seen[skill] then
            rec.profs[skill] = nil
        end
    end
    Publish(rec, me)
end

---------------------------------------------------------------------------
-- Recipes (profession window open)
---------------------------------------------------------------------------

local function Viewing()
    local T = C_TradeSkillUI
    if not T then
        return false
    end
    -- Someone else's profession (a chat link or the guild list) is not ours.
    if (T.IsTradeSkillLinked and T.IsTradeSkillLinked()) or (T.IsTradeSkillGuild and T.IsTradeSkillGuild())
        or (T.IsNPCCrafting and T.IsNPCCrafting()) then
        return false
    end
    return true
end

-- Which of our professions (by skill line id) the open window shows.
-- True when the game says (or the bundled catalog knows) that a recipe in the
-- open window belongs to a different profession. Right after switching
-- windows the game can still hand out the previous profession's list.
function P.OtherProfession(rid, skill)
    local T = C_TradeSkillUI
    if T.GetProfessionInfoByRecipeID then
        local ok, info = pcall(T.GetProfessionInfoByRecipeID, rid)
        if ok and type(info) == "table" and (info.professionID or 0) > 0 then
            local id, parent = info.professionID, info.parentProfessionID
            if id ~= skill and parent ~= skill and L.PROF[id] then
                return true
            end
        end
    end
    return ns.WrongSkill(rid, skill)
end

-- Removes recipes filed under the wrong profession from your own records.
function P.CleanOwn()
    for _, rec in pairs(ns.db.own or {}) do
        for skill, p in pairs(rec.profs or {}) do
            for rid in pairs(p.recipes or {}) do
                if ns.WrongSkill(rid, skill) then
                    p.recipes[rid] = nil
                    rec.stamp = time()
                end
            end
        end
    end
end

local function OpenSkill(rec)
    local T = C_TradeSkillUI
    local info = (T.GetBaseProfessionInfo and T.GetBaseProfessionInfo())
        or (T.GetChildProfessionInfo and T.GetChildProfessionInfo())
    if not info then
        return nil
    end
    for _, id in ipairs({ info.professionID, info.parentProfessionID }) do
        if id and rec.profs[id] then
            return id
        end
    end
    -- Fall back to the profession name shown in the spellbook.
    local name = info.parentProfessionName or info.professionName
    if name and GetProfessions then
        local list = { GetProfessions() }
        for i = 1, 6 do
            if list[i] then
                local pname, _, _, _, _, _, skill = GetProfessionInfo(list[i])
                if pname == name or pname == info.professionName then
                    return skill
                end
            end
        end
    end
    if info.professionID and L.PROF[info.professionID] then
        return info.professionID
    end
end

-- Item a recipe makes; 0 when it makes none (an enchant, for example).
function P.OutputItem(recipeID)
    local T = C_TradeSkillUI
    if T.GetRecipeSchematic then
        local ok, s = pcall(T.GetRecipeSchematic, recipeID, false)
        if ok and s and s.outputItemID and s.outputItemID > 0 then
            return s.outputItemID
        end
    end
    if T.GetRecipeOutputItemData then
        local ok, d = pcall(T.GetRecipeOutputItemData, recipeID)
        if ok and d and d.itemID and d.itemID > 0 then
            return d.itemID
        end
    end
    if T.GetRecipeItemLink then
        local ok, link = pcall(T.GetRecipeItemLink, recipeID)
        local id = ok and link and tonumber(link:match("item:(%d+)"))
        if id then
            return id
        end
    end
    return 0
end

---------------------------------------------------------------------------
-- Another member's recipes, opened from the directory (right-click).
-- The game shows them read-only; Knit Wits saves what it sees, so the
-- recipes show up even if that member has no addon.
---------------------------------------------------------------------------

local viewing -- { key, skill, at }

function P.GuildViewEnabled()
    local T = C_TradeSkillUI
    return T and T.IsGuildTradeSkillsEnabled and T.IsGuildTradeSkillsEnabled() or false
end

function P.ViewMember(key, skill)
    if not key or not skill or not P.GuildViewEnabled() then
        return false
    end
    viewing = { key = key, skill = skill, at = GetTime() }
    local guid = ns.guidOf[key]
    if guid and C_GuildInfo and C_GuildInfo.QueryGuildMemberRecipes then
        C_GuildInfo.QueryGuildMemberRecipes(guid, skill)
    elseif GetGuildMemberRecipes then
        GetGuildMemberRecipes(ns.whisper[key] or ns.ShortName(key), skill)
    else
        viewing = nil
        return false
    end
    return true
end

-- Who and which profession a read-only window shows: a profession link
-- clicked in chat (works in Forever), or a guild member opened from the
-- directory (only where the server enables guild professions).
local function OtherWindow()
    local T = C_TradeSkillUI
    if T.IsTradeSkillLinked then
        local linked, name = T.IsTradeSkillLinked()
        if linked then
            local key = ns.Key(name)
            local g = ns.Guild()
            if not key or key == ns.PlayerName() or not g or not g.names[key] then
                return nil -- not a guild member (or ourselves)
            end
            local info = (T.GetBaseProfessionInfo and T.GetBaseProfessionInfo()) or {}
            local skill
            for _, id in ipairs({ info.professionID, info.parentProfessionID }) do
                if id and L.PROF[id] then
                    skill = id
                end
            end
            if not skill then
                for id, pname in pairs(L.PROF) do
                    if pname == info.professionName or pname == info.parentProfessionName then
                        skill = id
                    end
                end
            end
            return key, skill
        end
    end
    if viewing and GetTime() - viewing.at <= 20 and T.IsTradeSkillGuild and T.IsTradeSkillGuild() then
        return viewing.key, viewing.skill
    end
end

local function ScanOther()
    local T = C_TradeSkillUI
    if not T or not T.GetAllRecipeIDs then
        return false
    end
    local key, skill = OtherWindow()
    if not key or not skill then
        return false
    end
    local recipes, count = {}, 0
    for _, id in ipairs(T.GetAllRecipeIDs() or {}) do
        local info = T.GetRecipeInfo and T.GetRecipeInfo(id)
        if info and info.learned then
            recipes[id] = P.OutputItem(id)
            count = count + 1
        end
    end
    local g = ns.Guild()
    if count == 0 or not g then
        return false
    end
    local rec = g.members[key]
    if rec and rec.account and rec.account ~= "" then
        return true -- they use Knit Wits; their own data is better
    end
    rec = rec or { account = "", profs = {} }
    rec.class = rec.class or ns.classOf[key]
    rec.profs = rec.profs or {}
    local known = g.roster[key] and g.roster[key][skill] or 0
    rec.profs[skill] = { rank = known, max = 0, recipes = recipes }
    rec.stamp = time()
    g.members[key] = rec
    g.lastSync = time()
    ns.Changed()
    ns.Print(L.VIEWED:format(count, ns.ProfName(skill), ns.ShortName(key)))
    return true
end

-- Returns true when a profession window was read.
function P.ScanOpenWindow(verbose)
    if ScanOther() then
        return true
    end
    if not Viewing() then
        return false
    end
    local T = C_TradeSkillUI
    local rec, me = OwnRecord()
    if not rec or not T.GetAllRecipeIDs then
        return false
    end
    P.ScanRanks()
    local skill = OpenSkill(rec)
    if not skill then
        return false
    end
    local recipes, all = {}, {}
    local count = 0
    for _, id in ipairs(T.GetAllRecipeIDs() or {}) do
        local info = T.GetRecipeInfo and T.GetRecipeInfo(id)
        if info and not P.OtherProfession(id, skill) then
            local item = P.OutputItem(id)
            all[id] = item
            if info.learned then
                recipes[id] = item
                count = count + 1
            end
        end
    end
    if count == 0 then
        return false -- the list is not loaded yet; the next update reads it
    end
    -- Save materials now: the game stops giving them when the window closes.
    local newMats = false
    for id in pairs(all) do
        if not ns.db.reagents[id] then
            local mats = ns.Directory.ReadReagents(id)
            if mats then
                ns.db.reagents[id] = mats
                newMats = true
            end
        end
    end
    P.AddCatalog(skill, all, newMats)
    local p = rec.profs[skill] or {}
    p.recipes = recipes
    rec.profs[skill] = p
    Publish(rec, me)
    -- Say it once per profession and session, so you know it worked.
    P.announced = P.announced or {}
    if verbose or P.announced[skill] ~= count then
        P.announced[skill] = count
        ns.Print(L.SCANNED:format(count, ns.ProfName(skill)))
    end
    return true
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local scanPending = false
local function ScanSoon()
    if scanPending then
        return
    end
    scanPending = true
    C_Timer.After(1, function()
        scanPending = false
        P.ScanOpenWindow(false)
    end)
end

ns.On("TRADE_SKILL_SHOW", ScanSoon)
ns.On("TRADE_SKILL_LIST_UPDATE", ScanSoon)
ns.On("NEW_RECIPE_LEARNED", ScanSoon)
ns.On("SKILL_LINES_CHANGED", function()
    if ns.db then
        P.ScanRanks()
    end
end)
ns.On("PLAYER_ENTERING_WORLD", function(isLogin, isReload)
    if isLogin or isReload then
        P.CleanOwn()
        C_Timer.After(3, P.ScanRanks)
    end
end)
