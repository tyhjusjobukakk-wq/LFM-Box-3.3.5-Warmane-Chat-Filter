local ADDON, ns = ...

-- Order of the tabs on the left
ns.CATEGORIES = { "LFM", "PvP", "WTB", "WTS", "Boost", "Guild", "Social", "Scam" }

local function Words(list)
    local set = {}
    for word in list:gmatch("%S+") do set[word] = true end
    return set
end
local BUY = Words("wtb wtbuy wtbuying wtbb buying kupujem compro")
local SELL = Words("wts wtsell wtsel wtselling wtss selling prodajem vendo")
local ASKING = Words("anyone anybody any1 someone who whos")      -- "anyone selling ...?"
local HEROIC = Words("hc h hm heroic")
local BOOST = Words("boost boosts boosting boosted carry carries gdkp")
local RECRUIT = Words("recruiting recruits recruit recruitment recrute recruting "
    .. "recluta reclutando reclutamos rekrutuje rekrutiert recruta recrutando recrutement")
local GUILD = Words("gild gilda gildas gilde gildia gildija hermandad cech ceh")
-- "looks for" in other languages; only counts next to a guild word
local GUILD_SEARCH = Words("iesko ieskome hleda hledame szuka szukamy cerca cerchiamo busca buscamos sucht suchen "
    .. "trazi trazimo cauta recherche keres")
local RUN = Words("run runs spot spots seat seats raid")
local SEARCH = Words("lf lfm looking need needs seeking searching")

---------------------------------------------------------------------------
-- Dungeons: all of them share one page
---------------------------------------------------------------------------
local DUNGEONS = {}
for name, words in pairs({
    HoR = "hor", PoS = "pos", FoS = "fos", ["ToC 5"] = "toc5 totc5", UK = "utgarde",
    UP = "pinnacle", Nexus = "nexus", Oculus = "oculus occu", AN = "azjol nerub",
    ["Old Kingdom"] = "ahnkahet kahet", DTK = "dtk draktharon", VH = "vh", Gundrak = "gundrak",
    HoS = "hos", HoL = "hol", CoS = "cos culling", Random = "rdf rhc", Dungeon = "dungeon dungeons",
}) do
    for word in words:gmatch("%S+") do DUNGEONS[word] = name end
end

-- "LFM FoS/PoS HC need tank" -> "FoS/PoS HC"
local function DungeonLabel(msg)
    local text = ns.CleanText((msg:gsub("|H.-|h.-|h", " "))):lower()
    text = text:gsub("to?t?[cg]c?%s*5%f[%D]", " toc5 "):gsub("icc%s*5%f[%D]", " dungeon ")
        :gsub("random%s+h%a*", " rhc "):gsub("violet hold", " vh "):gsub("old kingdom", " ahnkahet ")
        :gsub("halls? of stone", " hos "):gsub("halls? of lightning", " hol ")
        :gsub("halls? of reflections?", " hor "):gsub("pit of saron", " pos "):gsub("forge of souls", " fos ")
        :gsub("(%f[%a]lf)%d+(m)", "%1 %2 ")
    local wanted, lfm, lfg, heroic
    local names, seen = {}, {}
    for word in text:gmatch("%w+") do
        if SEARCH[word] then wanted = true end
        if word == "lfm" then lfm = true end
        if word == "lfg" or word == "lfr" then lfg = true end
        if HEROIC[word] or word == "rhc" then heroic = true end
        local name = DUNGEONS[word]
        if name and not seen[name] then
            seen[name] = true
            names[#names + 1] = name
        end
    end
    if #names > 1 and names[1] == "Dungeon" then table.remove(names, 1) end
    if #names == 0 or not wanted or (lfg and not lfm) then return end
    return table.concat(names, "/") .. (heroic and " HC" or "")
end

-- Raids named in a boost post, in the order they are written
local function RaidsIn(text)
    local list, seen = {}, {}
    for word in text:lower():gmatch("%a+") do
        local raid = word == "lod" and "ICC" or ns.RaidOfWord(word)      -- LOD is ICC 25 HC
        if raid and not seen[raid] then
            seen[raid] = true
            list[#list + 1] = raid
        end
    end
    return list
end

-- "WTS ICC 25 ..." sells a run: find the raid the same way as for LFM posts
local function RaidLabel(msg)
    local text = msg:lower():gsub("|h.-|h.-|h", " "):gsub("%a+", function(word)
        if BUY[word] or SELL[word] or RECRUIT[word] or word == "wtt" then return " " end
    end)
    return (ns.ParseLFM("lfm " .. text))
end

-- Item links keep their quality color, everything else is plain text
local function DisplayText(msg)
    msg = msg:gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", ""):gsub("{[^{}]*}", "")
    return (msg:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", ""))
end

-- Only when there is one price: with several it is not clear what it is for
local function FindPrice(clean)
    local text, price, count = clean:lower(), nil, 0
    for number, rest in text:gmatch("%f[%d](%d[%d%.,]*%s*k?)(%s*%a*)") do
        rest = rest:match("^%s*(%a*)")
        if rest == "g" or rest == "gold" or (number:find("k") and rest ~= "gs") then
            count, price = count + 1, number:gsub("%s", "")
        end
    end
    return count == 1 and price or nil
end

-- Returns category, label, text, price, guild, page(s)
function ns.Classify(msg)
    local clean = ns.CleanText(msg)
    local scam = ns.ParseScam(msg)
    if scam then return "Scam", scam, DisplayText(msg) end
    local typed = ns.CleanText((msg:gsub("|H.-|h.-|h", " "))):lower()
    local sell, boost, recruit, search, guild
    local first, run, previous, searchGuild
    for word in typed:gmatch("%a+") do
        if BUY[word] then first = first or "WTB" end
        if SELL[word] then
            if ASKING[previous] then
                first = first or "WTB"
            else
                sell = true first = first or "WTS"
            end
        end
        if BOOST[word] then boost = true end
        if RECRUIT[word] then recruit = true end
        if SEARCH[word] then search = true end
        if GUILD[word] or word:find("^guild") then guild = true end
        if GUILD_SEARCH[word] then searchGuild = true end
        if RUN[word] then run = true end
        previous = word
    end
    local text = DisplayText(msg)
    local guildName = clean:match(">>%s*(.-)%s*<<") or clean:match("<%s*([^<>]-)%s*>")
    if guildName and #guildName < 2 then guildName = nil end
    local social = not first and not boost and not recruit and ns.ParseSocial(msg) or nil
    if social and ns.IsSocialFirst(msg, social) then return "Social", social, text end
    local pvp, rating
    if not first and not boost then pvp, rating = ns.ParsePvP(msg) end
    if not first and (recruit or (guild and guildName)) and not (pvp and not guild and not guildName) then
        return "Guild", nil, text, nil, guildName
    end
    local label = ns.ParseLFM(msg)
    local dungeon = not first and DungeonLabel(msg)
    if dungeon and not (label and label:find("%d")) then return "LFM", dungeon, clean, nil, nil, "Dungeons" end
    if label and pvp == "World PvP" and not label:find("%d") then label = nil end      -- "world pvp in icecrown"
    if label then return "LFM", label, clean end
    if not first and (search or searchGuild) and guild then
        return "Guild", nil, text, nil, guildName
    end
    if pvp then return "PvP", pvp, clean, rating end
    if first == "WTB" then return "WTB", nil, text, FindPrice(clean) end
    local raid = RaidLabel(msg)
    if boost or (sell and raid and raid:find("%d") and (run or not msg:find("|Hitem"))) then
        local raids = RaidsIn(typed)
        if #raids > 1 then raid = table.concat(raids, ", ") end
        return "Boost", raid, text, FindPrice(clean), nil, #raids > 1 and raids or nil
    end
    if sell then return "WTS", nil, text, FindPrice(clean) end

    -- "ICC 25 HUNTER, 1 low in raid, BoE res, GS 5.5+ 24/25": a raid post
    -- without the word LFM. It has to name a raid with size, a class or role,
    -- and gearscore, reserves or the player count.
    local seeker = typed:find("%f[%a]lf[gr]%f[%A]")          -- "any ICC 10 LFG rogue"
    if raid and raid:find("%d") and not seeker then
        local details = ns.ParseDetails(msg)
        if #details.needs > 0 and (details.gear or #details.reserved > 0
            or clean:find("%d%s*/%s*25") or clean:find("%d%s*/%s*10")) then
            return "LFM", raid, clean
        end
    end
    if social then return "Social", social, text end
end
