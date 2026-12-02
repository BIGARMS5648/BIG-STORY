-- Big Story: the story window and the minimap button.
local ADDON, ns = ...
local L, S, R = ns.L, ns.Summarizer, ns.Recorder

local UI = { tab = "summary", follow = true }
ns.UI = UI

local WIDTH, HEIGHT = 620, 540
local TEXT_WIDTH = WIDTH - 72

local function Button(parent, text, width)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    b:SetText(text)
    return b
end

function UI:Create()
    if self.frame then return end

    local f = CreateFrame("Frame", "BigStoryFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(WIDTH, HEIGHT)
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = 32,
        insets = { left = 11, right = 12, top = 12, bottom = 11 },
    })
    f:Hide()
    table.insert(UISpecialFrames, "BigStoryFrame") -- Esc closes it
    self.frame = f

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -18)
    title:SetText(L.TITLE)

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -6, -6)

    -- zone selector: < zone >  [current zone]
    local prev = Button(f, "<", 26)
    prev:SetPoint("TOPLEFT", 22, -44)
    prev:SetScript("OnClick", function() UI:Cycle(-1) end)
    local nextB = Button(f, ">", 26)
    nextB:SetPoint("LEFT", prev, "RIGHT", 4, 0)
    nextB:SetScript("OnClick", function() UI:Cycle(1) end)
    self.prev, self.next = prev, nextB

    local current = Button(f, L.CURRENT_ZONE, 100)
    current:SetPoint("TOPRIGHT", -24, -44)
    current:SetScript("OnClick", function()
        UI.zone, UI.follow, UI.resetScroll = R.CurrentZone(), true, true
        UI:Refresh()
    end)

    local zoneText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    zoneText:SetPoint("LEFT", nextB, "RIGHT", 10, 0)
    zoneText:SetPoint("RIGHT", current, "LEFT", -10, 0)
    zoneText:SetJustifyH("LEFT")
    self.zoneText = zoneText

    -- tabs
    self.tabs = {}
    local tabDefs = {
        { key = "summary", text = L.TAB_SUMMARY },
        { key = "chronicle", text = L.TAB_CHRONICLE },
        { key = "export", text = L.TAB_EXPORT },
    }
    local last
    for _, def in ipairs(tabDefs) do
        local b = Button(f, def.text, 100)
        if last then b:SetPoint("LEFT", last, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", 22, -74) end
        b:SetScript("OnClick", function()
            UI.tab, UI.resetScroll = def.key, true
            UI:Refresh()
        end)
        self.tabs[def.key] = b
        last = b
    end

    -- summary / chronicle text
    local sf = CreateFrame("ScrollFrame", "BigStoryScrollFrame", f, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", 24, -106)
    sf:SetPoint("BOTTOMRIGHT", -42, 44)
    local child = CreateFrame("Frame", nil, sf)
    child:SetSize(TEXT_WIDTH, 10)
    sf:SetScrollChild(child)
    local text = child:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    text:SetPoint("TOPLEFT", 0, -2)
    text:SetWidth(TEXT_WIDTH)
    text:SetJustifyH("LEFT")
    text:SetJustifyV("TOP")
    if text.SetSpacing then text:SetSpacing(3) end
    self.scroll, self.child, self.text = sf, child, text

    -- export text (selectable)
    local esf = CreateFrame("ScrollFrame", "BigStoryExportScrollFrame", f, "UIPanelScrollFrameTemplate")
    esf:SetPoint("TOPLEFT", 24, -106)
    esf:SetPoint("BOTTOMRIGHT", -42, 44)
    local eb = CreateFrame("EditBox", nil, esf)
    eb:SetMultiLine(true)
    eb:SetAutoFocus(false)
    eb:SetMaxLetters(0)
    eb:SetFontObject(ChatFontNormal)
    eb:SetWidth(TEXT_WIDTH)
    eb:SetScript("OnEscapePressed", eb.ClearFocus)
    eb:SetScript("OnTextChanged", function(box, userInput)
        if userInput then -- read only
            box:SetText(UI.exportText or "")
            box:HighlightText()
        end
    end)
    esf:SetScrollChild(eb)
    esf:EnableMouse(true)
    esf:SetScript("OnMouseDown", function() eb:SetFocus() end)
    esf:Hide()
    self.exportScroll, self.edit = esf, eb

    local selectAll = Button(f, L.SELECT_ALL, 100)
    selectAll:SetPoint("BOTTOMRIGHT", -24, 16)
    selectAll:SetScript("OnClick", function()
        eb:SetFocus()
        eb:HighlightText()
    end)
    self.selectAll = selectAll

    local hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("BOTTOMLEFT", 24, 20)
    hint:SetPoint("RIGHT", selectAll, "LEFT", -10, 0)
    hint:SetJustifyH("LEFT")
    self.hint = hint

    f:SetScript("OnShow", function() UI:Refresh() end)
end

function UI:Cycle(delta)
    local zones = self.zones
    if not zones or #zones == 0 then return end
    local idx = 0
    for i, z in ipairs(zones) do
        if z == self.zone then idx = i end
    end
    if idx == 0 then idx = 1 else idx = ((idx - 1 + delta) % #zones) + 1 end
    self.zone, self.follow, self.resetScroll = zones[idx], false, true
    self:Refresh()
end

function UI:Refresh()
    local f = self.frame
    if not f or not f:IsShown() then return end

    local records = R:CompletedRecords()
    local current = R.CurrentZone()
    if self.follow or not self.zone then self.zone = current end
    self.zones = S.ZoneList(records, current)
    local model = S.Build(self.zone, records)

    self.zoneText:SetText(self.zone or L.UNKNOWN_ZONE)
    local many = #self.zones > 1
    if many then self.prev:Enable(); self.next:Enable() else self.prev:Disable(); self.next:Disable() end
    for key, b in pairs(self.tabs) do
        if key == self.tab then b:LockHighlight() else b:UnlockHighlight() end
    end

    if self.tab == "export" then
        self.scroll:Hide()
        self.exportScroll:Show()
        self.selectAll:Show()
        self.hint:SetText(L.EXPORT_HINT)
        self.exportText = S.RenderExport(model)
        self.edit:SetText(self.exportText)
        self.edit:SetCursorPosition(0)
        if self.resetScroll then self.exportScroll:SetVerticalScroll(0) end
    else
        self.exportScroll:Hide()
        self.edit:ClearFocus()
        self.scroll:Show()
        self.selectAll:Hide()
        self.hint:SetText(L.SUMMARY_HINT)
        local body
        if self.tab == "chronicle" then
            body = S.RenderChronicle(model)
        else
            body = S.RenderSummary(model)
            if R.serverCompletedCount and R.unrecordedCount and R.unrecordedCount > 0 then
                body = body .. "\n\n" .. L.C_DIM
                    .. L.FOOTER_UNRECORDED:format(R.serverCompletedCount, R.unrecordedCount) .. L.C_END
            end
        end
        self.text:SetText(body)
        self.child:SetHeight(self.text:GetStringHeight() + 20)
        if self.resetScroll then self.scroll:SetVerticalScroll(0) end
    end
    self.resetScroll = false
end

function UI:Show(zone)
    self:Create()
    if zone and zone ~= "" then
        self.zone, self.follow = zone, false
    else
        self.zone, self.follow = R.CurrentZone(), true
    end
    self.resetScroll = true
    if self.frame:IsShown() then self:Refresh() else self.frame:Show() end
end

function UI:Toggle()
    if self.frame and self.frame:IsShown() then
        self.frame:Hide()
    else
        self:Show()
    end
end

function UI:OnZoneChanged()
    if self.frame and self.frame:IsShown() and self.follow then
        self.resetScroll = true
        self:Refresh()
    end
end

-- Key binding (Bindings.xml)
function BigStory_Toggle()
    UI:Toggle()
end

---------------------------------------------------------------------------
-- Minimap button (no libraries needed)
---------------------------------------------------------------------------

local function PlaceMinimapButton(b, angle)
    local r = (Minimap:GetWidth() / 2) + 10
    local a = math.rad(angle)
    b:ClearAllPoints()
    b:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
end

function UI:CreateMinimapButton()
    if self.minimapButton or not Minimap then return end
    local settings = R.db.settings
    settings.minimap = settings.minimap or { hide = false, angle = 200 }

    local b = CreateFrame("Button", "BigStoryMinimapButton", Minimap)
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(20, 20)
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetPoint("TOPLEFT", 7, -5)
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetSize(17, 17)
    icon:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    icon:SetPoint("TOPLEFT", 7, -6)
    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetPoint("TOPLEFT")

    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnClick", function() UI:Toggle() end)
    b:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function(btn)
            local mx, my = Minimap:GetCenter()
            local px, py = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            px, py = px / scale, py / scale
            settings.minimap.angle = math.deg(math.atan2(py - my, px - mx))
            PlaceMinimapButton(btn, settings.minimap.angle)
        end)
    end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Big Story")
        GameTooltip:AddLine(L.MINIMAP_TIP, 1, 1, 1)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)

    PlaceMinimapButton(b, settings.minimap.angle or 200)
    if settings.minimap.hide then b:Hide() end
    self.minimapButton = b
end

function UI:ToggleMinimapButton()
    local m = R.db.settings.minimap
    m.hide = not m.hide
    if self.minimapButton then
        if m.hide then self.minimapButton:Hide() else self.minimapButton:Show() end
    end
    return not m.hide
end
