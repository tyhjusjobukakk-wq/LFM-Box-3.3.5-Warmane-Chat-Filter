local ADDON, ns = ...

---------------------------------------------------------------------------
-- Giveaways, streams, videos, Discord servers, and warnings about scammers
---------------------------------------------------------------------------
local function Plain(msg)
    return ns.CleanText((msg:gsub("|H.-|h.-|h", " "))):lower():gsub("['`]", "")
end

local function Has(text, list)
    for _, phrase in ipairs(list) do
        if text:find(phrase, 1, true) then return true end
    end
    return false
end

local QUESTION = { is = true, are = true, was = true, who = true, what = true, why = true, how = true, when = true,
    where = true, any = true, anyone = true, does = true, ["do"] = true, did = true, can = true, has = true }

local function IsQuestion(text)
    return text:find("%?%s*$") ~= nil or QUESTION[text:match("%a+") or ""] or false
end

---------------------------------------------------------------------------
-- Scam warnings
---------------------------------------------------------------------------
local ALERTS = { "warning", "warn ", "beware", "be aware", "attention", "alert", "careful", "be careful", "caution",
    "watch out", "avoid", "scam alert", "scam warning", "scammer", "do not trust", "dont trust", "do not trade", "dont trade",
    "never trust", "never trade", "do not buy", "dont buy", "do not invite", "dont invite" }
local MISDEED = { "scam", "ninja", "steals gold", "steals your gold", "steals items", "steals your items",
    "stealing gold", "stole my gold", "stole gold", "stole my item", "stole item", "stole the", "thief", "liar", "fraud", "cheater", " cod ", "not pay", "dont pay",
    "didnt pay", "doesnt pay", "wont pay", "dont buy it", "not buy it", "doesnt buy", "didnt buy", "took my", "took the gold",
    "take your gold", "takes your gold", "took gold", "run away with", "ran away with", "never paid" }
local ACCUSED = { "scammer", "scamer", "scammed", "scamed", "scamming", "ninjaed", "ninjad ", "ninja loot", "ninjaloot",
    "a ninja", "estafador", "golpista", "oszust", "prevarant" }
local GROUP_POST = { lfm = true, lf = true, wts = true, wtb = true, wtsell = true, wtbuy = true, recruiting = true }

-- Returns "Scam", "Ninja" or "Warning", and whether it is clearly a warning.
function ns.ParseScam(msg)
    local text = Plain(msg)
    -- "no scam", "not a scammer", "no ninja" are promises, not warnings
    for _, no in ipairs({ "no", "not", "not a", "never", "anti", "zero", "without", "0" }) do
        for _, deed in ipairs({ "scam", "ninja" }) do
            text = text:gsub("%f[%w]" .. no .. "[%s%-]+" .. deed .. "%a*", " ")
        end
    end
    local padded = text .. " "
    local start = text:gsub("^[^%a]+", "")
    local alert = false
    for _, word in ipairs(ALERTS) do
        if start:sub(1, #word) == word then alert = true end
    end
    alert = alert and Has(padded, MISDEED)
    if not alert then
        if not Has(padded, ACCUSED) or IsQuestion(text) then return end
        if Has(" " .. padded, { " lol ", " lmao ", " banned " }) then return end
        for word in text:gmatch("%w+") do
            if GROUP_POST[word] then return end
        end
        if select(2, text:gsub("%S+", "")) < 3 then return end
    end
    local label = padded:find("ninja") and "Ninja" or padded:find("scam") and "Scam" or "Warning"
    local clear = (alert and #text > 25 or text:find("%f[%a]is%s+a?%s*%a*%s*scam+er") or text:find("%f[%a]is%s+a?%s*%a*%s*ninja"))
        and not IsQuestion(text) and not text:find("%f[%a]lol%f[%A]") and not text:find("%f[%a]lmao%f[%A]")
    return label, clear and true or false
end

---------------------------------------------------------------------------
-- Social
---------------------------------------------------------------------------
local STREAM_LINKS = { "twitch.tv/", "kick.com/", "trovo.live/" }
local VIDEO_LINKS = { "youtube.com/", "youtu.be/", "tiktok.com/" }
local OTHER_LINKS = { "discord.gg/", "discord.com/invite", "facebook.com/", "instagram.com/" }
local GIVEAWAYS = { "giveaway", "give away", "give-away", "giving away", "raffle", "lottery" }
local ENTER = { "winner", "to enter", "to join", "subscribe", "follow", "win ", "coin", "gold", "whisper", "/w", "discord",
    "join", "free" }
local CALLS = { "tune in", "come watch", "come and watch", "come say", "come hang", "come chat", "watch me", "watch my",
    "follow me", "follow my", "check out my", "check my", "join my stream", "join the stream", "live now", "now live",
    "im live", "going live", "live on", "subscribe" }

-- Returns "Giveaway", "Stream", "Video" or "Discord", and whether it is clearly spam.
function ns.ParseSocial(msg)
    local text = Plain(msg)
    local question = IsQuestion(text)
    local stream, video, other = Has(text, STREAM_LINKS), Has(text, VIDEO_LINKS), Has(text, OTHER_LINKS)
    local link = stream or video or other
    local call = Has(text, CALLS)
    local streaming = text:find("%f[%a]stream") or text:find("%f[%a]twitch%f[%A]")
    if Has(text, GIVEAWAYS) and (link or not question) and (link or Has(text, ENTER)) then
        return "Giveaway", not question and (link or #text > 40)
    end
    if stream or (call and streaming and not question) then return "Stream", stream or #text > 25 end
    if video or (call and text:find("%f[%a]youtube%f[%A]") and not question) then
        return "Video", (call or text:find("channel") ~= nil) and not question
    end
    if other or (text:find("join%s+%a+%s+discord") and not question) then
        return "Discord", not question and (other or #text > 40)
    end
end

-- A stream or giveaway that also names a raid is still not a raid post,
-- unless it asks for players.
function ns.IsSocialFirst(msg, label)
    if label ~= "Stream" and label ~= "Giveaway" then return false end
    for word in Plain(msg):gmatch("%w+") do
        if GROUP_POST[word] or word:find("^lf%d+m$") then return false end
    end
    return #ns.ParseDetails(msg).needs == 0
end

---------------------------------------------------------------------------
-- Web links in a post, as typed: "twitch.tv/name", "https://youtu.be/AbC"
---------------------------------------------------------------------------
local MAX_LINKS = 3
local SITES = { tv = true, com = true, gg = true, be = true, net = true, org = true, eu = true, io = true, live = true, me = true }

function ns.FindLinks(msg)
    local links, seen = {}, {}
    for word in ns.CleanText((msg:gsub("|H.-|h.-|h", " "))):gmatch("%S+") do
        local lower = word:lower()
        local from = lower:find("https?://") or lower:find("%f[%w]www%.")
        if not from then
            local at, _, ending = lower:find("%f[%w][%w%-%.]+%.(%a+)/[%w@]")
            if at and SITES[ending] then from = at end
        end
        local link = from and word:sub(from):gsub("[%.,;:!%?%)%]>\"'%*]+$", "")
        if link and link:find("%w%.%w") and not seen[link] and #links < MAX_LINKS then
            seen[link] = true
            links[#links + 1] = link
        end
    end
    return links
end

---------------------------------------------------------------------------
-- Who a warning is about: "Beware of Bobo", "Bobo is a scammer",
-- "scammed by Bobo", "Scammers: Bobo, Kiki"
---------------------------------------------------------------------------
local MAX_ACCUSED = 4

local function Set(list)
    local set = {}
    for word in list:gmatch("%S+") do set[word] = true end
    return set
end

-- Words that may stand between "WARNING" and the name
local BEFORE_NAME = Set("warning warn warned beware be aware attention alert careful caution watch out avoid scam scams scammer "
    .. "scammers scamer ninja ninjas looter looters thief dont do not never trust trade trading buy sell deal invite join with of "
    .. "for to from by about player players guy dude man person named called name names nick is are the this a an big "
    .. "known all everyone everybody guys please pls plz and again here")
-- Words that may stand between the name and "scammer"
local AFTER_NAME = Set("is are was a an the big huge biggest known fucking just also same total real dirty from lordaeron icecrown "
    .. "frostmourne onyxia blackrock has have he she they who")
-- Never a name
local NO_NAME = Set("i im ive me my you your u we us our he she him her his they them their it its who whom that these those "
    .. "there someone somebody anyone people ppl player players guy guys man dude leader rl raid raids group party guild gm gms "
    .. "boost boosts booster boosters boosting run runs gold coin coins money item items loot mail trade chat global world "
    .. "server realm lordaeron icecrown frostmourne blackrock warmane mage mages rogue rogues hunter hunters druid druids priest "
    .. "priests paladin paladins pala warrior warriors shaman shamans warlock warlocks dk dks tank tanks healer healers dps "
    .. "horde alliance scam scams scammer scammers scammed scamming scamer ninja ninjas ninjaed looter looted thief liar fraud "
    .. "fake new old some many few every other others more most when while after before because if but so or as at on in into "
    .. "than then now today yesterday always got get gets getting is are was were be been being has have had will would can "
    .. "could should did does do dont not no never yes very really just also only what why how where which with without "
    .. "want wants buy buys sell sells selling buying took takes take stole steals said says say whisper kicked kick left "
    .. "huge big biggest real total common classic known possible lots lot much such big bigger another same "
    .. "leave leaves pay pays paid reported report block ignore alert warning attention beware careful cod dbw boe hc nm")
local JOINERS = Set("and & + , / or")
local DEEDS = Set("scammer scammers scamer scammed scams scam scamming ninja ninjas ninjaed ninjad ninjalooted ninjalooter thief "
    .. "liar fraud stole steals estafador golpista oszust")
local ACTS = Set("he she is his who they will has took stole want wants scam scams scammed scammer ninja ninjaed ninjad ninjas "
    .. "steals just and sells buys")

local function IsName(word)
    local lower = word and word:lower()
    return word and #word >= 2 and #word <= 24 and word:find("^[%a\128-\255]+$")
        and not NO_NAME[lower] and not BEFORE_NAME[lower] and not ns.IsRaidWord(lower)
end

local function IsCapital(word)
    return word:find("^[%u\128-\255]") ~= nil
end

function ns.FindAccused(msg)
    local text = ns.CleanText((msg:gsub("|H.-|h.-|h", " "))):gsub("['`]", "")
    local guild = text:match("<%s*([^<>]-)%s*>")
    text = text:gsub("<[^<>]*>", " ")
    local words = {}
    for word in text:gmatch("[%w\128-\255]+%s*[&%+,/]?") do
        local mark = word:match("[&%+,/]$")
        words[#words + 1] = word:match("^[%w\128-\255]+")
        if mark then words[#words + 1] = mark end
    end
    local names, seen = {}, {}

    local function Add(word, first)
        local name = word:sub(1, 1):upper() .. word:sub(2):lower()
        if seen[name] or #names >= MAX_ACCUSED then return end
        seen[name] = true
        table.insert(names, first and 1 or #names + 1, name)
    end
    -- "Bobo, Kiki and Zed": the names after the first one need a capital
    local function AddWithNext(i)
        Add(words[i])
        while JOINERS[(words[i + 1] or ""):lower()] do
            i = i + 1
            while JOINERS[(words[i] or ""):lower()] do i = i + 1 end
            if not IsName(words[i]) or not IsCapital(words[i]) then return end
            Add(words[i])
        end
    end
    -- A small-letter word only counts when the text goes on about a person
    local function Likely(i)
        return IsName(words[i]) and (IsCapital(words[i]) or not words[i + 1]
            or words[i + 1] == "," or ACTS[words[i + 1]:lower()])
    end

    -- "scammed by Bobo"
    for i = 2, #words - 1 do
        if words[i]:lower() == "by" and DEEDS[words[i - 1]:lower()] and IsName(words[i + 1]) then
            AddWithNext(i + 1)
            return names
        end
    end
    -- "WARNING !!! Bobo ...", "dont trade with Bobo", "Scammers: Bobo, Kiki"
    local i = 1
    while words[i] and (BEFORE_NAME[words[i]:lower()] or JOINERS[words[i]]) do i = i + 1 end
    if i > 1 and words[i] and Likely(i) then
        AddWithNext(i)
        return names
    end
    -- "Bobo is a scammer", "Bobo and Kiki are ninjas"
    for at = 2, #words do
        if DEEDS[words[at]:lower()] then
            local from = at - 1
            while from > 1 and (AFTER_NAME[words[from]:lower()] or words[from] == ",") do from = from - 1 end
            if IsName(words[from]) then
                Add(words[from])
                while from > 2 and JOINERS[words[from - 1]:lower()] and IsName(words[from - 2]) and IsCapital(words[from - 2]) do
                    from = from - 2
                    Add(words[from], true)
                end
                return names
            end
        end
    end
    -- "... boost from Bobo", "... a player named Bobo", "... scammer Bobo"
    for at = 1, #words - 1 do
        local word = words[at]:lower()
        if (word == "from" or word == "by" or word == "named" or word == "called" or word == "player" or word == "with" or DEEDS[word])
            and IsName(words[at + 1]) and IsCapital(words[at + 1]) then
            AddWithNext(at + 1)
            return names
        end
    end
    if guild and #guild > 1 then names[1] = "<" .. guild .. ">" end
    return names
end
