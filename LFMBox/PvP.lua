local ADDON, ns = ...

---------------------------------------------------------------------------
-- Arena and battleground posts
---------------------------------------------------------------------------
local BATTLEGROUNDS = { wsg = "WSG", warsong = "WSG", eots = "EotS", sota = "SotA", ioc = "IoC",
    wg = "WG", wintergrasp = "WG", wintersgrasp = "WG", arathi = "AB", alterac = "AV",
    strand = "SotA", conquest = "IoC", rbg = "BG", rbgs = "BG", premades = "BG",
    bg = "BG", bgs = "BG", battleground = "BG", battlegrounds = "BG", premade = "BG" }
-- Short names that only count next to another battleground word or after "LFM"
local SHORT = { ab = "AB", av = "AV" }
-- Words that also show up in normal chat: only with "LFM" or a word like "partner"
local LOOSE = { pvp = "PvP", wpvp = "World PvP", honor = "Honor", honour = "Honor", hk = "Honor", hks = "Honor",
    duel = "Duels", duels = "Duels", dueling = "Duels", gurubashi = "Gurubashi", twink = "PvP", twinks = "PvP",
    skirmish = "Arena", skirmishes = "Arena", gladiator = "Arena", glad = "Arena", fth = "City raid", fta = "City raid" }
-- Clearly after players. "need" alone is not: "need arena points"
local SEEKS = { lf = true, lfm = true, lfg = true, looking = true, anyone = true, any1 = true, anybody = true,
    partner = true, partners = true, mate = true, mates = true, more = true, players = true, ppl = true, team = true }
local GROUP = { partner = true, partners = true, mate = true, mates = true, team = true, group = true, grp = true }
local WANTED = { lf = true, lfm = true, lfg = true, looking = true, need = true, needs = true,
    anyone = true, any1 = true, anybody = true, partner = true, partners = true, mate = true }
local PARTNER = { partner = true, partners = true, mate = true, team = true, arena = true, rating = true, mmr = true }

-- "2v2", "3x3", "3vs3" -> "2v2"; "3s partner" -> "3v3"
local function Bracket(text)
    local a, b = text:match("%f[%w]([1235])%s*vs?%s*([1235])%f[%W]")
    if not a then a, b = text:match("%f[%w]([1235])x([1235])%f[%W]") end
    if a and a == b then return a .. "v" .. a end
end

local PHRASES = { ["eye of the storm"] = " eots ", ["isle of conquest"] = " ioc ", ["world pvp"] = " wpvp ",
    ["for the horde"] = " fth ", ["for the alliance"] = " fta ", ["solo queue"] = " arena ", ["soloq"] = " arena ", ["looking at"] = " " }

local function FindRating(text)
    for _, word in ipairs({ "rating", "rated", "mmr", "cr", "exp", "xp", "experience" }) do
        local number = text:match("%f[%w](%d%d%d%d)%s*%+?%s*" .. word .. "%f[%W]")
            or text:match("%f[%w](%d[%.,]?%d?k%d?)%s*%+?%s*" .. word .. "%f[%W]")
            or text:match("%f[%a]" .. word .. "%s*:?%s*(%d%d%d%d)%f[%D]")
        if number then return number .. "+ rating" end
    end
end

-- Returns a label such as "2v2" or "WSG" and the rating, or nil.
function ns.ParsePvP(msg)
    local text = ns.CleanText((msg:gsub("|H.-|h.-|h", " "))):lower()
    for phrase, word in pairs(PHRASES) do text = text:gsub(phrase, word) end
    local wanted, partner, arena, ground, short, lfm = false, false, false, nil, nil, false
    local seeks, group, loose = false, false, nil
    for word in text:gmatch("%w+") do
        if WANTED[word] or word:find("^lf%d+m$") then wanted = true end
        if PARTNER[word] then partner = true end
        if word == "arena" or word == "arenas" then arena = true end
        if word == "lfm" or word:find("^lf%d+m$") then lfm = true end
        if SEEKS[word] or lfm then seeks = true end
        if GROUP[word] then group = true end
        if LOOSE[word] and (not loose or loose == "PvP") then loose = LOOSE[word] end
        local name = BATTLEGROUNDS[word]
        if name and (not ground or ground == "BG") then ground = name end
        short = short or SHORT[word]
    end
    if not wanted then return end
    local label = Bracket(text)
    if not label and partner then
        local size = text:match("%f[%w]([235])s%f[%W]")
        label = size and size .. "v" .. size
    end
    if not label and not seeks then return end
    if not label and arena then label = "Arena" end
    if not label and short and (lfm or ground) then label = short end
    label = label or ground or ((lfm or group) and loose) or nil
    if label then return label, FindRating(text) end
end

-- "Resto druid LF 2v2 partner": the druid is the one who posts, so only the
-- words after LF say who is wanted.
function ns.PvPDetails(msg)
    local lower = msg:lower()
    local from
    for _, pattern in ipairs({ "%f[%w]lf%d*[mg]?%f[%W]", "%f[%w]looking%f[%W]", "%f[%w]needs?%f[%W]" }) do
        local at = lower:find(pattern)
        if at and (not from or at < from) then from = at end
    end
    local wanted = from and msg:sub(from) or ""
    -- The numbers in "3v3", "2200 rating" and "10 games" do not count players
    wanted = wanted:gsub("%d%s*[vVxX][sS]?%s*%d", " , "):gsub("%d%d%d%d", " , "):gsub("%d+%s*[gG]ames?", " , ")
    local details = ns.ParseDetails(wanted)
    details.reserved = {}
    return details
end
