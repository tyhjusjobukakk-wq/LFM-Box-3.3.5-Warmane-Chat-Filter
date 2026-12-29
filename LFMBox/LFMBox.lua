local ADDON, ns = ...

local EXPIRE_SECONDS = 300   -- remove a post 5 minutes after it was last seen
local HIGHLIGHT_SECONDS = 6  -- how long new/changed posts stay highlighted
local TEXT_LINE = 12         -- height of one line of the message
local NAME_LINE = 18         -- height of the name / raid / gearscore line
local NEED_LINE = 19         -- height of one line of role marks
local MARK_SIZE = 17
local CARD_PADDING = 6
local CARD_GAP = 4
local TEXT_LEFT = 12
local TAB_HEIGHT = 20
local MIN_WIDTH, MIN_HEIGHT = 500, 316
local LIST_LEFT = 94         -- the list starts right of the category tabs
local NAME_WIDTH = 130       -- room for "/w Name"
local SCROLL_STEP = 60
local BOX_SECONDS = 10       -- how long the floating box shows each post
local BOX_WIDTH = 400        -- the floating box
local BOX_ALPHA = 0.60       -- its background: 0 = invisible, 1 = solid

local db
local posts = {}   -- [player name, or "WTS:" .. player name] = post, see ReadPost
local sorted = {}  -- the same posts, newest first
local shown = {}   -- the part of sorted that belongs to the selected tab
local rows = {}
local tabs = {}    -- [raid name or "All"] = button

-- One color per raid, used for its tab, its label and the stripe on its posts
local RAID_COLORS = {
    All     = { 1.00, 0.82, 0.00 },
    ICC     = { 0.50, 0.80, 1.00 },
    RS      = { 1.00, 0.40, 0.33 },
    TOC     = { 0.93, 0.74, 0.34 },
    VOA     = { 0.74, 0.58, 1.00 },
    Ulduar  = { 0.40, 0.86, 0.76 },
    Naxx    = { 0.58, 0.86, 0.42 },
    OS      = { 1.00, 0.62, 0.30 },
    EoE     = { 0.48, 0.62, 1.00 },
    Onyxia  = { 0.90, 0.56, 0.46 },
    Dungeons = { 0.62, 0.84, 0.74 },
    Weekly  = { 0.95, 0.95, 0.60 },
}
local CATEGORY_COLORS = {
    LFM   = { 1.00, 0.82, 0.00 },
    PvP   = { 1.00, 0.36, 0.36 },
    WTB   = { 0.42, 0.78, 1.00 },
    WTS   = { 1.00, 0.58, 0.28 },
    Boost = { 0.80, 0.52, 1.00 },
    Guild = { 0.35, 0.90, 0.42 },        -- like guild chat
    Social = { 0.36, 0.86, 0.84 },
    Scam  = { 1.00, 0.50, 0.72 },
}
local OTHER_RAID_COLOR = { 0.78, 0.80, 0.85 }

local function RaidColor(raid)
    local color = RAID_COLORS[raid] or OTHER_RAID_COLOR
    return color[1], color[2], color[3]
end

local function Print(text)
    DEFAULT_CHAT_FRAME:AddMessage("|cffffd100LFM-Box:|r " .. text)
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local frame = CreateFrame("Frame", "LFMBoxFrame", UIParent)
frame:SetWidth(804)
frame:SetHeight(520)
frame:SetPoint("CENTER")
frame:SetFrameStrata("MEDIUM")
frame:SetClampedToScreen(true)
frame:SetMovable(true)
frame:SetResizable(true)
frame:SetMinResize(MIN_WIDTH, MIN_HEIGHT)
frame:SetMaxResize(1200, 900)
frame:EnableMouse(true)
frame:RegisterForDrag("LeftButton")
frame:SetScript("OnDragStart", frame.StartMoving)
frame:SetScript("OnDragStop", frame.StopMovingOrSizing)

local BACKDROP = {
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = false, edgeSize = 14,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}
local function Skin(window)
    window:SetBackdrop(BACKDROP)
    window:SetBackdropColor(0.03, 0.04, 0.07, 0.95)
    window:SetBackdropBorderColor(0.42, 0.50, 0.62)
end
Skin(frame)
frame:Hide()

local header = frame:CreateTexture(nil, "ARTWORK")
header:SetPoint("TOPLEFT", 4, -4)
header:SetPoint("TOPRIGHT", -4, -4)
header:SetHeight(26)
header:SetTexture(0.11, 0.15, 0.22, 1)

local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
title:SetPoint("TOPLEFT", 12, -11)

local empty = frame:CreateFontString(nil, "OVERLAY", "GameFontDisable")
empty:SetPoint("CENTER")

local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", 0, 0)
close:SetScript("OnClick", function()
    frame:Hide()
    db.shown = false
end)

local grip = CreateFrame("Button", nil, frame)
grip:SetWidth(16)
grip:SetHeight(16)
grip:SetPoint("BOTTOMRIGHT", -4, 4)
grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
grip:SetScript("OnMouseDown", function() frame:StartSizing("BOTTOMRIGHT") end)
grip:SetScript("OnMouseUp", function() frame:StopMovingOrSizing() end)

local scroll = CreateFrame("ScrollFrame", "LFMBoxScroll", frame, "FauxScrollFrameTemplate")
scroll:SetPoint("BOTTOMRIGHT", -30, 22)

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------
local function ClassColored(text, class)
    local color = class and RAID_CLASS_COLORS[class]
    if not color then return text end
    return ("|cff%02x%02x%02x%s|r"):format(
        color.r * 255 + 0.5, color.g * 255 + 0.5, color.b * 255 + 0.5, text)
end

-- The marks are the game's own role icons. It has none for ranged, so that one
-- is a bow placed inside the ring of the damage icon.
local ROLE_ICONS = "Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES"
local BOW_ICON = "Interface\\Icons\\INV_Weapon_Bow_07"
local UNKNOWN_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
local MARK_COORDS = {
    tank    = { 0, 19/64, 22/64, 41/64 },
    healer  = { 20/64, 39/64, 1/64, 20/64 },
    melee   = { 20/64, 39/64, 22/64, 41/64 },
    ranged  = { 20/64, 39/64, 22/64, 41/64 },
    unknown = { 0.08, 0.92, 0.08, 0.92 },
}
local ROLE_MARKS = {
    Tank = { "tank" },
    Healer = { "healer" },
    Melee = { "melee" },
    Ranged = { "ranged" },
    DPS = { "melee", "ranged" },          -- either will do
    ["All roles"] = { "tank", "healer", "melee", "ranged" },
}
local UNKNOWN_MARKS = { "unknown" }       -- "need priest": healer or shadow?

local function SpecText(specs)
    local names = {}
    for _, spec in ipairs(specs) do
        local name = ClassColored(spec.name, spec.class)
        names[#names + 1] = spec.count and (spec.count .. " " .. name) or name
    end
    return table.concat(names, ", ")
end

-- Groups that name specs get a line each. The others are only a number and a
-- mark, so they share the first line.
local function NeedLines(needs)
    local plain, lines = {}, {}
    for _, group in ipairs(needs) do
        if #group.specs == 0 then
            plain[#plain + 1] = group
        else
            lines[#lines + 1] = { group }
        end
    end
    if #plain > 0 then table.insert(lines, 1, plain) end
    return lines
end

-- Addons may not write to the clipboard, so a right-click on a name or a click
-- on a web link shows it selected in a small box, ready for Ctrl+C.
local copy = CreateFrame("Frame", nil, UIParent)
copy:SetWidth(170)
copy:SetHeight(48)
copy:SetFrameStrata("FULLSCREEN_DIALOG")
copy:SetClampedToScreen(true)
copy:EnableMouse(true)
Skin(copy)
copy:Hide()

local copyHint = copy:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
copyHint:SetPoint("TOPLEFT", 10, -8)
copyHint:SetText("Press Ctrl+C to copy")

local copyEdit = CreateFrame("EditBox", nil, copy)
copyEdit:SetPoint("TOPLEFT", 10, -22)
copyEdit:SetPoint("TOPRIGHT", -10, -22)
copyEdit:SetHeight(18)
copyEdit:SetFontObject("ChatFontNormal")
copyEdit:SetAutoFocus(false)

local function CloseCopy() copy:Hide() end
copyEdit:SetScript("OnEscapePressed", CloseCopy)
copyEdit:SetScript("OnEnterPressed", CloseCopy)
copyEdit:SetScript("OnEditFocusLost", CloseCopy)
copyEdit:SetScript("OnKeyUp", function(self, key)
    if key == "C" then CloseCopy() end       -- copied
end)
-- Any other typing closes it too, so it never swallows your movement keys
copyEdit:SetScript("OnChar", function(self, char)
    if char:byte() >= 32 then CloseCopy() end
end)

local function ShowCopy(name)
    copy:SetWidth(math.max(170, math.min(420, #name * 7 + 30)))       -- links are longer
    local x, y = GetCursorPosition()
    local scale = UIParent:GetEffectiveScale()
    copy:ClearAllPoints()
    copy:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale + 8, y / scale - 8)
    copy:Show()
    copyEdit:SetText(name)
    copyEdit:SetFocus()
    copyEdit:HighlightText()
end

-- Line 1: the message. Then name, raid, gearscore, reserves. Then role marks.
local function CreateRow(parent)
    local row = CreateFrame("Frame", nil, parent)

    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetPoint("TOPLEFT")
    row.bg:SetPoint("BOTTOMRIGHT", 0, CARD_GAP)

    row.stripe = row:CreateTexture(nil, "ARTWORK")
    row.stripe:SetPoint("TOPLEFT")
    row.stripe:SetPoint("BOTTOMLEFT", 0, CARD_GAP)
    row.stripe:SetWidth(3)

    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetPoint("TOPLEFT", TEXT_LEFT, -CARD_PADDING)
    row.text:SetPoint("TOPRIGHT", -8, -CARD_PADDING)
    row.text:SetJustifyH("LEFT")
    row.text:SetJustifyV("TOP")

    row.button = CreateFrame("Button", nil, row)
    row.button:SetHeight(16)
    row.button.bg = row.button:CreateTexture(nil, "BACKGROUND")
    row.button.bg:SetAllPoints()
    row.button.bg:SetTexture(1, 0.5, 1, 0.2)
    row.name = row.button:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.name:SetPoint("LEFT", 5, 0)
    row.name:SetTextColor(1, 0.5, 1)         -- the game's whisper pink
    row.button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.button:SetScript("OnClick", function(self, button)
        if not row.post then return end
        if button == "RightButton" then
            ShowCopy(row.post.name)
        else
            ChatFrame_SendTell(row.post.name)
        end
    end)

    row.meta = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.meta:SetHeight(16)
    row.meta:SetJustifyH("LEFT")

    row.age = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.age:SetWidth(34)
    row.age:SetHeight(16)
    row.age:SetJustifyH("RIGHT")

    row.marks, row.needs, row.items = {}, {}, {}    -- created when a post needs them
    return row
end

local function CreateMark(row)
    local mark = row:CreateTexture(nil, "ARTWORK")
    mark:SetWidth(MARK_SIZE)
    mark:SetHeight(MARK_SIZE)
    mark.bow = row:CreateTexture(nil, "OVERLAY")
    mark.bow:SetWidth(MARK_SIZE - 5)
    mark.bow:SetHeight(MARK_SIZE - 5)
    mark.bow:SetPoint("CENTER", mark, "CENTER", 0, 0)
    SetPortraitToTexture(mark.bow, BOW_ICON)      -- cuts the icon round
    return mark
end

local function CreateNeedText(row)
    local text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetHeight(MARK_SIZE)
    text:SetJustifyH("LEFT")
    return text
end

-- Draws "2 (mark) Prot Paladin, Blood DK" for every group, from y downwards
local function FillNeeds(row, needs, y)
    local marks, texts = 0, 0

    local function PlaceMark(kind, x)
        marks = marks + 1
        local mark = row.marks[marks] or CreateMark(row)
        row.marks[marks] = mark
        mark.kind = kind
        mark:SetTexture(kind == "unknown" and UNKNOWN_ICON or ROLE_ICONS)
        mark:SetTexCoord(unpack(MARK_COORDS[kind]))
        mark:SetPoint("TOPLEFT", x, -y)
        mark:Show()
        if kind == "ranged" then mark.bow:Show() else mark.bow:Hide() end
    end

    local function PlaceText(value, x)
        texts = texts + 1
        local text = row.needs[texts] or CreateNeedText(row)
        row.needs[texts] = text
        text:ClearAllPoints()
        text:SetPoint("TOPLEFT", x, -y)
        text:SetText(value)
        text:Show()
        return text
    end

    for _, line in ipairs(NeedLines(needs)) do
        local x = TEXT_LEFT
        for _, group in ipairs(line) do
            if group.count then PlaceText(group.count, x) end
            x = x + 16                   -- the marks line up below each other
            for _, kind in ipairs(ROLE_MARKS[group.role] or UNKNOWN_MARKS) do
                PlaceMark(kind, x)
                x = x + MARK_SIZE + 2
            end
            if #group.specs > 0 then
                PlaceText(SpecText(group.specs), x + 4):SetPoint("TOPRIGHT", -8, -y)
            end
            x = x + 12
        end
        y = y + NEED_LINE
    end

    for i = marks + 1, #row.marks do
        row.marks[i]:Hide()
        row.marks[i].bow:Hide()
    end
    for i = texts + 1, #row.needs do row.needs[i]:Hide() end
end

-- An item line: icon, name, amount, price. Linked items work like in chat,
-- because the click goes to the same function the chat window uses.
local function CreateItemLine(row)
    local line = CreateFrame("Button", nil, row)
    line:SetHeight(MARK_SIZE)
    line:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    line.icon = line:CreateTexture(nil, "ARTWORK")
    line.icon:SetWidth(MARK_SIZE - 1)
    line.icon:SetHeight(MARK_SIZE - 1)
    line.icon:SetPoint("LEFT")
    line.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    line.name = line:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    line.name:SetPoint("LEFT", MARK_SIZE + 6, 0)
    line.price = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    line.price:SetPoint("LEFT", line, "RIGHT", 12, 0)
    line:SetScript("OnClick", function(self, button)
        if self.item and self.item.url then
            ShowCopy(self.item.url)
        elseif self.item and self.item.link then
            SetItemRef(self.item.link, self.item.full, button, DEFAULT_CHAT_FRAME)
        end
    end)
    return line
end

local function FillItems(row, items, y)
    for index, item in ipairs(items) do
        local line = row.items[index] or CreateItemLine(row)
        row.items[index] = line
        line.item = item
        line:SetPoint("TOPLEFT", TEXT_LEFT, -y - (index - 1) * NEED_LINE)
        local icon = item.id and GetItemIcon(item.id)
        line.icon:SetTexture(icon or UNKNOWN_ICON)
        if item.link then line.icon:Show() else line.icon:Hide() end
        line.name:SetText(item.color and "|cff" .. item.color .. item.name .. "|r" or item.name)
        line:SetWidth(MARK_SIZE + 6 + math.ceil(line.name:GetStringWidth()))
        line:EnableMouse((item.link or item.url) and true or false)
        line.price:SetText((item.amount and item.amount .. "   " or "")
            .. (item.price and "|cffffd100" .. item.price .. "|r" or ""))
        line:Show()
        line.price:Show()
    end
    for index = #items + 1, #row.items do
        row.items[index]:Hide()
        row.items[index].price:Hide()
    end
end

local function RaidOf(post)
    if type(post.page) == "table" then return post.page[1] end      -- several raids
    return post.page or post.label and post.label:match("^%S+")     -- "ICC 25 HC" -> "ICC"
end

local function IsOnPage(post, name)
    if name == "All" then return true end
    if type(post.page) == "table" then
        for _, raid in ipairs(post.page) do
            if raid == name then return true end
        end
        return false
    end
    return RaidOf(post) == name
end

local function PostColor(post)
    if post.label and (post.category == "LFM" or post.category == "Boost") then return RaidColor(RaidOf(post)) end
    local color = CATEGORY_COLORS[post.category]
    return color[1], color[2], color[3]
end

-- "ICC 25 HC   GS 6.1k+   Res: SFS, BoE"
local function FormatMeta(post)
    local r, g, b = PostColor(post)
    local name = post.label or (post.guild and "<" .. post.guild .. ">") or ""
    local text = ("|cff%02x%02x%02x%s|r"):format(r * 255, g * 255, b * 255, name)
    if post.price then
        text = text .. (name ~= "" and "    " or "") .. "|cffffd100" .. post.price .. "|r"
    end
    if post.details.gear then
        text = text .. "    GS " .. post.details.gear .. "k+"
    end
    if #post.details.reserved > 0 then
        text = text .. "    |cffff6666Res: " .. table.concat(post.details.reserved, ", ") .. "|r"
    end
    return text
end

local function FormatAge(seconds)
    if seconds < 60 then return seconds .. "s" end
    return math.floor(seconds / 60) .. "m"
end

-- Never shown; tells how wide a message is before it is wrapped
local measure = UIParent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
measure:SetAlpha(0)

local function TextHeight(post, width)
    local room = width - TEXT_LEFT - 8
    measure:SetText(post.text)
    -- A bit extra, because lines break between words
    local lines = math.ceil(measure:GetStringWidth() * 1.05 / room)
    return math.max(1, math.min(lines, 6)) * TEXT_LINE + 2
end

-- Posts only take the height they need
local function RowHeight(post, width)
    return CARD_PADDING + TextHeight(post, width) + 2 + NAME_LINE
        + (#NeedLines(post.details.needs) + #(post.items or {})) * NEED_LINE + CARD_PADDING + CARD_GAP
end

local function FillRow(row, post, width, alpha)
    local now = time()
    row.post = post
    row.stripe:SetTexture(PostColor(post))
    row.text:SetHeight(TextHeight(post, width))
    row.text:SetText(post.text)

    local y = CARD_PADDING + TextHeight(post, width) + 2
    row.button:SetPoint("TOPLEFT", TEXT_LEFT, -y)
    row.name:SetText("/w " .. post.name)
    row.button:SetWidth(math.min(NAME_WIDTH, math.ceil(row.name:GetStringWidth()) + 10))
    local meta = FormatMeta(post)
    local left = TEXT_LEFT + NAME_WIDTH + 8
    measure:SetText(meta)
    if left + measure:GetStringWidth() > width - 46 then
        left = TEXT_LEFT + row.button:GetWidth() + 8      -- narrow window: use the gap
    end
    row.meta:SetPoint("TOPLEFT", left, -y)
    row.meta:SetPoint("TOPRIGHT", -46, -y)
    row.meta:SetText(meta)
    row.age:SetPoint("TOPRIGHT", -8, -y)
    row.age:SetText(FormatAge(now - post.seen))

    FillNeeds(row, post.details.needs, y + NAME_LINE + 1)
    FillItems(row, post.items or {}, y + NAME_LINE + 1 + #NeedLines(post.details.needs) * NEED_LINE)

    if now - post.changed < HIGHLIGHT_SECONDS then
        row.bg:SetTexture(0.21, 0.19, 0.11, alpha)
    else
        row.bg:SetTexture(0.09, 0.11, 0.16, alpha)
    end
end

---------------------------------------------------------------------------
-- Floating box: while the window is closed, shows each new or changed post for
-- a few seconds. Posts that arrive meanwhile wait for their turn.
---------------------------------------------------------------------------
local boxName                -- key in posts of the post it shows
local boxUntil = 0           -- when that post is done
local boxQueue = {}          -- keys of the posts that come next
local boxMoving = false

local box = CreateFrame("Frame", nil, UIParent)
box:SetWidth(BOX_WIDTH)
box:SetFrameStrata("MEDIUM")
box:SetClampedToScreen(true)
box:SetMovable(true)
box:EnableMouse(true)
box:RegisterForDrag("LeftButton")
box:Hide()

local boxRow = CreateRow(box)
boxRow:SetPoint("TOPLEFT")
boxRow:SetPoint("BOTTOMRIGHT")

local boxEmpty = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
boxEmpty:SetPoint("CENTER", 0, CARD_GAP / 2)
boxEmpty:SetText("LFM-Box: waiting for new posts")

-- Always placed by its top left corner, so it only grows downwards
local function PlaceBox()
    box:ClearAllPoints()
    if db.box then
        box:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", db.box.x, db.box.y)
    else
        box:SetPoint("TOP", UIParent, "TOP", 0, -140)
    end
end

box:SetScript("OnDragStart", function()
    boxMoving = true
    box:StartMoving()
end)
box:SetScript("OnDragStop", function()
    boxMoving = false
    box:StopMovingOrSizing()
    db.box = { x = box:GetLeft(), y = box:GetTop() }
    PlaceBox()
end)

-- The post, if it is still there and its kind is ticked in the menu
local function BoxPost(key)
    local post = posts[key or ""]
    return post and db.boxShow[post.category] and post or nil
end

local function IsBoxOn()
    return not frame:IsShown() and next(db.boxShow) ~= nil
end

local function LatestPost()
    local latest
    for _, post in ipairs(sorted) do
        if db.boxShow[post.category] and (not latest or post.changed > latest.changed
            or (post.changed == latest.changed and (post.order or 0) > (latest.order or 0))) then
            latest = post
        end
    end
    return latest
end

local function ShowInBox(name)
    boxName = name
    boxUntil = time() + BOX_SECONDS
end

-- A player who is already shown or waiting keeps that place, with the new text.
local function QueueForBox(name)
    if not IsBoxOn() or not BoxPost(name) then return end
    if name == boxName and time() < boxUntil then return end
    for _, waiting in ipairs(boxQueue) do
        if waiting == name then return end
    end
    boxQueue[#boxQueue + 1] = name
end

local function UpdateBox()
    if not IsBoxOn() then
        boxName, boxUntil = nil, 0
        wipe(boxQueue)
        box:Hide()
        return
    end
    -- Next one, when the time is up, the post is gone or nothing is shown yet
    if not boxMoving and (time() >= boxUntil or not BoxPost(boxName)) then
        local name
        repeat
            name = table.remove(boxQueue, 1)
        until not name or BoxPost(name)      -- skip posts that have expired
        if name then
            ShowInBox(name)
        elseif time() >= boxUntil then
            boxName = nil
            box:Hide()
            return
        end
    end
    local post = BoxPost(boxName)
    if post then
        box:SetHeight(RowHeight(post, BOX_WIDTH))
        FillRow(boxRow, post, BOX_WIDTH, BOX_ALPHA)
        boxRow:Show()
        boxEmpty:Hide()
    else
        boxRow.post = nil
        boxRow:Hide()
        box:SetHeight(24)
        boxEmpty:Show()
    end
    box:Show()
end

---------------------------------------------------------------------------
-- Tabs
---------------------------------------------------------------------------
local Refresh

local function SelectTab(name)
    db.tab = name
    FauxScrollFrame_SetOffset(scroll, 0)
    LFMBoxScrollScrollBar:SetValue(0)
    Refresh()
end

local function CreateTab(name)
    local tab = CreateFrame("Button", nil, frame)
    tab:SetHeight(TAB_HEIGHT)
    tab.bg = tab:CreateTexture(nil, "BACKGROUND")
    tab.bg:SetAllPoints()
    tab.label = tab:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    tab.label:SetPoint("CENTER")
    tab.line = tab:CreateTexture(nil, "ARTWORK")
    tab.line:SetPoint("BOTTOMLEFT")
    tab.line:SetPoint("BOTTOMRIGHT")
    tab.line:SetHeight(2)
    tab.line:SetTexture(RaidColor(name))
    tab:SetScript("OnClick", function() SelectTab(name) end)
    tabs[name] = tab
    return tab
end

-- Shows "All" and every raid that has posts. Returns where the list starts.
local function LayoutTabs()
    if db.category ~= "LFM" and db.category ~= "Boost" then
        for _, tab in pairs(tabs) do tab:Hide() end
        return 36
    end
    local counts = { All = 0 }
    for _, post in ipairs(sorted) do
        if post.category == db.category then
            local raid = RaidOf(post)
            counts.All = counts.All + 1
            for _, name in ipairs(type(post.page) == "table" and post.page or { raid }) do
                counts[name] = (counts[name] or 0) + 1
            end
        end
    end

    local x, y, limit = LIST_LEFT, 36, frame:GetWidth() - 8
    local function Place(name)
        local tab = tabs[name]
        -- The selected tab stays even when its last post is gone
        if not counts[name] and name ~= db.tab then
            if tab then tab:Hide() end
            return
        end
        tab = tab or CreateTab(name)
        tab.label:SetText(name .. " (" .. (counts[name] or 0) .. ")")
        local width = math.ceil(tab.label:GetStringWidth()) + 16
        if x > LIST_LEFT and x + width > limit then      -- next line
            x, y = LIST_LEFT, y + TAB_HEIGHT + 2
        end
        tab:SetWidth(width)
        tab:ClearAllPoints()
        tab:SetPoint("TOPLEFT", x, -y)
        x = x + width + 3
        if name == db.tab then
            tab.bg:SetTexture(0.20, 0.26, 0.37, 1)
            tab.label:SetTextColor(1, 1, 1)
            tab.line:Show()
        else
            tab.bg:SetTexture(0.09, 0.11, 0.16, 1)
            tab.label:SetTextColor(RaidColor(name))
            tab.line:Hide()
        end
        tab:Show()
    end
    Place("All")
    for _, raid in ipairs(ns.RAID_ORDER) do Place(raid) end
    Place("Dungeons")
    return y + TAB_HEIGHT + 6
end

---------------------------------------------------------------------------
-- Category tabs on the left
---------------------------------------------------------------------------
local categoryTabs = {}

local rail = frame:CreateTexture(nil, "ARTWORK")
rail:SetPoint("TOPLEFT", 4, -30)
rail:SetPoint("BOTTOMLEFT", 4, 4)
rail:SetWidth(LIST_LEFT - 10)
rail:SetTexture(0.06, 0.08, 0.12, 1)

for index, name in ipairs(ns.CATEGORIES) do
    local tab = CreateFrame("Button", nil, frame)
    tab:SetPoint("TOPLEFT", 4, -36 - (index - 1) * 34)
    tab:SetWidth(LIST_LEFT - 10)
    tab:SetHeight(32)
    tab.bg = tab:CreateTexture(nil, "BACKGROUND")
    tab.bg:SetAllPoints()
    tab.line = tab:CreateTexture(nil, "ARTWORK")
    tab.line:SetPoint("TOPLEFT")
    tab.line:SetPoint("BOTTOMLEFT")
    tab.line:SetWidth(3)
    tab.line:SetTexture(unpack(CATEGORY_COLORS[name]))
    tab.label = tab:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    tab.label:SetPoint("LEFT", 12, 0)
    tab.label:SetText(name)
    tab.count = tab:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    tab.count:SetPoint("RIGHT", -8, 0)
    tab:SetScript("OnClick", function()
        db.category = name
        SelectTab("All")
    end)
    categoryTabs[name] = tab
end

local function LayoutCategories()
    local counts = {}
    for _, post in ipairs(sorted) do
        counts[post.category] = (counts[post.category] or 0) + 1
    end
    for name, tab in pairs(categoryTabs) do
        tab.count:SetText(counts[name] or 0)
        if name == db.category then
            tab.bg:SetTexture(0.20, 0.26, 0.37, 1)
            tab.label:SetTextColor(1, 1, 1)
            tab.line:Show()
        else
            tab.bg:SetTexture(0.06, 0.08, 0.12, 1)
            tab.label:SetTextColor(unpack(CATEGORY_COLORS[name]))
            tab.line:Hide()
        end
    end
end

---------------------------------------------------------------------------
-- Drawing the list
---------------------------------------------------------------------------
function Refresh()
    if not db then return end
    UpdateBox()
    if not frame:IsShown() then return end

    title:SetText("LFM-Box 3.3.5 Warmane Chat Filter")
    LayoutCategories()
    local top = LayoutTabs()
    scroll:SetPoint("TOPLEFT", LIST_LEFT, -top)

    wipe(shown)
    for _, post in ipairs(sorted) do
        if post.category == db.category and IsOnPage(post, db.tab) then
            shown[#shown + 1] = post
        end
    end
    if #shown == 0 then
        local what = db.tab ~= "All" and db.tab or db.category
        empty:SetText("No " .. what .. " posts right now. Tick more channels under Menu to find more.")
        empty:Show()
    else
        empty:Hide()
    end

    -- How many posts fit when scrolled all the way down
    local space = frame:GetHeight() - top - 22
    local width = frame:GetWidth() - 30 - LIST_LEFT
    local fit, used = 0, 0
    for i = #shown, 1, -1 do
        used = used + RowHeight(shown[i], width)
        if used > space and fit > 0 then break end
        fit = fit + 1
    end

    FauxScrollFrame_Update(scroll, #shown, fit, SCROLL_STEP)
    local offset = FauxScrollFrame_GetOffset(scroll)
    offset = math.max(0, math.min(offset, #shown - fit))

    local count, y = 0, 0
    for index = offset + 1, #shown do
        local post = shown[index]
        local height = RowHeight(post, width)
        if count > 0 and y + height > space then break end
        count = count + 1
        local row = rows[count]
        if not row then
            row = CreateRow(frame)
            rows[count] = row
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", LIST_LEFT, -(top + y))
        row:SetPoint("TOPRIGHT", -30, -(top + y))
        row:SetHeight(height)
        FillRow(row, post, width, 0.95)
        row:Show()
        y = y + height
    end
    for i = count + 1, #rows do
        rows[i].post = nil
        rows[i]:Hide()
    end
end

scroll:SetScript("OnVerticalScroll", function(self, offset)
    FauxScrollFrame_OnVerticalScroll(self, offset, SCROLL_STEP, Refresh)
end)
frame:SetScript("OnSizeChanged", Refresh)
frame:SetScript("OnShow", function()
    -- A window made small in an older version has no room for the tabs
    if frame:GetWidth() < MIN_WIDTH then frame:SetWidth(MIN_WIDTH) end
    if frame:GetHeight() < MIN_HEIGHT then frame:SetHeight(MIN_HEIGHT) end
    Refresh()
end)
frame:SetScript("OnHide", function()
    -- Also shown once on closing, so there is something to drag into place.
    -- (IsShown is still true when only the whole interface was hidden.)
    if not frame:IsShown() then
        local latest = LatestPost()
        ShowInBox(latest and ns.PostKey(latest.name, latest.category))
    end
    Refresh()
end)

---------------------------------------------------------------------------
-- Minimap button: click opens or closes the window, drag moves it
---------------------------------------------------------------------------
local DEFAULT_ANGLE = 200
local minimapButton = CreateFrame("Button", "LFMBoxMinimapButton", Minimap)
minimapButton:SetWidth(31)
minimapButton:SetHeight(31)
minimapButton:SetFrameStrata("MEDIUM")
minimapButton:SetFrameLevel(8)
minimapButton:RegisterForDrag("LeftButton")

local minimapIcon = minimapButton:CreateTexture(nil, "BACKGROUND")
minimapIcon:SetWidth(20)
minimapIcon:SetHeight(20)
minimapIcon:SetPoint("TOPLEFT", 7, -5)
SetPortraitToTexture(minimapIcon, "Interface\\Icons\\INV_Misc_GroupNeedMore")

local minimapRing = minimapButton:CreateTexture(nil, "OVERLAY")
minimapRing:SetWidth(53)
minimapRing:SetHeight(53)
minimapRing:SetPoint("TOPLEFT")
minimapRing:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

local function PlaceMinimapButton()
    local angle = math.rad(db.minimapAngle or DEFAULT_ANGLE)
    local radius = Minimap:GetWidth() / 2 + 10
    minimapButton:ClearAllPoints()
    minimapButton:SetPoint("CENTER", Minimap, "CENTER",
        math.cos(angle) * radius, math.sin(angle) * radius)
end

local function FollowCursor()
    local centerX, centerY = Minimap:GetCenter()
    local scale = Minimap:GetEffectiveScale()
    local x, y = GetCursorPosition()
    db.minimapAngle = math.deg(math.atan2(y / scale - centerY, x / scale - centerX)) % 360
    PlaceMinimapButton()
end

minimapButton:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", FollowCursor)
end)
minimapButton:SetScript("OnDragStop", function(self)
    self:SetScript("OnUpdate", nil)
end)

---------------------------------------------------------------------------
-- Posts
---------------------------------------------------------------------------
local function Resort()
    wipe(sorted)
    for _, post in pairs(posts) do
        sorted[#sorted + 1] = post
    end
    -- Sorted by first appearance, so reposts do not make lines jump around.
    table.sort(sorted, function(a, b)
        if a.first ~= b.first then return a.first > b.first end
        if a.name ~= b.name then return a.name < b.name end
        return a.category < b.category
    end)
end

local function RemoveExpired()
    local now, removed = time(), false
    for name, post in pairs(posts) do
        if now - post.seen >= EXPIRE_SECONDS then
            posts[name] = nil
            removed = true
        end
    end
    if removed then Resort() end
end

-- Reads a message. Returns nil when it does not belong on any tab.
local function ReadPost(name, msg)
    local category, label, text, price, guild, page = ns.Classify(msg)
    if not category then return end
    local post = { name = name, category = category, raw = msg, text = text,
        label = label, guild = guild, page = page }
    if category == "PvP" then
        post.details, post.price = ns.PvPDetails(msg), price        -- price: the rating
    elseif category == "LFM" or category == "Guild" then
        post.details = ns.ParseDetails(msg)
        -- Guild posts name classes and roles in passing; only trust "need ..."
        if category == "Guild" and not msg:lower():find("%f[%a]need") then post.details.needs = {} end
    else
        post.details = { needs = {}, reserved = {} }
    end
    if category == "WTS" or category == "WTB" then
        post.items, post.price = ns.ParseItems(msg)     -- prices stand behind the items
    elseif price and category ~= "PvP" then
        post.price = price .. " gold"
    end
    if category == "Scam" then
        post.items = {}
        for _, accused in ipairs(ns.FindAccused(msg)) do
            post.items[#post.items + 1] = { name = (label == "Ninja" and "Ninja: " or "Scammer: ") .. accused, url = accused,
                color = "ff4040", amount = "|cff8c8c8cclick to copy|r" }
        end
    end
    for _, url in ipairs(ns.FindLinks(msg)) do
        post.items = post.items or {}
        table.insert(post.items, { name = url, url = url, color = "59b8ff", amount = "|cff8c8c8cclick to copy|r" })
    end
    return post
end

-- One post per player and category. LFM posts are stored under the plain name.
function ns.PostKey(name, category)
    return category == "LFM" and name or category .. ":" .. name
end

-- Saved posts may come from an older version, so read them again.
local function ReparseSaved()
    local saved = {}
    for _, post in pairs(posts) do saved[#saved + 1] = post end
    wipe(posts)
    for _, old in ipairs(saved) do
        local post = ReadPost(old.name, old.raw or old.text)
        if post then
            post.first, post.seen, post.changed, post.order = old.first, old.seen, old.changed, old.order
            posts[ns.PostKey(post.name, post.category)] = post
        end
    end
end

local order = 0      -- tells which of two posts from the same second is newer

local function AddPost(name, msg)
    local post = ReadPost(name, msg)
    if not post then return end
    local key, now = ns.PostKey(name, post.category), time()
    local old = posts[key]
    if old and old.text == post.text then
        old.seen = now
    else
        order = order + 1
        post.order = order
        post.first, post.seen, post.changed = old and old.first or now, now, now
        posts[key] = post
        QueueForBox(key)
        Resort()
    end
    Refresh()
end

local function ClearPosts()
    wipe(posts)
    Resort()
    Refresh()
end

local function ToggleWindow()
    if frame:IsShown() then frame:Hide() else frame:Show() end
    db.shown = frame:IsShown() and true or false
end

local function ResetWindow()
    frame:ClearAllPoints()
    frame:SetPoint("CENTER")
    frame:SetWidth(804)
    frame:SetHeight(520)
    frame:Show()
    db.shown = true
    db.box, db.minimapAngle = nil, nil
    PlaceBox()
    PlaceMinimapButton()
end

---------------------------------------------------------------------------
-- Menu
---------------------------------------------------------------------------
local LAST_CHANNEL = 10
local CHECK_HEIGHT = 22
local MENU_COLUMN = 195        -- channels on the left, kinds of posts on the right

local menu = CreateFrame("Frame", "LFMBoxMenu", frame)
menu:SetWidth(MENU_COLUMN * 2)
menu:SetHeight(100 + (#ns.CATEGORIES * 2 + 1) * CHECK_HEIGHT)
menu:SetPoint("TOPLEFT", frame, "TOPRIGHT", 2, 0)
menu:SetFrameStrata("DIALOG")
menu:SetClampedToScreen(true)
menu:EnableMouse(true)
Skin(menu)
menu:Hide()

local function CreateMenuButton(parent, text, width, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetWidth(width)
    button:SetHeight(20)
    button.bg = button:CreateTexture(nil, "BORDER")
    button.bg:SetAllPoints()
    button.bg:SetTexture(0.20, 0.26, 0.37, 1)
    button:SetNormalFontObject("GameFontNormalSmall")
    button:SetText(text)
    button:SetScript("OnClick", onClick)
    return button
end

local clearButton = CreateMenuButton(menu, "Clear", MENU_COLUMN - 15, ClearPosts)
clearButton:SetPoint("TOPLEFT", 10, -12)
local resetButton = CreateMenuButton(menu, "Reset", MENU_COLUMN - 15, ResetWindow)
resetButton:SetPoint("TOPRIGHT", -10, -12)

local scanTitle = menu:CreateFontString(nil, "OVERLAY", "GameFontNormal")
scanTitle:SetPoint("TOPLEFT", 12, -42)
scanTitle:SetText("Scan these channels:")

local function CreateCheck(line, onClick)
    local check = CreateFrame("CheckButton", nil, menu, "UICheckButtonTemplate")
    check:SetWidth(24)
    check:SetHeight(24)
    check:SetPoint("TOPLEFT", 10, -58 - (line - 1) * CHECK_HEIGHT)
    check:SetHitRectInsets(0, -160, 0, 0)   -- the label is clickable too
    check.label = check:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    check.label:SetPoint("LEFT", check, "RIGHT", 2, 0)
    check.label:SetWidth(155)
    check.label:SetHeight(12)
    check.label:SetJustifyH("LEFT")
    check:SetScript("OnClick", onClick)
    return check
end

local yellCheck = CreateCheck(1, function(self)
    db.yell = self:GetChecked() and true or false
end)
yellCheck.label:SetText("/yell")

local channelChecks = {}
for number = 1, LAST_CHANNEL do
    channelChecks[number] = CreateCheck(number + 1, function(self)
        db.channels[number] = self:GetChecked() and true or nil
    end)
end

-- A title and one tick per kind of post, in the right column.
-- setting is the name of a table in the saved settings: { LFM = true, ... }
local kindChecks = {}
local function CreateKindChecks(text, top, setting)
    local kindTitle = menu:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    kindTitle:SetPoint("TOPLEFT", MENU_COLUMN + 7, -top)
    kindTitle:SetText(text)
    for index, category in ipairs(ns.CATEGORIES) do
        local check = CreateCheck(1, function(self)
            db[setting][category] = self:GetChecked() and true or nil
            UpdateBox()
        end)
        check:SetPoint("TOPLEFT", MENU_COLUMN + 5, -top - 16 - (index - 1) * CHECK_HEIGHT)
        check.label:SetText(category)
        check.label:SetTextColor(unpack(CATEGORY_COLORS[category]))
        check.setting, check.category = setting, category
        kindChecks[#kindChecks + 1] = check
    end
end
CreateKindChecks("When closed, show new:", 42, "boxShow")     -- none ticked: no box at all
local hideTop = 42 + 28 + #ns.CATEGORIES * CHECK_HEIGHT
CreateKindChecks("Hide from chat:", hideTop, "hideChat")
local foreignCheck = CreateCheck(1, function(self)
    db.hideForeign = self:GetChecked() and true or false
end)
foreignCheck:SetPoint("TOPLEFT", MENU_COLUMN + 5, -hideTop - 16 - #ns.CATEGORIES * CHECK_HEIGHT)
foreignCheck.label:SetText("Other faction in /yell")
foreignCheck.label:SetTextColor(1.00, 0.25, 0.25)      -- like yells

local function UpdateMenu()
    for _, check in ipairs(kindChecks) do
        check:SetChecked(db[check.setting][check.category])
    end
    yellCheck:SetChecked(db.yell)
    foreignCheck:SetChecked(db.hideForeign)
    for number, check in ipairs(channelChecks) do
        local id, name = GetChannelName(number)
        check:SetChecked(db.channels[number])
        if id and id > 0 and name then
            check.label:SetText("/" .. number .. "  " .. name)
            check.label:SetTextColor(1, 1, 1)
        else
            check.label:SetText("/" .. number .. "  (not joined)")
            check.label:SetTextColor(0.5, 0.5, 0.5)
        end
    end
end
menu:SetScript("OnShow", UpdateMenu)

local menuButton = CreateMenuButton(frame, "Menu", 60, function()
    if menu:IsShown() then menu:Hide() else menu:Show() end
end)
minimapButton:SetScript("OnClick", ToggleWindow)
menuButton:SetPoint("TOPRIGHT", -32, -7)

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local function IsScanned(event, number)
    if event == "CHAT_MSG_CHANNEL" then return db.channels[number] end
    return db.yell
end

-- A language this character does not understand: the game turns it into
-- gibberish, "[Common] BOR V VIL ...". That is how the other faction looks.
local function IsForeign(language)
    if not language or language == "" or language == "Universal" then return false end
    local count = GetNumLanguages()
    for index = 1, count do
        if GetLanguageByIndex(index) == language then return false end
    end
    return count > 0
end

-- Hides ads from the chat windows. Only what is listed here is hidden: this
-- frame gets the message by itself, no matter what the chat windows do with it.
-- The game asks once per chat window, so the last answer is kept.
local lastMsg, lastCategory
local function HideFromChat(_, event, msg, author, language, _, _, _, _, number)
    if not db or not msg then return end
    if not author or author == "" or author == UnitName("player") then return end
    if event == "CHAT_MSG_YELL" and IsForeign(language) then
        return db.hideForeign or nil
    end
    if not next(db.hideChat) then return end
    if not IsScanned(event, number) then return end
    if msg ~= lastMsg then
        local category, label = ns.Classify(msg)
        lastMsg = msg
        lastCategory = category and ns.IsAd(msg, category, label) and category or nil
    end
    if lastCategory and db.hideChat[lastCategory] then return true end
end
ChatFrame_AddMessageEventFilter("CHAT_MSG_CHANNEL", HideFromChat)
ChatFrame_AddMessageEventFilter("CHAT_MSG_YELL", HideFromChat)

-- Separate, always-visible frame: OnUpdate does not run on a hidden window.
local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("CHAT_MSG_CHANNEL")
events:RegisterEvent("CHAT_MSG_YELL")

events:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        if ... ~= ADDON then return end
        LFMBoxDB = LFMBoxDB or {}
        db = LFMBoxDB
        if db.shown == nil then db.shown = true end
        db.channels = db.channels
            or { [2] = true, [3] = true, [4] = true, [5] = true, [6] = true }
        if db.yell == nil then db.yell = true end
        if not db.boxShow then      -- up to 1.12 there was one switch, for LFM posts
            db.boxShow = { LFM = db.floating ~= false or nil }
            db.floating = nil
        end
        db.hideChat = db.hideChat or {}      -- nothing is hidden until it is ticked
        db.tab = db.tab or "All"
        db.category = db.category or "LFM"
        db.posts = db.posts or {}
        posts = db.posts          -- posts survive /reload and short relogs
        ReparseSaved()
        RemoveExpired()
        Resort()
        PlaceBox()
        PlaceMinimapButton()
        if db.shown then frame:Show() end
        Refresh()
        self:UnregisterEvent("ADDON_LOADED")
        return
    end

    if not db then return end
    local msg, author = ...
    if not msg or not author or author == "" then return end
    if event == "CHAT_MSG_YELL" and IsForeign((select(3, ...))) then return end     -- gibberish
    if IsScanned(event, select(8, ...)) then AddPost(author, msg) end
end)

local elapsedTotal = 0
events:SetScript("OnUpdate", function(self, elapsed)
    elapsedTotal = elapsedTotal + elapsed
    if elapsedTotal < 1 or not db then return end
    elapsedTotal = 0
    RemoveExpired()
    Refresh()
end)

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
SLASH_LFMBOX1 = "/lfmbox"
SLASH_LFMBOX2 = "/lfb"
SlashCmdList["LFMBOX"] = function(input)
    local command, arg = input:lower():match("^(%S*)%s*(.-)%s*$")
    if command == "" then
        ToggleWindow()
    elseif command == "clear" then
        ClearPosts()
    elseif command == "reset" then
        ResetWindow()
    elseif command == "channel" and tonumber(arg) then
        local number = tonumber(arg)
        db.channels[number] = not db.channels[number] or nil
        Print("channel /" .. number .. (db.channels[number] and " is now watched." or " is now ignored."))
        UpdateMenu()
    else
        Print("/lfb - show or hide the window")
        Print("/lfb channel 1 - start or stop watching a channel number")
        Print("/lfb clear - empty the list")
        Print("/lfb reset - put the window, floating box and minimap button back")
    end
end
