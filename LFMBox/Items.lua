local ADDON, ns = ...

---------------------------------------------------------------------------
-- Items and prices in WTS / WTB posts
---------------------------------------------------------------------------
local UNITS = { stack = "stack", stacks = "stack", stk = "stack", st = "stack",
    each = "each", ea = "each", pc = "each", piece = "each" }
local CURRENCY = { g = "gold", gold = "gold", golds = "gold", coin = "coins", coins = "coins",
    koin = "coins", koina = "coins", koins = "coins" }
local EDGE_WORDS = { wtsell = true, wtsel = true, wtselling = true, wtss = true, wtbuy = true, wtbuying = true, wtbb = true,
    wts = true, wtb = true, buying = true, selling = true,
    prodajem = true, kupujem = true, vendo = true, compro = true, ["and"] = true,
    ["or"] = true, ["for"] = true, at = true, paying = true, pay = true, price = true, only = true,
    also = true, all = true, each = true, me = true, w = true, cod = true, stack = true, per = true,
    max = true, min = true, maximum = true, minimum = true, offer = true, offers = true, budget = true,
    about = true, around = true, up = true, to = true, have = true, my = true, is = true }

-- Finds the first price: "40g/stack", "1.1k g each", "9k", "250-324 coins".
-- Returns where it starts and ends, and the text to show.
local function FindPrice(text)
    local lower, init = text:lower(), 1
    while true do
        local from, to, number = lower:find("%f[%w](%d[%d%.,]*%-?%d*k?)", init)
        if not from then return end
        number = number:gsub("[%.,]$", "")
        to = from + #number - 1
        local kilo = number:find("k$")
        local space, word, after = lower:match("^(%s*)(%a+)()", to + 1)
        local currency = word and CURRENCY[word]
        if word == "k" then                          -- "11 k g"
            number, kilo, to = number .. "k", true, after - 1
            space, word, after = lower:match("^(%s*)(%a+)()", to + 1)
            currency = word and CURRENCY[word]
        end
        if currency then to = after - 1 end
        if currency or (kilo and word ~= "gs") then
            local result = number .. " " .. (currency or "gold")
            -- "/stack", "per stack", "each"
            local unit, unitEnd = lower:match("^%s*/?%s*(%a+)()", to + 1)
            if unit == "per" then unit, unitEnd = lower:match("^%s*(%a+)()", unitEnd) end
            if unit and UNITS[unit] then
                to = unitEnd - 1
                result = result .. (UNITS[unit] == "each" and " each" or " / " .. UNITS[unit])
            end
            return from, to, result
        end
        init = to + 1
    end
end

-- "x5", "5x", "30Stack", "(20 stacks)"
local function FindAmount(text)
    local lower = text:lower()
    local number = lower:match("^[%s%(]*x%s*(%d+)%f[%W]")
    if number then return "x" .. number end
    number = lower:match("^[%s%(]*(%d+)%s*x?%s*stacks?%f[%A]")
    if number then return number .. (number == "1" and " stack" or " stacks") end
end

-- The name ends at these: "Warrior via warmane trade only", "rooster /w me"
local STOP_WORDS = { via = true, with = true, on = true, ["in"] = true, pst = true, whisper = true,
    w = true, ["for"] = true, at = true, only = true, max = true, min = true, offer = true,
    offers = true, cod = true, me = true, pay = true, paying = true, price = true }
local SKIP_WORDS = { cheap = true, some = true, any = true, a = true, an = true, the = true }

local function IsEdge(word)
    return EDGE_WORDS[word:lower()] or SKIP_WORDS[word:lower()] or not word:find("%a")
end

-- Cuts a piece of text down to the name of what is traded, or nil
local function CleanName(part, limit)
    local words = {}
    for word in part:gmatch("%S+") do
        local lower = word:lower()
        local stop = STOP_WORDS[lower] or lower:find("^/?w/") or lower == "/w"
        if #words > 0 or not IsEdge(word) then
            if stop then break end
            words[#words + 1] = word
        elseif stop and lower ~= "for" and not EDGE_WORDS[lower] then
            break
        end
    end
    while limit and #words > limit do table.remove(words) end
    while #words > 0 and IsEdge(words[#words]) do table.remove(words) end
    local name = table.concat(words, " ")
    if #words >= 1 and #words <= 6 and #name >= 3 and #name <= 40 then return name end
end

-- The name in front of a price, when an item was typed instead of linked
local function TypedName(text)
    return CleanName(text:match("([^,;/|&%+%(%)!%[%]]+)$") or "")
end

-- What a post without links is about: the words after WTS or WTB
local function Subject(text)
    local lower, from = text:lower(), nil
    for _, word in ipairs({ "wts", "wtb", "wtsell", "wtsel", "wtselling", "wtss", "wtbuy", "wtbuying", "wtbb", "selling", "buying", "prodajem", "kupujem", "vendo", "compro" }) do
        local _, to = lower:find("%f[%a]" .. word .. "%f[%A]")
        if to and (not from or to < from) then from = to end
    end
    if not from then return end
    local rest = text:sub(from + 1):gsub("^[%s:%-]+", "")
    local stop = #rest + 1
    for _, pattern in ipairs({ "[%(%)%[%]!%?,;:|%+~%*]", "%.%s", "%.$", "%s%-+%s", "%s[%-=]+>" }) do
        stop = math.min(stop, rest:find(pattern) or stop)
    end
    stop = math.min(stop, FindPrice(rest) or stop)
    local after = rest:sub(stop):lower()
    local amount = after:match("^%s*%(?%s*x%s*(%d+)%f[%W]") or after:match("^%s*%(?%s*(%d+)%s*x%f[%W]")
    return CleanName(rest:sub(1, stop - 1), 6), amount and "x" .. amount
end

-- "[Battered Hilt]" typed by hand is treated like a link. When the same item is
-- also linked in the post, it becomes that link.
local function MarkTypedItems(msg)
    local links, byName = {}, {}
    local function Keep(link, name)
        links[#links + 1] = link
        byName[name:lower()] = byName[name:lower()] or link
        return "\1" .. #links .. "\2"
    end
    msg = msg:gsub("(|c%x%x%x%x%x%x%x%x|H.-|h(.-)|h|r)", Keep):gsub("(|H.-|h(.-)|h)", Keep)
    msg = msg:gsub("%[([^%[%]\1\2|]+)%]", function(name)
        local link = byName["[" .. name:lower() .. "]"]
        if link then return link end
        if name:find("%a%a%a") and not name:find("/") and not name:lower():find("discord") then
            return "|Htyped:" .. name .. "|h[" .. name .. "]|h"
        end
    end)
    return (msg:gsub("\1(%d+)\2", function(index) return links[tonumber(index)] end))
end

local function IsJoiner(text)      -- nothing but "," "+" "and" between two links
    return not text:lower():gsub("%f[%a]and%f[%A]", ""):gsub("%f[%a]or%f[%A]", ""):find("%w")
end

-- Returns a list of { name, link, color, id, amount, price }, and a price that
-- belongs to the whole post ("[A] [B] [C] 5k").
function ns.ParseItems(msg)
    msg = MarkTypedItems((msg:gsub("{[^{}]*}", " "):gsub("|T.-|t", " ")))
    -- Cut the message into links and the text that follows each of them
    local parts, init = { { text = "" } }, 1
    while true do
        local from, to, link, name = msg:find("|H(.-)|h(.-)|h", init)
        if not from then break end
        local before = msg:sub(init, from - 1)
        local color = before:match("|c%x%x(%x%x%x%x%x%x)$")
        parts[#parts].text = before:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        parts[#parts + 1] = { link = link, name = name, color = color }
        init = to + 1
    end
    parts[#parts].text = msg:sub(init):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")

    local items, byLink, run, total = {}, {}, {}, nil
    local loose, looseCount = nil, 0      -- prices without an item name in front
    local function Typed(text)
        local gold        -- "31.5k gold for 11 coins": the gold is what is sold
        while true do
            local from, to, price = FindPrice(text)
            if not from then return end
            local name = TypedName(text:sub(1, from - 1))
            if name then
                items[#items + 1] = { name = name, price = price }
            elseif gold and price:find("coins") then
                items[#items + 1] = { name = gold, price = price }
                looseCount = looseCount - 1
            else
                loose, looseCount = price, looseCount + 1
            end
            gold = not name and price:find("gold$") and price or nil
            text = text:sub(to + 1)
        end
    end

    for index, part in ipairs(parts) do
        local text = part.text
        if part.link then
            local item = byLink[part.link]
            if not item then
                item = { name = part.name, link = part.link, color = part.color,
                    id = tonumber(part.link:match("^item:(%d+)")) }
                item.full = "|cff" .. (part.color or "ffffff") .. "|H" .. part.link .. "|h" .. part.name .. "|h|r"
                byLink[part.link] = item
                items[#items + 1] = item
                run[#run + 1] = item
            end
            item.amount = item.amount or FindAmount(text)
            local from, to, price = FindPrice(text)
            -- The price has to follow the item, not another typed item
            if from and not TypedName((text:sub(1, from - 1):gsub("^[%s%(]*x?%s*%d*%s*x?%s*[Ss]?t?a?c?k?s?", ""))) then
                if #run == 1 or price:find("each$") or price:find("stack$") then
                    for _, other in ipairs(run) do other.price = other.price or price end
                else
                    total = price
                end
                text, run = text:sub(to + 1), {}
            elseif not (parts[index + 1] and IsJoiner(text)) then
                run = {}
            end
        end
        -- "5x [Item]" / "x5 [Item]"
        local nextPart = parts[index + 1]
        if nextPart then
            local lead = text:lower():match("%f[%w](%d+)%s*x%s*$") or text:lower():match("%f[%w]x%s*(%d+)%s*$")
            if lead and not (part.link and items[#items].amount) then nextPart.lead = "x" .. lead end
        end
        if part.lead and part.link then byLink[part.link].amount = part.lead end
        Typed(text)
    end
    for _, item in ipairs(items) do
        if item.link and item.link:find("^typed:") then item.link, item.full, item.color = nil, nil, nil end
    end
    if #items == 0 then
        local price = looseCount == 1 and loose or nil
        local name, amount = Subject(parts[1].text)
        if name then
            items[1] = { name = name, amount = amount, price = price }
        elseif price and price:find("coins$") then
            items[1] = { name = price }      -- "WTS 212 coins": the coins are the goods
        else
            total = price
        end
    end
    return items, total
end
