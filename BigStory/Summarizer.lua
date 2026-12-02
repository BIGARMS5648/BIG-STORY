-- Big Story: turns the recorded quests of a zone into a story summary.
--
-- Addons cannot reach the internet, so this is done locally:
--   1. Quests are linked into storylines (next quest offered by the NPC you just
--      reported to, or numbered parts of the same title).
--   2. Words that recur across the zone's quests are treated as the zone's
--      story keywords.
--   3. For each storyline the sentences that carry the most of those keywords
--      are picked from the quest text and stitched together with short
--      narrative phrases.
local ADDON, ns = ...
local U, L = ns.U, ns.L

local S = {}
ns.Summarizer = S

local log, sqrt, max = math.log, math.sqrt, math.max
local tinsert, concat = table.insert, table.concat

local CHAIN_WINDOW = 15 * 60   -- seconds between turning one quest in and taking the next
local QUOTE_LEN = 150          -- characters per quoted sentence
local SIDE_QUOTE_LEN = 100
local MAX_TERMS = 6
local MAX_PEOPLE = 4

---------------------------------------------------------------------------
-- Selection and ordering
---------------------------------------------------------------------------

function S.InZone(r, zone)
    return r.zone == zone or r.acceptZone == zone or r.turnInZone == zone
end

function S.ZoneList(records, current)
    local set, list = {}, {}
    local function add(z)
        if z and z ~= "" and not set[z] then
            set[z] = true
            list[#list + 1] = z
        end
    end
    for _, r in ipairs(records) do
        add(r.zone); add(r.acceptZone); add(r.turnInZone)
    end
    add(current)
    table.sort(list)
    return list
end

-- Completed time is the story order. Quests with unknown time (finished
-- before recording) come first, ordered by level and ID.
local function Before(a, b)
    local ta, tb = a.completed or 0, b.completed or 0
    if ta == 0 or tb == 0 then
        if ta ~= 0 then return false end
        if tb ~= 0 then return true end
        local la, lb = a.level or 0, b.level or 0
        if la ~= lb then return la < lb end
        return (a.id or 0) < (b.id or 0)
    end
    if ta ~= tb then return ta < tb end
    return (a.accepted or 0) < (b.accepted or 0)
end

function S.SortRecords(list)
    U.StableSort(list, Before)
    for i, r in ipairs(list) do r.order = i end
    return list
end

---------------------------------------------------------------------------
-- Keywords and sentence scoring
---------------------------------------------------------------------------

local GREETINGS = {
    "안녕", "어서 오", "반갑", "반가워", "왔군", "왔구나", "오셨군", "잘 왔", "이봐", "여보게",
    "greetings", "hello", "well met", "welcome", "hail", "ah, ", "hey ",
}

local function IsGreeting(s)
    local l = s:lower()
    for _, g in ipairs(GREETINGS) do
        if l:find(g, 1, true) then return true end
    end
    return false
end

local function Uniq(list)
    local set, out = {}, {}
    for _, t in ipairs(list) do
        if not set[t] then
            set[t] = true
            out[#out + 1] = t
        end
    end
    return out
end

local function QuestText(r)
    return concat({ r.title or "", r.desc or "", r.obj or "", r.reward or "" }, "\n")
end

-- Context shared by all sentence scoring in one zone.
function S.BuildContext(zone, quests)
    local stop = {}
    local function addStop(text)
        if not text then return end
        for _, t in ipairs(U.Tokenize(text)) do stop[t] = true end
    end
    addStop(zone)
    for _, r in ipairs(quests) do
        addStop(r.giver)
        addStop(r.turnInNPC)
    end
    if UnitName then addStop(UnitName("player")) end

    -- df: in how many of the zone's quests a word appears; pdf: same for
    -- two-word phrases such as "붉은 두건단"
    local df, tf, pdf = {}, {}, {}
    for _, r in ipairs(quests) do
        local tokens, pos = U.TokenizeWithPos(QuestText(r), stop)
        for _, t in ipairs(tokens) do tf[t] = (tf[t] or 0) + 1 end
        for _, t in ipairs(Uniq(tokens)) do df[t] = (df[t] or 0) + 1 end
        local seen = {}
        for i = 1, #tokens - 1 do
            if pos[i + 1] == pos[i] + 1 and tokens[i] ~= tokens[i + 1] then
                local phrase = tokens[i] .. " " .. tokens[i + 1]
                if not seen[phrase] then
                    seen[phrase] = true
                    pdf[phrase] = (pdf[phrase] or 0) + 1
                end
            end
        end
    end
    return { stop = stop, df = df, tf = tf, pdf = pdf, used = {} }
end

-- Sentences that only ask for something ("...해 주게", "Bring me ...") repeat
-- the objective and say little about the story.
local REQUEST_ENDINGS = {
    "주게", "주세요", "주시오", "주십시오", "주시게", "주겠나", "주겠소", "주겠어", "주겠니", "줄래",
    "주렴", "주오", "줘", "오게", "오세요", "오시오", "가게", "하게", "해라", "하라", "하시오",
    "하십시오", "가져와", "찾아와", "있겠나", "없겠나", "않겠나", "않겠소", "않겠어",
}
local REQUEST_STARTS = {
    "bring ", "kill ", "collect ", "go ", "find ", "clear ", "slay ", "gather ", "return ",
    "take ", "speak ", "travel ", "deliver ", "get ", "head ", "please ", "will you", "can you",
}

local function IsRequest(s)
    local core = s:gsub("[%s%p]+$", "")
    for _, e in ipairs(REQUEST_ENDINGS) do
        if #core > #e and core:sub(-#e) == e then return true end
    end
    local l = s:lower()
    for _, p in ipairs(REQUEST_STARTS) do
        if l:sub(1, #p) == p then return true end
    end
    return false
end

local function ScoreSentence(ctx, s, index)
    local len = U.Utf8Len(s)
    if len < 8 then return -1 end
    local tokens = Uniq(U.Tokenize(s, ctx.stop))
    local sum = 0
    for _, t in ipairs(tokens) do
        local df = ctx.df[t] or 0
        if df >= 2 then
            sum = sum + 1 + log(df)
        else
            sum = sum + 0.15
        end
    end
    local score = sum / sqrt(#tokens + 1)
    -- index counts sentences that are not greetings
    if index == 1 then score = score + 0.35 elseif index == 2 then score = score + 0.15 end
    if IsGreeting(s) then score = score * 0.4 end
    if IsRequest(s) then score = score * 0.6 end
    if s:find("%?[\"'”]?$") then score = score * 0.8 end
    if len < 20 then score = score * (0.5 + len / 40) end
    if len > 160 then score = score * 0.75 end
    return score
end

-- Best sentence of a text, or nil. Sentences already used are skipped.
function S.KeySentence(ctx, text, maxLen)
    if not text then return nil end
    local best, bestScore
    local sents = U.SplitSentences(U.OneLine(text))
    local index = 0
    for _, s in ipairs(sents) do
        if not IsGreeting(s) then index = index + 1 end
        if not ctx.used[s] then
            local score = ScoreSentence(ctx, s, index)
            if score >= 0 and (not bestScore or score > bestScore) then
                best, bestScore = s, score
            end
        end
    end
    if not best and #sents > 0 and not ctx.used[sents[1]] then
        best, bestScore = sents[1], 0
    end
    if best then ctx.used[best] = true end
    return best and U.Utf8Truncate(best, maxLen or QUOTE_LEN), bestScore
end

-- Recurring words of the zone. Two words that nearly always appear together
-- ("붉은" + "두건단") are shown as one phrase.
function S.TopTerms(ctx, n)
    local phrases = {}
    for p, d in pairs(ctx.pdf) do
        local a, b = p:match("^(%S+) (%S+)$")
        if d >= 2 and d >= 0.7 * max(ctx.df[a] or 0, ctx.df[b] or 0) then
            phrases[#phrases + 1] = { term = p, df = d, tf = d, a = a, b = b, phrase = true }
        end
    end
    table.sort(phrases, function(x, y)
        if x.df ~= y.df then return x.df > y.df end
        return x.term < y.term
    end)
    local covered, cands = {}, {}
    for _, p in ipairs(phrases) do
        if not covered[p.a] and not covered[p.b] then
            covered[p.a], covered[p.b] = true, true
            cands[#cands + 1] = p
        end
    end
    for t, d in pairs(ctx.df) do
        if d >= 2 and not covered[t] then
            cands[#cands + 1] = { term = t, df = d, tf = ctx.tf[t] or d }
        end
    end
    table.sort(cands, function(x, y)
        if x.df ~= y.df then return x.df > y.df end
        if (x.phrase or false) ~= (y.phrase or false) then return x.phrase or false end
        if x.tf ~= y.tf then return x.tf > y.tf end
        return x.term < y.term
    end)
    local out = {}
    for i = 1, math.min(n, #cands) do out[i] = cands[i].term end
    return out
end

function S.TopPeople(quests, n)
    local count, order = {}, {}
    for _, r in ipairs(quests) do
        local seen = {}
        for _, npc in ipairs({ r.giver or false, r.turnInNPC or false }) do
            if npc and not seen[npc] then
                seen[npc] = true
                if not count[npc] then order[#order + 1] = npc end
                count[npc] = (count[npc] or 0) + 1
            end
        end
    end
    U.StableSort(order, function(a, b) return count[a] > count[b] end)
    local out = {}
    for _, npc in ipairs(order) do
        if #out >= n then break end
        if count[npc] >= 2 or #quests <= 2 then out[#out + 1] = npc end
    end
    if #out == 0 then
        for i = 1, math.min(2, #order) do out[i] = order[i] end
    end
    return out, count
end

---------------------------------------------------------------------------
-- Storylines
---------------------------------------------------------------------------

local function Linked(a, b)
    -- b was offered by the NPC a was just turned in to
    if a.turnInNPC and b.giver and a.turnInNPC == b.giver
        and (a.completed or 0) > 0 and b.accepted and not b.backfill
        and b.accepted >= a.completed - 5 and b.accepted - a.completed <= CHAIN_WINDOW then
        return true
    end
    -- numbered parts of the same quest title
    local ba, bb = U.BaseTitle(a.title), U.BaseTitle(b.title)
    if ba and ba == bb then return true end
    return false
end

function S.BuildStorylines(quests)
    local parent = {}
    local function find(i)
        while parent[i] ~= i do
            parent[i] = parent[parent[i]]
            i = parent[i]
        end
        return i
    end
    for i = 1, #quests do parent[i] = i end
    for i = 1, #quests do
        for j = 1, #quests do
            if i ~= j and Linked(quests[i], quests[j]) then
                local a, b = find(i), find(j)
                if a ~= b then parent[b] = a end
            end
        end
    end

    local groups, groupOf = {}, {}
    for i = 1, #quests do
        local root = find(i)
        if not groupOf[root] then
            groupOf[root] = {}
            groups[#groups + 1] = groupOf[root]
        end
        tinsert(groupOf[root], quests[i])
    end

    local lines, singles = {}, {}
    for _, g in ipairs(groups) do
        if #g >= 2 then
            lines[#lines + 1] = { kind = "chain", quests = g }
        else
            singles[#singles + 1] = g[1]
        end
    end

    -- Unlinked quests from the same NPC become that NPC's storyline.
    local byGiver, giverOrder = {}, {}
    for _, r in ipairs(singles) do
        local key = r.giver or false
        if key then
            if not byGiver[key] then
                byGiver[key] = {}
                giverOrder[#giverOrder + 1] = key
            end
            tinsert(byGiver[key], r)
        end
    end
    local rest = {}
    for _, r in ipairs(singles) do
        if not (r.giver and #byGiver[r.giver] >= 2) then rest[#rest + 1] = r end
    end
    for _, npc in ipairs(giverOrder) do
        if #byGiver[npc] >= 2 then
            lines[#lines + 1] = { kind = "npc", npc = npc, quests = byGiver[npc] }
        end
    end

    for _, line in ipairs(lines) do
        U.StableSort(line.quests, function(a, b) return a.order < b.order end)
        line.first = line.quests[1].order
        if line.kind == "chain" then
            line.title = U.BaseTitle(line.quests[1].title)
        else
            line.title = L.NPC_GROUP:format(line.npc)
        end
    end
    U.StableSort(lines, function(a, b) return a.first < b.first end)
    return lines, rest
end

---------------------------------------------------------------------------
-- Model
---------------------------------------------------------------------------

function S.Build(zone, records)
    local quests = {}
    for _, r in ipairs(records) do
        if zone and S.InZone(r, zone) then quests[#quests + 1] = r end
    end
    S.SortRecords(quests)
    local ctx = S.BuildContext(zone, quests)
    local lines, singles = S.BuildStorylines(quests)
    local people = S.TopPeople(quests, MAX_PEOPLE)
    return {
        zone = zone,
        quests = quests,
        lines = lines,
        singles = singles,
        people = people,
        terms = S.TopTerms(ctx, MAX_TERMS),
        ctx = ctx,
    }
end

---------------------------------------------------------------------------
-- Rendering
---------------------------------------------------------------------------

local INDENT = "   "

local function NPC(name)
    return L.C_NPC .. name .. L.C_END
end

local function SideLine(ctx, r, showGiver)
    local s = "· " .. L.Q(r.title)
    if showGiver and r.giver then
        s = s .. " " .. L.C_DIM .. "(" .. r.giver .. ")" .. L.C_END
    end
    local key = S.KeySentence(ctx, r.desc, SIDE_QUOTE_LEN) or (r.obj and U.Utf8Truncate(U.OneLine(r.obj), SIDE_QUOTE_LEN))
    if key then s = s .. " — " .. L.C_QUOTE .. key .. L.C_END end
    return s
end

local function ChainParagraph(ctx, line)
    local q = line.quests
    local first, last = q[1], q[#q]
    local out = {}

    local opening = S.KeySentence(ctx, first.desc) or (first.obj and U.Utf8Truncate(U.OneLine(first.obj), QUOTE_LEN))
    if first.giver then
        tinsert(out, L.StartGiver(first.giver))
    else
        tinsert(out, L.StartTitle(first.title))
    end
    if opening then tinsert(out, L.Quote(opening)) end

    -- pick the ending first so the turning point does not repeat it
    local ending = S.KeySentence(ctx, last.reward)

    local titles = {}
    for i = 2, #q do titles[#titles + 1] = L.Q(q[i].title) end
    tinsert(out, L.Middle(U.JoinList(titles, L.LIST_SEP, 5, L.MORE), #titles))

    -- turning point: the strongest sentence from what happened in between
    local texts = { first.reward }
    for i = 2, #q - 1 do
        texts[#texts + 1] = q[i].desc
        texts[#texts + 1] = q[i].reward
    end
    texts[#texts + 1] = last.desc
    local best, bestScore, bestRaw
    for _, text in ipairs(texts) do
        local before = {}
        for k in pairs(ctx.used) do before[k] = true end
        local s, score = S.KeySentence(ctx, text)
        -- KeySentence marks its pick as used; undo that until the winner is known
        for k in pairs(ctx.used) do
            if not before[k] then
                ctx.used[k] = nil
                if s and (not bestScore or score > bestScore) then bestRaw = k end
            end
        end
        if s and (not bestScore or score > bestScore) then best, bestScore = s, score end
    end
    if best and bestScore > 0.5 then
        ctx.used[bestRaw] = true
        tinsert(out, L.TURNING_POINT .. " " .. L.Quote(best))
    end

    if ending then
        if last.turnInNPC then
            tinsert(out, L.EndNPC(last.turnInNPC) .. " " .. L.Quote(ending))
        else
            tinsert(out, L.END_GENERIC .. " " .. L.Quote(ending))
        end
    elseif last.turnInNPC then
        tinsert(out, L.EndNPCNoQuote(last.turnInNPC))
    end
    return INDENT .. concat(out, "\n" .. INDENT)
end

function S.RenderSummary(model)
    local zone = model.zone or L.UNKNOWN_ZONE
    local out = {}
    tinsert(out, L.C_GOLD .. L.HEADER:format(zone) .. L.C_END)
    if #model.quests == 0 then
        tinsert(out, "")
        tinsert(out, L.NO_QUESTS:format(zone))
        return concat(out, "\n")
    end
    local ctx = model.ctx
    ctx.used = {}

    tinsert(out, L.C_DIM .. L.STATS:format(#model.quests, #model.lines) .. L.C_END)
    tinsert(out, "")

    local termsPlain = {}
    for i = 1, math.min(3, #model.terms) do termsPlain[i] = model.terms[i] end
    local peoplePlain = {}
    for i = 1, math.min(2, #model.people) do peoplePlain[i] = model.people[i] end
    tinsert(out, L.Overview(zone, concat(peoplePlain, L.LIST_SEP), concat(termsPlain, L.TERM_SEP)))

    if #model.people > 0 then
        local p = {}
        for i, name in ipairs(model.people) do p[i] = NPC(name) end
        tinsert(out, L.C_DIM .. L.KEY_PEOPLE .. L.C_END .. " " .. concat(p, L.LIST_SEP))
    end
    if #model.terms > 0 then
        tinsert(out, L.C_DIM .. L.KEY_TERMS .. L.C_END .. " " .. concat(model.terms, L.LIST_SEP))
    end

    for i, line in ipairs(model.lines) do
        tinsert(out, "")
        tinsert(out, L.C_GOLD .. L.STORYLINE:format(i, line.title) .. L.C_END
            .. " " .. L.C_DIM .. "(" .. L.QUEST_COUNT:format(#line.quests) .. ")" .. L.C_END)
        if line.kind == "chain" then
            tinsert(out, ChainParagraph(ctx, line))
        else
            for _, r in ipairs(line.quests) do
                tinsert(out, INDENT .. SideLine(ctx, r, false))
            end
        end
    end

    if #model.singles > 0 then
        tinsert(out, "")
        tinsert(out, L.C_GOLD .. L.SIDE_QUESTS .. L.C_END
            .. " " .. L.C_DIM .. "(" .. L.QUEST_COUNT:format(#model.singles) .. ")" .. L.C_END)
        for _, r in ipairs(model.singles) do
            tinsert(out, INDENT .. SideLine(ctx, r, true))
        end
    end
    return concat(out, "\n")
end

local function NPCs(r, plain)
    local g, t = r.giver, r.turnInNPC
    local wrap = plain and function(x) return x end or NPC
    if g and t and g ~= t then return wrap(g) .. " → " .. wrap(t) end
    if g or t then return wrap(g or t) end
    return nil
end

function S.RenderChronicle(model)
    local zone = model.zone or L.UNKNOWN_ZONE
    local out = { L.C_GOLD .. L.HEADER:format(zone) .. L.C_END }
    if #model.quests == 0 then
        tinsert(out, "")
        tinsert(out, L.NO_QUESTS:format(zone))
        return concat(out, "\n")
    end
    for i, r in ipairs(model.quests) do
        tinsert(out, "")
        local head = L.C_GOLD .. i .. ".|r " .. L.Q(r.title)
        local meta = {}
        if r.level then meta[#meta + 1] = L.LABEL_LEVEL:format(r.level) end
        if r.imported or (r.completed or 0) == 0 then meta[#meta + 1] = L.LABEL_IMPORTED end
        if #meta > 0 then head = head .. " " .. L.C_DIM .. "[" .. concat(meta, ", ") .. "]" .. L.C_END end
        local npcs = NPCs(r)
        if npcs then head = head .. "  " .. npcs end
        tinsert(out, head)
        if r.desc then tinsert(out, INDENT .. L.C_DIM .. L.LABEL_DESC .. ":|r " .. r.desc:gsub("\n", "\n" .. INDENT)) end
        if r.obj then tinsert(out, INDENT .. L.C_DIM .. L.LABEL_OBJ .. ":|r " .. r.obj:gsub("\n", "\n" .. INDENT)) end
        if r.reward then tinsert(out, INDENT .. L.C_DIM .. L.LABEL_END .. ":|r " .. r.reward:gsub("\n", "\n" .. INDENT)) end
    end
    return concat(out, "\n")
end

-- Plain text for pasting into an AI chat.
function S.RenderExport(model)
    local zone = model.zone or L.UNKNOWN_ZONE
    local out = { L.EXPORT_PROMPT:format(zone) }
    for i, r in ipairs(model.quests) do
        tinsert(out, "")
        local head = L.EXPORT_QUEST:format(i, r.title)
        if r.level then head = head .. " (" .. L.LABEL_LEVEL:format(r.level) .. ")" end
        tinsert(out, head)
        if r.giver then tinsert(out, L.EXPORT_GIVER:format(r.giver)) end
        if r.turnInNPC and r.turnInNPC ~= r.giver then tinsert(out, L.EXPORT_TURNIN:format(r.turnInNPC)) end
        if r.desc then tinsert(out, L.LABEL_DESC .. ": " .. U.OneLine(r.desc)) end
        if r.obj then tinsert(out, L.LABEL_OBJ .. ": " .. U.OneLine(r.obj)) end
        if r.reward then tinsert(out, L.LABEL_END .. ": " .. U.OneLine(r.reward)) end
    end
    return concat(out, "\n")
end
