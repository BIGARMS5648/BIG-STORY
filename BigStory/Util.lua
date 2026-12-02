-- Big Story: text helpers (pure Lua 5.1, no game API needed except where guarded)
local ADDON, ns = ...
ns = ns or {}

local U = {}
ns.U = U

local byte, sub, gsub, find, lower = string.byte, string.sub, string.gsub, string.find, string.lower
local floor, tinsert, concat = math.floor, table.insert, table.concat

---------------------------------------------------------------------------
-- UTF-8
---------------------------------------------------------------------------

-- Number of characters (not bytes) in a UTF-8 string.
function U.Utf8Len(s)
    if not s then return 0 end
    local n = 0
    for i = 1, #s do
        local b = byte(s, i)
        if b < 0x80 or b >= 0xC0 then n = n + 1 end
    end
    return n
end

-- First `maxChars` characters of s, with an ellipsis when cut.
function U.Utf8Truncate(s, maxChars, ellipsis)
    if not s or U.Utf8Len(s) <= maxChars then return s end
    local count, i = 0, 1
    while i <= #s do
        local b = byte(s, i)
        if b < 0x80 or b >= 0xC0 then
            count = count + 1
            if count > maxChars then break end
        end
        i = i + 1
    end
    local cut = sub(s, 1, i - 1)
    cut = gsub(cut, "%s+$", "")
    return cut .. (ellipsis or "…")
end

-- Codepoint of the last character, ignoring trailing spaces/ASCII punctuation.
local function LastCodepoint(s)
    s = gsub(s or "", "[%s%p]+$", "")
    local i = #s
    if i == 0 then return nil end
    while i > 1 do
        local b = byte(s, i)
        if b < 0x80 or b >= 0xC0 then break end
        i = i - 1
    end
    local b = byte(s, i)
    if b < 0x80 then
        return b
    elseif b >= 0xF0 then
        return (b % 0x08) * 0x40000 + (byte(s, i + 1) % 0x40) * 0x1000
            + (byte(s, i + 2) % 0x40) * 0x40 + (byte(s, i + 3) % 0x40)
    elseif b >= 0xE0 then
        return (b % 0x10) * 0x1000 + (byte(s, i + 1) % 0x40) * 0x40 + (byte(s, i + 2) % 0x40)
    else
        return (b % 0x20) * 0x40 + (byte(s, i + 1) % 0x40)
    end
end

---------------------------------------------------------------------------
-- Korean particles (josa): picks 이/가, 을/를, 은/는, 와/과, (으)로 by final consonant
---------------------------------------------------------------------------

-- Digits read in Korean: 0 영, 1 일, 3 삼, 6 육, 7 칠, 8 팔 end in a consonant.
local DIGIT_BATCHIM = { [48] = true, [49] = true, [51] = true, [54] = true, [55] = true, [56] = true }

-- Returns hasFinalConsonant, finalIsRieul
function U.Batchim(word)
    local cp = LastCodepoint(word)
    if not cp then return false, false end
    if cp >= 0xAC00 and cp <= 0xD7A3 then
        local jong = (cp - 0xAC00) % 28
        return jong ~= 0, jong == 8
    end
    if DIGIT_BATCHIM[cp] then return true, cp == 49 or cp == 55 or cp == 56 end
    return false, false
end

-- U.Particle("마샬 드위드", "이", "가") -> "가"
function U.Particle(word, withFinal, withoutFinal)
    local has, rieul = U.Batchim(word)
    if withFinal == "으로" then
        return (has and not rieul) and "으로" or "로"
    end
    return has and withFinal or withoutFinal
end

-- U.Josa("마샬 드위드", "이", "가") -> "마샬 드위드가"
function U.Josa(word, withFinal, withoutFinal)
    return word .. U.Particle(word, withFinal, withoutFinal)
end

---------------------------------------------------------------------------
-- Cleaning quest text
---------------------------------------------------------------------------

local function PlayerInfo()
    local name, class, race, female
    if UnitName then name = UnitName("player") end
    if UnitClass then class = UnitClass("player") end
    if UnitRace then race = UnitRace("player") end
    if UnitSex then female = (UnitSex("player") == 3) end
    return name, class, race, female
end

-- Removes UI escape codes and leftover quest tokens, normalizes whitespace.
function U.Clean(s)
    if not s or s == "" then return nil end
    s = gsub(s, "\r\n?", "\n")
    s = gsub(s, "|c%x%x%x%x%x%x%x%x", "")
    s = gsub(s, "|r", "")
    s = gsub(s, "|T.-|t", "")
    s = gsub(s, "|A.-|a", "")
    s = gsub(s, "|H.-|h(.-)|h", "%1")
    s = gsub(s, "|n", "\n")
    s = gsub(s, "|", "")
    -- Unsubstituted quest tokens ($N, $C, $R, $Gmale:female;) if any slipped through.
    if find(s, "%$") then
        local name, class, race, female = PlayerInfo()
        s = gsub(s, "%$[Gg]%s*([^:;]*):([^;]*);", function(m, f) return female and f or m end)
        s = gsub(s, "%$[Bb]", "\n")
        s = gsub(s, "%$[Nn]", name or "")
        s = gsub(s, "%$[Cc]", class or "")
        s = gsub(s, "%$[Rr]", race or "")
    end
    s = gsub(s, "[ \t]+", " ")
    s = gsub(s, " *\n *", "\n")
    s = gsub(s, "\n\n\n+", "\n\n")
    s = gsub(s, "^%s+", "")
    s = gsub(s, "%s+$", "")
    if s == "" then return nil end
    return s
end

-- One-line version of a text (newlines folded into spaces).
function U.OneLine(s)
    if not s then return nil end
    s = gsub(s, "%s*\n+%s*", " ")
    return s
end

---------------------------------------------------------------------------
-- Sentences
---------------------------------------------------------------------------

-- Splits text into sentences. Works for Korean and English quest text.
function U.SplitSentences(text)
    local out = {}
    if not text then return out end
    for para in text:gmatch("[^\n]+") do
        local buf = {}
        local i, n = 1, #para
        while i <= n do
            local c = sub(para, i, i)
            tinsert(buf, c)
            if c == "." or c == "!" or c == "?" then
                -- swallow runs like "..." "?!" and a closing quote
                while i < n and find(sub(para, i + 1, i + 1), "[%.!%?\"')]") do
                    i = i + 1
                    tinsert(buf, sub(para, i, i))
                end
                local nextc = sub(para, i + 1, i + 1)
                if nextc == "" or nextc == " " then
                    tinsert(out, concat(buf))
                    buf = {}
                end
            end
            i = i + 1
        end
        if #buf > 0 then tinsert(out, concat(buf)) end
    end
    -- trim and merge tiny fragments into the previous sentence
    local merged = {}
    for _, s in ipairs(out) do
        s = gsub(gsub(s, "^%s+", ""), "%s+$", "")
        if s ~= "" then
            if #merged > 0 and U.Utf8Len(s) < 4 then
                merged[#merged] = merged[#merged] .. " " .. s
            else
                tinsert(merged, s)
            end
        end
    end
    return merged
end

---------------------------------------------------------------------------
-- Tokenizer used for keyword / sentence scoring
---------------------------------------------------------------------------

-- Multibyte punctuation turned into spaces before tokenizing.
local MB_PUNCT = { "“", "”", "‘", "’", "…", "·", "「", "」", "『", "』", "《", "》", "〈", "〉", "～", "—", "–" }

-- Korean particles stripped from the end of a word (longest first).
local JOSA = {
    "에서부터", "으로부터", "에게서", "에서는", "으로는", "이라고", "이라는", "에게는", "에서도",
    "에서", "에게", "으로", "까지", "부터", "께서", "처럼", "보다", "이나", "이며", "이고",
    "라고", "라는", "한테", "들을", "들이", "들은", "들의", "들과", "들도", "들에게",
    "을", "를", "이", "가", "은", "는", "의", "에", "와", "과", "도", "로", "만", "들",
}

-- Words ending like this are verbs/adjectives, not story keywords.
local VERB_ENDINGS = {
    "니다", "니까", "세요", "시오", "하라", "해라", "어라", "아라", "거라", "어요", "아요", "해요",
    "했다", "한다", "된다", "였다", "었다", "았다", "겠다", "는데", "지만", "면서", "으면", "려면",
    "하게", "하여", "해야", "해도", "네요", "군요", "구나", "지요", "다오", "주게", "주오", "소서",
    "나요", "까요", "는가", "던가", "리라", "겠지", "거든", "잖아", "는지", "을지", "려고", "도록",
    "하지", "했지", "해서", "하면", "하는", "했던", "하던", "되는", "있는", "없는", "같은", "이다",
    "인가", "이야", "이오", "이요", "에요", "예요", "란다", "단다", "구려", "시게", "주시", "해줘",
    "있네", "하네", "겠네", "었네", "았네", "였네", "있군", "하군", "었군", "였군", "있지", "있어",
    "있게", "겠나", "겠소", "겠어", "였지", "었지", "았지", "는군", "는걸", "을걸", "일세", "이네",
}

-- Endings that mark a verb form only in words of 3+ characters
-- ("처치한", "필요하다"), so short nouns like "바다" or "권한" stay.
local VERB_ENDINGS_LONG = { "다", "한", "된", "던", "할", "될", "하고", "되고", "있고", "없고", "지고" }

-- A word ending in 해 is nearly always a verb form ("전해", "위해", "말해").
local VERB_ENDINGS_ANY = { "해" }

local STOPWORDS = {}
do
    local list = {
        -- Korean
        "당신", "그리고", "하지만", "그러나", "그런데", "그래서", "그러니", "그러면", "우리", "저희",
        "나는", "내가", "제가", "저는", "너는", "네가", "이곳", "그곳", "저곳", "여기", "거기", "저기",
        "이제", "지금", "정말", "아주", "매우", "너무", "모든", "어떤", "그것", "이것", "저것", "무엇",
        "그들", "그녀", "혹시", "부디", "바로", "다시", "먼저", "조금", "많은", "많이", "가서", "다른",
        "친구", "모험가", "어서", "안녕", "반갑", "고맙", "감사", "부탁", "그래", "만약", "마리",
        "하나", "모두", "아직", "벌써", "이미", "결코", "아마", "물론", "어디", "언제", "누가", "얼마",
        "가지", "이런", "그런", "저런", "자네", "그대", "여러분", "이번", "다음", "동안", "때문", "위해",
        "대해", "통해", "함께", "같이", "정도", "생각", "필요", "도움", "일을", "일이", "때가", "것",
        "놈들", "녀석", "녀석들", "그놈", "그자", "자네", "이들", "그곳에",
        -- English
        "the", "and", "you", "your", "yours", "for", "that", "this", "with", "have", "has", "had",
        "are", "was", "were", "will", "would", "can", "could", "should", "from", "they", "them",
        "their", "there", "here", "what", "when", "where", "who", "why", "how", "but", "not", "all",
        "any", "some", "into", "out", "our", "ours", "his", "her", "him", "she", "its", "it's",
        "been", "being", "than", "then", "too", "very", "just", "about", "more", "most", "such",
        "only", "own", "same", "also", "these", "those", "back", "bring", "return", "please", "now",
        "must", "may", "might", "one", "two", "three", "need", "help", "friend", "well", "yes",
        "know", "time", "come", "make", "take", "get", "got", "see", "let", "like", "much", "many",
    }
    for _, w in ipairs(list) do STOPWORDS[w] = true end
end

-- Particles that only follow a final consonant (true) or only follow none (false).
-- Checking this avoids cutting names such as "드레나이" into "드레나".
local JOSA_AFTER_FINAL = {
    ["이"] = true, ["을"] = true, ["은"] = true, ["과"] = true, ["으로"] = true,
    ["이나"] = true, ["이며"] = true, ["이고"] = true, ["이라고"] = true, ["이라는"] = true,
    ["가"] = false, ["를"] = false, ["는"] = false, ["와"] = false,
    ["라고"] = false, ["라는"] = false,
}

local function JosaFits(stem, josa)
    local need = JOSA_AFTER_FINAL[josa]
    if need == nil then
        if josa == "로" then
            local has, rieul = U.Batchim(stem)
            return (not has) or rieul
        end
        return true
    end
    local has = U.Batchim(stem)
    return has == need
end

-- true when s is longer than suffix and ends with it
local function EndsWith(s, suffix)
    return #s > #suffix and sub(s, -#suffix) == suffix
end

-- like EndsWith, but the whole word may be the ending itself ("있네")
local function EndsWithOrIs(s, suffix)
    return #s >= #suffix and sub(s, -#suffix) == suffix
end

-- Normalizes one word into a keyword, or returns nil if it is not one.
function U.Normalize(word, extraStop)
    if not word or word == "" then return nil end
    word = lower(word)
    if find(word, "^%d+$") then return nil end
    local ascii = not find(word, "[\128-\255]")
    if not ascii then
        for _, e in ipairs(VERB_ENDINGS) do
            if EndsWithOrIs(word, e) then return nil end
        end
        for _, e in ipairs(VERB_ENDINGS_ANY) do
            if EndsWithOrIs(word, e) then return nil end
        end
        if U.Utf8Len(word) >= 3 then
            for _, e in ipairs(VERB_ENDINGS_LONG) do
                if EndsWith(word, e) then return nil end
            end
        end
        for _, j in ipairs(JOSA) do
            if EndsWith(word, j) then
                local stem = sub(word, 1, #word - #j)
                -- "의"/"에" may sit on a one-syllable noun ("숲의"); such stems are dropped below
                local minStem = (j == "의" or j == "에") and 1 or 2
                if U.Utf8Len(stem) >= minStem and JosaFits(stem, j) then
                    word = stem
                    break
                end
            end
        end
        -- plural marker left in front of a particle ("코볼트들에게" -> "코볼트")
        if EndsWith(word, "들") and U.Utf8Len(word) >= 3 then
            word = sub(word, 1, #word - #"들")
        end
        if U.Utf8Len(word) < 2 then return nil end
    else
        word = gsub(word, "'s$", "")
        if #word > 4 and find(word, "[^s]s$") then word = sub(word, 1, -2) end -- plural
        if #word < 3 then return nil end
    end
    if STOPWORDS[word] or (extraStop and extraStop[word]) then return nil end
    return word
end

-- Returns keyword tokens (may contain duplicates) and, for each token, the
-- position of its word in the text (used to find two-word phrases).
function U.TokenizeWithPos(text, extraStop)
    local out, pos = {}, {}
    if not text then return out, pos end
    for _, p in ipairs(MB_PUNCT) do
        text = gsub(text, p, " ")
    end
    -- Punctuation between words breaks a phrase: it becomes a "|" chunk that
    -- takes up a position, so the words on either side are not adjacent.
    text = gsub(text, "[%.!%?,;:]", " | ")
    local n = 0
    for chunk in text:gmatch("%S+") do
        n = n + 1
        if chunk ~= "|" then
            for word in chunk:gmatch("[^%p]+") do
                local t = U.Normalize(word, extraStop)
                if t then
                    tinsert(out, t)
                    tinsert(pos, n)
                end
            end
        end
    end
    return out, pos
end

function U.Tokenize(text, extraStop)
    return (U.TokenizeWithPos(text, extraStop))
end

---------------------------------------------------------------------------
-- Misc
---------------------------------------------------------------------------

-- Strips "part" markers so chained quests with numbered titles share a base.
-- "데피아스단 (2)" / "The Defias Brotherhood" / "Red Linen Goods 2" / "잃어버린 서류 2부"
function U.BaseTitle(title)
    if not title then return nil end
    local t = title
    t = gsub(t, "%s*%(%s*%d+%s*%)%s*$", "")
    t = gsub(t, "%s*%(%s*[IVX]+%s*%)%s*$", "")
    t = gsub(t, "%s*%-%s*%d+%s*$", "")
    t = gsub(t, "%s+%d+%s*부%s*$", "")
    t = gsub(t, "%s+[Pp]art%s+%d+%s*$", "")
    t = gsub(t, "%s+[IVX]+%s*$", "")
    t = gsub(t, "%s+%d+%s*$", "")
    t = gsub(t, "%s+$", "")
    if t == "" then return title end
    return t
end

function U.JoinList(list, sep, max, moreFmt)
    local n = #list
    if max and n > max then
        local shown = {}
        for i = 1, max do shown[i] = list[i] end
        return concat(shown, sep) .. (moreFmt and moreFmt:format(n - max) or "")
    end
    return concat(list, sep)
end

-- Stable sort helper (table.sort is not stable).
function U.StableSort(list, less)
    for i, v in ipairs(list) do list[i] = { v = v, i = i } end
    table.sort(list, function(a, b)
        if less(a.v, b.v) then return true end
        if less(b.v, a.v) then return false end
        return a.i < b.i
    end)
    for i, w in ipairs(list) do list[i] = w.v end
    return list
end

function U.Round(x) return floor(x + 0.5) end

return U
