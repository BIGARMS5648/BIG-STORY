-- Big Story: strings. Korean client gets Korean, everything else English.
local ADDON, ns = ...
local U = ns.U

local L = {}
ns.L = L

local locale = GetLocale and GetLocale() or "enUS"
ns.isKO = (locale == "koKR")

-- Colors
L.C_GOLD = "|cffffd100"
L.C_NPC = "|cff7fd4ff"
L.C_QUOTE = "|cffe6e0cc"
L.C_DIM = "|cff9d9d9d"
L.C_TITLE = "|cffffeb9a"
L.C_END = "|r"

if ns.isKO then
    L.TITLE = "Big Story - 지역 이야기"
    L.TAB_SUMMARY = "요약"
    L.TAB_CHRONICLE = "연대기"
    L.TAB_EXPORT = "내보내기"
    L.CURRENT_ZONE = "현재 지역"
    L.SELECT_ALL = "전체 선택"
    L.EXPORT_HINT = "전체 선택 후 Ctrl+C로 복사해서 Claude 같은 AI에 붙여 넣으면 더 매끄러운 요약을 받을 수 있어요."
    L.SUMMARY_HINT = "퀘스트 내용은 이 애드온이 켜진 뒤 대화창에서 본 것만 기록됩니다."
    L.UNKNOWN_ZONE = "알 수 없는 지역"

    L.HEADER = "%s — 지금까지의 이야기"
    L.STATS = "완료한 퀘스트 %d개 · 이야기 줄기 %d개"
    L.KEY_PEOPLE = "주요 인물:"
    L.KEY_TERMS = "핵심 키워드:"
    L.STORYLINE = "이야기 %d. %s"
    L.QUEST_COUNT = "퀘스트 %d개"
    L.NPC_GROUP = "%s의 의뢰"
    L.SIDE_QUESTS = "그 밖의 의뢰"
    L.MORE = " 외 %d개"
    L.NO_QUESTS = "%s 지역에서 기록된 완료 퀘스트가 아직 없습니다.\n\n애드온을 켠 상태로 퀘스트를 받고 완료하면 내용이 자동으로 기록됩니다. 다른 캐릭터로 이미 기록해 둔 퀘스트는 이 캐릭터가 완료한 경우 함께 표시됩니다."
    L.FOOTER_UNRECORDED = "※ 서버 기준으로 이 캐릭터가 완료한 퀘스트는 %d개이고, 그중 %d개는 내용이 기록되지 않아(애드온 설치 전 완료 등) 요약에서 빠졌습니다."

    L.LABEL_DESC = "내용"
    L.LABEL_OBJ = "목표"
    L.LABEL_END = "완료"
    L.LABEL_LEVEL = "Lv %d"
    L.LABEL_IMPORTED = "기록 전 완료"

    L.EXPORT_PROMPT = "아래는 월드 오브 워크래프트: 포에버에서 내가 '%s' 지역에서 완료한 퀘스트 기록이야(대략 완료 순서). 이 지역에서 무슨 일이 있었는지 하나의 이야기로 요약해 줘. 주요 인물과 세력, 사건의 흐름과 결말을 중심으로, 아직 밝혀지지 않은 떡밥이 있으면 따로 짚어 줘."
    L.EXPORT_QUEST = "%d. %s"
    L.EXPORT_GIVER = "의뢰인: %s"
    L.EXPORT_TURNIN = "보고 대상: %s"

    L.NOTIFY_ZONE = "%s 지역에서 완료한 퀘스트 %d개의 이야기가 있습니다. %s/bigstory|r 로 보기"
    L.LOADED = "로드됨. %s/bigstory|r 로 현재 지역의 이야기를 볼 수 있습니다."
    L.NOTIFY_ON = "지역 이동 시 알림: 켜짐"
    L.NOTIFY_OFF = "지역 이동 시 알림: 꺼짐"
    L.SCAN_DONE = "퀘스트 로그를 다시 읽었습니다. (진행 중 %d개)"
    L.RESET_ASK = "이 캐릭터의 기록을 지우려면 %s/bigstory reset confirm|r 을 입력하세요."
    L.RESET_DONE = "이 캐릭터의 퀘스트 기록을 지웠습니다."
    L.STATUS = "기록된 퀘스트 내용 %d개(계정 공용) · 이 캐릭터 완료 기록 %d개"
    L.MINIMAP_TIP = "클릭: 이야기 창 열기/닫기\n드래그: 버튼 위치 옮기기"
    L.MINIMAP_ON = "미니맵 버튼: 보임"
    L.MINIMAP_OFF = "미니맵 버튼: 숨김 (|cffffd100/bigstory minimap|r 으로 다시 표시)"
    L.BINDING_TOGGLE = "이야기 창 열기/닫기"
    L.HELP = {
        "/bigstory — 현재 지역 이야기 창 열기/닫기",
        "/bigstory minimap — 미니맵 버튼 보이기/숨기기",
        "/bigstory <지역 이름> — 해당 지역 이야기 보기",
        "/bigstory notify — 지역 이동 시 알림 켜기/끄기",
        "/bigstory scan — 퀘스트 로그 다시 읽기",
        "/bigstory status — 기록 현황",
        "/bigstory reset — 이 캐릭터의 기록 지우기",
    }

    -- Narrative pieces. Particles are chosen from the word's final consonant.
    function L.StartGiver(npc)
        return L.C_NPC .. npc .. L.C_END .. U.Particle(npc, "이", "가") .. " 도움을 청하며 이야기가 시작되었다."
    end
    function L.StartTitle(title)
        return "이야기의 시작은 「" .. title .. "」 퀘스트였다."
    end
    function L.Middle(titles, count)
        if count > 1 then
            return "이어서 " .. titles .. " 임무를 차례로 해냈다."
        end
        return "이어서 " .. titles .. " 임무를 해냈다."
    end
    L.TURNING_POINT = "그 과정에서:"
    function L.EndNPC(npc)
        return "마지막으로 " .. L.C_NPC .. npc .. L.C_END .. "에게 보고하자 이런 말이 돌아왔다."
    end
    function L.EndNPCNoQuote(npc)
        return "마지막으로 " .. L.C_NPC .. npc .. L.C_END .. "에게 보고하며 이야기는 일단락되었다."
    end
    L.END_GENERIC = "이야기는 이렇게 마무리되었다."
    function L.Overview(zone, people, terms)
        local s = zone .. " 지역에서 당신은"
        if people and people ~= "" then
            s = s .. " 주로 " .. U.Josa(people, "과", "와") .. " 함께"
        end
        if terms and terms ~= "" then
            s = s .. " " .. terms .. "에 얽힌 일들을 해결해 왔다."
        else
            s = s .. " 여러 의뢰를 해결해 왔다."
        end
        return s
    end
    L.LIST_SEP = ", "
    L.TERM_SEP = "·"
else
    L.TITLE = "Big Story - Zone Story"
    L.TAB_SUMMARY = "Summary"
    L.TAB_CHRONICLE = "Chronicle"
    L.TAB_EXPORT = "Export"
    L.CURRENT_ZONE = "Current zone"
    L.SELECT_ALL = "Select all"
    L.EXPORT_HINT = "Select all, copy with Ctrl+C and paste it into an AI such as Claude for a smoother retelling."
    L.SUMMARY_HINT = "Quest text is recorded only from dialogs you see while this addon is enabled."
    L.UNKNOWN_ZONE = "Unknown zone"

    L.HEADER = "%s — the story so far"
    L.STATS = "Quests completed: %d · Storylines: %d"
    L.KEY_PEOPLE = "Key people:"
    L.KEY_TERMS = "Keywords:"
    L.STORYLINE = "Story %d. %s"
    L.QUEST_COUNT = "%d quests"
    L.NPC_GROUP = "Requests from %s"
    L.SIDE_QUESTS = "Other requests"
    L.MORE = " and %d more"
    L.NO_QUESTS = "No completed quests recorded in %s yet.\n\nAccept and complete quests with the addon enabled and their text is recorded automatically. Quests recorded on another character also show up here if this character has completed them."
    L.FOOTER_UNRECORDED = "* The server says this character has completed %d quests; %d of them have no recorded text (e.g. done before the addon was installed) and are left out."

    L.LABEL_DESC = "Story"
    L.LABEL_OBJ = "Objective"
    L.LABEL_END = "Completion"
    L.LABEL_LEVEL = "Lv %d"
    L.LABEL_IMPORTED = "done before recording"

    L.EXPORT_PROMPT = "Below are the quests I completed in the zone '%s' in World of Warcraft: Forever (roughly in completion order). Summarize what happened in this zone as one story: the key characters and factions, how events unfolded and how they ended. Point out any loose threads separately."
    L.EXPORT_QUEST = "%d. %s"
    L.EXPORT_GIVER = "Quest giver: %s"
    L.EXPORT_TURNIN = "Turned in to: %s"

    L.NOTIFY_ZONE = "%s: you have a story of %d completed quests here. Type %s/bigstory|r to read it."
    L.LOADED = "loaded. Type %s/bigstory|r to read the story of your current zone."
    L.NOTIFY_ON = "Zone change notice: on"
    L.NOTIFY_OFF = "Zone change notice: off"
    L.SCAN_DONE = "Quest log re-read (%d in progress)."
    L.RESET_ASK = "To erase this character's records, type %s/bigstory reset confirm|r."
    L.RESET_DONE = "This character's quest records were erased."
    L.STATUS = "Quest texts recorded: %d (account-wide) · completions on this character: %d"
    L.MINIMAP_TIP = "Click: toggle the story window\nDrag: move this button"
    L.MINIMAP_ON = "Minimap button: shown"
    L.MINIMAP_OFF = "Minimap button: hidden (type |cffffd100/bigstory minimap|r to show it again)"
    L.BINDING_TOGGLE = "Toggle story window"
    L.HELP = {
        "/bigstory — toggle the story window for your current zone",
        "/bigstory minimap — show/hide the minimap button",
        "/bigstory <zone name> — show the story of that zone",
        "/bigstory notify — toggle the zone change notice",
        "/bigstory scan — re-read the quest log",
        "/bigstory status — show what is recorded",
        "/bigstory reset — erase this character's records",
    }

    function L.StartGiver(npc)
        return L.C_NPC .. npc .. L.C_END .. " asked for your help, and the story began."
    end
    function L.StartTitle(title)
        return "It all began with \"" .. title .. "\"."
    end
    function L.Middle(titles, count)
        if count > 1 then
            return "Then you took on " .. titles .. ", one after another."
        end
        return "Then you took on " .. titles .. "."
    end
    L.TURNING_POINT = "Along the way:"
    function L.EndNPC(npc)
        return "Finally you reported back to " .. L.C_NPC .. npc .. L.C_END .. ":"
    end
    function L.EndNPCNoQuote(npc)
        return "Finally you reported back to " .. L.C_NPC .. npc .. L.C_END .. ", closing this chapter."
    end
    L.END_GENERIC = "And so this chapter came to a close."
    function L.Overview(zone, people, terms)
        local s = "In " .. zone .. " you"
        if people and people ~= "" then
            s = s .. " worked mostly with " .. people .. " and"
        end
        if terms and terms ~= "" then
            s = s .. " dealt with matters of " .. terms .. "."
        else
            s = s .. " took care of many requests."
        end
        return s
    end
    L.LIST_SEP = ", "
    L.TERM_SEP = ", "
end

-- Quest titles inside narrative text.
function L.Q(title)
    if ns.isKO then
        return L.C_TITLE .. "「" .. title .. "」" .. L.C_END
    end
    return L.C_TITLE .. "\"" .. title .. "\"" .. L.C_END
end

function L.Quote(text)
    if ns.isKO then
        return L.C_QUOTE .. "“" .. text .. "”" .. L.C_END
    end
    return L.C_QUOTE .. "\"" .. text .. "\"" .. L.C_END
end
