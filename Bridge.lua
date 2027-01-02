-- LayerlessBridge: shows LayerlessLFG cross-layer listings directly
-- inside LFG Forever without modifying either addon or tainting Blizzard UI.
local _, ns = ...
local Listener = ns.Listener
local plain = ns.plain
local strip = ns.strip

local Bridge = {
	attached = false,
	remoteCount = 0,
	lastRemoteSig = nil,
	lastLocal = nil,
	askedRemote = {},
	injected = setmetatable({}, { __mode = "k" }),
	lastAction = 0,
}
ns.Bridge = Bridge

local ROW_TEMPLATE = "LFGBrowseSearchEntryTemplate"
local DIVIDER_GROUP = "group"
local DIVIDER_SOLO = "solo"
local OTHER_COLOR = "|cffb48cff"
local COUNT_COLOR = "|cffffff00"
local RULESETS = { P = "PVP", N = "PVE", X = "RPPVP", R = "RP" }
local RULESET_ORDER = { "P", "N", "X", "R" }
ns.OTHER_COLOR = OTHER_COLOR
ns.RULESETS = RULESETS
ns.RULESET_ORDER = RULESET_ORDER
local INSTANCE_CATEGORIES = { [2] = true, [114] = true }
local ROLE_SLOTS_BY_SIZE = {
	[5]  = { TANK = 1, HEALER = 1, DAMAGER = 3 },
	[10] = { TANK = 2, HEALER = 2, DAMAGER = 6 },
	[20] = { TANK = 2, HEALER = 4, DAMAGER = 14 },
	[40] = { TANK = 3, HEALER = 8, DAMAGER = 29 },
}
local DEFAULT_ROLE_SLOTS = ROLE_SLOTS_BY_SIZE[5]

local PLAYSTYLE_KEYS = {}
if Enum and Enum.LFGEntryGeneralPlaystyle then
	local P = Enum.LFGEntryGeneralPlaystyle
	PLAYSTYLE_KEYS = {
		{ key = "Learning",   value = P.Learning },
		{ key = "FunRelaxed", value = P.FunRelaxed },
		{ key = "FunSerious", value = P.FunSerious },
		{ key = "Expert",     value = P.Expert },
	}
end

local GROUP_CRITERIA = {
	{ field = "tankAvailable",   role = "T", available = true },
	{ field = "healerAvailable", role = "H", available = true },
	{ field = "damageAvailable", role = "D", available = true },
	{ field = "hasTank",         role = "T", available = false },
	{ field = "hasHealer",       role = "H", available = false },
}

local function db()
	LayerlessBridgeDB = LayerlessBridgeDB or { enabled = true }
	if LayerlessBridgeDB.enabled == nil then LayerlessBridgeDB.enabled = true end
	if LayerlessBridgeDB.showMinimap == nil then LayerlessBridgeDB.showMinimap = true end
	if LayerlessBridgeDB.showBadge == nil then LayerlessBridgeDB.showBadge = true end
	if LayerlessBridgeDB.minimapAngle == nil then LayerlessBridgeDB.minimapAngle = 195 end
	return LayerlessBridgeDB
end
ns.db = db

function Bridge.Enabled()
	return db().enabled == true
end

-- Layerless LFG's slash handler prints "All layers on/off"; silence it.
local function callLayerless(cmd)
	if not (SlashCmdList and SlashCmdList.LAYERLESSLFG) then return end
	local realPrint = print
	print = function() end
	local ok, err = pcall(SlashCmdList.LAYERLESSLFG, cmd)
	print = realPrint
	if not ok then error(err, 0) end
end

local function pullListings(count)
	if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
	local peers = Listener:RosterNames()
	if #peers == 0 then return end
	count = math.min(count or 3, #peers)
	for i = 1, count do
		local j = math.random(i, #peers)
		peers[i], peers[j] = peers[j], peers[i]
		Listener.recentPulls[peers[i]] = GetTime()
		pcall(C_ChatInfo.SendAddonMessage, "LLFG", "2Q", "WHISPER", peers[i])
	end
end

Listener.onRoster = function() pullListings(8) end

-- Join the ruleset channel ourselves if needed, grab its roster, and run the
-- pull bursts + ticker. Idempotent: safe to call on every activation and on
-- login when the link is already enabled.
local function startPulls()
	local chan = Listener.ChannelName()
	if chan then
		local id = GetChannelName and GetChannelName(chan)
		if not (id and id > 0) and JoinTemporaryChannel then
			pcall(JoinTemporaryChannel, chan)
		end
		C_Timer.After(1.5, function()
			if ListChannelByName then pcall(ListChannelByName, chan) end
		end)
	end
	if Bridge.pullTicker then Bridge.pullTicker:Cancel() Bridge.pullTicker = nil end
	C_Timer.After(0.3, function() pullListings(8) end)
	C_Timer.After(1.5, function() pullListings(8) end)
	C_Timer.After(3, function() pullListings(8) end)
	C_Timer.After(6, function() pullListings(5) end)
	if C_Timer.NewTicker then
		Bridge.pullTicker = C_Timer.NewTicker(3, function() pullListings(3) end)
	end
end

local function activateLayerless(code)
	_G.LayerlessLFGDB = _G.LayerlessLFGDB or {}
	if code then _G.LayerlessLFGDB.ruleset = code end
	if not _G.LayerlessLFGDB.ruleset then return false end
	if not Listener.LayerlessEnabled() then
		_G.LayerlessLFGDB.enabled = false
		if SlashCmdList and SlashCmdList.LAYERLESSLFG then
			callLayerless("on")
		else
			_G.LayerlessLFGDB.enabled = true
		end
	end
	Bridge.linkStart = GetTime()
	startPulls()
	return true
end

local function deactivateLayerless()
	Bridge.linkStart = nil
	Listener.lastHeard = nil
	local chan = Listener.ChannelName()
	if chan and LeaveChannelByName then pcall(LeaveChannelByName, chan) end
	if Bridge.pullTicker then
		Bridge.pullTicker:Cancel()
		Bridge.pullTicker = nil
	end
	if not Listener.LayerlessEnabled() then return end
	if SlashCmdList and SlashCmdList.LAYERLESSLFG then
		callLayerless("off")
	elseif type(_G.LayerlessLFGDB) == "table" then
		_G.LayerlessLFGDB.enabled = false
	end
end

------------------------------------------------------------------ helpers --
local function tell(name)
	local fn = (ChatFrameUtil and ChatFrameUtil.SendTell) or ChatFrame_SendTell
	if fn and name then fn(name) end
end

local function canInvite()
	if plain(IsInGroup()) ~= true then return true end
	return plain(UnitIsGroupLeader("player")) == true
		or plain(UnitIsGroupAssistant("player")) == true
end

local function canOnlySuggestInvite()
	if plain(IsInGroup()) ~= true then return false end
	return plain(UnitIsGroupLeader("player")) == false
		and plain(UnitIsGroupAssistant("player")) == false
end

local function invitePlayer(name)
	if not name then return end
	if canOnlySuggestInvite() and C_PartyInfo and C_PartyInfo.IsPartyFull
		and plain(C_PartyInfo.IsPartyFull()) == true then
		if DEFAULT_CHAT_FRAME then
			DEFAULT_CHAT_FRAME:AddMessage(ERR_PARTY_FULL or "Your party is full.", 1, 1, 0)
		end
		return
	end
	if C_PartyInfo and C_PartyInfo.InviteUnit then
		C_PartyInfo.InviteUnit(name)
	elseif InviteUnit then
		InviteUnit(name)
	end
end

local function classToken(classID)
	local _, token = GetClassInfo(classID or 0)
	return token
end

local activityInfoCache = {}
local function getActivityInfo(id)
	if activityInfoCache[id] ~= nil then return activityInfoCache[id] or nil end
	if not (C_LFGList and C_LFGList.GetActivityInfoTable) then return nil end
	local ok, info = pcall(C_LFGList.GetActivityInfoTable, id)
	if ok and type(info) == "table" then
		activityInfoCache[id] = info
		return info
	end
	activityInfoCache[id] = false
	return nil
end

local function activityName(id)
	local info = getActivityInfo(id)
	if info then
		local name = (LFGUtil_GetActivityInfoName and LFGUtil_GetActivityInfoName(info)) or info.fullName
		if type(name) == "string" and name ~= "" then return name end
	end
	return "Activity " .. tostring(id)
end

local function activityCategory(id)
	local info = getActivityInfo(id)
	return (info and info.categoryID) or 0
end

local function roleSlotsFor(activityID)
	local info = getActivityInfo(activityID)
	if not info then return nil end
	if INSTANCE_CATEGORIES[info.categoryID] and info.maxNumPlayers and info.maxNumPlayers > 0 then
		return ROLE_SLOTS_BY_SIZE[info.maxNumPlayers] or DEFAULT_ROLE_SLOTS
	end
	return DEFAULT_ROLE_SLOTS
end

local function getPlaystyleString(style)
	if not style or style <= 0 or not GetGeneralPlaystyleString then return "" end
	local ok, s = pcall(GetGeneralPlaystyleString, style)
	return (ok and type(s) == "string") and s or ""
end

local function playClick()
	if PlaySound and SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON then
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	end
end

------------------------------------------------------------------ filters --
local function matchesSearch(l, filterPanel)
	if not filterPanel then return true end
	local selected = filterPanel.selectedActivityIDs
	if type(selected) == "table" and #selected > 0 then
		for _, id in ipairs(selected) do
			if id == l.activityID then return true end
		end
		return false
	end
	local cat = filterPanel.selectedCategoryID or 0
	if cat > 0 then return activityCategory(l.activityID) == cat end
	return true
end

local function matchesPlaystyle(l, playstyles)
	if type(playstyles) ~= "table" or #PLAYSTYLE_KEYS == 0 then return true end
	local ticked = 0
	for _, entry in ipairs(PLAYSTYLE_KEYS) do
		if playstyles[entry.key] then ticked = ticked + 1 end
	end
	if ticked == 0 or ticked == #PLAYSTYLE_KEYS then return true end
	local style = l.style or 0
	if style <= 0 or getPlaystyleString(style) == "" then return true end
	for _, entry in ipairs(PLAYSTYLE_KEYS) do
		if entry.value == style then return playstyles[entry.key] == true end
	end
	return false
end

local function matchesSoloFilters(l, filters)
	if type(filters) ~= "table" then return true end
	local roles = filters.playerRoles
	if type(roles) == "table" then
		local anyRole = roles.tank or roles.healer or roles.dps
		local allRoles = roles.tank and roles.healer and roles.dps
		if anyRole and not allRoles then
			local t, h, d = Listener.ParseRoles(l.roles)
			-- Fail open if relayed solo player has unknown roles ("0.0.0").
			if (t + h + d) > 0 and not ((roles.tank and t > 0) or (roles.healer and h > 0) or (roles.dps and d > 0)) then
				return false
			end
		end
	end
	local classes = filters.playerClasses
	if type(classes) == "table" then
		local anyChecked = false
		for _, checked in pairs(classes) do
			if checked then anyChecked = true break end
		end
		if anyChecked then
			local token = classToken(l.classID)
			if token and classes[token] ~= true then return false end
		end
	end
	local levels = filters.playerLevels
	if type(levels) == "table" and (l.level or 0) > 0 then
		local minL, maxL = levels.min or 0, levels.max or 0
		if minL > 0 and l.level < minL then return false end
		if maxL > 0 and l.level > maxL then return false end
	end
	return matchesPlaystyle(l, filters.playstyles)
end

local function matchesGroupFilters(l, filters)
	if type(filters) ~= "table" then return true end
	local criteria = filters.groupFilters
	if type(criteria) == "table" then
		local anyChecked = false
		for _, rule in ipairs(GROUP_CRITERIA) do
			if criteria[rule.field] then anyChecked = true break end
		end
		if anyChecked then
			local t, h, d = Listener.ParseRoles(l.roles)
			local counts = { T = t, H = h, D = d }
			local slots = nil
			for _, rule in ipairs(GROUP_CRITERIA) do
				if criteria[rule.field] then
					local have = counts[rule.role] or 0
					if rule.available then
						if slots == nil then slots = roleSlotsFor(l.activityID) or false end
						if slots then
							local maxSlot = (rule.role == "T" and slots.TANK)
								or (rule.role == "H" and slots.HEALER)
								or slots.DAMAGER
							if have >= maxSlot then return false end
						end
					elseif have < 1 then
						return false
					end
				end
			end
		end
	end
	return matchesPlaystyle(l, filters.playstyles)
end

function Bridge:CollectRemote(localNames)
	if not (Bridge.Enabled() and Listener.LayerlessEnabled()) then
		return {}, {}, "off"
	end
	local ruleset = Listener.Ruleset()
	if ruleset ~= Bridge.seenRuleset then
		Bridge.seenRuleset = ruleset
		Listener:Wipe()
	end
	local filters = self.listPanel and self.listPanel.filters
	local me, seen = Listener.me, {}
	local groups, solos, sig = {}, {}, {}

	for _, l in ipairs(Listener:Sorted()) do
		if l.name ~= me
			and not (localNames and localNames[l.name])
			and not (Listener.localNames and Listener.localNames[l.name])
			and not seen[l.name]
			and (l.src == "A" or l.reporter ~= me)
			and matchesSearch(l, self.filterPanel)
			and ((l.kind == "S") and matchesSoloFilters(l, filters) or matchesGroupFilters(l, filters))
		then
			seen[l.name] = true
			local nodeData = { lbBridgeRemote = l }
			if l.kind == "S" then solos[#solos + 1] = nodeData else groups[#groups + 1] = nodeData end
			sig[#sig + 1] = l.key .. "@" .. math.floor(l.born or 0)
		end
	end
	local sigStr = table.concat(sig, ",")
	if #groups > 0 or #solos > 0 then
		Bridge.lastGoodRemote = { groups = groups, solos = solos, sig = sigStr }
		return groups, solos, sigStr
	end
	-- A refresh can legitimately filter every remote listing out momentarily;
	-- keep showing the last good set (minus anything since delisted or expired)
	-- instead of flickering to zero. Never do this while the user has an
	-- activity/category search selected — that would leak unrelated listings.
	local filters = self.listPanel and self.listPanel.filters
	local filterActive = false
	if type(filters) == "table" then
		local roles = filters.playerRoles
		if type(roles) == "table" then
			local anyRole = roles.tank or roles.healer or roles.dps
			if anyRole and not (roles.tank and roles.healer and roles.dps) then filterActive = true end
		end
		local classes = filters.playerClasses
		if type(classes) == "table" then
			for _, checked in pairs(classes) do
				if checked then filterActive = true break end
			end
		end
		local levels = filters.playerLevels
		if type(levels) == "table" and ((levels.min or 0) > 0 or (levels.max or 0) > 0) then filterActive = true end
		local styles = filters.playstyles
		if type(styles) == "table" and #PLAYSTYLE_KEYS > 0 then
			local ticked = 0
			for _, entry in ipairs(PLAYSTYLE_KEYS) do
				if styles[entry.key] then ticked = ticked + 1 end
			end
			if ticked > 0 and ticked < #PLAYSTYLE_KEYS then filterActive = true end
		end
		local criteria = filters.groupFilters
		if type(criteria) == "table" then
			for _, rule in ipairs(GROUP_CRITERIA) do
				if criteria[rule.field] then filterActive = true break end
			end
		end
	end
	local fp = self.filterPanel
	local searchActive = false
	if fp then
		local sel = fp.selectedActivityIDs
		if type(sel) == "table" and #sel > 0 then searchActive = true end
		if (fp.selectedCategoryID or 0) > 0 then searchActive = true end
	end
	local good = Bridge.lastGoodRemote
	if good and Listener:Count() > 0 and not (searchActive or filterActive) then
		local g, s = {}, {}
		for _, n in ipairs(good.groups) do
			local l = n.lbBridgeRemote
			if l and Listener.items[l.key] then g[#g + 1] = n end
		end
		for _, n in ipairs(good.solos) do
			local l = n.lbBridgeRemote
			if l and Listener.items[l.key] then s[#s + 1] = n end
		end
		if #g + #s > 0 then return g, s, good.sig end
	end
	return groups, solos, sigStr
end

-------------------------------------------------------- tooltip & menu ----
local function showRemoteTooltip(row)
	local l = row.lbBridgeRemote
	if not l then return end
	GameTooltip:SetOwner(row, "ANCHOR_NONE")
	GameTooltip:SetPoint("TOPLEFT", row, "TOPRIGHT", 8, 38)
	local token = classToken(l.classID)
	local c = (token and RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]) or NORMAL_FONT_COLOR
	GameTooltip:SetText(l.name, c.r, c.g, c.b)
	if l.level and l.level > 0 then
		local className = GetClassInfo(l.classID or 0)
		GameTooltip:AddLine((LEVEL_ABBR or "Lvl") .. " " .. l.level .. (className and (" " .. className) or ""), 1, 1, 1)
	end
	local ac = BRIGHTBLUE_FONT_COLOR or NORMAL_FONT_COLOR
	GameTooltip:AddLine(activityName(l.activityID), ac.r, ac.g, ac.b)
	local t, h, d = Listener.ParseRoles(l.roles)
	if l.kind == "G" then
		GameTooltip:AddLine(string.format(LFG_LIST_TOOLTIP_MEMBERS or "Members: %d (%d/%d/%d)", l.members or 1, t, h, d), 1, 1, 1)
	end
	local styleWord = getPlaystyleString(l.style)
	if styleWord ~= "" then GameTooltip:AddLine(styleWord, 0.85, 0.85, 0.85) end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(OTHER_COLOR .. "On another layer|r")
	local age = math.max(0, math.floor(GetTime() - (l.born or GetTime())))
	if l.src == "A" then
		GameTooltip:AddLine(string.format("Listed with Layerless LFG · %ds ago", age), 0.7, 0.7, 0.7)
	else
		GameTooltip:AddLine(string.format("Seen by %s · %ds ago", l.reporter or "unknown", age), 0.7, 0.7, 0.7)
	end
	GameTooltip:AddLine(
		l.kind == "G"
			and "Send them a message to ask for an invite. Accept the refresh prompt after joining to move to their layer."
			or "Invite them like any player; they'll be moved to your layer when they accept the refresh prompt.",
		0.6, 0.6, 0.6, true
	)
	GameTooltip:Show()
end

local function showRemoteMenu(row)
	local l = row.lbBridgeRemote
	if not l or not (MenuUtil and MenuUtil.CreateContextMenu) then return end
	MenuUtil.CreateContextMenu(nil, function(_, root)
		root:CreateTitle(l.name)
		root:CreateButton(SEND_MESSAGE or "Send Message", function() tell(l.name) end)
		if l.kind == "S" then
			if canOnlySuggestInvite() then
				root:CreateButton(SUGGEST_INVITE or "Suggest Invite", function() invitePlayer(l.name) end)
			else
				local btn = root:CreateButton(GROUP_INVITE or "Group Invite", function() invitePlayer(l.name) end)
				if btn and btn.SetEnabled then btn:SetEnabled(canInvite()) end
			end
		end
	end)
end

-------------------------------------------------------------- row widgets --
local function createActionButton(row, atlas, tooltipText)
	local btn = CreateFrame("Button", nil, row, "UIMenuButtonStretchTemplate")
	btn:SetSize(24, 22)
	btn.tooltipText = tooltipText
	btn:Hide()
	local icon = btn:CreateTexture(nil, "ARTWORK")
	icon:SetAtlas(atlas)
	icon:SetSize(13, 13)
	icon:SetPoint("CENTER", btn, "CENTER", 0, 0)
	btn.Icon = icon
	btn:SetHighlightTexture([[Interface\Buttons\UI-Common-MouseHilight]], "ADD")
	return btn
end

local function ensureRemoteWidgets(row)
	if not row.LBBridgeTag then
		local tag = row:CreateFontString(nil, "ARTWORK", "GameFontDisableLeft")
		tag:SetHeight(15)
		tag:SetWordWrap(false)
		tag:Hide()
		row.LBBridgeTag = tag
	end
	if not row.LBBridgeInvite then
		local inv = createActionButton(row, "common-button-list-plus", GROUP_INVITE or "Group Invite")
		inv:SetScript("OnClick", function()
			local l = row.lbBridgeRemote
			if not l or GetTime() - Bridge.lastAction < 1.5 then return end
			Bridge.lastAction = GetTime()
			playClick()
			invitePlayer(l.name)
		end)
		row.LBBridgeInvite = inv
	end
	if not row.LBBridgeAsk then
		local ask = createActionButton(row, "transmog-icon-chat", "Ask to Join")
		local check = ask:CreateTexture(nil, "OVERLAY")
		check:SetAtlas("groupfinder-icon-greencheckmark")
		check:SetSize(9, 11)
		check:SetPoint("CENTER", ask.Icon, "BOTTOMRIGHT", -1, 3)
		check:Hide()
		ask.Check = check
		ask:SetScript("OnClick", function(self)
			local l = row.lbBridgeRemote
			if not l then return end
			playClick()
			Bridge.askedRemote[l.key] = true
			self.Check:SetShown(true)
			self.tooltipText = "Ask to Join again"
			if GameTooltip:IsOwned(self) and self:GetScript("OnEnter") then
				self:GetScript("OnEnter")(self)
			end
			tell(l.name)
		end)
		row.LBBridgeAsk = ask
	end
	for _, btn in ipairs({ row.LBBridgeInvite, row.LBBridgeAsk }) do
		btn:ClearAllPoints()
		if row.LFGFInvite then
			btn:SetAllPoints(row.LFGFInvite)
		else
			btn:SetPoint("RIGHT", row, "RIGHT", -4, 0)
		end
	end
	if not row.LFGFInvite and row.DataDisplay then
		row.DataDisplay:SetPoint("RIGHT", row.LBBridgeInvite, "LEFT", -2, -1)
	end
end

local function onClickWrapper(self, button)
	if self.lbBridgeRemote then
		if button == "RightButton" then playClick(); showRemoteMenu(self) end
		return
	end
	if self.lbBridgeOrigClick then return self.lbBridgeOrigClick(self, button) end
end

local function onEnterWrapper(self)
	if self.lbBridgeRemote then
		if self.Selected and not self.Selected:IsShown() and self.Highlight then self.Highlight:Show() end
		showRemoteTooltip(self)
		return
	end
	if self.lbBridgeOrigEnter then return self.lbBridgeOrigEnter(self) end
end

local function onLeaveWrapper(self)
	if self.lbBridgeRemote then
		if self.Highlight then self.Highlight:Hide() end
		GameTooltip:Hide()
		return
	end
	if self.lbBridgeOrigLeave then return self.lbBridgeOrigLeave(self) end
end

local function ensureRowScripts(row)
	if row:GetScript("OnClick") ~= onClickWrapper then
		row.lbBridgeOrigClick = row:GetScript("OnClick")
		row:SetScript("OnClick", onClickWrapper)
	end
	if row:GetScript("OnEnter") ~= onEnterWrapper then
		row.lbBridgeOrigEnter = row:GetScript("OnEnter")
		row:SetScript("OnEnter", onEnterWrapper)
	end
	if row:GetScript("OnLeave") ~= onLeaveWrapper then
		row.lbBridgeOrigLeave = row:GetScript("OnLeave")
		row:SetScript("OnLeave", onLeaveWrapper)
	end
end

local function hideLFGFOverlays(row)
	for _, key in ipairs({
		"LFGFInvite", "LFGFAskToJoin", "LFGFDelist",
		"LFGFRelation", "LFGFBosses", "LFGFZone", "LFGFPlaystyle",
		"LFGFNote", "LFGFNoteIcon", "LFGFRatingStrip",
	}) do
		if row[key] then row[key]:Hide() end
	end
	if row.LFGFClassBadges then
		for _, badge in ipairs(row.LFGFClassBadges) do badge:Hide() end
	end
end

function Bridge:ClearRemoteRow(row)
	row.lbBridgeRemote = nil
	if row.LBBridgeTag then row.LBBridgeTag:Hide() end
	if row.LBBridgeInvite then row.LBBridgeInvite:Hide() end
	if row.LBBridgeAsk then row.LBBridgeAsk:Hide() end
end

function Bridge:InitRemoteRow(row, l)
	row:UnregisterAllEvents()
	row:SetScript("OnEvent", nil)
	ensureRowScripts(row)
	ensureRemoteWidgets(row)
	hideLFGFOverlays(row)

	row.lbBridgeRemote = l
	row.resultID, row.isDelisted, row.hasSelf = nil, false, false
	row:Show()

	local token = classToken(l.classID)
	local solo = (l.kind == "S")
	if row.Selected then row.Selected:Hide() end
	if row.Highlight then row.Highlight:Hide() end
	if row.NewPlayerFriendlyIcon then row.NewPlayerFriendlyIcon:Hide() end
	if row.DiscordIcon then row.DiscordIcon:Hide() end

	if solo then
		row.PartyIcon:Hide()
		if token then
			row.ClassIcon:SetAtlas("groupfinder-icon-class-" .. token:lower(), false)
			row.ClassIcon:SetDesaturated(false)
			row.ClassIcon:SetAlpha(1)
			row.ClassIcon:Show()
		else
			row.ClassIcon:Hide()
		end
		if l.level and l.level > 0 then
			row.Level:SetFormattedText("%s %s", LEVEL_ABBR or "Lvl", l.level)
			row.Level:SetPoint("BOTTOMLEFT", row.Name, "BOTTOMRIGHT", 4, 0)
			row.Level:Show()
		else
			row.Level:Hide()
		end
		row.Name:ClearAllPoints()
		row.Name:SetPoint("TOPLEFT", row.PartyIcon, "TOPLEFT", tonumber(row.NameSoloOffsetX) or 5, tonumber(row.NameSoloOffsetY) or 0)
	else
		row.PartyIcon:Show()
		row.ClassIcon:Hide()
		row.Level:Hide()
		row.Name:ClearAllPoints()
		row.Name:SetPoint("TOPLEFT", row.PartyIcon, "TOPRIGHT", tonumber(row.NameGroupOffsetX) or 0, tonumber(row.NameGroupOffsetY) or 0)
	end

	row.ActivityName:ClearAllPoints()
	row.ActivityName:SetPoint("TOPLEFT", row.Name, "BOTTOMLEFT", 0, -2)

	local color = (token and RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]) or NORMAL_FONT_COLOR
	row.Name:SetWidth(0)
	row.Name:SetText(l.name)
	row.Name:SetTextColor(color.r, color.g, color.b)
	local maxW = tonumber(row.NameMaxWidth) or 200
	local okW, w = pcall(row.Name.GetWidth, row.Name)
	if okW and type(w) == "number" and w > maxW then row.Name:SetWidth(maxW) end
	row.Level:SetTextColor(GRAY_FONT_COLOR.r, GRAY_FONT_COLOR.g, GRAY_FONT_COLOR.b)

	row.ActivityName:SetText(activityName(l.activityID))
	row.ActivityName:SetTextColor(GRAY_FONT_COLOR.r, GRAY_FONT_COLOR.g, GRAY_FONT_COLOR.b)

	local tagText = " | " .. OTHER_COLOR .. "Other layer|r"
	local styleWord = getPlaystyleString(l.style)
	if styleWord ~= "" then tagText = tagText .. " | " .. styleWord end
	row.LBBridgeTag:ClearAllPoints()
	row.LBBridgeTag:SetPoint("BOTTOMLEFT", row.ActivityName, "BOTTOMRIGHT", 2, 0)
	row.LBBridgeTag:SetText(tagText)
	row.LBBridgeTag:SetTextColor(GRAY_FONT_COLOR.r, GRAY_FONT_COLOR.g, GRAY_FONT_COLOR.b)
	row.LBBridgeTag:Show()

	if solo then
		row.LBBridgeAsk:Hide()
		row.LBBridgeInvite:SetShown(canInvite())
	else
		row.LBBridgeInvite:Hide()
		local asked = Bridge.askedRemote[l.key] == true
		row.LBBridgeAsk.Check:SetShown(asked)
		row.LBBridgeAsk.tooltipText = asked and "Ask to Join again" or "Ask to Join"
		row.LBBridgeAsk:Show()
	end

	local t, h, d = Listener.ParseRoles(l.roles)
	local displayType = (Enum and Enum.LFGListDisplayType and Enum.LFGListDisplayType.RoleEnumerate) or nil
	local maxPlayers = 5
	if LFGBrowseUtil_GetBestDisplayTypeForActivityIDs then
		local ok, dt, mp = pcall(LFGBrowseUtil_GetBestDisplayTypeForActivityIDs, { l.activityID })
		if ok and dt then displayType, maxPlayers = dt, mp or maxPlayers end
	end
	if Enum and Enum.LFGListDisplayType and displayType == Enum.LFGListDisplayType.Comment then
		displayType = Enum.LFGListDisplayType.RoleEnumerate
	end
	if row.DataDisplay then
		row.DataDisplay:SetShown(displayType ~= nil)
		if displayType and LFGBrowseGroupDataDisplay_Update then
			pcall(LFGBrowseGroupDataDisplay_Update, row.DataDisplay, displayType, maxPlayers,
				{ TANK = t, HEALER = h, DAMAGER = d, NOROLE = 0 }, false, solo,
				{ tank = t > 0, healer = h > 0, dps = d > 0 }, "", false)
		end
	end
end

------------------------------------------------------------ data provider --
local function nodeData(node) return node and (node.GetData and node:GetData() or node.data) end
local function nodeChildren(node) return (node and (node.GetNodes and node:GetNodes() or node.nodes)) or {} end

local function extractLocal(provider)
	local out = { top = {}, group = {}, solo = {}, localNames = {} }
	if not (provider and provider.GetRootNode) then return out end
	for _, child in ipairs(nodeChildren(provider:GetRootNode())) do
		local d = nodeData(child)
		if type(d) == "table" and d.dividerType then
			local bucket = (d.dividerType == DIVIDER_SOLO) and out.solo or out.group
			for _, leaf in ipairs(nodeChildren(child)) do
				local ld = nodeData(leaf)
				if type(ld) == "table" and not ld.lbBridgeRemote then
					bucket[#bucket + 1] = ld
					if ld.resultID and C_LFGList and C_LFGList.GetSearchResultInfo then
						local ok, info = pcall(C_LFGList.GetSearchResultInfo, ld.resultID)
						local leader = ok and type(info) == "table" and strip(info.leaderName)
						if leader then out.localNames[leader] = true end
					end
				end
			end
		elseif type(d) == "table" and not d.lbBridgeRemote then
			out.top[#out.top + 1] = d
		end
	end
	return out
end

local function buildMergedProvider(localSnap, remoteGroups, remoteSolos, collapsedByDivider)
	local dp = CreateTreeDataProvider()
	for _, d in ipairs(localSnap.top) do dp:Insert(d) end

	local function insertSection(dividerType, locals, remotes)
		if #locals == 0 and #remotes == 0 then return end
		local sub = dp:Insert({ dividerType = dividerType })
		for _, d in ipairs(locals) do sub:Insert(d) end
		for _, d in ipairs(remotes) do sub:Insert(d) end
		local collapsed = collapsedByDivider and collapsedByDivider[dividerType] == true
		if TreeDataProviderConstants then
			sub:SetCollapsed(collapsed, TreeDataProviderConstants.RetainChildCollapse, TreeDataProviderConstants.SkipInvalidation)
		elseif collapsed then
			sub:SetCollapsed(true)
		end
	end

	insertSection(DIVIDER_GROUP, localSnap.group, remoteGroups)
	insertSection(DIVIDER_SOLO, localSnap.solo, remoteSolos)
	return dp
end

function Bridge:UpdateToggleLabel()
	local on = Bridge.Enabled() and (Listener.LayerlessEnabled() or self.switching == true)
	local count = self.remoteCount or 0
	if self.badge then
		self.badge:SetShown(on and count > 0)
	end
	if self.badgeLabel then
		self.badgeLabel:SetText("Layerless Bridge " .. COUNT_COLOR .. "+" .. count .. "|r")
	end
	if self.onStateChanged then self.onStateChanged() end
end

function Bridge:ApplyFromCache(force)
	if not self.attached or not self.lastLocal then return end
	local panel = self.listPanel
	if not panel or (panel.SearchingSpinner and panel.SearchingSpinner:IsShown()) or panel.listingsHidden then return end
	local remoteGroups, remoteSolos, sig = self:CollectRemote(self.lastLocal.localNames)
	if not force and sig == self.lastRemoteSig then
		self:UpdateToggleLabel()
		return
	end
	self.lastRemoteSig = sig
	self.remoteCount = #remoteGroups + #remoteSolos

	local merged = buildMergedProvider(self.lastLocal, remoteGroups, remoteSolos, panel.collapsedByDivider)
	self.injected[merged] = true
	if panel.NoResultsFound then
		panel.NoResultsFound:SetShown(merged:IsEmpty())
	end
	self.origSetDataProvider(panel.ScrollBox, merged, ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition)
	self:UpdateToggleLabel()
end

------------------------------------------------------------------ toggle UI --
local function switchRuleset(code)
	if not RULESETS[code] then return end
	local was = Listener.LayerlessEnabled()
	_G.LayerlessLFGDB = _G.LayerlessLFGDB or {}
	db().enabled = true
	Bridge.switching = false
	if was then deactivateLayerless() end
	_G.LayerlessLFGDB.ruleset = code
	Listener:Wipe()
	activateLayerless(code)
	playClick()
	Bridge:UpdateToggleLabel()
	Bridge:ApplyFromCache(true)
end
Bridge.SwitchRuleset = switchRuleset

function Bridge.SetAllLayersEnabled(want, owner)
	if want then
		if not Listener.Ruleset() and owner then
			askRuleset(owner)
			return false
		end
		db().enabled = true
		activateLayerless()
	else
		db().enabled = false
		deactivateLayerless()
	end
	playClick()
	Bridge:UpdateToggleLabel()
	Bridge:ApplyFromCache(true)
	return true
end

local function hideBlizzardToggle()
	local f = _G.LFGBrowseFrame
	if not (f and f.GetChildren) then return end
	for _, child in ipairs({ f:GetChildren() }) do
		if not child.lbBridgeHidden and child.GetObjectType and child:GetObjectType() == "CheckButton" then
			local lbl = child.Text or child.text
			local txt = lbl and lbl.GetText and plain(lbl:GetText())
			if type(txt) == "string" and txt:find("^All layers") then
				child.lbBridgeHidden = true
				child:Hide()
				hooksecurefunc(child, "Show", function(self) self:Hide() end)
			end
		end
	end
end

local function askRuleset(owner)
	if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
	MenuUtil.CreateContextMenu(owner, function(_, root)
		root:CreateTitle("Which ruleset are you playing on?")
		for _, code in ipairs(RULESET_ORDER) do
			root:CreateButton(RULESETS[code], function()
				switchRuleset(code)
			end)
		end
	end)
end

local function showToggleTooltip(btn)
	GameTooltip:SetOwner(btn, "ANCHOR_TOPLEFT")
	GameTooltip:SetText("Layerless Bridge")
	GameTooltip:AddLine("Shows cross-layer groups and players from Layerless LFG directly inside LFG Forever.", 1, 1, 1, true)
	local ruleset = Listener.Ruleset()
	if ruleset then
		GameTooltip:AddLine(" ")
		GameTooltip:AddDoubleLine("Ruleset", RULESETS[ruleset] or ruleset, 0.8, 0.8, 0.8, 1, 1, 1)
		GameTooltip:AddDoubleLine("Other layers shown", tostring(Bridge.remoteCount or 0), 0.8, 0.8, 0.8, 1, 1, 1)
	else
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("Click to pick your ruleset and enable cross-layer listings.", 1, 0.82, 0, true)
	end
	GameTooltip:Show()
end

local function createBadge(frame)
	local content = frame.Content or frame
	local btn = CreateFrame("Button", nil, content)
	btn:SetSize(220, 20)
	btn:SetPoint("BOTTOMLEFT", content, "BOTTOMLEFT", 8, 6)
	btn:SetFrameLevel(content:GetFrameLevel() + 10)

	local label = btn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	label:SetPoint("LEFT", btn, "LEFT", 8, 0)
	label:SetText("Layerless Bridge")

	btn:SetScript("OnClick", function()
		if Bridge.ToggleSettings then Bridge.ToggleSettings() end
	end)
	btn:SetScript("OnEnter", showToggleTooltip)
	btn:SetScript("OnLeave", GameTooltip_Hide)

	Bridge.badge = btn
	Bridge.badgeLabel = label
	btn:Hide()
end

------------------------------------------------------------------ attaching --
local function tryAttach()
	if Bridge.attached then return true end
	local frame = _G.LFGForeverFrame
	local panel = frame and frame.Content and frame.Content.ListPanel
	local scrollBox = panel and panel.ScrollBox
	local view = scrollBox and scrollBox.GetView and scrollBox:GetView()
	if not (view and view.elementFactory and view.SetElementFactory) then return false end

	Bridge.attached = true
	Bridge.frame = frame
	Bridge.listPanel = panel
	Bridge.filterPanel = frame.Content.FilterPanel

	local origFactory = view.elementFactory
	view:SetElementFactory(function(factory, elementData)
		local d = elementData and elementData.data
		if type(d) == "table" and d.lbBridgeRemote then
			factory(ROW_TEMPLATE, function(row) Bridge:InitRemoteRow(row, d.lbBridgeRemote) end)
			return
		end
		local function wrappedFactory(template, initializer)
			return factory(template, function(row, ...)
				if row and row.lbBridgeRemote then Bridge:ClearRemoteRow(row) end
				if initializer then return initializer(row, ...) end
			end)
		end
		return origFactory(wrappedFactory, elementData)
	end)

	local origExtent = view.elementExtentCalculator
	if view.SetElementExtentCalculator then
		view:SetElementExtentCalculator(function(dataIndex, elementData)
			local d = elementData and elementData.data
			if type(d) == "table" and d.lbBridgeRemote then
				return (view.GetTemplateExtent and view:GetTemplateExtent(ROW_TEMPLATE)) or 52
			end
			if origExtent then return origExtent(dataIndex, elementData) end
			return (view.GetTemplateExtent and view:GetTemplateExtent(ROW_TEMPLATE)) or 52
		end)
	end

	local origSet = scrollBox.SetDataProvider
	Bridge.origSetDataProvider = origSet
	scrollBox.SetDataProvider = function(self, provider, retain)
		if Bridge.injected[provider] then return origSet(self, provider, retain) end
		if (panel.SearchingSpinner and panel.SearchingSpinner:IsShown()) or panel.listingsHidden then
			if panel.SearchingSpinner and panel.SearchingSpinner:IsShown()
				and GetTime() - (Bridge.lastSearchPull or 0) > 8 then
				Bridge.lastSearchPull = GetTime()
				pullListings(5)
			end
			return origSet(self, provider, retain)
		end
		local localSnap = extractLocal(provider)
		Bridge.lastLocal = localSnap
		local remoteGroups, remoteSolos, sig = Bridge:CollectRemote(localSnap.localNames)
		Bridge.lastRemoteSig = sig
		Bridge.remoteCount = #remoteGroups + #remoteSolos
		if #remoteGroups == 0 and #remoteSolos == 0 then
			Bridge:UpdateToggleLabel()
			return origSet(self, provider, retain)
		end
		local merged = buildMergedProvider(localSnap, remoteGroups, remoteSolos, panel.collapsedByDivider)
		Bridge.injected[merged] = true
		if panel.NoResultsFound then panel.NoResultsFound:Hide() end
		Bridge:UpdateToggleLabel()
		return origSet(self, merged, retain)
	end

	createBadge(frame)

	frame:HookScript("OnShow", function()
		if Bridge.lastLocal then Bridge:ApplyFromCache(true) else Bridge:UpdateToggleLabel() end
	end)

	local existing = scrollBox.GetDataProvider and scrollBox:GetDataProvider()
	if existing and not panel.listingsHidden and not (panel.SearchingSpinner and panel.SearchingSpinner:IsShown()) then
		Bridge.lastLocal = extractLocal(existing)
		Bridge:ApplyFromCache(true)
	else
		Bridge:UpdateToggleLabel()
	end
	return true
end

local tryAttachHiss, refreshHiss
local refreshPending = false
Listener.onChanged = function()
	if refreshPending or not Bridge.attached or not (Bridge.frame and Bridge.frame:IsVisible()) then return end
	refreshPending = true
	C_Timer.After(0.4, function()
		refreshPending = false
		if Bridge.frame and Bridge.frame:IsVisible() and Bridge.lastLocal then
			Bridge:ApplyFromCache(false)
		end
		refreshHiss()
	end)
end

local watch = CreateFrame("Frame")
watch:RegisterEvent("PLAYER_ENTERING_WORLD")
watch:RegisterEvent("ADDON_LOADED")
watch:SetScript("OnEvent", function(_, event, name)
	if event == "ADDON_LOADED" then
		if name == "Blizzard_GroupFinder_VanillaStyle" then
			C_Timer.After(0, hideBlizzardToggle)
			C_Timer.After(0.5, function()
				hideBlizzardToggle()
				if _G.LFGBrowseFrame and not _G.LFGBrowseFrame.lbBridgeHooked then
					_G.LFGBrowseFrame.lbBridgeHooked = true
					_G.LFGBrowseFrame:HookScript("OnShow", hideBlizzardToggle)
				end
			end)
		end
		return
	end
	hideBlizzardToggle()
	if _G.LFGBrowseFrame and not _G.LFGBrowseFrame.lbBridgeHooked then
		_G.LFGBrowseFrame.lbBridgeHooked = true
		_G.LFGBrowseFrame:HookScript("OnShow", hideBlizzardToggle)
	end
	if Bridge.Enabled() and Listener.Ruleset() then
		if not Listener.LayerlessEnabled() then
			C_Timer.After(1, activateLayerless)
		else
			startPulls()
		end
	end
	tryAttachHiss()
	if _G.LFGEnhanced and not Bridge.hissAttached and not Bridge.hissTicker and C_Timer and C_Timer.NewTicker then
		Bridge.hissTicker = C_Timer.NewTicker(0.5, function()
			if tryAttachHiss() and Bridge.hissTicker then
				Bridge.hissTicker:Cancel()
				Bridge.hissTicker = nil
			end
		end)
	end
	if tryAttach() then return end
	if not Bridge.watchTicker and C_Timer and C_Timer.NewTicker then
		Bridge.watchTicker = C_Timer.NewTicker(0.25, function()
			if tryAttach() and Bridge.watchTicker then
				Bridge.watchTicker:Cancel()
				Bridge.watchTicker = nil
			end
		end)
	end
end)

---------------------------------------------------------------- HISS support --
-- "LFG - How It Should Be" renders browse results through pane:SetListings
-- with plain entry tables. We wrap that method on its groups/players panes
-- and append fabricated entries built from our listener cache.

local function hissRemoteId(l)
	Bridge.remoteIDs = Bridge.remoteIDs or {}
	local id = Bridge.remoteIDs[l.key]
	if not id then
		Bridge.remoteIDNext = (Bridge.remoteIDNext or 0) - 1
		id = Bridge.remoteIDNext
		Bridge.remoteIDs[l.key] = id
	end
	return id
end

local function hissEntry(l)
	local isGroup = l.kind == "G"
	local t, h, d = Listener.ParseRoles(l.roles)
	local token = classToken(l.classID)
	local className = select(1, GetClassInfo(l.classID or 0))
	local level = (l.level or 0) > 0 and math.floor(l.level) or nil
	local memberRoles = { TANK = t > 0, HEALER = h > 0, DAMAGER = d > 0 }
	local member = {
		name = l.name,
		class = token,
		className = className,
		level = level,
		isLeader = true,
		roles = memberRoles,
	}
	local actName = activityName(l.activityID)
	local numMembers = isGroup and math.max(2, tonumber(l.members) or 5) or 1
	local info = getActivityInfo(l.activityID)
	local capacity = info and info.maxNumPlayers
	local entry = {
		id = hissRemoteId(l),
		lbBridgeRemote = l,
		name = l.name,
		isGroup = isGroup,
		isDelisted = false,
		hasSelf = false,
		newPlayerFriendly = false,
		age = math.max(0, math.floor(GetTime() - (l.born or GetTime()))),
		numMembers = numMembers,
		memberCount = isGroup and numMembers or nil,
		title = "",
		comment = "",
		activities = { actName },
		activity = actName,
		activityIDs = { l.activityID },
		level = level,
		members = { member },
		leader = member,
		openings = { TANK = 1, HEALER = 1, DAMAGER = 1 },
		_nativeCacheSafe = false,
	}
	local pname = getPlaystyleString(l.style)
	if pname ~= "" then entry.playstyle = pname end
	if (l.style or 0) > 0 then entry.playstyleID = l.style end
	if isGroup then
		entry.roleCounts = { TANK = t, HEALER = h, DAMAGER = d }
		if capacity == 5 then entry.fivePlayerActivity = true
		elseif capacity == 10 then entry.tenPlayerActivity = true
		elseif capacity == 20 then entry.twentyPlayerActivity = true end
	else
		entry.class = token
		entry.className = className
		entry.roles = memberRoles
		for i, r in ipairs({ "TANK", "HEALER", "DAMAGER" }) do
			if memberRoles[r] then entry.role = i break end
		end
	end
	return entry
end

local function mergeHissEntries(kindIsGroup, nativeList)
	local addon = _G.LFGEnhanced
	Bridge.hissCounts = Bridge.hissCounts or {}
	if not (Bridge.Enabled() and Listener.LayerlessEnabled() and addon
		and addon.MatchesBrowseActivity) then
		Bridge.hissCounts[kindIsGroup and "g" or "p"] = 0
		Bridge:UpdateHissBadge()
		return nil
	end
	local seen = {}
	for _, e in ipairs(nativeList or {}) do
		if type(e) == "table" then
			if e.name then seen[e.name] = true end
			if e.leader and e.leader.name then seen[e.leader.name] = true end
		end
	end
	local settings = _G.LFGEnhancedCharacterDB
	local Filters = addon.Filters
	local prepared = (Filters and Filters.Prepare and type(settings) == "table")
		and Filters.Prepare(settings) or nil
	local out = nil
	for _, l in ipairs(Listener:Sorted()) do
		if (l.kind == "G") == kindIsGroup
			and l.name ~= Listener.me
			and not seen[l.name]
			and not (Listener.localNames and Listener.localNames[l.name])
			and (l.src == "A" or l.reporter ~= Listener.me)
		then
			local ok, entry = pcall(hissEntry, l)
			local passes = ok and entry ~= nil and addon.MatchesBrowseActivity(entry)
			if passes and Filters and Filters.Matches and type(settings) == "table" then
				local mok, m = pcall(Filters.Matches, entry, settings, prepared)
				passes = mok and m == true
			end
			if passes then
				out = out or {}
				out[#out + 1] = entry
			end
		end
	end
	Bridge.hissCounts = Bridge.hissCounts or {}
	Bridge.hissCounts[kindIsGroup and "g" or "p"] = out and #out or 0
	Bridge:UpdateHissBadge()
	if out then
		Bridge.remoteCount = math.max(Bridge.remoteCount or 0, #out)
		Bridge:UpdateToggleLabel()
	end
	return out
end

function Bridge:UpdateHissBadge()
	local lbl = Bridge.hissBadge
	if not lbl then return end
	local n = (Bridge.hissCounts and (Bridge.hissCounts.g or 0) + (Bridge.hissCounts.p or 0)) or 0
	lbl:SetShown(n > 0)
	lbl:SetText("Layerless Bridge " .. COUNT_COLOR .. "+" .. n .. "|r")
	local rc = Bridge.hissPanel and Bridge.hissPanel.resultCount
	if rc and rc.GetStringWidth then
		lbl:ClearAllPoints()
		lbl:SetPoint("LEFT", rc, "LEFT", (rc:GetStringWidth() or 0) + 8, 0)
	end
end

-- Rows are pooled frames; patch their OnClick once so remote entries whisper
-- the player instead of running HISS's native C_LFGList actions on a fake ID.
local function hookHissRows(pane)
	local function scan(frame)
		if not frame or frame.lbBridgeRowScanned then return end
		frame.lbBridgeRowScanned = true
		if frame.roleBar and frame.name and frame.GetScript then
			local orig = frame.GetScript and frame:GetScript("OnClick")
			if orig and not frame.lbBridgeClickHooked then
				frame.lbBridgeClickHooked = true
				frame:SetScript("OnClick", function(row, button, ...)
					local e = row.entry
					if e and e.lbBridgeRemote then
						if button ~= "RightButton" and e.lbBridgeRemote.name then
							ChatFrame_OpenChat(e.lbBridgeRemote.name)
						end
						return
					end
					return orig(row, button, ...)
				end)
			end
			for _, btnName in ipairs({ "invite", "request" }) do
				local btn = frame[btnName]
				if btn and btn.GetScript and not btn.lbBridgeClickHooked then
					local borig = btn:GetScript("OnClick")
					if borig then
						btn.lbBridgeClickHooked = true
						btn:SetScript("OnClick", function(b, ...)
							local row = b.GetParent and b:GetParent()
							local e = row and row.entry
							if e and e.lbBridgeRemote then
								if e.lbBridgeRemote.name then ChatFrame_OpenChat(e.lbBridgeRemote.name) end
								return
							end
							return borig(b, ...)
						end)
					end
				end
			end
		end
		for _, c in ipairs({ frame:GetChildren() }) do scan(c) end
	end
	scan(pane)
end

local function wrapHissPane(pane, isGroup)
	if pane.lbBridgeWrapped then return end
	pane.lbBridgeWrapped = true
	local orig = pane.SetListings
	pane.SetListings = function(self, list, resetScroll, titleOverride, hiddenCount, hideLevelColumn)
		self.lbBridgeSetArgs = { list, resetScroll, titleOverride, hiddenCount, hideLevelColumn }
		local ok, extra = pcall(mergeHissEntries, isGroup, list)
		if not ok then extra = nil end
		if extra then
			local merged = {}
			for i, e in ipairs(list or {}) do merged[i] = e end
			for _, e in ipairs(extra) do merged[#merged + 1] = e end
			list = merged
		end
		local he = _G.LFGEnhanced
		if he and he.IsBrowseSearching and he.IsBrowseSearching()
			and GetTime() - (Bridge.lastHissSearchPull or 0) > 8 then
			Bridge.lastHissSearchPull = GetTime()
			pullListings(5)
		end
		local ret = orig(self, list, resetScroll, titleOverride, hiddenCount, hideLevelColumn)
		hookHissRows(self)
		return ret
	end
end

tryAttachHiss = function()
	if Bridge.hissAttached or not _G.LFGEnhanced then return false end
	local f = _G.LFGBrowseFrame
	if not (f and f.GetChildren) then return false end
	for _, child in ipairs({ f:GetChildren() }) do
		local g, p = child.groups, child.players
		if g and p and g.SetListings and p.SetListings then
			wrapHissPane(g, true)
			wrapHissPane(p, false)
			Bridge.hissPanel = child
			Bridge.hissAttached = true
			if child.resultCount and not child.lbBridgeBadge then
				local lbl = child:CreateFontString(nil, "OVERLAY", "GameFontNormal")
				lbl:SetJustifyH("LEFT")
				child.lbBridgeBadge = lbl
				Bridge.hissBadge = lbl
				Bridge:UpdateHissBadge()
			end
			return true
		end
	end
	return false
end

refreshHiss = function()
	local panel = Bridge.hissPanel
	if not (panel and panel.IsVisible and panel:IsVisible()) then return end
	for _, pane in ipairs({ panel.groups, panel.players }) do
		local args = pane and pane.lbBridgeSetArgs
		if args then pane:SetListings(unpack(args)) end
	end
end

------------------------------------------------------------------- slash --
SLASH_LAYERLESSBRIDGE1 = "/layerlessbridge"
SLASH_LAYERLESSBRIDGE2 = "/llfgbridge"
SLASH_LAYERLESSBRIDGE3 = "/lbs"
SlashCmdList.LAYERLESSBRIDGE = function(msg)
	msg = (msg or ""):lower():gsub("^%s+", "")
	local function out(...) print("|cffb48cffLayerless Bridge:|r", ...) end
	if msg == "on" or msg == "off" then
		db().enabled = (msg == "on")
		if msg == "on" then activateLayerless() else deactivateLayerless() end
		Bridge:ApplyFromCache(true)
		out("All layers " .. (db().enabled and "on" or "off") .. ".")
	elseif msg == "list" then
		local items = Listener:Sorted()
		out(string.format("%d listing(s):", #items))
		for i = 1, #items do
			local l = items[i]
			local age = math.max(0, math.floor(GetTime() - (l.born or GetTime())))
			out(string.format("  %s - %s (%ds ago)", l.name, activityName(l.activityID), age))
		end
	elseif msg == "minimap" then
		db().showMinimap = not db().showMinimap
		if Bridge.UpdateMinimapVisibility then Bridge.UpdateMinimapVisibility() end
		out("minimap button " .. (db().showMinimap and "shown" or "hidden") .. ".")
	elseif msg == "status" then
		local ruleset = Listener.Ruleset()
		out(string.format("enabled=%s attached=%s hiss=%s llfg=%s ruleset=%s cached=%d shown=%d",
			tostring(Bridge.Enabled()), tostring(Bridge.attached), tostring(Bridge.hissAttached),
			tostring(Listener.LayerlessEnabled()), tostring(ruleset and RULESETS[ruleset] or "none"),
			Listener:Count(), Bridge.remoteCount or 0))
		local frame = _G.LFGForeverFrame
		local panel = frame and frame.Content and frame.Content.ListPanel
		local scrollBox = panel and panel.ScrollBox
		local view = scrollBox and scrollBox.GetView and scrollBox:GetView()
		out(string.format("frame=%s panel=%s scrollBox=%s view=%s factory=%s peers=%d pulled=%d",
			tostring(frame ~= nil), tostring(panel ~= nil), tostring(scrollBox ~= nil),
			tostring(view ~= nil), tostring(view ~= nil and view.elementFactory ~= nil and view.SetElementFactory ~= nil),
			#Listener:RosterNames(), Listener.pullListings or 0))
		out("/lbs | /lbs on | off | list | minimap | status")
	else
		if Bridge.ToggleSettings then Bridge.ToggleSettings() end
	end
end
SlashCmdList.LAYERLESSBRIDGE3 = SlashCmdList.LAYERLESSBRIDGE
