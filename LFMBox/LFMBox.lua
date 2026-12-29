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
local NAME_WIDTH = 130       -- room for "/w Name"
local SCROLL_STEP = 60
local BOX_SECONDS = 10       -- how long the floating box shows each post
local BOX_WIDTH = 400        -- the floating box
local BOX_ALPHA = 0.60       -- its background: 0 = invisible, 1 = solid

local db
local posts = {}   -- [player name] = { name, raw, text, label, details, first, seen, changed }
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
    Weekly  = { 0.95, 0.95, 0.60 },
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
frame:SetWidth(720)
frame:SetHeight(520)
frame:SetPoint("CENTER")
frame:SetFrameStrata("MEDIUM")
frame:SetClampedToScreen(true)
frame:SetMovable(true)
frame:SetResizable(true)
frame:SetMinResize(420, 170)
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

-- Addons may not write to the clipboard, so a right-click on a name shows it
-- selected in a small box, ready for Ctrl+C.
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

    row.marks, row.needs = {}, {}    -- created when a post needs them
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

local function RaidOf(post)
    return post.label:match("^%S+")     -- "ICC 25 HC" -> "ICC"
end

-- "ICC 25 HC   GS 6.1k+   Res: SFS, BoE"
local function FormatMeta(post)
    local r, g, b = RaidColor(RaidOf(post))
    local text = ("|cff%02x%02x%02x%s|r"):format(r * 255, g * 255, b * 255, post.label)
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
        + #NeedLines(post.details.needs) * NEED_LINE + CARD_PADDING + CARD_GAP
end

local function FillRow(row, post, width, alpha)
    local now = time()
    row.post = post
    row.stripe:SetTexture(RaidColor(RaidOf(post)))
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
local boxName                -- whose post it shows
local boxUntil = 0           -- when that post is done
local boxQueue = {}          -- names of the players whose posts come next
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
boxEmpty:SetText("LFM-Box: waiting for raid groups")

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

local function LatestPost()
    local latest
    for _, post in ipairs(sorted) do
        if not latest or post.changed > latest.changed
            or (post.changed == latest.changed and (post.order or 0) > (latest.order or 0)) then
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
    if frame:IsShown() or not db.floating then return end
    if name == boxName and time() < boxUntil then return end
    for _, waiting in ipairs(boxQueue) do
        if waiting == name then return end
    end
    boxQueue[#boxQueue + 1] = name
end

local function UpdateBox()
    if frame:IsShown() or not db.floating then
        boxName, boxUntil = nil, 0
        wipe(boxQueue)
        box:Hide()
        return
    end
    -- Next one, when the time is up, the post is gone or nothing is shown yet
    if not boxMoving and (time() >= boxUntil or not posts[boxName or ""]) then
        local name
        repeat
            name = table.remove(boxQueue, 1)
        until not name or posts[name]        -- skip posts that have expired
        if name then
            ShowInBox(name)
        elseif time() >= boxUntil then
            boxName = nil
            box:Hide()
            return
        end
    end
    local post = posts[boxName or ""]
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
    local counts = { All = #sorted }
    for _, post in ipairs(sorted) do
        local raid = RaidOf(post)
        counts[raid] = (counts[raid] or 0) + 1
    end

    local x, y, limit = 8, 36, frame:GetWidth() - 8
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
        if x > 8 and x + width > limit then      -- next line
            x, y = 8, y + TAB_HEIGHT + 2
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
    return y + TAB_HEIGHT + 6
end

---------------------------------------------------------------------------
-- Drawing the list
---------------------------------------------------------------------------
function Refresh()
    if not db then return end
    UpdateBox()
    if not frame:IsShown() then return end

    title:SetText("LFM-Box 3.3.5 Warmane Chat Filter  |cffaab4c4" .. #sorted .. (#sorted == 1 and " raid group|r" or " raid groups|r"))
    local top = LayoutTabs()
    scroll:SetPoint("TOPLEFT", 8, -top)

    wipe(shown)
    for _, post in ipairs(sorted) do
        if db.tab == "All" or RaidOf(post) == db.tab then
            shown[#shown + 1] = post
        end
    end
    if #shown == 0 then
        empty:SetText(db.tab == "All" and "No raid groups yet. Tick more channels under Menu to find more."
            or "No " .. db.tab .. " posts right now.")
        empty:Show()
    else
        empty:Hide()
    end

    -- How many posts fit when scrolled all the way down
    local space = frame:GetHeight() - top - 22
    local width = frame:GetWidth() - 38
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
        row:SetPoint("TOPLEFT", 8, -(top + y))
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
frame:SetScript("OnShow", Refresh)
frame:SetScript("OnHide", function()
    -- Also shown once on closing, so there is something to drag into place.
    -- (IsShown is still true when only the whole interface was hidden.)
    if not frame:IsShown() then
        local latest = LatestPost()
        ShowInBox(latest and latest.name)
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
        return a.name < b.name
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

-- Saved posts may come from an older version, so read them again.
local function ReparseSaved()
    for name, post in pairs(posts) do
        post.raw = post.raw or post.text
        post.label, post.text = ns.ParseLFM(post.raw)
        if post.label then
            post.details = ns.ParseDetails(post.raw)
        else
            posts[name] = nil
        end
    end
end

local order = 0      -- tells which of two posts from the same second is newer

local function AddPost(name, msg)
    local label, text = ns.ParseLFM(msg)
    if not label then return end
    local now = time()
    local post = posts[name]
    if post then
        post.seen = now
        if post.text ~= text then
            post.text, post.label, post.changed = text, label, now
            post.raw, post.details = msg, ns.ParseDetails(msg)
            order = order + 1
            post.order = order
            QueueForBox(name)
        end
    else
        order = order + 1
        QueueForBox(name)
        posts[name] = {
            order = order,
            name = name, raw = msg, text = text, label = label,
            details = ns.ParseDetails(msg),
            first = now, seen = now, changed = now,
        }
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
    frame:SetWidth(720)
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

local menu = CreateFrame("Frame", "LFMBoxMenu", frame)
menu:SetWidth(210)
menu:SetHeight(86 + (LAST_CHANNEL + 2) * CHECK_HEIGHT)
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

local clearButton = CreateMenuButton(menu, "Clear", 92, ClearPosts)
clearButton:SetPoint("TOPLEFT", 10, -12)
local resetButton = CreateMenuButton(menu, "Reset", 92, ResetWindow)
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

local boxCheck = CreateCheck(LAST_CHANNEL + 2, function(self)
    db.floating = self:GetChecked() and true or false
    UpdateBox()
end)
boxCheck:SetPoint("TOPLEFT", 10, -68 - (LAST_CHANNEL + 1) * CHECK_HEIGHT)
boxCheck.label:SetText("Show new posts when closed")

local function UpdateMenu()
    boxCheck:SetChecked(db.floating)
    yellCheck:SetChecked(db.yell)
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
        if db.floating == nil then db.floating = true end
        db.tab = db.tab or "All"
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
    if event == "CHAT_MSG_CHANNEL" then
        local number = select(8, ...)
        if not db.channels[number] then return end
    elseif not db.yell then
        return
    end
    AddPost(author, msg)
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
