-- Knit Wits: the game's own guild lists.
-- 1) The guild roster: who is a member, who is online, class, last login.
-- 2) The guild professions list: every member's professions and skill level,
--    also for members without Knit Wits.
local _, ns = ...

local R = {}
ns.Roster = R

local PRUNE_DAYS = 60

ns.online = {}   -- [fullName] = true while online
ns.classOf = {}  -- [fullName] = class file ("MAGE")
ns.guidOf = {}   -- [fullName] = character GUID
local rosterSize = 0

---------------------------------------------------------------------------
-- Guild roster
---------------------------------------------------------------------------

local function DaysOffline(i)
    if not GetGuildRosterLastOnline then
        return 0
    end
    local y, m, d = GetGuildRosterLastOnline(i)
    if not y then
        return 0
    end
    return y * 365 + m * 30 + d
end

local function ReadRoster()
    local g = ns.Guild()
    if not g then
        return
    end
    local n = GetNumGuildMembers() or 0
    if n == 0 then
        return -- not loaded yet; never prune from an empty list
    end
    local inGuild = {}
    wipe(ns.online)
    local myGUID = UnitGUID("player")
    for i = 1, n do
        local name, _, _, _, _, _, _, _, isOnline, _, classFile, _, _, _, _, _, guid = GetGuildRosterInfo(i)
        local full = ns.Key(name)
        if full then
            inGuild[full] = DaysOffline(i)
            ns.classOf[full] = classFile
            ns.guidOf[full] = guid
            ns.SetDisplay(full, name, true)
            g.names[full] = ns.display[full]
            if isOnline then
                ns.online[full] = true
            end
            if guid and myGUID and guid == myGUID then
                ns.SetMyKey(full)
            end
        end
    end
    for key in pairs(g.names) do
        if not inGuild[key] then
            g.names[key] = nil
        end
    end
    rosterSize = n
    local me = ns.PlayerName()
    -- Forget characters that left the guild or have not logged in for 60 days.
    for _, list in ipairs({ g.members, g.roster }) do
        for full in pairs(list) do
            local days = inGuild[full]
            if full ~= me and (days == nil or days > PRUNE_DAYS) then
                list[full] = nil
            end
        end
    end
    ns.Changed()
end

function R.Size()
    return rosterSize
end

function R.IsOnline(full)
    return ns.online[full] == true
end

---------------------------------------------------------------------------
-- Guild professions list
---------------------------------------------------------------------------

local expandedByUs = {}
local lastRequest = 0

local function ReadTradeSkills()
    local g = ns.Guild()
    if not g or not GetNumGuildTradeSkill or not GetGuildTradeSkillInfo then
        return
    end
    local n = GetNumGuildTradeSkill() or 0
    local current, currentOpen
    local fresh = {}   -- [skill] = { [fullName] = rank } for expanded headers
    local collapsed = {}
    for i = 1, n do
        local skillID, isCollapsed, _, headerName, _, _, _, playerName, playerFullName, _, _, _, skill =
            GetGuildTradeSkillInfo(i)
        if headerName and not playerName then
            current = skillID
            currentOpen = not isCollapsed
            if current then
                if currentOpen then
                    fresh[current] = fresh[current] or {}
                else
                    collapsed[current] = true
                end
            end
        elseif playerName and current and currentOpen then
            local full = ns.Key(playerName or playerFullName)
            if full then
                ns.SetDisplay(full, playerName or playerFullName)
                -- Forever's server sends 1 for everyone: the level is not shared.
                local rank = tonumber(skill) or 0
                fresh[current][full] = rank > 1 and rank or 0
            end
        end
    end
    -- Only professions whose header was open are replaced; collapsed ones
    -- keep what we read last time.
    local changed = false
    for skill, members in pairs(fresh) do
        for full, list in pairs(g.roster) do
            -- The list only shows members who are online; someone offline
            -- keeps what we saw last time. Online and missing = dropped it.
            if list[skill] and not members[full] and ns.online[full] then
                list[skill] = nil
                changed = true
            end
        end
        for full, rank in pairs(members) do
            g.roster[full] = g.roster[full] or {}
            if g.roster[full][skill] ~= rank then
                g.roster[full][skill] = rank
                changed = true
            end
        end
    end
    for full, list in pairs(g.roster) do
        if next(list) == nil then
            g.roster[full] = nil
        end
    end
    -- Put back the headers we opened, so the guild window looks as before.
    if next(expandedByUs) and CollapseGuildTradeSkillHeader then
        local toClose = expandedByUs
        expandedByUs = {}
        for skill in pairs(toClose) do
            if fresh[skill] then
                CollapseGuildTradeSkillHeader(skill)
            end
        end
    end
    if changed then
        ns.Changed()
    end
    return collapsed
end

-- Ask the server for both lists (at most once every 5 minutes, unless forced).
function R.Request(force)
    if not ns.GuildKey() then
        return
    end
    if C_GuildInfo and C_GuildInfo.GuildRoster then
        C_GuildInfo.GuildRoster()
    elseif GuildRoster then
        GuildRoster()
    end
    if not force and GetTime() - lastRequest < 300 then
        return
    end
    lastRequest = GetTime()
    -- Collapsed headers hide their members; open them once to read them.
    if GetNumGuildTradeSkill and ExpandGuildTradeSkillHeader then
        for i = 1, GetNumGuildTradeSkill() or 0 do
            local skillID, isCollapsed, _, headerName, _, _, _, playerName = GetGuildTradeSkillInfo(i)
            if headerName and not playerName and isCollapsed and skillID then
                expandedByUs[skillID] = true
                ExpandGuildTradeSkillHeader(skillID)
            end
        end
    end
    if QueryGuildRecipes then
        QueryGuildRecipes()
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

ns.On("GUILD_ROSTER_UPDATE", ReadRoster)
ns.On("GUILD_TRADESKILL_UPDATE", ReadTradeSkills)
ns.On("PLAYER_GUILD_UPDATE", function()
    C_Timer.After(2, function() R.Request(true) end)
end)
ns.On("PLAYER_ENTERING_WORLD", function(isLogin, isReload)
    if isLogin or isReload then
        C_Timer.After(5, function() R.Request(true) end)
    end
end)
