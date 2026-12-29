local ADDON, ns = ...

---------------------------------------------------------------------------
-- Is this clearly an ad? Used for hiding posts from the chat box.
-- Stricter than ns.Classify: a chat line that ends up on a tab by mistake does
-- little harm, but one that vanishes from chat does. When in doubt: false.
---------------------------------------------------------------------------
local function Words(list)
    local set = {}
    for word in list:gmatch("%S+") do set[word] = true end
    return set
end
-- A message that starts like this is a question or talk
local TALK_START = Words("what whats how why who whos where when which is are was does do did can could "
    .. "should would will i im ive we he she they you u that this lol lmao anyone anybody someone "
    .. "stop dont never nice gratz grats gz ty thx yes no ok")
-- Without a clear "LFM", "WTS" or "WTB", one of these makes it talk
local TALK = Words("i im ive my mine he she they was were did didnt dont does lol lmao rofl xd haha "
    .. "why how what where who someone kicked wiped scam banned yesterday tomorrow someday "
    .. "we are advice help tips best worst bad expensive "
    .. "better harder easier than tbh imo costs cost win wins won lost")
local ABOUT_MARKER = Words("mean means is are was stands spam spammers post posts message messages guy guys channel chat")
local DEAL_TAG = Words("wts wtb wtsell wtsel wtselling wtss wtbuy wtbuying wtbb")
local DEAL_START = Words("selling buying prodajem kupujem vendo compro")
local RECRUIT = Words("recruiting recruits recruit recruitment recrute recruting recluta reclutando "
    .. "reclutamos rekrutuje rekrutiert recruta recrutando recrutement")

local function IsMarker(word, after)
    return DEAL_TAG[word] or word == "lfm" or (word == "lf" and after and after:find("^%d+m$"))
        or word:find("^lf%d+m$")
end

function ns.IsAd(msg, category, label)
    if category == "Scam" then return select(2, ns.ParseScam(msg)) or false end
    if category == "Social" then return select(2, ns.ParseSocial(msg)) and true or false end
    local hasLink = msg:find("|Hitem") ~= nil
    local text = ns.CleanText((msg:gsub("|H.-|h.-|h", " "))):lower():gsub("['`]", "")
    local words = {}
    for word in text:gmatch("%w+") do words[#words + 1] = word end

    if TALK_START[words[1] or ""] then return false end
    local talk, recruits, searches, marked = false, false, false, false
    for i, word in ipairs(words) do
        if IsMarker(word, words[i + 1]) then
            if ABOUT_MARKER[words[i + 1] or ""] then return false end
            if i == 1 then return true end      -- "WTS ...", "LFM ..."
            marked = true
        end
        if TALK[word] then talk = true end
        if RECRUIT[word] then recruits = true end
        if word == "lf" or (word == "need" and words[i + 1] ~= "to" and words[i + 1] ~= "cd") then searches = true end
    end
    local named = text:find("<%s*[^<>]-%s*>") or text:find(">>.-<<")
    local guild = text:find("%f[%a]guild") or text:find("%f[%a]gild")
    -- "<Night Owls> are recruiting", "Guildas <Night Owls> iesko nauju ..."
    if category == "Guild" and named and (recruits or (guild and not talk and #text > 50)) then return true end

    -- "LF any1 2v2, my team!"
    if category == "PvP" and (words[1] == "lf" or words[1] == "lfg" or (words[1] == "looking" and words[2] == "for"))
        and not text:find("advice") and not text:find("tips") and not text:find("help") then
        return true
    end
    if talk then return false end

    -- "/w me", "w/me", "pst"
    local contact = text:find("/%s*w%f[%W]") or text:find("%f[%w]w%s*/") or text:find("%f[%w]pst%f[%W]")
    local price = text:find("%d%s*k%f[%W]") or text:find("%d%s*g%f[%W]") or text:find("%d%s*gold")
        or text:find("%d%s*coin")
    local raid = label and label:find("%d")

    -- "ICC 25 LFM ...": the word is there, but not in front
    if marked and (raid or category == "PvP" or hasLink or contact or price) then return true end

    if category == "LFM" then
        local details = ns.ParseDetails(msg)
        if #details.needs == 0 then return false end
        return (searches and label ~= nil and (raid or label:find("HC"))) or #details.reserved > 0
            or text:find("%d%s*/%s*25") ~= nil or text:find("%d%s*/%s*10%f[%D]") ~= nil
    elseif category == "PvP" then
        return searches and (label:find("v") or label == "Arena" or contact) and true or false
    elseif category == "WTS" or category == "WTB" then
        return (DEAL_START[words[1] or ""] and (hasLink or contact or price)) and true or false
    elseif category == "Boost" then
        return (raid or contact or price) and true or false
    elseif category == "Guild" then
        return (named and (recruits or searches or contact or #text > 80)
            or recruits and (contact or #text > 80 or (guild and #text > 40))) and true or false
    end
    return false
end
