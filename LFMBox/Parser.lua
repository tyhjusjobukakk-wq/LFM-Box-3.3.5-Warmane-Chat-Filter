-- Decides whether a chat message is a raid LFM post.
local ADDON, ns = ...

-- Add your own words here. Lower case, letters only (digits are split off,
-- so "icc10" is seen as "icc" + "10").
local RAIDS = {
    icc = "ICC", icecrown = "ICC", marrowgar = "ICC", deathwhisper = "ICC",
    rs = "RS", ruby = "RS", halion = "RS",
    toc = "TOC", togc = "TOC", totc = "TOC", totgc = "TOC", jaraxxus = "TOC",
    voa = "VOA", archavon = "VOA", toravon = "VOA",
    ulduar = "Ulduar", ulda = "Ulduar", uld = "Ulduar", razorscale = "Ulduar",
    naxx = "Naxx", nax = "Naxx", naxxramas = "Naxx", patchwerk = "Naxx",
    os = "OS", obsidian = "OS", sarth = "OS", sartharion = "OS",
    eoe = "EoE", malygos = "EoE", maly = "EoE",
    ony = "Onyxia", onyxia = "Onyxia",
    weekly = "Weekly",
    kara = "Kara", karazhan = "Kara", za = "ZA", ssc = "SSC", tk = "TK",
    hyjal = "Hyjal", bt = "BT", swp = "SWP", sunwell = "SWP",
    mc = "MC", bwl = "BWL", aq = "AQ", zg = "ZG",
}

-- Order of the tabs. A raid added above needs its name here to get a tab.
ns.RAID_ORDER = {
    "ICC", "RS", "TOC", "VOA", "Ulduar", "Naxx", "OS", "EoE", "Onyxia", "Weekly",
    "Kara", "ZA", "SSC", "TK", "Hyjal", "BT", "SWP", "MC", "BWL", "AQ", "ZG",
}

function ns.RaidOfWord(word)
    return RAIDS[word]
end

function ns.IsRaidWord(word)
    return RAIDS[word] ~= nil
end

-- A post needs at least one of these.
local WANTED = {
    lfm = true, lf = true, need = true, needs = true, needed = true,
    looking = true, forming = true,
}

-- Sellers and guild recruitment are always skipped.
local BLOCKED = {
    wts = true, wtb = true, wtt = true, selling = true,
    wtsell = true, wtsel = true, wtselling = true, wtss = true, wtbuy = true, wtbuying = true, wtbb = true,
    recruiting = true, recruits = true, recruitment = true,
}

-- Players looking for a group; skipped unless the post also says LFM.
local SEEKER = { lfg = true, lfr = true }

local HEROIC = { hc = true, h = true, hm = true, heroic = true }

-- Text without colour codes, item/achievement links, textures or raid icons.
function ns.CleanText(msg)
    msg = msg:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    msg = msg:gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", "")
    msg = msg:gsub("{[^{}]*}", ""):gsub("|", "")
    msg = msg:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    return msg
end

local function Tokenize(text)
    text = text:lower()
    text = text:gsub("%d+%s*/%s*12", " ")          -- boss progress, "11/12"
    text = select(2, ns.FindGear(text))            -- gearscore, "5.25k"
    text = text:gsub("(%a)(%d)", "%1 %2"):gsub("(%d)(%a)", "%1 %2")
    local tokens = {}
    for token in text:gmatch("%w+") do
        tokens[#tokens + 1] = token
    end
    return tokens
end

-- "LOD", Light of Dawn: the whole of ICC 25 heroic. Returns nil when the word
-- only asks for the achievement: "ICC 25, link LOD", "LOD achiev required".
local ASKS_BEFORE = { link = true, have = true, having = true, with = true, w = true }
local function IsLodRun(tokens)
    for i, token in ipairs(tokens) do
        local after = tokens[i + 1] or ""
        if token == "lod" and not ASKS_BEFORE[tokens[i - 1] or ""]
            and not after:find("^ac[hi]") and not after:find("^arch") and not after:find("^req") then
            return true
        end
    end
end

local function FindRaid(tokens)
    for i, token in ipairs(tokens) do
        local raid = RAIDS[token]
        local prev, after = tokens[i - 1], tokens[i + 1]
        -- "MS > OS" is a loot rule, not Obsidian Sanctum
        if token == "os" and (prev == "ms" or after == "ms") then
            raid = nil
        end
        -- "TOC 5" is the dungeon
        if raid == "TOC" and after == "5" then raid = nil end
        if raid then return raid, i end
    end
end

local function IsSize(tokens, i)
    local token = tokens[i]
    return token == "10" or token == "25"
end

local function FindSize(tokens, raidIndex)
    -- The number right next to the raid name wins: "ICC 25", then "25 ICC"
    if IsSize(tokens, raidIndex + 1) then return raidIndex + 1 end
    if IsSize(tokens, raidIndex - 1) then return raidIndex - 1 end
    for i = raidIndex + 2, #tokens do
        if IsSize(tokens, i) then return i end
    end
    for i = 1, raidIndex - 2 do
        if IsSize(tokens, i) then return i end
    end
end

-- Returns a label such as "ICC 25 HC", or nil if this is not a raid LFM.
function ns.ParseLFM(msg)
    -- Link names like [The Frozen Throne (25 player)] would confuse the raid
    -- size, so look at the typed text first and only then at the links.
    local clean = ns.CleanText(msg)
    local typed = ns.CleanText((msg:gsub("|H.-|h.-|h", " "))):lower()
    typed = Tokenize((typed:gsub("light of the dawn", "lod"):gsub("light of dawn", "lod")))
    local all = Tokenize(clean)

    local has = {}
    for _, token in ipairs(typed) do
        if BLOCKED[token] then return nil end
        has[token] = true
    end
    local wanted, seeker = false, false
    for token in pairs(has) do
        if WANTED[token] then wanted = true end
        if SEEKER[token] then seeker = true end
    end
    if not wanted or (seeker and not has.lfm) then return nil end

    local tokens = typed
    local raid, index = FindRaid(tokens)
    local lod = IsLodRun(tokens)
    if not raid and lod then return "ICC 25 HC", clean end
    if not raid then
        -- [Sartharion Must Die!] and friends are the weekly raid quest
        if clean:lower():find("must die") then return "Weekly", clean end
        tokens = all
        raid, index = FindRaid(tokens)
    end
    if not raid then return nil end

    local label = raid
    local sizeIndex = FindSize(tokens, index)
    if sizeIndex then
        label = label .. " " .. tokens[sizeIndex]
        local after = tokens[sizeIndex + 1]
        if after == "man" or after == "m" then after = tokens[sizeIndex + 2] end
        if HEROIC[after] then label = label .. " HC" end
    end
    if lod and (label == "ICC" or label == "ICC 25") and not has.nm then label = "ICC 25 HC" end
    return label, clean
end
