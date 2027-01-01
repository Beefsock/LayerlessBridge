-- LayerlessBridge: minimap button + settings & info panel.
-- Uses only confirmed WoW Forever templates and zero external libraries.
local _, ns = ...
local Listener = ns.Listener
local Bridge = ns.Bridge
local db = ns.db
local OTHER_COLOR = ns.OTHER_COLOR
local RULESETS = ns.RULESETS
local RULESET_ORDER = ns.RULESET_ORDER

local ICON_ATLAS = "friends-icon-tab-quickJoin"
local DEFAULT_ANGLE = 195
local BUTTON_SIZE = 31
local RADIUS_PAD = 5
local CORNER_INSET = 10

local minimapBtn, settingsFrame

local function isActive()
	return Bridge.Enabled() and (Listener.LayerlessEnabled() or Bridge.switching == true)
end

------------------------------------------------------------ minimap icon ---
local function placeMinimapButton(btn, angleDeg)
	if not (btn and Minimap) then return end
	local rad = math.rad(angleDeg or DEFAULT_ANGLE)
	local x, y = math.cos(rad), math.sin(rad)
	local halfW = (Minimap:GetWidth() or 140) / 2
	local halfH = (Minimap:GetHeight() or 140) / 2
	local shape = (type(GetMinimapShape) == "function") and GetMinimapShape() or "ROUND"
	if shape == "SQUARE" then
		local diag = math.sqrt(2)
		local ox = math.max(-halfW - RADIUS_PAD, math.min(halfW + RADIUS_PAD, x * (diag * halfW - CORNER_INSET)))
		local oy = math.max(-halfH - RADIUS_PAD, math.min(halfH + RADIUS_PAD, y * (diag * halfH - CORNER_INSET)))
		btn:ClearAllPoints()
		btn:SetPoint("CENTER", Minimap, "CENTER", ox, oy)
	else
		btn:ClearAllPoints()
		btn:SetPoint("CENTER", Minimap, "CENTER", x * (halfW + RADIUS_PAD), y * (halfH + RADIUS_PAD))
	end
end

local function updateMinimapVisual()
	if not minimapBtn then return end
	local on = isActive()
	minimapBtn:SetShown(db().showMinimap ~= false)

	-- Vivid dual-layer purple/cyan look when ON; muted grey when OFF.
	if on then
		minimapBtn.BackIcon:SetDesaturated(false)
		minimapBtn.BackIcon:SetVertexColor(0.38, 0.76, 1.0, 0.72)
		minimapBtn.Icon:SetDesaturated(false)
		minimapBtn.Icon:SetVertexColor(0.88, 0.60, 1.0, 1.0)
		minimapBtn.Bg:SetVertexColor(0.16, 0.08, 0.30, 1.0)
		minimapBtn.Border:SetVertexColor(0.82, 0.70, 1.0, 1.0)
		if not minimapBtn.GlowPulse:IsPlaying() then
			minimapBtn.Glow:Show()
			minimapBtn.GlowPulse:Play()
		end
	else
		minimapBtn.BackIcon:SetDesaturated(true)
		minimapBtn.BackIcon:SetVertexColor(0.45, 0.45, 0.45, 0.45)
		minimapBtn.Icon:SetDesaturated(true)
		minimapBtn.Icon:SetVertexColor(0.65, 0.65, 0.65, 0.9)
		minimapBtn.Bg:SetVertexColor(0.12, 0.12, 0.12, 0.95)
		minimapBtn.Border:SetVertexColor(0.75, 0.75, 0.75, 1.0)
		minimapBtn.GlowPulse:Stop()
		minimapBtn.Glow:Hide()
	end

	local count = Bridge.remoteCount or 0
	if on and db().showBadge ~= false and count > 0 then
		minimapBtn.BadgeText:SetText(count > 99 and "99+" or tostring(count))
		minimapBtn.Badge:Show()
	else
		minimapBtn.Badge:Hide()
	end
end

local function showMinimapTooltip(self)
	GameTooltip:SetOwner(self, "ANCHOR_LEFT")
	GameTooltip:SetText(OTHER_COLOR .. "Layerless Bridge|r")
	local on = isActive()
	local ruleset = Listener.Ruleset()
	GameTooltip:AddDoubleLine(
		"Status",
		on and ("On (" .. (RULESETS[ruleset] or "?") .. ")") or "Off",
		0.8, 0.8, 0.8,
		on and 0.4 or 1, on and 1 or 0.45, 0.45
	)
	GameTooltip:AddDoubleLine("Cached listings", tostring(Listener:Count()), 0.8, 0.8, 0.8, 1, 1, 1)
	GameTooltip:AddDoubleLine("Shown in LFG Forever", tostring(Bridge.remoteCount or 0), 0.8, 0.8, 0.8, 1, 1, 1)
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine("Left-click: Open settings & info", 0.9, 0.9, 0.9)
	GameTooltip:AddLine("Right-click: Toggle Layerless LFG link", 0.9, 0.9, 0.9)
	GameTooltip:AddLine("Drag: Move button", 0.65, 0.65, 0.65)
	GameTooltip:Show()
end

local function buildMinimapButton()
	if minimapBtn or not Minimap then return end
	local btn = CreateFrame("Button", "LayerlessBridgeMinimapButton", Minimap)
	btn:SetSize(BUTTON_SIZE, BUTTON_SIZE)
	btn:SetFrameStrata("MEDIUM")
	btn:SetFixedFrameStrata(true)
	btn:SetFrameLevel(8)
	btn:SetFixedFrameLevel(true)
	btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	btn:RegisterForDrag("LeftButton")
	btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

	-- Deep violet circular backing.
	local bg = btn:CreateTexture(nil, "BACKGROUND")
	bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	bg:SetSize(24, 24)
	bg:SetPoint("CENTER", btn, "CENTER", 0, 0)
	btn.Bg = bg

	-- Subtle pulsing arcane halo behind the emblem.
	local glow = btn:CreateTexture(nil, "BORDER")
	glow:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
	glow:SetBlendMode("ADD")
	glow:SetVertexColor(0.68, 0.35, 1.0, 0.45)
	glow:SetSize(30, 30)
	glow:SetPoint("CENTER", btn, "CENTER", 0, 0)
	btn.Glow = glow

	local pulse = glow:CreateAnimationGroup()
	pulse:SetLooping("BOUNCE")
	local fade = pulse:CreateAnimation("Alpha")
	fade:SetFromAlpha(0.18)
	fade:SetToAlpha(0.62)
	fade:SetDuration(1.8)
	fade:SetSmoothing("IN_OUT")
	btn.GlowPulse = pulse

	-- Back "second layer" silhouette slightly offset up-left (cyan).
	local backIcon = btn:CreateTexture(nil, "ARTWORK", nil, 0)
	backIcon:SetAtlas(ICON_ATLAS)
	backIcon:SetSize(16, 16)
	backIcon:SetPoint("CENTER", btn, "CENTER", -2, 2)
	btn.BackIcon = backIcon

	-- Front "main layer" emblem (vivid lavender).
	local icon = btn:CreateTexture(nil, "ARTWORK", nil, 1)
	icon:SetAtlas(ICON_ATLAS)
	icon:SetSize(16, 16)
	icon:SetPoint("CENTER", btn, "CENTER", 1.5, -1.5)
	btn.Icon = icon

	-- Rim ring tinted cool silver-violet.
	local border = btn:CreateTexture(nil, "OVERLAY", nil, 0)
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	border:SetSize(50, 50)
	border:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
	btn.Border = border

	-- Live count badge on the bottom-right corner.
	local badge = CreateFrame("Frame", nil, btn)
	badge:SetSize(16, 14)
	badge:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 3, -2)
	badge:SetFrameLevel(btn:GetFrameLevel() + 2)
	local badgeBg = badge:CreateTexture(nil, "BACKGROUND")
	badgeBg:SetAllPoints(badge)
	badgeBg:SetColorTexture(0.28, 0.12, 0.50, 0.95)
	local badgeText = badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	badgeText:SetPoint("CENTER", badge, "CENTER", 0, 0)
	local fontPath, _, fontFlags = badgeText:GetFont()
	if fontPath then badgeText:SetFont(fontPath, 9, fontFlags or "OUTLINE") end
	badge:Hide()
	btn.Badge = badge
	btn.BadgeText = badgeText

	btn:SetScript("OnMouseDown", function(self)
		if not self.isDown then
			self.isDown = true
			self.Icon:AdjustPointsOffset(1, -1)
			self.BackIcon:AdjustPointsOffset(1, -1)
		end
	end)
	local function release(self)
		if self.isDown then
			self.isDown = false
			self.Icon:AdjustPointsOffset(-1, 1)
			self.BackIcon:AdjustPointsOffset(-1, 1)
		end
	end
	btn:SetScript("OnMouseUp", release)
	btn:SetScript("OnHide", release)

	btn:SetScript("OnClick", function(self, mouseButton)
		if mouseButton == "RightButton" then
			Bridge.SetAllLayersEnabled(not isActive(), self)
		else
			Bridge.ToggleSettings()
		end
	end)

	btn:SetScript("OnEnter", function(self)
		if not self.dragging then showMinimapTooltip(self) end
	end)
	btn:SetScript("OnLeave", GameTooltip_Hide)

	btn:SetScript("OnDragStart", function(self)
		self.dragging = true
		self.dragAngle = db().minimapAngle or DEFAULT_ANGLE
		self:LockHighlight()
		GameTooltip_Hide()
		self:SetScript("OnUpdate", function()
			local mx, my = Minimap:GetCenter()
			local cx, cy = GetCursorPosition()
			local scale = Minimap:GetEffectiveScale() or 1
			if not (mx and my) then return end
			local angle = math.deg(math.atan2(cy / scale - my, cx / scale - mx))
			self.dragAngle = angle
			placeMinimapButton(self, angle)
		end)
	end)
	btn:SetScript("OnDragStop", function(self)
		self:SetScript("OnUpdate", nil)
		self:UnlockHighlight()
		self.dragging = false
		db().minimapAngle = self.dragAngle or DEFAULT_ANGLE
	end)

	minimapBtn = btn
	placeMinimapButton(btn, db().minimapAngle)
	updateMinimapVisual()
end

------------------------------------------------------- settings & info UI --
local function updateSettingsPanel()
	if not settingsFrame then return end
	local on = isActive()
	local ruleset = Listener.Ruleset()
	local llfgOn = Listener.LayerlessEnabled()

	local t = GetTime()
	local started = Bridge.linkStart or 0
	local heard = Listener.lastHeard or 0
	local connecting = (not llfgOn) or ((t - started) < 3 and (t - heard) > 3)
	settingsFrame._connecting = connecting
	if not Bridge.Enabled() then
		settingsFrame._connecting = false
		settingsFrame.LinkStatus:SetText("|cffff6666Off|r")
	elseif connecting then
		local dots = ("."):rep(1 + (math.floor(t * 2) % 3))
		settingsFrame.LinkStatus:SetText("|cffffcc44Connecting" .. dots .. "|r")
	else
		settingsFrame.LinkStatus:SetText("|cff55ff77Connected|r")
	end
	settingsFrame.RulesetVal:SetText(ruleset and (OTHER_COLOR .. (RULESETS[ruleset] or ruleset) .. "|r") or "|cffffcc44Not set|r")
	settingsFrame.CachedVal:SetText(tostring(Listener:Count()))
	settingsFrame.ShownVal:SetText(tostring(Bridge.remoteCount or 0))

	settingsFrame.LinkCheck:SetChecked(on)

	for code, b in pairs(settingsFrame.RulesetButtons) do
		local selected = (ruleset == code and on)
		b:SetEnabled(not selected)
		if b.ActiveGlow then b.ActiveGlow:SetShown(ruleset == code) end
	end
end

local function makeStatRow(parent, labelText, yOffset)
	local label = parent:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	label:SetPoint("TOPLEFT", parent, "TOPLEFT", 12, yOffset)
	label:SetTextColor(0.82, 0.82, 0.88)
	label:SetText(labelText)

	local val = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	val:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -12, yOffset)
	val:SetJustifyH("RIGHT")
	return val
end

local function makeCheckbox(parent, text, x, y, onClick)
	local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	cb:SetSize(24, 24)
	cb:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	local lbl = cb.Text or cb.text
	if not lbl then
		lbl = cb:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		lbl:SetPoint("LEFT", cb, "RIGHT", 2, 0)
	end
	lbl:SetFontObject("GameFontHighlightSmall")
	lbl:SetText(text)
	cb:SetScript("OnClick", function(self)
		onClick(self, self:GetChecked() and true or false)
	end)
	return cb
end

local function buildSettingsFrame()
	if settingsFrame then return settingsFrame end
	local f = CreateFrame("Frame", "LayerlessBridgeSettingsFrame", UIParent)
	f:SetSize(344, 300)
	f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
	f:SetFrameStrata("DIALOG")
	f:SetToplevel(true)
	f:EnableMouse(true)
	f:SetMovable(true)
	f:SetClampedToScreen(true)
	f:Hide()

	local content = CreateFrame("Frame", nil, f, "PortraitFrameTemplateNoCloseButton")
	content:SetAllPoints(f)
	content:SetTitle("Layerless Bridge")
	content:SetPortraitAtlasRaw(ICON_ATLAS)
	local portrait = content.GetPortrait and content:GetPortrait()
	if portrait and portrait.SetVertexColor then
		portrait:SetVertexColor(0.84, 0.56, 1.0, 1.0)
	end

	local close = CreateFrame("Button", nil, f, "UIPanelCloseButtonNoScripts")
	close:SetPoint("TOPRIGHT")
	close:SetScript("OnClick", function() f:Hide() end)

	local dragBar = CreateFrame("Button", nil, content, "PanelDragBarTemplate")
	dragBar:SetAllPoints(content.TitleContainer)
	dragBar:Init(f)

	-- Live status card.
	local statusBox = CreateFrame("Frame", nil, content, "InsetFrameTemplate")
	statusBox:SetPoint("TOPLEFT", content, "TOPLEFT", 10, -64)
	statusBox:SetPoint("TOPRIGHT", content, "TOPRIGHT", -10, -64)
	statusBox:SetHeight(108)

	local sTitle = statusBox:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	sTitle:SetPoint("TOPLEFT", statusBox, "TOPLEFT", 12, -10)
	sTitle:SetText(OTHER_COLOR .. "Live Status|r")

	f.LinkCheck = makeCheckbox(statusBox, "Layerless LFG link", 8, -24, function(self, want)
		Bridge.SetAllLayersEnabled(want, self)
		updateSettingsPanel()
	end)
	f.LinkStatus = statusBox:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	f.LinkStatus:SetPoint("TOPRIGHT", statusBox, "TOPRIGHT", -12, -34)
	f.LinkStatus:SetJustifyH("RIGHT")

	f.RulesetVal = makeStatRow(statusBox, "Ruleset", -56)
	f.CachedVal  = makeStatRow(statusBox, "Cross-layer listings", -73)
	f.ShownVal   = makeStatRow(statusBox, "Shown in LFG Forever", -90)

	-- Controls card.
	local ctrlBox = CreateFrame("Frame", nil, content, "InsetFrameTemplate")
	ctrlBox:SetPoint("TOPLEFT", statusBox, "BOTTOMLEFT", 0, -8)
	ctrlBox:SetPoint("TOPRIGHT", statusBox, "BOTTOMRIGHT", 0, -8)
	ctrlBox:SetHeight(56)

	local rLabel = ctrlBox:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	rLabel:SetPoint("TOPLEFT", ctrlBox, "TOPLEFT", 12, -10)
	rLabel:SetTextColor(0.85, 0.85, 0.90)
	rLabel:SetText("Ruleset:")

	f.RulesetButtons = {}
	local btnW = 70
	for i, code in ipairs(RULESET_ORDER) do
		local b = CreateFrame("Button", nil, ctrlBox, "UIPanelButtonTemplate")
		b:SetSize(btnW, 22)
		b:SetPoint("TOPLEFT", ctrlBox, "TOPLEFT", 12 + (i - 1) * (btnW + 6), -26)
		b:SetText(RULESETS[code])

		local glow = b:CreateTexture(nil, "OVERLAY")
		glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
		glow:SetBlendMode("ADD")
		glow:SetVertexColor(0.76, 0.48, 1.0, 0.75)
		glow:SetPoint("TOPLEFT", b, "TOPLEFT", -10, 8)
		glow:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 10, -8)
		glow:Hide()
		b.ActiveGlow = glow

		b:SetScript("OnClick", function()
			Bridge.SwitchRuleset(code)
			updateSettingsPanel()
		end)
		f.RulesetButtons[code] = b
	end

	-- Action buttons footer.
	local openBtn = CreateFrame("Button", nil, content, "UIPanelButtonTemplate")
	openBtn:SetSize(152, 24)
	openBtn:SetPoint("BOTTOMLEFT", content, "BOTTOMLEFT", 12, 16)
	openBtn:SetText("Open LFG Forever")
	openBtn:SetScript("OnClick", function()
		if SlashCmdList and SlashCmdList.LFGFOREVER then
			SlashCmdList.LFGFOREVER("")
		end
	end)

	local listBtn = CreateFrame("Button", nil, content, "UIPanelButtonTemplate")
	listBtn:SetSize(152, 24)
	listBtn:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", -12, 16)
	listBtn:SetText("Print List")
	listBtn:SetScript("OnClick", function()
		if SlashCmdList and SlashCmdList.LAYERLESSBRIDGE then
			SlashCmdList.LAYERLESSBRIDGE("list")
		end
	end)

	-- Refresh live counters once per second while open.
	f:SetScript("OnShow", function()
		updateSettingsPanel()
		if C_Timer and C_Timer.NewTicker and not f.refreshTicker then
			f.refreshTicker = C_Timer.NewTicker(1, updateSettingsPanel)
			f.animTicker = C_Timer.NewTicker(0.4, function()
				if settingsFrame and settingsFrame._connecting then updateSettingsPanel() end
			end)
		end
	end)
	f:SetScript("OnHide", function()
		if f.refreshTicker then
			f.refreshTicker:Cancel()
			f.refreshTicker = nil
		end
		if f.animTicker then
			f.animTicker:Cancel()
			f.animTicker = nil
		end
	end)

	tinsert(UISpecialFrames, "LayerlessBridgeSettingsFrame")
	settingsFrame = f
	return f
end

------------------------------------------------------------------ wiring ---
function Bridge.ToggleSettings()
	local f = buildSettingsFrame()
	if f:IsShown() then
		f:Hide()
	else
		f:Show()
	end
end

function Bridge.UpdateMinimapVisibility()
	updateMinimapVisual()
end

Bridge.onStateChanged = function()
	updateMinimapVisual()
	if settingsFrame and settingsFrame:IsShown() then
		updateSettingsPanel()
	end
end

local initFrame = CreateFrame("Frame")
initFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
initFrame:SetScript("OnEvent", function()
	buildMinimapButton()
	updateMinimapVisual()
end)
