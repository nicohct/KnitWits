-- Knit Wits: the directory index built from the saved data.
-- Joins two sources per character: the record shared by Knit Wits (recipes)
-- and the game's guild professions list (skill levels, also without addon).
local _, ns = ...

local D = {}
ns.Directory = D

local people = {}     -- [fullName] = entry
local byItem = {}     -- [itemID] = { fullName, ... }
local itemRecipe = {} -- [itemID] = recipeID
local recipes = {}    -- list of { rid, iid, crafters = { fullName, ... } }
local recipeById = {} -- [rid] = entry of the list above
local accounts = {}   -- [account] = { fullName, ... }
local names = {}      -- [rid] = lowercased display name (cache)
local stats = { members = 0, withAddon = 0, recipes = 0 }

local function Entry(full)
    local e = people[full]
    if not e then
        e = { name = full, profs = {} }
        people[full] = e
    end
    return e
end

function D.Rebuild()
    wipe(people)
    wipe(byItem)
    wipe(itemRecipe)
    wipe(recipes)
    wipe(recipeById)
    wipe(accounts)
    stats.members, stats.withAddon, stats.recipes = 0, 0, 0
    local g = ns.Guild()
    if not g then
        return
    end
    for full, list in pairs(g.roster) do
        local e = Entry(full)
        for skill, rank in pairs(list) do
            e.profs[skill] = { rank = rank, count = 0 }
        end
    end
    local byRecipe = recipeById
    for full, rec in pairs(g.members) do
        local e = Entry(full)
        e.hasAddon = rec.account ~= nil and rec.account ~= ""
        e.viewed = not e.hasAddon
        e.account = e.hasAddon and rec.account or nil
        e.class = e.class or rec.class
        if rec.account and rec.account ~= "" then
            accounts[rec.account] = accounts[rec.account] or {}
            table.insert(accounts[rec.account], full)
        end
        for skill, p in pairs(rec.profs or {}) do
            local count = 0
            for rid, iid in pairs(p.recipes or {}) do
              if not ns.WrongSkill(rid, skill) then
                count = count + 1
                local r = byRecipe[rid]
                if not r then
                    r = { rid = rid, iid = iid or 0, skill = skill, crafters = {} }
                    byRecipe[rid] = r
                    table.insert(recipes, r)
                end
                table.insert(r.crafters, full)
                if iid and iid > 0 then
                    itemRecipe[iid] = rid
                    byItem[iid] = byItem[iid] or {}
                    table.insert(byItem[iid], full)
                end
              end
            end
            local known = e.profs[skill]
            e.profs[skill] = {
                rank = math.max(p.rank or 0, known and known.rank or 0),
                max = p.max,
                count = count,
            }
        end
    end
    -- Catalog recipes that nobody in the guild knows yet.
    for key, cat in pairs(g.catalog or {}) do
        local skill = tonumber(key:sub(2))
        local p = skill and cat.profs and cat.profs[skill]
        for rid, iid in pairs(p and p.recipes or {}) do
            if not byRecipe[rid] and not ns.WrongSkill(rid, skill) then
                local r = { rid = rid, iid = iid or 0, skill = skill, crafters = {} }
                byRecipe[rid] = r
                table.insert(recipes, r)
                if iid and iid > 0 and not itemRecipe[iid] then
                    itemRecipe[iid] = rid
                end
            end
        end
    end
    -- The bundled catalog: every recipe of the game we know of.
    for skill, list in pairs(ns.BaseCatalog or {}) do
        for rid, iid in pairs(list) do
            if not byRecipe[rid] then
                local r = { rid = rid, iid = iid, skill = skill, crafters = {} }
                byRecipe[rid] = r
                table.insert(recipes, r)
                if iid > 0 and not itemRecipe[iid] then
                    itemRecipe[iid] = rid
                end
            end
        end
    end
    for full, e in pairs(people) do
        e.class = e.class or ns.classOf[full]
        if next(e.profs) then
            stats.members = stats.members + 1
        end
        if e.hasAddon then
            stats.withAddon = stats.withAddon + 1
        end
        -- A level of 0 means unknown; keep it out of the sort.
    end
    stats.recipes = #recipes
end

function D.Stats()
    return stats
end

function D.Person(full)
    return people[full]
end

-- Other characters of the same player (only known for Knit Wits users).
function D.Alts(full)
    local e = people[full]
    local list = e and e.account and accounts[e.account]
    local out = {}
    for _, n in ipairs(list or {}) do
        if n ~= full then
            table.insert(out, n)
        end
    end
    return out
end

-- Online first, then by skill or name.
local function SortNames(list, skill)
    table.sort(list, function(a, b)
        local oa, ob = ns.online[a] and 1 or 0, ns.online[b] and 1 or 0
        if oa ~= ob then
            return oa > ob
        end
        if skill then
            local ra = people[a] and people[a].profs[skill] and people[a].profs[skill].rank or 0
            local rb = people[b] and people[b].profs[skill] and people[b].profs[skill].rank or 0
            if ra ~= rb then
                return ra > rb
            end
        end
        return ns.ShortName(a) < ns.ShortName(b)
    end)
    return list
end
D.SortNames = SortNames

function D.CraftersOfItem(itemID)
    local list = byItem[itemID]
    if not list then
        return nil
    end
    local copy = {}
    for i, n in ipairs(list) do
        copy[i] = n
    end
    return SortNames(copy)
end

---------------------------------------------------------------------------
-- Materials of a recipe, with how many you have (bags and bank)
---------------------------------------------------------------------------

function D.RecipeById(rid)
    return recipeById[rid]
end

function D.RecipeOfItem(itemID)
    return itemRecipe[itemID]
end

-- Live from the game (works while a profession window is open).
function D.ReadReagents(rid)
    local T = C_TradeSkillUI
    if not rid or not T or not T.GetRecipeSchematic then
        return nil
    end
    local ok, s = pcall(T.GetRecipeSchematic, rid, false)
    if not ok or not s or not s.reagentSlotSchematics then
        return nil
    end
    local out = {}
    for _, slot in ipairs(s.reagentSlotSchematics) do
        local first = slot.reagents and slot.reagents[1]
        local qty = slot.quantityRequired or 0
        -- Optional and finishing slots are not needed to craft.
        local required = slot.required ~= false and (slot.reagentType == nil or slot.reagentType == 1)
        if first and first.itemID and qty > 0 and required then
            table.insert(out, { itemID = first.itemID, qty = qty })
        end
    end
    if #out == 0 then
        return nil
    end
    return out
end

-- Saved materials first (also shared by the guild), else live.
function D.Reagents(rid)
    if not rid then
        return nil
    end
    local cache = ns.db and ns.db.reagents
    local saved = cache and cache[rid]
    if saved then
        return saved
    end
    local base = ns.BaseReagents and ns.BaseReagents[rid]
    if base then
        local out = {}
        for item, qty in base:gmatch("(%d+)%*(%d+)") do
            table.insert(out, { itemID = tonumber(item), qty = tonumber(qty) })
        end
        return out
    end
    local live = D.ReadReagents(rid)
    if live and cache then
        cache[rid] = live
    end
    return live
end

-- Adds the materials to a tooltip. compact = one line.
function D.AddReagentLines(tooltip, rid, L)
    local list = D.Reagents(rid)
    if not list or #list == 0 then
        return
    end
    tooltip:AddLine("|cffd39ef0" .. L.REAGENTS .. "|r")
    for _, r in ipairs(list) do
        local name = ns.ItemName(r.itemID)
        local have = C_Item.GetItemCount and C_Item.GetItemCount(r.itemID, true) or 0
        local color = have >= r.qty and "|cff20ff20" or "|cffff6060"
        tooltip:AddDoubleLine(("%dx %s"):format(r.qty, name or "..."),
            color .. L.HAVE:format(have) .. "|r", 1, 1, 1, 1, 1, 1)
    end
end

---------------------------------------------------------------------------
-- Names (item names load asynchronously; the window refreshes when they do)
---------------------------------------------------------------------------

function D.RecipeName(r)
    if r.iid and r.iid > 0 then
        local name = ns.ItemName(r.iid)
        if name then
            return name
        end
    end
    local spell = (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(r.rid))
        or (GetSpellInfo and GetSpellInfo(r.rid))
    return spell or ("#" .. r.rid)
end

local function LowerName(r)
    local cached = names[r.rid]
    if cached then
        return cached
    end
    local name = D.RecipeName(r)
    if name:sub(1, 1) ~= "#" then
        names[r.rid] = name:lower()
    end
    return name:lower()
end

ns.On("ITEM_DATA_LOAD_RESULT", function()
    if ns.UI.RefreshSoon then
        ns.UI.RefreshSoon()
    end
end)

ns.On("GET_ITEM_INFO_RECEIVED", function()
    if ns.UI.RefreshSoon then
        ns.UI.RefreshSoon()
    end
end)

---------------------------------------------------------------------------
-- Queries for the window
---------------------------------------------------------------------------

-- Characters with a profession (or the given one), online first.
function D.Members(skill)
    local list = {}
    for full, e in pairs(people) do
        if (skill and e.profs[skill]) or (not skill and next(e.profs)) then
            table.insert(list, full)
        end
    end
    return SortNames(list, skill)
end

-- One member's recipes (optionally of one profession, matching a text).
function D.RecipesOf(key, skill, text)
    local g = ns.Guild()
    local rec = g and g.members[key]
    local out = {}
    if not rec then
        return out
    end
    text = (text or ""):lower()
    for s, p in pairs(rec.profs or {}) do
        if not skill or s == skill then
            for rid in pairs(p.recipes or {}) do
                local r = recipeById[rid]
                if r and (text == "" or LowerName(r):find(text, 1, true)) then
                    table.insert(out, r)
                end
            end
        end
    end
    table.sort(out, function(a, b)
        if a.skill ~= b.skill then
            return ns.ProfName(a.skill) < ns.ProfName(b.skill)
        end
        return LowerName(a) < LowerName(b)
    end)
    return out
end

-- Recipes whose name contains the text, optionally of one profession.
-- Item type and subtype of what a recipe makes, like the auction house
-- categories (instant: no item cache needed). Recipes that make no item
-- (enchants) get type -1.
function D.ItemClass(r)
    if r.classID == nil then
        local cls, sub
        if r.iid and r.iid > 0 and C_Item.GetItemInfoInstant then
            local _, _, _, _, _, c, s = C_Item.GetItemInfoInstant(r.iid)
            cls, sub = c, s
        end
        if r.iid and r.iid > 0 then
            r.classID, r.subID = cls or -2, sub or -2
        else
            r.classID, r.subID = -1, -1
        end
    end
    return r.classID, r.subID
end

function D.ClassName(cls, sub)
    if cls == -1 then
        return ns.L.ENCHANTS
    end
    local name
    if sub ~= nil then
        name = (C_Item.GetItemSubClassInfo and C_Item.GetItemSubClassInfo(cls, sub))
            or (GetItemSubClassInfo and GetItemSubClassInfo(cls, sub))
    else
        name = (C_Item.GetItemClassInfo and C_Item.GetItemClassInfo(cls))
            or (GetItemClassInfo and GetItemClassInfo(cls))
    end
    return name or ns.L.OTHER
end

-- Types (or subtypes of one type) present among the recipes of a profession.
function D.Classes(skill, cls)
    local seen, out = {}, {}
    for _, r in ipairs(recipes) do
        if not skill or r.skill == skill then
            local c, s = D.ItemClass(r)
            local id = cls and (c == cls and s) or (not cls and c)
            if id and not seen[id] then
                seen[id] = true
                table.insert(out, { id = id, name = cls and D.ClassName(cls, id) or D.ClassName(id) })
            end
        end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

-- filter = { classID, subID, known }
function D.Search(text, skill, filter)
    text = (text or ""):lower()
    filter = filter or {}
    local out = {}
    for _, r in ipairs(recipes) do
        if (not skill or r.skill == skill) and (text == "" or LowerName(r):find(text, 1, true)) then
            local ok = true
            if filter.classID or filter.subID then
                local c, s = D.ItemClass(r)
                ok = (not filter.classID or c == filter.classID) and (not filter.subID or s == filter.subID)
            end
            if ok and filter.known and #r.crafters == 0 then
                ok = false
            end
            if ok then
                table.insert(out, r)
            end
        end
    end
    table.sort(out, function(a, b)
        local ka, kb = #a.crafters > 0, #b.crafters > 0
        if ka ~= kb then
            return ka
        end
        return LowerName(a) < LowerName(b)
    end)
    return out
end

-- Professions that have a recipe list (gathering ones do not, except Mining).
local GATHERING = { [182] = true, [393] = true, [356] = true }
function D.HasRecipes(skill)
    return not GATHERING[skill]
end

-- Professions present in the guild, by name.
function D.Skills()
    local seen, list = {}, {}
    for _, e in pairs(people) do
        for skill in pairs(e.profs) do
            if not seen[skill] then
                seen[skill] = true
                table.insert(list, skill)
            end
        end
    end
    table.sort(list, function(a, b) return ns.ProfName(a) < ns.ProfName(b) end)
    return list
end
