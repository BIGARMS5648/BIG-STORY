-- Runs Big Story outside the game against a mocked client.
--   lua5.1 tests/run_tests.lua           (from the repository root)
--   lua5.1 tests/run_tests.lua -v        (also prints the rendered texts)
-- The quest texts below are made up for the test.
package.path = "./tests/?.lua;" .. package.path
local verbose = arg and arg[1] == "-v"

local failures, passed = 0, 0
local function check(cond, msg)
    if cond then
        passed = passed + 1
    else
        failures = failures + 1
        print("FAIL: " .. msg)
    end
end
local function eq(a, b, msg)
    check(a == b, msg .. " (expected " .. tostring(b) .. ", got " .. tostring(a) .. ")")
end

local function ValidUtf8(s)
    local i, n = 1, #s
    while i <= n do
        local b = s:byte(i)
        local len = b < 0x80 and 1 or b >= 0xF0 and 4 or b >= 0xE0 and 3 or b >= 0xC0 and 2 or nil
        if not len or i + len - 1 > n then return false end
        for j = i + 1, i + len - 1 do
            local c = s:byte(j)
            if c < 0x80 or c >= 0xC0 then return false end
        end
        i = i + len
    end
    return true
end

---------------------------------------------------------------------------
-- Korean client
---------------------------------------------------------------------------
local M = dofile("tests/wow_mock.lua")
local st = M.state
local ns = M.LoadAddon("BigStory", "BigStory")
local U, R, S, L, UI = ns.U, ns.Recorder, ns.Summarizer, ns.L, ns.UI

-- text helpers
eq(U.Josa("보안관 한스", "이", "가"), "보안관 한스가", "josa 가")
eq(U.Josa("대장 그레이슨", "이", "가"), "대장 그레이슨이", "josa 이")
eq(U.Josa("농부 마리아", "과", "와"), "농부 마리아와", "josa 와")
eq(U.Josa("스톰윈드", "으로", "로"), "스톰윈드로", "josa 로 (no final)")
eq(U.Josa("엘윈 숲", "으로", "로"), "엘윈 숲으로", "josa 으로")
eq(U.Josa("서부 몰락지대", "을", "를"), "서부 몰락지대를", "josa 를")
eq(U.Josa("레벨 7", "을", "를"), "레벨 7을", "josa after digit")
eq(U.Utf8Len("가나다abc"), 6, "utf8 length")
local cut = U.Utf8Truncate("가나다라마바사아자차", 4)
eq(cut, "가나다라…", "utf8 truncate")
check(ValidUtf8(cut), "truncate keeps valid UTF-8")
eq(U.Clean("|cffff0000빨간|r 글자$B둘째 줄"), "빨간 글자\n둘째 줄", "clean color codes and $B")
local sents = U.SplitSentences("첫 문장입니다. 둘째 문장이에요! 셋째는요? 넷째...정말요. 마지막 문장")
eq(#sents, 5, "sentence split count")
eq(sents[4], "넷째...정말요.", "ellipsis stays inside a sentence")
eq(U.BaseTitle("붉은 두건단 수배 (2)"), "붉은 두건단 수배", "base title (n)")
eq(U.BaseTitle("잃어버린 서류 2부"), "잃어버린 서류", "base title n부")
eq(U.Normalize("코볼트들을"), "코볼트", "strip josa 들을")
eq(U.Normalize("드레나이"), "드레나이", "keep name ending in 이 after open syllable")
eq(U.Normalize("고블린이"), "고블린", "strip 이 after final consonant")
eq(U.Normalize("처치하십시오"), nil, "drop verbs")

-- saved variables
M.Fire("ADDON_LOADED", "BigStory")
check(BigStoryDB and BigStoryCharDB, "saved variables created")

-- a quest already in the log before the addon ever ran
st.log = {
    { header = "엘윈 숲" },
    { questID = 150, title = "오래된 의뢰", level = 3,
      desc = "오래전에 받은 의뢰다. 숲의 거미들이 늘어나고 있다.", obj = "거미 5마리를 처치하십시오." },
}
M.Fire("PLAYER_LOGIN")
M.Fire("PLAYER_ENTERING_WORLD", true, false)
eq(BigStoryDB.quests[150].desc, "오래전에 받은 의뢰다. 숲의 거미들이 늘어나고 있다.", "backfill reads quest log text")
eq(BigStoryDB.quests[150].zone, "엘윈 숲", "backfill reads zone header")
check(BigStoryCharDB.quests[150].backfill, "backfilled quest is flagged")
eq(st.selected, 0, "quest log selection restored")

local Q = {
    [101] = { id = 101, title = "광산의 그림자", level = 5,
        desc = "어서 오게, 아서스. 요즘 파고 광산에서 이상한 일이 벌어지고 있네. 코볼트 무리가 광산을 점거하고 광부들을 쫓아냈다는 소식이 들려왔지. 누군가 코볼트들에게 무기를 대 주고 있는 게 분명하네. 광산으로 가서 코볼트 일꾼 8마리를 처치해 주게.",
        obj = "파고 광산에서 코볼트 일꾼 8마리를 처치한 후 골드샤이어의 보안관 한스에게 돌아가십시오.",
        reward = "잘 해냈네. 그런데 코볼트들이 들고 있던 이 무기에 붉은 두건단의 표식이 새겨져 있군. 이건 단순한 코볼트 소동이 아니야." },
    [102] = { id = 102, title = "코볼트 두목", level = 6,
        desc = "붉은 두건단의 표식이라니, 불길하군. 코볼트들을 이끄는 두목 그를락이 붉은 두건단과 거래를 하고 있는 게 틀림없네. 그를락을 쓰러뜨리고 그가 가진 거래 장부를 찾아오게.",
        obj = "코볼트 두목 그를락을 처치하고 거래 장부를 보안관 한스에게 가져가십시오.",
        reward = "이 장부를 보게. 붉은 두건단이 코볼트들에게 무기를 넘기고 광산의 금을 받아 갔다고 적혀 있네. 대장 그레이슨에게 이 사실을 알려야겠어." },
    [103] = { id = 103, title = "붉은 두건단의 흔적", level = 7,
        desc = "이 장부를 대장 그레이슨에게 전해 주게. 그는 붉은 두건단을 오랫동안 쫓아온 사람이야. 붉은 두건단이 엘윈 숲을 노리고 있다면 서둘러 대비해야 하네.",
        obj = "거래 장부를 대장 그레이슨에게 전달하십시오.",
        reward = "결국 붉은 두건단이 배후였군. 자네 덕분에 그들의 거래 경로가 드러났네. 이제 엘윈 숲의 경비를 강화하고, 놈들의 본거지를 찾아낼 차례일세." },
    [110] = { id = 110, title = "잃어버린 호박", level = 4,
        desc = "우리 밭의 호박이 밤마다 사라지고 있어요. 범인은 아마 숲의 멧돼지들일 거예요. 멧돼지들에게서 호박 6개를 되찾아 주세요.",
        obj = "멧돼지에게서 호박 6개를 되찾아 농부 마리아에게 가져가십시오.",
        reward = "호박이 돌아왔네요! 올해 수확 축제는 무사히 열 수 있겠어요." },
    [111] = { id = 111, title = "늑대 사냥", level = 6,
        desc = "요즘 밤마다 늑대 울음소리가 들려요. 늑대들이 양 우리를 습격하고 있답니다. 굶주린 늑대 10마리를 처치해 주세요.",
        obj = "굶주린 늑대 10마리를 처치한 후 농부 마리아에게 돌아가십시오.",
        reward = "이제 양들도 편히 잠들 수 있겠어요. 정말 고마워요." },
    [120] = { id = 120, title = "편지 배달", level = 5,
        desc = "스톰윈드에서 온 편지가 대장장이 아르고스에게 가야 하는데, 다리가 아파서 갈 수가 없네. 대신 전해 줄 수 있겠나?",
        obj = "편지를 대장장이 아르고스에게 전달하십시오.",
        reward = "아, 기다리던 편지로군. 스톰윈드 대장장이 조합에서 새 주문이 들어왔어." },
    [130] = { id = 130, title = "붉은 두건단 수배 (1)", level = 8,
        desc = "수배: 붉은 두건단 정찰병. 엘윈 숲 동쪽 농장에서 붉은 두건단 정찰병이 목격되었다. 정찰병 6명을 처치하는 자에게 보상을 지급한다.",
        obj = "붉은 두건단 정찰병 6명을 처치한 후 대장 그레이슨에게 보고하십시오.",
        reward = "정찰병들을 처리했다니 다행이군. 하지만 놈들의 우두머리는 아직 숲 어딘가에 숨어 있네." },
    [131] = { id = 131, title = "붉은 두건단 수배 (2)", level = 9,
        desc = "붉은 두건단 우두머리 '외눈' 바르크가 동쪽 계곡의 오두막에 숨어 있다는 정보가 들어왔네. 그를 처치하고 붉은 두건단의 깃발을 가져오게.",
        obj = "'외눈' 바르크를 처치하고 붉은 두건단 깃발을 대장 그레이슨에게 가져가십시오.",
        reward = "바르크가 쓰러졌다니! 붉은 두건단은 한동안 엘윈 숲에 발을 들이지 못할 걸세. 자네는 이 숲의 영웅이야." },
    [140] = { id = 140, title = "서부로 가는 길", level = 10,
        desc = "붉은 두건단의 잔당이 서부 몰락지대로 달아났다는 소식이네. 서부 몰락지대의 보초 그라이언에게 가서 이 사실을 알리게.",
        obj = "서부 몰락지대의 보초 그라이언에게 보고하십시오.",
        reward = "엘윈 숲에서 왔다고? 그레이슨이 보냈다면 믿을 만하겠군. 이곳 상황도 좋지 않네." },
    [200] = { id = 200, title = "서부의 허수아비", level = 11,
        desc = "밭의 허수아비들이 밤마다 움직인다네. 누군가 마법을 건 게 틀림없어. 움직이는 허수아비 8개를 부숴 주게.",
        obj = "움직이는 허수아비 8개를 파괴하십시오.",
        reward = "허수아비들이 잠잠해졌군. 이제 수확을 할 수 있겠어." },
}

-- the chain: each next quest is offered right after the previous turn-in
M.Accept(Q[101], "보안관 한스", "엘윈 숲")
eq(BigStoryCharDB.quests[101].giver, "보안관 한스", "giver recorded")
eq(BigStoryCharDB.quests[101].acceptZone, "엘윈 숲", "accept zone recorded")
eq(BigStoryDB.quests[101].zone, "엘윈 숲", "quest log header recorded")
check(BigStoryDB.quests[101].desc:find("$N", 1, true), "player name stored as $N")
M.Advance(600); M.TurnIn(Q[101], "보안관 한스")
check((BigStoryCharDB.quests[101].completed or 0) > 0, "turn-in recorded")
eq(BigStoryCharDB.quests[101].turnInNPC, "보안관 한스", "turn-in NPC recorded")
check(BigStoryDB.quests[101].reward:find("붉은 두건단", 1, true), "completion text recorded")
M.Advance(10); M.Accept(Q[102], "보안관 한스", "엘윈 숲")
M.Advance(900); M.TurnIn(Q[102], "보안관 한스")
M.Advance(5); M.Accept(Q[103], "보안관 한스", "엘윈 숲")

-- a farmer's unrelated requests
M.Advance(60); M.Accept(Q[110], "농부 마리아", "엘윈 숲")
M.Advance(400); M.TurnIn(Q[110], "농부 마리아")
st.subzone = "골드샤이어"
M.Advance(300); M.TurnIn(Q[103], "대장 그레이슨")

M.Advance(60); M.Accept(Q[120], "우편배달부 키토", "엘윈 숲")
M.Advance(200); M.TurnIn(Q[120], "대장장이 아르고스")

-- a quest offered by an object (no NPC name) whose dialog has no quest ID
st.npc = nil
st.dialog = { id = 0, title = Q[130].title, desc = Q[130].desc, obj = Q[130].obj }
M.Fire("QUEST_DETAIL")
check(BigStoryDB.quests["t:" .. Q[130].title], "quest without ID kept under its title")
st.log[#st.log + 1] = { questID = 130, title = Q[130].title, level = 8, desc = Q[130].desc, obj = Q[130].obj }
M.Fire("QUEST_ACCEPTED", #st.log, 130)
st.dialog = nil
check(BigStoryDB.quests["t:" .. Q[130].title] == nil, "title key merged into quest ID")
eq(BigStoryDB.quests[130].desc and BigStoryDB.quests[130].desc:sub(1, 7), "수배:", "merged text kept")
M.Advance(1200); M.TurnIn(Q[130], "대장 그레이슨")

M.Advance(3000); M.Accept(Q[111], "농부 마리아", "엘윈 숲")
M.Advance(500); M.TurnIn(Q[111], "농부 마리아")
M.Advance(3000); M.Accept(Q[131], "대장 그레이슨", "엘윈 숲")
M.Advance(900); M.TurnIn(Q[131], "대장 그레이슨")

-- a breadcrumb into the next zone
M.Advance(3000); M.Accept(Q[140], "대장 그레이슨", "서부 몰락지대")
st.zone, st.subzone = "서부 몰락지대", "감시의 언덕"
M.Fire("ZONE_CHANGED_NEW_AREA")
M.Advance(600); M.TurnIn(Q[140], "보초 그라이언")
M.Advance(60); M.Accept(Q[200], "농부 살든", "서부 몰락지대")
M.Advance(600); M.TurnIn(Q[200], "농부 살든")

-- an abandoned / unfinished quest must not show up
st.zone, st.subzone = "엘윈 숲", "골드샤이어"

-- summary of Elwynn
local records = R:CompletedRecords()
local model = S.Build("엘윈 숲", records)
eq(#model.quests, 9, "completed quests in 엘윈 숲")
local chainA, chainB, npcGroup
for _, line in ipairs(model.lines) do
    if line.kind == "chain" and line.quests[1].id == 101 then chainA = line end
    if line.kind == "chain" and line.quests[1].id == 130 then chainB = line end
    if line.kind == "npc" then npcGroup = line end
end
check(chainA and #chainA.quests == 3, "chain linked by NPC hand-off (101→102→103)")
check(chainB and #chainB.quests == 2, "chain linked by numbered title (130, 131)")
check(npcGroup and npcGroup.npc == "농부 마리아" and #npcGroup.quests == 2, "same-giver group")
eq(#model.singles, 2, "remaining single quests")
eq(model.people[1], "대장 그레이슨", "most involved NPC")
local termSet = {}
for _, t in ipairs(model.terms) do termSet[t] = true end
check(termSet["붉은 두건단"], "two-word story keyword found")
check(not termSet["숲의"] and not termSet["있네"], "particles and verbs are not keywords")

local summary = S.RenderSummary(model)
check(ValidUtf8(summary), "summary is valid UTF-8")
local plain = M.Plain(summary)
check(plain:find("엘윈 숲 — 지금까지의 이야기", 1, true), "summary header")
check(plain:find("보안관 한스가 도움을 청하며", 1, true), "narrative opening with particle")
check(plain:find("마지막으로 대장 그레이슨에게 보고하자", 1, true), "narrative ending")
check(not plain:find("$N", 1, true), "no raw $N tokens in summary")
check(not summary:find("|c%x%x%x%x%x%x%x%x|r"), "no empty color spans")

local chronicle = S.RenderChronicle(model)
check(M.Plain(chronicle):find("어서 오게, 아서스.", 1, true), "chronicle shows full text with player name")
local export = S.RenderExport(model)
check(not export:find("|c", 1, true), "export has no color codes")
check(export:find("의뢰인: 보안관 한스", 1, true), "export lists quest giver")

local westfall = S.Build("서부 몰락지대", records)
eq(#westfall.quests, 2, "quests in 서부 몰락지대 (incl. breadcrumb)")
local zones = S.ZoneList(records, "엘윈 숲")
eq(#zones, 2, "zone list")

-- window
UI:Show()
check(UI.frame:IsShown(), "window opens")
check(M.Plain(UI.text:GetText()):find("이야기 1.", 1, true), "window shows summary")
UI.tab = "export"; UI:Refresh()
eq(UI.edit:GetText(), UI.exportText, "export box filled")
UI:Cycle(1) -- zones are sorted: 서부 몰락지대, 엘윈 숲
eq(UI.zone, "서부 몰락지대", "cycle to the next zone (wraps around)")
UI:Cycle(1)
eq(UI.zone, "엘윈 숲", "cycle back")
UI.frame:Hide()

-- zone notice
M.chat = {}
st.zone = "엘윈 숲"
ns.Core.notified = {}
M.Fire("ZONE_CHANGED_NEW_AREA")
check(M.chat[1] and M.Plain(M.chat[1]):find("엘윈 숲 지역에서 완료한 퀘스트 9개", 1, true), "zone notice printed")

-- slash commands
SlashCmdList.BIGSTORY("status")
check(M.Plain(M.chat[#M.chat]):find("이 캐릭터 완료 기록 10개", 1, true), "status command")
SlashCmdList.BIGSTORY("서부 몰락지대")
eq(UI.zone, "서부 몰락지대", "slash with a zone name")

if verbose then
    print(("="):rep(70)); print(M.Plain(summary))
    print(("="):rep(70)); print(M.Plain(chronicle))
    print(("="):rep(70)); print(export)
end

---------------------------------------------------------------------------
-- An alt on the same account: quests done before recording, text from the main
---------------------------------------------------------------------------
st.player = "제이나"
BigStoryCharDB = nil
R:InitDB()
st.completed = { [101] = true, [102] = true, [110] = true, [999] = true }
R:ReconcileCompleted()
local alt = R:CompletedRecords()
eq(#alt, 3, "alt sees quests recorded by another character")
eq(R.unrecordedCount, 1, "unrecorded completed quests counted")
local altModel = S.Build("엘윈 숲", alt)
eq(altModel.quests[1].id, 110, "unknown completion times ordered by level")
local altText = M.Plain(S.RenderChronicle(altModel))
check(altText:find("어서 오게, 제이나.", 1, true), "text personalized for the alt")
check(altText:find("기록 전 완료", 1, true), "imported quests are marked")
if verbose then print(("="):rep(70)); print(M.Plain(S.RenderSummary(altModel))) end

---------------------------------------------------------------------------
-- English client
---------------------------------------------------------------------------
M = dofile("tests/wow_mock.lua")
st = M.state
st.locale, st.player, st.zone, st.subzone = "enUS", "Arthas", "Elwynn Forest", "Goldshire"
BigStoryDB, BigStoryCharDB = nil, nil
ns = M.LoadAddon("BigStory", "BigStory")
M.Fire("ADDON_LOADED", "BigStory")
local E = {
    { id = 1, title = "Shadows in the Mine", level = 5,
      desc = "Greetings, Arthas. Kobolds have overrun the mine and chased the miners away. Someone is arming these kobolds. Clear the kobold workers out of the mine.",
      obj = "Kill 8 kobold workers.", reward = "Well done. These kobold weapons carry the mark of the Red Hoods. This is no simple kobold trouble." },
    { id = 2, title = "The Kobold Boss", level = 6,
      desc = "The mark of the Red Hoods... The kobold boss must be trading with the Red Hoods. Bring me his ledger.",
      obj = "Bring the trade ledger to the Sheriff.", reward = "This ledger proves the Red Hoods paid the kobolds in mine gold. The Red Hoods were behind it all along." },
}
M.Accept(E[1], "Sheriff Hans", "Elwynn Forest"); M.Advance(300); M.TurnIn(E[1], "Sheriff Hans")
M.Advance(5); M.Accept(E[2], "Sheriff Hans", "Elwynn Forest"); M.Advance(300); M.TurnIn(E[2], "Sheriff Hans")
local en = ns.Summarizer.Build("Elwynn Forest", ns.Recorder:CompletedRecords())
eq(#en.lines, 1, "English chain detected")
local enText = M.Plain(ns.Summarizer.RenderSummary(en))
check(enText:find("Sheriff Hans asked for your help", 1, true), "English narrative")
check(not enText:find("Greetings,", 1, true), "greeting sentence not chosen as key sentence")
if verbose then print(("="):rep(70)); print(enText) end

print(("%d passed, %d failed"):format(passed, failures))
os.exit(failures == 0 and 0 or 1)
