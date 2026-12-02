-- Minimal stand-ins for the WoW client API, enough to load Big Story and
-- drive its events from plain Lua 5.1.
local M = {}

M.state = {
    locale = "koKR",
    player = "아서스",
    zone = "엘윈 숲",
    subzone = "골드샤이어",
    now = 1000000,
    npc = nil,            -- name of the NPC in the open quest dialog
    npcIsPlayer = false,
    dialog = nil,         -- { id, title, desc, obj, reward }
    log = {},             -- quest log rows: { header = "Zone" } or { questID, title, level, desc, obj }
    selected = 0,
    completed = {},       -- server-side completed quest IDs
}
local st = M.state

---------------------------------------------------------------------------
-- Frames
---------------------------------------------------------------------------

local frames = {}
local Methods = {}

local function NewObject(kind)
    local o = { __scripts = {}, __events = {}, __shown = true, __kind = kind }
    return setmetatable(o, {
        __index = function(_, k)
            return Methods[k] or function() end
        end,
    })
end

function Methods.SetScript(self, name, fn) self.__scripts[name] = fn end
function Methods.GetScript(self, name) return self.__scripts[name] end
function Methods.Show(self)
    local was = self.__shown
    self.__shown = true
    if not was and self.__scripts.OnShow then self.__scripts.OnShow(self) end
end
function Methods.Hide(self) self.__shown = false end
function Methods.IsShown(self) return self.__shown end
function Methods.CreateFontString() return NewObject("FontString") end
function Methods.CreateTexture() return NewObject("Texture") end
function Methods.SetText(self, t) self.__text = t end
function Methods.GetText(self) return self.__text end
function Methods.GetStringHeight() return 100 end
function Methods.GetWidth() return 140 end
function Methods.GetCenter() return 0, 0 end
function Methods.GetEffectiveScale() return 1 end
function Methods.RegisterEvent(self, e)
    if e == "UNKNOWN_EVENT_FOR_TEST" then error("Attempt to register unknown event") end
    self.__events[e] = true
end
function Methods.UnregisterEvent(self, e) self.__events[e] = nil end

function CreateFrame(kind, name, parent, template)
    local f = NewObject(kind)
    f.__name = name
    if name then _G[name] = f end
    frames[#frames + 1] = f
    return f
end

function M.Fire(event, ...)
    for _, f in ipairs(frames) do
        if f.__events[event] and f.__scripts.OnEvent then
            f.__scripts.OnEvent(f, event, ...)
        end
    end
end

UIParent = NewObject("Frame")
Minimap = NewObject("Frame")
GameTooltip = NewObject("GameTooltip")
UISpecialFrames = {}
SlashCmdList = {}
BackdropTemplateMixin = {}
ChatFontNormal = {}

M.chat = {}
DEFAULT_CHAT_FRAME = {
    AddMessage = function(_, msg) M.chat[#M.chat + 1] = msg end,
}

C_Timer = { After = function(_, fn) fn() end }
function hooksecurefunc() end
function time() return st.now end

---------------------------------------------------------------------------
-- Game state
---------------------------------------------------------------------------

function GetLocale() return st.locale end
function UnitName(unit)
    if unit == "player" then return st.player end
    if unit == "npc" then return st.npc end
end
function UnitIsPlayer(unit)
    if unit == "player" then return true end
    if unit == "npc" then return st.npcIsPlayer end
end
function UnitClass() return "전사" end
function UnitRace() return "인간" end
function UnitSex() return 2 end
function GetRealZoneText() return st.zone end
function GetZoneText() return st.zone end
function GetSubZoneText() return st.subzone end

function GetQuestID() return st.dialog and st.dialog.id or 0 end
function GetTitleText() return st.dialog and st.dialog.title end
function GetQuestText() return st.dialog and st.dialog.desc end
function GetObjectiveText() return st.dialog and st.dialog.obj end
function GetRewardText() return st.dialog and st.dialog.reward end

function GetNumQuestLogEntries() return #st.log end
-- Classic layout: title, level, suggestedGroup, isHeader, isCollapsed, isComplete, frequency, questID
function GetQuestLogTitle(i)
    local row = st.log[i]
    if not row then return nil end
    if row.header then return row.header, 0, 0, true, false, false, 0, 0 end
    return row.title, row.level, 0, false, false, false, 0, row.questID
end
function GetQuestLogSelection() return st.selected end
function SelectQuestLogEntry(i) st.selected = i end
function GetQuestLogQuestText()
    local row = st.log[st.selected]
    if row and not row.header then return row.desc, row.obj end
    return "", ""
end
function GetQuestsCompleted()
    local t = {}
    for id in pairs(st.completed) do t[id] = true end
    return t
end
C_QuestLog = {}

---------------------------------------------------------------------------
-- Helpers to act like a player
---------------------------------------------------------------------------

function M.Advance(seconds) st.now = st.now + seconds end

local function LogHeaderIndex(zone)
    for i, row in ipairs(st.log) do
        if row.header == zone then return i end
    end
end

-- Talk to `npc`, read quest `q` and accept it. `header` is the quest log zone.
function M.Accept(q, npc, header)
    st.npc = npc
    st.dialog = { id = q.id, title = q.title, desc = q.desc, obj = q.obj }
    M.Fire("QUEST_DETAIL")
    local h = LogHeaderIndex(header)
    if not h then
        st.log[#st.log + 1] = { header = header }
        h = #st.log
    end
    table.insert(st.log, h + 1, { questID = q.id, title = q.title, level = q.level, desc = q.desc, obj = q.obj })
    local index
    for i, row in ipairs(st.log) do if row.questID == q.id then index = i end end
    M.Fire("QUEST_ACCEPTED", index, q.id)
    M.Fire("QUEST_FINISHED")
    st.dialog, st.npc = nil, nil
end

function M.TurnIn(q, npc)
    st.npc = npc
    st.dialog = { id = q.id, title = q.title, reward = q.reward }
    M.Fire("QUEST_COMPLETE")
    for i, row in ipairs(st.log) do
        if row.questID == q.id then table.remove(st.log, i) break end
    end
    st.completed[q.id] = true
    M.Fire("QUEST_TURNED_IN", q.id, 100, 0)
    M.Fire("QUEST_FINISHED")
    st.dialog, st.npc = nil, nil
end

function M.LoadAddon(dir, name)
    local ns = {}
    local toc = assert(io.open(dir .. "/" .. name .. ".toc"))
    for line in toc:lines() do
        line = line:gsub("%s+$", "")
        if line ~= "" and not line:find("^##") and line:find("%.lua$") then
            local chunk = assert(loadfile(dir .. "/" .. line))
            chunk(name, ns)
        end
    end
    toc:close()
    return ns
end

-- Strips color codes for readable output.
function M.Plain(s)
    return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

return M
