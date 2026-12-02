-- Big Story: records quest text, quest givers and zones as you play.
--
-- The game cannot hand an addon the text of quests you finished in the past,
-- so the addon keeps its own record:
--   BigStoryDB.quests[questID]      quest properties, shared by all characters
--                                   (title, level, story text, objective,
--                                   completion text, zone, giver, turn-in NPC)
--   BigStoryCharDB.quests[questID]  this character's history
--                                   (when/where it was accepted and turned in)
local ADDON, ns = ...
local U = ns.U

local R = {
    pendingAccept = {},  -- key -> { npc, zone, sub } seen in the quest offer dialog
    pendingTurnIn = {},  -- key -> { npc, zone, sub } seen in the reward dialog
    needHeader = {},     -- questID -> true while its quest log zone header is unknown
    serverCompleted = nil,
    unrecordedCount = 0,
}
ns.Recorder = R

local DB_VERSION = 1

local function Now()
    return time and time() or os.time()
end

local function Key(id, title)
    if type(id) == "number" and id > 0 then return id end
    if title and title ~= "" then return "t:" .. title end
    return nil
end

local function CurrentZone()
    local z = GetRealZoneText and GetRealZoneText()
    if not z or z == "" then z = GetZoneText and GetZoneText() end
    if z == "" then z = nil end
    return z
end

local function CurrentSubZone()
    local z = GetSubZoneText and GetSubZoneText()
    if z == "" then z = nil end
    return z
end

-- Name of the quest giver / turn-in target. Nil for shared quests (a player)
-- and for quests started from an item.
local function NPCName()
    if UnitIsPlayer and UnitIsPlayer("npc") then return nil end
    local name = UnitName and UnitName("npc")
    if name == "" then name = nil end
    return name
end

local function EscapePattern(s)
    return (s:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1"))
end

-- Stored text uses "$N" in place of the character's name so other characters
-- on the account see their own name.
local function Depersonalize(text)
    if not text then return nil end
    local name = UnitName and UnitName("player")
    if not name or name == "" then return text end
    local pat = EscapePattern(name)
    if name:find("^[%w]+$") then
        return (text:gsub("%f[%w]" .. pat .. "%f[%W]", "$N"))
    end
    return (text:gsub(pat, "$N"))
end

function R.Personalize(text)
    if not text then return nil end
    local name = UnitName and UnitName("player") or ""
    return (text:gsub("%$N", (name:gsub("%%", "%%%%"))))
end

local function StoreText(text)
    return Depersonalize(U.Clean(text))
end

---------------------------------------------------------------------------
-- Saved variables
---------------------------------------------------------------------------

function R:InitDB()
    BigStoryDB = BigStoryDB or {}
    BigStoryCharDB = BigStoryCharDB or {}
    local db, cdb = BigStoryDB, BigStoryCharDB
    db.version = db.version or DB_VERSION
    db.quests = db.quests or {}
    db.settings = db.settings or {}
    if db.settings.notify == nil then db.settings.notify = true end
    cdb.version = cdb.version or DB_VERSION
    cdb.quests = cdb.quests or {}
    self.db, self.cdb = db, cdb
end

function R:Quest(key)
    local q = self.db.quests[key]
    if not q then
        q = {}
        self.db.quests[key] = q
    end
    return q
end

function R:Char(key)
    local c = self.cdb.quests[key]
    if not c then
        c = {}
        self.cdb.quests[key] = c
    end
    return c
end

local function FillMissing(dst, src)
    for k, v in pairs(src) do
        if dst[k] == nil then dst[k] = v end
    end
end

-- A quest first seen without an ID (keyed by title) gets moved to its real ID.
function R:MergeTitleKey(questID, title)
    if type(questID) ~= "number" or questID <= 0 or not title then return end
    local tkey = "t:" .. title
    if self.db.quests[tkey] then
        FillMissing(self:Quest(questID), self.db.quests[tkey])
        self.db.quests[tkey] = nil
    end
    if self.cdb.quests[tkey] then
        FillMissing(self:Char(questID), self.cdb.quests[tkey])
        self.cdb.quests[tkey] = nil
    end
    for _, pending in ipairs({ self.pendingAccept, self.pendingTurnIn }) do
        if pending[tkey] and not pending[questID] then
            pending[questID] = pending[tkey]
        end
        pending[tkey] = nil
    end
end

---------------------------------------------------------------------------
-- Quest log access (legacy Classic API first, C_QuestLog as a fallback)
---------------------------------------------------------------------------

local QL = {}
R.QL = QL

function QL.Num()
    if GetNumQuestLogEntries then
        return (GetNumQuestLogEntries()) or 0
    end
    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries then
        return (C_QuestLog.GetNumQuestLogEntries()) or 0
    end
    return 0
end

-- returns title, level, isHeader, questID
function QL.Entry(i)
    if GetQuestLogTitle then
        local r = { GetQuestLogTitle(i) }
        local isHeader, questID = r[4], r[8]
        if type(questID) ~= "number" and type(r[9]) == "number" then
            -- older layout: title, level, tag, suggestedGroup, isHeader, ..., questID
            isHeader, questID = r[5], r[9]
        end
        return r[1], r[2], isHeader and true or false, questID
    end
    if C_QuestLog and C_QuestLog.GetInfo then
        local info = C_QuestLog.GetInfo(i)
        if info then
            return info.title, info.level, info.isHeader and true or false, info.questID
        end
    end
end

-- returns description, objective text for a quest log entry
function QL.Text(i, questID)
    if SelectQuestLogEntry and GetQuestLogQuestText then
        local prev = GetQuestLogSelection and GetQuestLogSelection()
        SelectQuestLogEntry(i)
        local desc, obj = GetQuestLogQuestText()
        if prev then SelectQuestLogEntry(prev) end
        return desc, obj
    end
    if C_QuestLog and C_QuestLog.SetSelectedQuest and GetQuestLogQuestText then
        local prev = C_QuestLog.GetSelectedQuest and C_QuestLog.GetSelectedQuest()
        C_QuestLog.SetSelectedQuest(questID)
        local desc, obj = GetQuestLogQuestText(i)
        if prev and prev ~= 0 then C_QuestLog.SetSelectedQuest(prev) end
        return desc, obj
    end
end

-- All quests in the log with the zone header they are listed under.
-- (Quests under collapsed headers are not visible to the API and are skipped.)
function QL.Scan()
    local out, header = {}, nil
    for i = 1, QL.Num() do
        local title, level, isHeader, questID = QL.Entry(i)
        if isHeader then
            header = title
        elseif type(questID) == "number" and questID > 0 then
            out[#out + 1] = { index = i, questID = questID, title = title, level = level, header = header }
        end
    end
    return out
end

function QL.Find(questID)
    for _, e in ipairs(QL.Scan()) do
        if e.questID == questID then return e end
    end
end

---------------------------------------------------------------------------
-- Event handlers
---------------------------------------------------------------------------

-- Applies what the quest log knows about a quest (title, level, zone header, text).
function R:ApplyLogEntry(e)
    self:MergeTitleKey(e.questID, e.title)
    local q = self:Quest(e.questID)
    if e.title and e.title ~= "" then q.title = e.title end
    if type(e.level) == "number" and e.level > 0 then q.level = e.level end
    if e.header and e.header ~= "" then q.zone = e.header end
    if not q.desc or not q.obj then
        local desc, obj = QL.Text(e.index, e.questID)
        q.desc = q.desc or StoreText(desc)
        q.obj = q.obj or StoreText(obj)
    end
    self.needHeader[e.questID] = nil
    return q
end

-- Quest offer dialog (QUEST_DETAIL): the story text of the quest.
function R:OnQuestDetail()
    local id = GetQuestID and GetQuestID()
    local title = GetTitleText and GetTitleText()
    local key = Key(id, title)
    if not key then return end
    local q = self:Quest(key)
    if title and title ~= "" then q.title = title end
    q.desc = StoreText(GetQuestText and GetQuestText()) or q.desc
    q.obj = StoreText(GetObjectiveText and GetObjectiveText()) or q.obj
    local npc = NPCName()
    self.pendingAccept[key] = { npc = npc, zone = CurrentZone(), sub = CurrentSubZone() }
    self.lastDetailKey = key
end

-- QUEST_ACCEPTED: Classic passes (questLogIndex, questID), newer clients (questID).
function R:OnQuestAccepted(a1, a2)
    local questID = a2 or a1
    if type(questID) ~= "number" or questID <= 0 then return end

    local entry = QL.Find(questID)
    local q
    if entry then
        q = self:ApplyLogEntry(entry)
    else
        if self.lastDetailKey and type(self.lastDetailKey) == "string" then
            self:MergeTitleKey(questID, self.lastDetailKey:sub(3))
        end
        q = self:Quest(questID)
        self.needHeader[questID] = true
    end

    local p = self.pendingAccept[questID]
    self.pendingAccept[questID] = nil
    local c = self:Char(questID)
    c.accepted = Now()
    c.acceptZone = (p and p.zone) or CurrentZone()
    c.acceptSub = (p and p.sub) or CurrentSubZone()
    c.giver = (p and p.npc) or c.giver
    c.backfill = nil

    q.acceptZone = q.acceptZone or c.acceptZone
    q.giver = q.giver or c.giver
end

-- Reward dialog (QUEST_COMPLETE): how the story of the quest ends.
function R:OnQuestComplete()
    local id = GetQuestID and GetQuestID()
    local title = GetTitleText and GetTitleText()
    local key = Key(id, title)
    if not key then return end
    local q = self:Quest(key)
    if title and title ~= "" then q.title = q.title or title end
    q.reward = StoreText(GetRewardText and GetRewardText()) or q.reward
    self.pendingTurnIn[key] = { npc = NPCName(), zone = CurrentZone(), sub = CurrentSubZone() }
    self.lastCompleteKey = key
end

-- QUEST_TURNED_IN (or the GetQuestReward fallback): the quest is done.
function R:OnQuestTurnedIn(questID)
    if type(questID) ~= "number" or questID <= 0 then return end
    if not self.pendingTurnIn[questID] and type(self.lastCompleteKey) == "string" then
        self:MergeTitleKey(questID, self.lastCompleteKey:sub(3))
    end
    local p = self.pendingTurnIn[questID]
    self.pendingTurnIn[questID] = nil
    self.needHeader[questID] = nil

    local c = self:Char(questID)
    if c.completed and c.completed > 0 and Now() - c.completed < 5 then return end -- duplicate signal
    c.completed = Now()
    c.turnInZone = (p and p.zone) or CurrentZone()
    c.turnInSub = (p and p.sub) or CurrentSubZone()
    c.turnInNPC = (p and p.npc) or c.turnInNPC
    c.imported = nil

    local q = self:Quest(questID)
    if not q.title then
        local t
        if C_QuestLog and C_QuestLog.GetTitleForQuestID then
            t = C_QuestLog.GetTitleForQuestID(questID)
        elseif C_QuestLog and C_QuestLog.GetQuestInfo then
            t = C_QuestLog.GetQuestInfo(questID)
        end
        if type(t) == "string" and t ~= "" then q.title = t end
    end
    q.acceptZone = q.acceptZone or c.acceptZone
    q.turnInZone = q.turnInZone or c.turnInZone
    q.giver = q.giver or c.giver
    q.turnInNPC = q.turnInNPC or c.turnInNPC
    if self.serverCompleted then self.serverCompleted[questID] = true end
end

-- Fills in zone headers that were not visible yet when a quest was accepted.
function R:OnQuestLogUpdate()
    if not next(self.needHeader) then return end
    for _, e in ipairs(QL.Scan()) do
        if self.needHeader[e.questID] then
            self:ApplyLogEntry(e)
        end
    end
end

---------------------------------------------------------------------------
-- Catching up after login
---------------------------------------------------------------------------

-- Reads every quest currently in the log (also covers quests accepted before
-- the addon was installed). Returns the number of quests seen.
function R:ScanQuestLog()
    local n = 0
    for _, e in ipairs(QL.Scan()) do
        self:ApplyLogEntry(e)
        local c = self:Char(e.questID)
        if not c.accepted and not c.completed then
            c.accepted = Now()
            c.backfill = true
        end
        n = n + 1
    end
    return n
end

-- Quest IDs the server says this character has completed, as a set.
function R:GetServerCompleted()
    if C_QuestLog and C_QuestLog.GetAllCompletedQuestIDs then
        local ids = C_QuestLog.GetAllCompletedQuestIDs()
        if type(ids) == "table" then
            local set = {}
            for _, id in ipairs(ids) do set[id] = true end
            return set
        end
    end
    if GetQuestsCompleted then
        local t = GetQuestsCompleted()
        if type(t) == "table" then
            local set = {}
            for k, v in pairs(t) do
                if v == true then set[k] = true elseif type(v) == "number" then set[v] = true end
            end
            return set
        end
    end
    return nil
end

-- Marks quests finished while the addon was off as completed, and brings in
-- quests this character finished that another character already recorded.
function R:ReconcileCompleted()
    local done = self:GetServerCompleted()
    if not done or not next(done) then return false end
    self.serverCompleted = done
    local total, unrecorded = 0, 0
    for id in pairs(done) do
        total = total + 1
        local c = self.cdb.quests[id]
        local q = self.db.quests[id]
        if c then
            if not c.completed then c.completed = 0 end
        elseif q and q.title then
            self.cdb.quests[id] = { completed = 0, imported = true }
        end
        if not (q and q.title and (q.desc or q.reward)) then
            unrecorded = unrecorded + 1
        end
    end
    self.serverCompletedCount = total
    self.unrecordedCount = unrecorded
    return true
end

---------------------------------------------------------------------------
-- Reading the records
---------------------------------------------------------------------------

-- All completed quests of this character that have recorded text, merged
-- with the shared quest properties.
function R:CompletedRecords()
    local out = {}
    for key, c in pairs(self.cdb.quests) do
        local q = self.db.quests[key]
        if c.completed and q and q.title then
            out[#out + 1] = {
                key = key,
                id = type(key) == "number" and key or nil,
                title = q.title,
                level = q.level,
                desc = R.Personalize(q.desc),
                obj = R.Personalize(q.obj),
                reward = R.Personalize(q.reward),
                zone = q.zone,
                acceptZone = c.acceptZone or q.acceptZone,
                turnInZone = c.turnInZone or q.turnInZone,
                giver = c.giver or q.giver,
                turnInNPC = c.turnInNPC or q.turnInNPC,
                accepted = c.accepted,
                completed = c.completed,
                imported = c.imported,
                backfill = c.backfill,
            }
        end
    end
    return out
end

function R:CountRecorded()
    local texts, done = 0, 0
    for _, q in pairs(self.db.quests) do
        if q.title and (q.desc or q.reward) then texts = texts + 1 end
    end
    for _, c in pairs(self.cdb.quests) do
        if c.completed then done = done + 1 end
    end
    return texts, done
end

function R:ResetCharacter()
    for k in pairs(self.cdb.quests) do self.cdb.quests[k] = nil end
end

R.CurrentZone = CurrentZone
