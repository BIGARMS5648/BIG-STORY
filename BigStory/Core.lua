-- Big Story: events, slash commands and zone notices.
local ADDON, ns = ...
local L, R, UI, S = ns.L, ns.Recorder, ns.UI, ns.Summarizer

local Core = { notified = {} }
ns.Core = Core

BINDING_HEADER_BIGSTORY = "Big Story"
BINDING_NAME_BIGSTORY_TOGGLE = L.BINDING_TOGGLE

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage(L.C_GOLD .. "Big Story|r: " .. msg)
end
Core.Print = Print

local function After(seconds, fn)
    if C_Timer and C_Timer.After then C_Timer.After(seconds, fn) else fn() end
end

-- Refreshes the window once after a burst of events.
local refreshQueued = false
local function QueueRefresh()
    if refreshQueued then return end
    refreshQueued = true
    After(0.2, function()
        refreshQueued = false
        UI:Refresh()
    end)
end

function Core:CountInZone(zone)
    if not zone then return 0 end
    local n = 0
    for _, r in ipairs(R:CompletedRecords()) do
        if S.InZone(r, zone) then n = n + 1 end
    end
    return n
end

-- One chat notice per zone per session when there is a story to read.
function Core:CheckZone()
    if not R.db.settings.notify then return end
    local zone = R.CurrentZone()
    if not zone or self.notified[zone] then return end
    self.notified[zone] = true
    local n = self:CountInZone(zone)
    if n > 0 then
        Print(L.NOTIFY_ZONE:format(zone, n, L.C_GOLD))
    end
end

function Core:CatchUp()
    R:ScanQuestLog()
    if QueryQuestsCompleted and self.hasQueryEvent then
        QueryQuestsCompleted() -- answered by QUEST_QUERY_COMPLETE
    else
        R:ReconcileCompleted()
    end
    self:CheckZone()
    QueueRefresh()
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local frame = CreateFrame("Frame")
Core.frame = frame

local function TryRegister(event)
    local ok = pcall(frame.RegisterEvent, frame, event)
    return ok
end

local handlers = {}

function handlers.ADDON_LOADED(name)
    if name ~= ADDON then return end
    R:InitDB()
    frame:UnregisterEvent("ADDON_LOADED")
end

function handlers.PLAYER_LOGIN()
    UI:CreateMinimapButton()
    if not R.db.settings.welcomed then
        R.db.settings.welcomed = true
        Print(L.LOADED:format(L.C_GOLD))
    end
end

function handlers.PLAYER_ENTERING_WORLD()
    if Core.started then
        Core:CheckZone()
        return
    end
    Core.started = true
    After(3, function() Core:CatchUp() end)
end

function handlers.QUEST_QUERY_COMPLETE()
    R:ReconcileCompleted()
    QueueRefresh()
end

function handlers.QUEST_DETAIL()
    R:OnQuestDetail()
end

function handlers.QUEST_ACCEPTED(a1, a2)
    R:OnQuestAccepted(a1, a2)
end

function handlers.QUEST_COMPLETE()
    R:OnQuestComplete()
end

function handlers.QUEST_TURNED_IN(questID)
    R:OnQuestTurnedIn(questID)
    QueueRefresh()
end

function handlers.QUEST_LOG_UPDATE()
    R:OnQuestLogUpdate()
end

function handlers.ZONE_CHANGED_NEW_AREA()
    Core:CheckZone()
    UI:OnZoneChanged()
end

frame:SetScript("OnEvent", function(_, event, ...)
    local h = handlers[event]
    if not h then return end
    if not R.db and event ~= "ADDON_LOADED" then R:InitDB() end
    h(...)
end)

for _, event in ipairs({
    "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "QUEST_DETAIL",
    "QUEST_ACCEPTED", "QUEST_COMPLETE", "QUEST_LOG_UPDATE", "ZONE_CHANGED_NEW_AREA",
}) do
    TryRegister(event)
end
Core.hasQueryEvent = TryRegister("QUEST_QUERY_COMPLETE")

-- Turn-ins: prefer the event; if this client lacks it, watch the reward click.
if not TryRegister("QUEST_TURNED_IN") and hooksecurefunc and GetQuestReward then
    hooksecurefunc("GetQuestReward", function()
        local id = GetQuestID and GetQuestID()
        if id and id > 0 then
            R:OnQuestTurnedIn(id)
            QueueRefresh()
        end
    end)
end

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------

SLASH_BIGSTORY1 = "/bigstory"
SLASH_BIGSTORY2 = "/bstory"

SlashCmdList.BIGSTORY = function(msg)
    msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local cmd = msg:lower()
    if msg == "" then
        UI:Toggle()
    elseif cmd == "help" or cmd == "?" or cmd == "도움말" then
        for _, line in ipairs(L.HELP) do Print(line) end
    elseif cmd == "notify" then
        R.db.settings.notify = not R.db.settings.notify
        Print(R.db.settings.notify and L.NOTIFY_ON or L.NOTIFY_OFF)
    elseif cmd == "minimap" then
        Print(UI:ToggleMinimapButton() and L.MINIMAP_ON or L.MINIMAP_OFF)
    elseif cmd == "scan" then
        local n = R:ScanQuestLog()
        R:ReconcileCompleted()
        Print(L.SCAN_DONE:format(n))
        QueueRefresh()
    elseif cmd == "status" then
        Print(L.STATUS:format(R:CountRecorded()))
    elseif cmd == "reset" then
        Print(L.RESET_ASK:format(L.C_GOLD))
    elseif cmd == "reset confirm" then
        R:ResetCharacter()
        Print(L.RESET_DONE)
        QueueRefresh()
    else
        UI:Show(msg) -- a zone name
    end
end
