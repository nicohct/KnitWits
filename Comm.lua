-- Knit Wits: sharing data with the guild through the hidden addon channel
-- (C_ChatInfo.SendAddonMessage to GUILD). Nothing shows in chat.
--
-- Built for big guilds (up to 1,000 characters with alts):
--   * each client waits a random time after login before talking;
--   * only data that changed is sent (every record has a timestamp);
--   * a newcomer asks once for a digest (name = timestamp), and only one
--     member answers it; anyone holding a record can pass it on while its
--     owner is offline;
--   * an outgoing queue stays under the game's limit (10 messages per prefix,
--     refilled at 1 per second) and slows down when many members are online;
--   * nothing is sent in combat; messages wait and go out later.
--
-- Messages: "1~TYPE~fields". Types:
--   H~stamp[~name]     owner announces the record of the character they play
--                      (or a catalog "#skill" that grew)
--   Q                  newcomer asks for a digest
--   K~seq~total~data   digest chunk: "name=stamp,name=stamp"
--   R~name,name        ask for these records
--   C~name             "I will pass on this record" (others stop waiting)
--   D~name~stamp~seq~total~data   record chunk
local _, ns = ...

local C = {}
ns.Comm = C

local PREFIX = "KnitWits"
local PROTO = "2"
local SEP = "~"
local CHUNK = 200          -- payload bytes per message (limit is 255)
local BURST = 8            -- stay below the server's 10-message allowance

---------------------------------------------------------------------------
-- Base-36 numbers keep messages short
---------------------------------------------------------------------------

local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"

local function B36(n)
    n = math.floor(tonumber(n) or 0)
    if n <= 0 then
        return "0"
    end
    local t = {}
    while n > 0 do
        local d = n % 36
        table.insert(t, 1, DIGITS:sub(d + 1, d + 1))
        n = math.floor(n / 36)
    end
    return table.concat(t)
end

local function N36(s)
    return tonumber(s or "", 36) or 0
end

---------------------------------------------------------------------------
-- Record <-> text
---------------------------------------------------------------------------

-- class;account;stamp;skill_rank_max_rid.iid,rid.iid/skill_...
-- sigOnly leaves the stamp out (used to see if anything really changed).
function C.Serialize(rec, sigOnly)
    local skills = {}
    for skill in pairs(rec.profs or {}) do
        table.insert(skills, skill)
    end
    table.sort(skills)
    local parts = {}
    for _, skill in ipairs(skills) do
        local p = rec.profs[skill]
        local ids = {}
        for rid in pairs(p.recipes or {}) do
            table.insert(ids, rid)
        end
        table.sort(ids)
        local rs = {}
        for i, rid in ipairs(ids) do
            local iid = p.recipes[rid]
            rs[i] = iid and iid > 0 and (B36(rid) .. "." .. B36(iid)) or B36(rid)
        end
        table.insert(parts, ("%s_%s_%s_%s"):format(B36(skill), B36(p.rank), B36(p.max), table.concat(rs, ",")))
    end
    local text = ("%s;%s;%s;%s"):format(rec.class or "", rec.account or "", sigOnly and "" or B36(rec.stamp),
        table.concat(parts, "/"))
    -- Catalogs carry the materials of their recipes: rid:item*qty+item*qty
    if rec.account == "#" and ns.db and ns.db.reagents then
        local mats = {}
        for _, skill in ipairs(skills) do
            local ids = {}
            for rid in pairs(rec.profs[skill].recipes or {}) do
                table.insert(ids, rid)
            end
            table.sort(ids)
            for _, rid in ipairs(ids) do
                local list = ns.db.reagents[rid]
                if list then
                    local m = {}
                    for i, r in ipairs(list) do
                        m[i] = B36(r.itemID) .. "*" .. B36(r.qty)
                    end
                    table.insert(mats, B36(rid) .. ":" .. table.concat(m, "+"))
                end
            end
        end
        text = text .. ";" .. table.concat(mats, ",")
    end
    return text
end

function C.Deserialize(text)
    local class, account, stamp, body = text:match("^([^;]*);([^;]*);([^;]*);(.*)$")
    if not class then
        return nil
    end
    local rec = { class = class ~= "" and class or nil, account = account, stamp = N36(stamp), profs = {} }
    local matText
    body, matText = body:match("^([^;]*);?(.*)$")
    if matText and matText ~= "" then
        rec.reagents = {}
        for entry in matText:gmatch("[^,]+") do
            local rid, list = entry:match("^(%w+):(.+)$")
            if rid then
                local mats = {}
                for item, qty in list:gmatch("(%w+)%*(%w+)") do
                    table.insert(mats, { itemID = N36(item), qty = N36(qty) })
                end
                if #mats > 0 then
                    rec.reagents[N36(rid)] = mats
                end
            end
        end
    end
    for part in body:gmatch("[^/]+") do
        local skill, rank, max, list = part:match("^(%w+)_(%w*)_(%w*)_(.*)$")
        if skill then
            local recipes = {}
            for item in list:gmatch("[^,]+") do
                local rid, iid = item:match("^(%w+)%.(%w+)$")
                if rid then
                    recipes[N36(rid)] = N36(iid)
                else
                    recipes[N36(item)] = 0
                end
            end
            rec.profs[N36(skill)] = { rank = N36(rank), max = N36(max), recipes = recipes }
        end
    end
    return rec
end

---------------------------------------------------------------------------
-- Outgoing queue
---------------------------------------------------------------------------

local queue = {}
local tokens = BURST
local lastRefill = 0
local peers = {}       -- [sender] = last time we heard them
local queuedData = {}  -- [name] = true while a record is waiting in the queue
local sentAt = {}      -- [name] = when we finished sending that record

local function PeerCount()
    local n, now = 0, GetTime()
    for name, t in pairs(peers) do
        if now - t < 600 then
            n = n + 1
        else
            peers[name] = nil
        end
    end
    return n
end

-- Seconds per message: 1 with few members online, slower with many.
local function Interval()
    return math.min(4, 1 + PeerCount() / 25)
end

local function Locked()
    if InCombatLockdown() then
        return true
    end
    if IsEncounterInProgress and IsEncounterInProgress() then
        return true
    end
    return false
end

local function Send(text)
    if not C_ChatInfo or not C_ChatInfo.SendAddonMessage then
        return true
    end
    local ok, result = pcall(C_ChatInfo.SendAddonMessage, PREFIX, text, "GUILD")
    if not ok then
        return false
    end
    -- Newer clients return a result code (0 = success); older ones a boolean.
    if result == nil or result == true or result == 0 then
        return true
    end
    if Enum and Enum.SendAddonMessageResult and result == Enum.SendAddonMessageResult.Success then
        return true
    end
    return false
end

local function Pump()
    if #queue == 0 or not ns.GuildKey() then
        return
    end
    local now = GetTime()
    tokens = math.min(BURST, tokens + (now - lastRefill) / Interval())
    lastRefill = now
    if Locked() then
        return
    end
    while tokens >= 1 and #queue > 0 do
        local msg = queue[1]
        if Send(msg.text) then
            table.remove(queue, 1)
            tokens = tokens - 1
            if msg.done then
                msg.done()
            end
        else
            tokens = 0 -- throttled or locked by the server; try again later
            return
        end
    end
end

local function Enqueue(text, front, done)
    local msg = { text = text, done = done }
    if front then
        table.insert(queue, 1, msg)
    else
        table.insert(queue, msg)
    end
end

-- Several messages at the head of the queue, keeping their order.
local function EnqueueFirst(texts)
    for i, text in ipairs(texts) do
        table.insert(queue, i, { text = text })
    end
end

local function Msg(...)
    return table.concat({ PROTO, ... }, SEP)
end

function C.QueueSize()
    return #queue
end

---------------------------------------------------------------------------
-- Sending records and digests
---------------------------------------------------------------------------

local function Chunks(text)
    local out = {}
    for i = 1, math.max(1, #text), CHUNK do
        table.insert(out, text:sub(i, i + CHUNK - 1))
    end
    return out
end

local function QueueRecord(name, rec)
    if queuedData[name] or not rec then
        return
    end
    -- A request that crossed a record we just broadcast needs nothing new.
    if sentAt[name] and GetTime() - sentAt[name] < 10 then
        return
    end
    queuedData[name] = true
    local parts = Chunks(C.Serialize(rec))
    for i, part in ipairs(parts) do
        local last = i == #parts
        Enqueue(Msg("D", name, B36(rec.stamp), i, #parts, part), false,
            last and function()
                queuedData[name] = nil
                sentAt[name] = GetTime()
            end or nil)
    end
end

local function QueueDigest()
    local g = ns.Guild()
    if not g then
        return
    end
    local entries = {}
    for name, rec in pairs(g.members) do
        table.insert(entries, name .. "=" .. B36(rec.stamp))
    end
    for name, rec in pairs(g.catalog) do
        table.insert(entries, name .. "=" .. B36(rec.stamp))
    end
    if #entries == 0 then
        return
    end
    local parts = Chunks(table.concat(entries, ","))
    -- Chunks may cut an entry in two; the receiver joins them back in order.
    -- The digest goes first in the queue, so others see it soon and stop
    -- preparing their own.
    local texts = {}
    for i, part in ipairs(parts) do
        texts[i] = Msg("K", i, #parts, part)
    end
    EnqueueFirst(texts)
end

---------------------------------------------------------------------------
-- Waiting replies (only one member should answer each question)
---------------------------------------------------------------------------

local pendingDigest       -- timer handle
local pendingRelay = {}   -- [name] = timer handle
local relaySeen = {}      -- [name] = last time someone else passed it on
local wanted = {}         -- [name] = time we asked
local wantList = {}
local wantTimer

local function Cancel(t)
    if t then
        t:Cancel()
    end
end

local function Want(name)
    if wanted[name] and GetTime() - wanted[name] < 60 then
        return
    end
    wanted[name] = GetTime()
    table.insert(wantList, name)
    if wantTimer then
        return
    end
    -- Gather requests for a few seconds (longer in a busy guild), then ask
    -- for all of them together. Whoever asks first saves the others asking.
    wantTimer = C_Timer.NewTimer(2 + math.random() * 4 * (1 + PeerCount() / 20), function()
        wantTimer = nil
        local line = {}
        local len = 0
        for _, n in ipairs(wantList) do
            if len + #n + 1 > CHUNK and #line > 0 then
                Enqueue(Msg("R", table.concat(line, ",")))
                line, len = {}, 0
            end
            table.insert(line, n)
            len = len + #n + 1
        end
        if #line > 0 then
            Enqueue(Msg("R", table.concat(line, ",")))
        end
        wipe(wantList)
    end)
end

local function Have(name)
    local g = ns.Guild()
    if not g then
        return nil
    end
    if name:sub(1, 1) == "#" then
        return g.catalog[name]
    end
    return g.members[name]
end

---------------------------------------------------------------------------
-- Incoming
---------------------------------------------------------------------------

local buffers = {}   -- [key] = { parts = {}, got = n, total = n, at = time }
local digestBuf      -- { from, parts, got, total }

local function Store(name, rec)
    local g = ns.Guild()
    if not g or not rec then
        return
    end
    if name:sub(1, 1) == "#" then
        -- Catalogs are joined, never replaced: nobody loses recipes.
        local skill = tonumber(name:sub(2))
        local p = skill and rec.profs[skill]
        if p then
            local added, _, cat = ns.Professions.MergeCatalog(skill, p.recipes or {}, rec.stamp)
            for rid, mats in pairs(rec.reagents or {}) do
                if ns.db.reagents and not ns.db.reagents[rid] then
                    ns.db.reagents[rid] = mats
                    added = true
                end
            end
            local mine = 0
            for _ in pairs(cat.profs[skill].recipes) do
                mine = mine + 1
            end
            local theirs = 0
            for _ in pairs(p.recipes or {}) do
                theirs = theirs + 1
            end
            if mine > theirs then
                -- We know recipes they did not send: tell the guild.
                cat.stamp = time()
                C.Announce(name, cat.stamp)
            end
            if added then
                g.lastSync = time()
                ns.Changed()
            end
        end
        return
    end
    local old = g.members[name]
    if old and (old.stamp or 0) >= (rec.stamp or 0) then
        return
    end
    g.members[name] = rec
    g.lastSync = time()
    ns.Changed()
end

local function OnDigest(sender, seq, total, data)
    if pendingDigest then
        Cancel(pendingDigest) -- someone else is answering
        pendingDigest = nil
    end
    if seq == 1 or not digestBuf or digestBuf.from ~= sender then
        digestBuf = { from = sender, parts = {}, got = 0, total = total }
    end
    if not digestBuf.parts[seq] then
        digestBuf.parts[seq] = data
        digestBuf.got = digestBuf.got + 1
    end
    if digestBuf.got < digestBuf.total then
        return
    end
    local text = table.concat(digestBuf.parts)
    digestBuf = nil
    local me = ns.PlayerName()
    for name, stamp in text:gmatch("([^,=]+)=(%w+)") do
        local have = Have(name)
        if name ~= me and (not have or (have.stamp or 0) < N36(stamp)) then
            Want(name)
        end
    end
end

local function OnRequest(list)
    -- Someone already asked for these; the answer reaches everyone.
    for name in list:gmatch("[^,]+") do
        for i = #wantList, 1, -1 do
            if wantList[i] == name then
                table.remove(wantList, i)
            end
        end
    end
    local me = ns.PlayerName()
    local scale = 1 + PeerCount() / 4
    for name in list:gmatch("[^,]+") do
        local rec = Have(name)
        if rec then
            if name == me then
                QueueRecord(name, rec)
            elseif not ns.online[name] and not pendingRelay[name]
                and GetTime() - (relaySeen[name] or 0) > 30 then
                -- Owner is offline: pass it on, unless someone else does first.
                pendingRelay[name] = C_Timer.NewTimer((1 + math.random() * 5) * scale, function()
                    pendingRelay[name] = nil
                    EnqueueFirst({ Msg("C", name) })
                    QueueRecord(name, Have(name))
                end)
            end
        end
    end
end

local function OnData(sender, name, stamp, seq, total, data)
    relaySeen[name] = GetTime()
    if pendingRelay[name] then
        Cancel(pendingRelay[name])
        pendingRelay[name] = nil
    end
    local have = Have(name)
    if have and (have.stamp or 0) >= stamp then
        return
    end
    local key = sender .. "|" .. name .. "|" .. stamp
    local buf = buffers[key]
    if not buf then
        buf = { parts = {}, got = 0, total = total, at = GetTime() }
        buffers[key] = buf
    end
    if not buf.parts[seq] then
        buf.parts[seq] = data
        buf.got = buf.got + 1
    end
    if buf.got >= buf.total then
        buffers[key] = nil
        local ok, rec = pcall(C.Deserialize, table.concat(buf.parts))
        if ok and rec and rec.stamp == stamp then
            Store(name, rec)
            wanted[name] = nil
        end
    end
end

function C.OnMessage(sender, text)
    local fields = { strsplit(SEP, text) }
    if fields[1] ~= PROTO then
        return
    end
    peers[sender] = GetTime()
    local kind = fields[2]
    if kind == "H" then
        local stamp = N36(fields[3])
        local name = (fields[4] and fields[4] ~= "") and fields[4] or sender
        local have = Have(name)
        if not have or (have.stamp or 0) < stamp then
            Want(name)
        end
    elseif kind == "Q" then
        if not pendingDigest then
            pendingDigest = C_Timer.NewTimer(2 + math.random() * 6 * (1 + PeerCount() / 10), function()
                pendingDigest = nil
                QueueDigest()
            end)
        end
    elseif kind == "K" then
        OnDigest(sender, tonumber(fields[3]) or 1, tonumber(fields[4]) or 1, fields[5] or "")
    elseif kind == "R" then
        OnRequest(fields[3] or "")
    elseif kind == "C" then
        local name = fields[3] or ""
        relaySeen[name] = GetTime()
        if pendingRelay[name] then
            Cancel(pendingRelay[name])
            pendingRelay[name] = nil
        end
    elseif kind == "D" then
        OnData(sender, fields[3] or "", N36(fields[4]), tonumber(fields[5]) or 1, tonumber(fields[6]) or 1,
            fields[7] or "")
    end
end

---------------------------------------------------------------------------
-- Public
---------------------------------------------------------------------------

local ready = false
local announcePending = false

-- Tell the guild our record changed (at most once every 5 seconds).
function C.AnnounceSelf()
    if not ready or announcePending then
        return
    end
    announcePending = true
    C_Timer.After(5, function()
        announcePending = false
        local rec = Have(ns.PlayerName())
        if rec then
            Enqueue(Msg("H", B36(rec.stamp)))
        end
    end)
end

-- Announce a catalog (or any record we hold) that changed.
function C.Announce(name, stamp)
    if ready then
        Enqueue(Msg("H", B36(stamp), name))
    end
end

function C.RequestSync()
    Enqueue(Msg("Q"))
end

local function Start()
    if ready or not ns.GuildKey() then
        return
    end
    ready = true
    C.AnnounceSelf()
    C.RequestSync()
end

ns.On("CHAT_MSG_ADDON", function(prefix, text, channel, sender)
    if prefix ~= PREFIX or channel ~= "GUILD" or ns.IsSecret(text) then
        return
    end
    local full = ns.FullName(sender)
    if not full or full == ns.PlayerName() or not ns.Guild() then
        return
    end
    C.OnMessage(full, text)
end)

ns.On("PLAYER_LOGIN", function()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
    end
    C_Timer.NewTicker(0.2, Pump)
    -- Random start, so a whole guild logging in after a restart does not
    -- talk at the same moment.
    C_Timer.After(8 + math.random() * 22, Start)
    -- Drop half-received records that never completed.
    C_Timer.NewTicker(60, function()
        local now = GetTime()
        for key, buf in pairs(buffers) do
            if now - buf.at > 180 then
                buffers[key] = nil
            end
        end
    end)
end)

ns.On("PLAYER_GUILD_UPDATE", function()
    if not ready then
        C_Timer.After(5 + math.random() * 10, Start)
    end
end)

C._test = { B36 = B36, N36 = N36, queue = queue, Pump = Pump }
