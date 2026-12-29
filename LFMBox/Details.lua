-- Reads what a raid post asks for: roles, classes, specs, gearscore, reserves.
-- All words are lower case. Add your server's slang to the tables below.
local ADDON, ns = ...

local function Words(target, list, value)
    for word in list:gmatch("%S+") do target[word] = value end
end

---------------------------------------------------------------------------
-- Word lists
---------------------------------------------------------------------------
local ROLE_ORDER = { "Tank", "Healer", "DPS", "Melee", "Ranged" }

local ROLES = {}
Words(ROLES, "tank tanks mt ot tanque tanques", "Tank")
Words(ROLES, "heal heals healer healers healz heala", "Healer")
Words(ROLES, "dps dpss dd dds dmg damage", "DPS")
Words(ROLES, "melee melees meele mele mdps mdd", "Melee")
Words(ROLES, "ranged range ranges rdps rdd caster casters", "Ranged")

local CLASSES = {}
Words(CLASSES, "paladin paladins pala palas pally pallys pal", "PALADIN")
Words(CLASSES, "warrior warriors warr war", "WARRIOR")
Words(CLASSES, "dk dks deathknight", "DEATHKNIGHT")
Words(CLASSES, "druid druids dudu drood", "DRUID")
Words(CLASSES, "shaman shamans sham shammy shamy", "SHAMAN")
Words(CLASSES, "priest priests", "PRIEST")
Words(CLASSES, "rogue rogues rog rouge", "ROGUE")
Words(CLASSES, "hunter hunters hunt hunta", "HUNTER")
Words(CLASSES, "mage mages", "MAGE")
Words(CLASSES, "warlock warlocks lock locks wl", "WARLOCK")

local CLASS_NAMES = {
    PALADIN = "Paladin", WARRIOR = "Warrior", DEATHKNIGHT = "DK",
    DRUID = "Druid", SHAMAN = "Shaman", PRIEST = "Priest", ROGUE = "Rogue",
    HUNTER = "Hunter", MAGE = "Mage", WARLOCK = "Warlock",
}

-- Classes that can only do one job
local CLASS_ROLES = {
    ROGUE = "Melee", HUNTER = "Ranged", MAGE = "Ranged", WARLOCK = "Ranged",
}

-- "pala dps" can only be melee, "priest dps" only ranged.
-- Druids and shamans can be both, so they stay under DPS.
local DPS_ROLES = {
    PALADIN = "Melee", WARRIOR = "Melee", DEATHKNIGHT = "Melee", PRIEST = "Ranged",
}

-- Words that name class and spec by themselves
local SPECS = {}
local function Spec(list, name, class, role)
    Words(SPECS, list, { name = name, class = class, role = role })
end
Spec("ppala ppal ppally protpala", "Prot Paladin", "PALADIN", "Tank")
Spec("hpala hpal hpally holypala", "Holy Paladin", "PALADIN", "Healer")
Spec("ret retri retribution rpala rpally retpala", "Ret Paladin", "PALADIN", "Melee")
Spec("pwar pwarr protwar protwarr", "Prot Warrior", "WARRIOR", "Tank")
Spec("fwar fwarr fury furywar", "Fury Warrior", "WARRIOR", "Melee")
Spec("awar awarr arms", "Arms Warrior", "WARRIOR", "Melee")
Spec("bdk blooddk", "Blood DK", "DEATHKNIGHT", "Tank")
Spec("fdk frostdk", "Frost DK", "DEATHKNIGHT", "Melee")
Spec("uh uhdk udk unholy uholy", "Unholy DK", "DEATHKNIGHT", "Melee")
Spec("bear", "Bear Druid", "DRUID", "Tank")
Spec("rdruid rdudu rdru tree", "Resto Druid", "DRUID", "Healer")
Spec("cat cats feral ferals", "Feral Druid", "DRUID", "Melee")
Spec("boomie boomies bommie bommy bomie bomi boomy boomkin boomkins moonkin oomkin balance owl",
    "Balance Druid", "DRUID", "Ranged")
Spec("rsham rham rshaman rshammy rsha", "Resto Shaman", "SHAMAN", "Healer")
Spec("enh enha enhance enhancement", "Enh Shaman", "SHAMAN", "Melee")
Spec("ele elem elemental esham", "Ele Shaman", "SHAMAN", "Ranged")
Spec("disco disc discipline dpriest", "Disc Priest", "PRIEST", "Healer")
Spec("hpriest", "Holy Priest", "PRIEST", "Healer")
Spec("sp spriest spri", "Shadow Priest", "PRIEST", "Ranged")
Spec("crog crogue", "Combat Rogue", "ROGUE", "Melee")
Spec("muti mutilate mutirogue", "Mutilate Rogue", "ROGUE", "Melee")
Spec("dlock demo demolock demonology", "Demo Warlock", "WARLOCK", "Ranged")
Spec("alock affli affliction afflilock", "Affli Warlock", "WARLOCK", "Ranged")
Spec("destro destrolock destruction", "Destro Warlock", "WARLOCK", "Ranged")
Spec("amage", "Arcane Mage", "MAGE", "Ranged")
Spec("fmage", "Fire Mage", "MAGE", "Ranged")

-- Words that only make sense together with a class: "holy pala", "dk blood"
local PAIRS = {
    prot = { PALADIN = SPECS.ppala, WARRIOR = SPECS.pwar },
    holy = { PALADIN = SPECS.hpala, PRIEST = SPECS.hpriest },
    resto = { SHAMAN = SPECS.rsham, DRUID = SPECS.rdruid },
    blood = { DEATHKNIGHT = SPECS.bdk },
    frost = { DEATHKNIGHT = SPECS.fdk,
        MAGE = { name = "Frost Mage", class = "MAGE", role = "Ranged" } },
    shadow = { PRIEST = SPECS.sp },
    combat = { ROGUE = SPECS.crog },
    arcane = { MAGE = SPECS.amage },
    fire = { MAGE = SPECS.fmage },
    mm = { HUNTER = { name = "MM Hunter", class = "HUNTER", role = "Ranged" } },
    surv = { HUNTER = { name = "Surv Hunter", class = "HUNTER", role = "Ranged" } },
}
-- ...and what they mean when no class is given
local LONE = {
    prot = { name = "Prot", role = "Tank" },
    holy = { name = "Holy", role = "Healer" },
    resto = { name = "Resto", role = "Healer" },
}

local ITEMS = {}
Words(ITEMS, "sfs shadowfrost shard shards", { "SFS" })
Words(ITEMS, "boe boes", { "BoE" })
Words(ITEMS, "primo primos primordial primordials saronite saronites p", { "Primo" })
Words(ITEMS, "bp", { "BoE", "Primo" })       -- also "B.P", "B+P", "B-P"
Words(ITEMS, "dbw", { "DBW" })
Words(ITEMS, "dfo", { "DFO" })
Words(ITEMS, "sts", { "STS" })
Words(ITEMS, "cts", { "CTS" })
Words(ITEMS, "pnl phylactery", { "Phylactery" })
Words(ITEMS, "dv", { "DV" })
Words(ITEMS, "solace", { "Solace" })
Words(ITEMS, "bryntroll", { "Bryntroll" })
Words(ITEMS, "glorenzelf", { "Glorenzelf" })
Words(ITEMS, "invincible", { "Invincible" })
Words(ITEMS, "mount mounts", { "Mount" })
Words(ITEMS, "orb orbs", { "Orbs" })
Words(ITEMS, "pattern patterns recipe recipes", { "Patterns" })
Words(ITEMS, "fragment fragments frag frags", { "Fragments" })
Words(ITEMS, "token tokens mark marks", { "Tokens" })

local RESERVED = {}
Words(RESERVED, "res ress rez rezz resed ressed resd reserv reserve reserved reserves hr", true)
local NOTHING = {}
Words(NOTHING, "nothing noting nothin none no not zero 0", true)
-- May stand between items: "SFS and BoE are res"
local GLUE = {}
Words(GLUE, "and n s x all both are is only the 1 2 3 4 5", true)
-- May stand between a number and a role: "1 random dps"
local FILLER = {}
Words(FILLER, "random rnd more x good geared", true)

---------------------------------------------------------------------------
-- Gearscore
---------------------------------------------------------------------------
local GEAR_PATTERNS = {
    "()%f[%d]([3-7])[%.,](%d%d?)%f[%D]()",   -- 6.1  5,85
    "()%f[%d]([3-7])k(%d%d?)%f[%D]()",       -- 5k8
    "()%f[%d]([3-7])(%d%d%d)%f[%D]()",       -- 6100
    "()%f[%d]([3-7])(%s?)k%f[%W]()",         -- 6k
}

local function MentionsGear(text)
    return text:find("gs") or text:find("gear") or text:find("score")
end

-- Returns the gearscore text ("6.1") and the message without those numbers,
-- so that they are not mistaken for player counts or raid sizes.
function ns.FindGear(text)
    local best
    for _, pattern in ipairs(GEAR_PATTERNS) do
        text = text:gsub(pattern, function(from, whole, part, to)
            local after = text:sub(to)
            local isGold = after:find("^k?%s*g%f[%W]") or after:find("^k?%s*gold")
            local isDps = after:find("^k%s*%+?%s*dps")
                or (text:sub(to - 1, to - 1) == "k" and after:find("^%s*%+?%s*dps"))
            if not isGold then
                local near = MentionsGear(text:sub(math.max(1, from - 9), from - 1))
                    or MentionsGear(after:sub(1, 9))
                if near or not isDps then
                    local rank = near and 0 or 1
                    if not best or rank < best.rank
                        or (rank == best.rank and from < best.from) then
                        local value = tonumber(whole .. "." .. (part:match("%d+") or "0"))
                        best = { rank = rank, from = from,
                            text = (("%.2f"):format(value):gsub("0$", "")) }
                    end
                end
            end
            return (" "):rep(to - from)      -- keep positions unchanged
        end)
    end
    return best and best.text, text
end

---------------------------------------------------------------------------
-- Tokens
---------------------------------------------------------------------------
-- Returns the words, and for each word the characters in front of it.
local function Split(text)
    text = text:gsub("(%a)(%d)", "%1 %2"):gsub("(%d)(%a)", "%1 %2")
    local tokens, gaps, last = {}, {}, 1
    for from, word, to in text:gmatch("()(%w+)()") do
        tokens[#tokens + 1] = word
        gaps[#gaps + 1] = text:sub(last, from - 1)
        last = to
    end
    return tokens, gaps
end

---------------------------------------------------------------------------
-- Reserved items
---------------------------------------------------------------------------
local function FindReserved(tokens, items)
    local list, seen, nothing = {}, {}, false

    local function Collect(from, step)
        local found, i = {}, from
        while tokens[i] and (items[tokens[i]] or GLUE[tokens[i]]) do
            if items[tokens[i]] and tokens[i + 1] ~= "free" then
                table.insert(found, step < 0 and 1 or #found + 1, items[tokens[i]])
            end
            i = i + step
        end
        return found
    end

    for i, token in ipairs(tokens) do
        if RESERVED[token] then
            if NOTHING[tokens[i - 1]] or NOTHING[tokens[i + 1]] then
                nothing = true
            else
                local found = Collect(i - 1, -1)              -- "SFS + BoE res"
                if #found == 0 then found = Collect(i + 1, 1) end   -- "res: SFS"
                for _, names in ipairs(found) do
                    for _, name in ipairs(names) do
                        if not seen[name] then
                            seen[name] = true
                            list[#list + 1] = name
                        end
                    end
                end
            end
        end
    end
    if #list == 0 and nothing then list[1] = "Nothing" end
    return list
end

---------------------------------------------------------------------------
-- Roles, classes and specs
---------------------------------------------------------------------------
local function IsSpecWord(word)
    return CLASSES[word] or SPECS[word] or PAIRS[word]
end

local function FindNeeds(tokens, gaps, first)
    local groups, found = {}, false

    local function Group(role)
        groups[role] = groups[role] or { role = role, specs = {} }
        found = true
        return groups[role]
    end

    local function CountBefore(i)
        local j = i - 1
        while j >= first and FILLER[tokens[j]] do j = j - 1 end
        if j < first then return end
        local number = tonumber(tokens[j])
        -- "ICC 10 dps": that 10 is the raid size
        if number and number >= 1 and number <= 20
            and not ns.IsRaidWord(tokens[j - 1]) then
            return number
        end
    end

    local function Joined(i)   -- only spaces between this word and the previous
        return gaps[i] and not gaps[i]:find("%S")
    end

    local listRole   -- set inside "Healer (...)"
    local i = first
    while i <= #tokens do
        local token, start = tokens[i], i
        if gaps[i]:find("%)") then listRole = nil end
        if gaps[i]:find("%(") then listRole = ROLES[tokens[i - 1]] end

        local negated = tokens[i - 1] == "no" or tokens[i - 1] == "not"
        local class, spec = CLASSES[token], SPECS[token]
        local nextToken = Joined(i + 1) and tokens[i + 1]

        if PAIRS[token] then
            spec = PAIRS[token][CLASSES[nextToken or ""] or ""]
            if spec then i = i + 1 else spec = LONE[token] end
        elseif spec then
            -- "unholy dk": the class word adds nothing
            if nextToken and CLASSES[nextToken] == spec.class then i = i + 1 end
            -- "disc mandatory" is Discord
            if token == "disc" and (nextToken == "mandatory" or nextToken == "required"
                or nextToken == "req") then spec = nil end
        elseif class then
            if nextToken and PAIRS[nextToken] and PAIRS[nextToken][class]
                and not (Joined(i + 2) and CLASSES[tokens[i + 2]]) then
                spec = PAIRS[nextToken][class]         -- "pala prot"
                i = i + 1
            elseif nextToken and SPECS[nextToken] and SPECS[nextToken].class == class then
                spec = SPECS[nextToken]                -- "dk unholy"
                i = i + 1
            else
                local role = CLASS_ROLES[class] or (nextToken and ROLES[nextToken]) or listRole
                if role == "DPS" then role = DPS_ROLES[class] or role end
                spec = { name = CLASS_NAMES[class], class = class, role = role }
            end
        end

        if negated then
            -- "no dk": not wanted
        elseif spec then
            local group = Group(spec.role or "Any")
            local known
            for _, other in ipairs(group.specs) do
                if other.name == spec.name then known = true end
            end
            if not known then
                table.insert(group.specs,
                    { name = spec.name, class = spec.class, count = CountBefore(start) })
            end
        elseif ROLES[token] then
            local group = Group(ROLES[token])
            group.count = group.count or CountBefore(i)
            -- "Dps (Ret, Hunter)" and "pala dps" say which dps is wanted;
            -- a plain "dps" means any.
            local before, after = tokens[i - 1], tokens[i + 1]
            local listed = after and IsSpecWord(after) and not gaps[i + 1]:find("[,/+&]")
            local described = before and IsSpecWord(before) and Joined(i)
            if not listed and not described then group.any = true end
        elseif token == "all" and i > 1 and (tokens[i - 1] == "need" or tokens[i - 1] == "lf") then
            groups.all, found = true, true
        end
        i = i + 1
    end
    if not found then return end

    -- The specs of "3 Dps (Ret, Hunter)" are listed under Melee and Ranged,
    -- so DPS itself only stays for its number, or when any dps will do.
    local dps = groups.DPS
    if dps and #dps.specs == 0 and not dps.any and (groups.Melee or groups.Ranged) then
        if dps.count then dps.total = true else groups.DPS = nil end
    end

    local list = {}
    if groups.all and not next(groups, next(groups)) then
        list[1] = { role = "All roles", specs = {} }
    end
    for _, role in ipairs(ROLE_ORDER) do list[#list + 1] = groups[role] end
    if groups.Any then
        groups.Any.role = nil
        list[#list + 1] = groups.Any
    end
    return list
end

---------------------------------------------------------------------------
-- Returns { needs = {...}, gear = "6.1" or nil, reserved = {...} }
---------------------------------------------------------------------------
function ns.ParseDetails(msg)
    local items = setmetatable({}, { __index = ITEMS })
    local links = 0
    -- Linked items become one made-up word each, so "[Item] res" works.
    local text = msg:gsub("|Hitem:.-|h%[?(.-)%]?|h", function(name)
        links = links + 1
        if links > 26 then return " " end
        local word = "zzlink" .. string.char(96 + links)
        items[word] = { name }
        return " " .. word .. " "
    end)
    text = ns.CleanText((text:gsub("|H.-|h.-|h", " "))):lower()
    -- "8/12" bosses done, "18/25" players: neither is a player count
    text = text:gsub("%d+%s*/%s*(%d+)", function(total)
        if total == "10" or total == "12" or total == "25" then return " " end
    end)
    -- "demo/retry" means ret; a lone "retry" is just the word
    text = text:gsub("/%s*retry%f[%W]", "/ret"):gsub("%f[%w]retry%s*/", "ret/")
    text = text:gsub("%f[%w]b%s*[%.%+%-/&]%s*p%f[%W]", "bp")

    local gear
    gear, text = ns.FindGear(text)
    local tokens, gaps = Split(text)

    local first
    for i, token in ipairs(tokens) do
        if token == "need" or token == "needs" then first = i break end
    end
    local needs = first and FindNeeds(tokens, gaps, first)
    if not needs then needs = FindNeeds(tokens, gaps, 1) end

    return { needs = needs or {}, gear = gear, reserved = FindReserved(tokens, items) }
end
