-- LayerlessBridge: passive read-only listener for LayerlessLFG's
-- "LLFG" v2 addon messages. Sends zero messages and modifies nothing.
local _, ns = ...

local PREFIX = "LLFG"
local VERSION = "2"
local FS, RS = "~", ";"
local TTL = 180
local TOMB = 120

local FIELDS = {
	"kind", "src", "name", "seq", "classID", "level", "activityID",
	"members", "needs", "note", "age", "reporter", "hops", "roles", "style",
}
local NUM = {
	seq = true, classID = true, level = true, activityID = true,
	members = true, age = true, hops = true, style = true,
}

local Listener = {
	items = {},
	tomb = {},
	fullNames = {},
	localNames = {},
	me = nil,
	lastHeard = nil,
	peers = {},
	peerList = {},
	pullListings = 0,
	onRoster = nil,
	recentPulls = {},
	onChanged = function() end,
}
ns.Listener = Listener

local function plain(v)
	if issecretvalue and issecretvalue(v) then return nil end
	if canaccessvalue and not canaccessvalue(v) then return nil end
	return v
end
ns.plain = plain

local function strip(name)
	name = plain(name)
	if type(name) ~= "string" then return nil end
	name = name:gsub("%-.*$", "")
	return (name ~= "") and name or nil
end
ns.strip = strip

local function playerName()
	local full = GetUnitName and plain(GetUnitName("player", true))
	if type(full) == "string" and full:find(" ", 1, true) then
		return (full:gsub("%-.*$", ""))
	end
	local first, last = UnitName("player")
	first, last = plain(first), plain(last)
	local realm = GetRealmName and plain(GetRealmName())
	if type(last) == "string" and last ~= "" and last ~= realm then
		return (first or "?") .. " " .. last
	end
	return (type(first) == "string" and (first:gsub("%-.*$", "")) or "?")
end

function Listener.LayerlessEnabled()
	local db = _G.LayerlessLFGDB
	return type(db) == "table" and db.enabled == true and db.ruleset ~= nil
end

function Listener.Ruleset()
	local db = _G.LayerlessLFGDB
	return (type(db) == "table" and db.ruleset) or nil
end

function Listener.ChannelName()
	local ruleset = Listener.Ruleset()
	if not ruleset then return nil end
	local fac = (UnitFactionGroup("player") == "Horde") and "H" or "A"
	return "LayerlessLFG" .. fac .. ruleset
end

local function isOurChannel(...)
	local name = Listener.ChannelName()
	if not name then return false end
	for i = 1, select("#", ...) do
		local v = plain(select(i, ...))
		if type(v) == "string" and v:find(name, 1, true) then
			return true
		end
	end
	return false
end

--------------------------------------------------------------- wire codec --
local function split(s, sep)
	local out, start = {}, 1
	while true do
		local i = s:find(sep, start, true)
		if not i then
			out[#out + 1] = s:sub(start)
			return out
		end
		out[#out + 1] = s:sub(start, i - 1)
		start = i + 1
	end
end

local function decodeListing(s)
	local parts = split(s, FS)
	if #parts ~= #FIELDS then return nil end
	local l = {}
	for i, f in ipairs(FIELDS) do
		local v = parts[i]
		if NUM[f] then
			v = tonumber(v)
			if not v then return nil end
		end
		l[f] = v
	end
	if (l.kind ~= "G" and l.kind ~= "S") or (l.src ~= "A" and l.src ~= "B") or l.name == "" then
		return nil
	end
	return l
end

local function decodeMessage(msg)
	if type(msg) ~= "string" or #msg < 2 or msg:sub(1, 1) ~= VERSION then return nil end
	local kind, body = msg:sub(2, 2), msg:sub(3)
	if kind == "L" then
		local list = {}
		for _, rec in ipairs(split(body, RS)) do
			local l = decodeListing(rec)
			if l then list[#list + 1] = l end
		end
		return kind, list
	elseif kind == "X" then
		return kind, split(body, FS)
	end
	return nil
end

function Listener.ParseRoles(s)
	local t, h, d = tostring(s or ""):match("^(%d+)%.(%d+)%.(%d+)$")
	return tonumber(t) or 0, tonumber(h) or 0, tonumber(d) or 0
end

--------------------------------------------------------------- full names --
function Listener:LearnName(full)
	if type(full) ~= "string" then return end
	local first = full:match("^(%S+) ")
	if not first then return end
	local cur = self.fullNames[first]
	if cur == nil then
		self.fullNames[first] = full
	elseif cur and cur ~= full then
		self.fullNames[first] = false
	end
end

function Listener:ResolveName(name, sender)
	if type(name) ~= "string" or name:find(" ", 1, true) then return name end
	if sender and sender:sub(1, #name + 1) == name .. " " then return sender end
	return self.fullNames[name] or name
end

local function parseChannelList(text)
	local names = {}
	for part in tostring(text or ""):gmatch("[^,]+") do
		local n = part:gsub("^%s+", ""):gsub("%s+$", ""):gsub("^[%*@]+", "")
		if n ~= "" then names[#names + 1] = n end
	end
	return names
end

------------------------------------------------------------ listing store --
function Listener.Key(l)
	if l.src == "A" then
		return "A:" .. l.name .. ":" .. tostring(l.seq)
	end
	return "B:" .. l.name .. ":" .. tostring(l.activityID)
end

function Listener:Upsert(l, now)
	local key = Listener.Key(l)
	local t = self.tomb[key]
	if t and t > now then return false end
	local born = now - math.max(0, l.age or 0)
	if born < now - TTL then return false end
	local cur = self.items[key]
	if cur and cur.born >= born - 1 then return false end
	l.key, l.born, l.age = key, born, nil
	self.items[key] = l
	if l.src == "A" then
		local post = math.floor((l.seq or 0) / 10)
		for k, other in pairs(self.items) do
			if k ~= key and other.src == "A" and other.name == l.name and math.floor((other.seq or 0) / 10) < post then
				self.items[k] = nil
			end
		end
	end
	return true
end

function Listener:Remove(key, now)
	self.items[key] = nil
	self.tomb[key] = now + TOMB
end

function Listener:Prune(now)
	local cutoff = now - TTL
	local changed = false
	for k, l in pairs(self.items) do
		if l.born < cutoff then
			self.items[k] = nil
			changed = true
		end
	end
	for k, t in pairs(self.tomb) do
		if t <= now then self.tomb[k] = nil end
	end
	return changed
end

function Listener:Wipe()
	self.items = {}
	self.tomb = {}
	self.lastHeard = nil
end

function Listener:Count()
	local n = 0
	for _ in pairs(self.items) do n = n + 1 end
	return n
end

function Listener:Sorted()
	local out, addonNames = {}, {}
	for _, l in pairs(self.items) do
		if l.src == "A" then addonNames[l.name] = true end
	end
	for _, l in pairs(self.items) do
		if not (l.src == "B" and addonNames[l.name]) then
			out[#out + 1] = l
		end
	end
	table.sort(out, function(a, b) return a.born > b.born end)
	return out
end

function Listener:RosterNames()
	local out = {}
	for _, n in ipairs(self.peerList) do out[#out + 1] = n end
	return out
end

function Listener:AddPeer(name)
	if type(name) ~= "string" or name == "" or name == self.me then return end
	if self.peers[name] then return end
	self.peers[name] = true
	self.peerList[#self.peerList + 1] = name
end

function Listener:RemovePeer(name)
	if not self.peers[name] then return end
	self.peers[name] = nil
	for i, n in ipairs(self.peerList) do
		if n == name then table.remove(self.peerList, i) break end
	end
end

function Listener:RefreshLocalNames()
	local names = {}
	if C_LFGList and C_LFGList.GetSearchResults and C_LFGList.GetSearchResultInfo then
		local ok, _, results = pcall(C_LFGList.GetSearchResults)
		if ok and type(results) == "table" then
			for _, id in ipairs(results) do
				local okI, info = pcall(C_LFGList.GetSearchResultInfo, id)
				if okI and type(info) == "table" then
					local leader = strip(info.leaderName)
					if leader then names[leader] = true end
				end
			end
		end
	end
	self.localNames = names
end

------------------------------------------------------------------ events --
local frame = CreateFrame("Frame")

local function onAddonMessage(prefix, text, chatType, sender)
	if prefix ~= PREFIX or not Listener.LayerlessEnabled() then return end
	sender = strip(sender) or ""
	local kind, data = decodeMessage(plain(text))
	if not kind then return end
	if not Listener.me then Listener.me = playerName() end
	Listener:LearnName(sender)
	if sender == Listener.me then return end

	local now, changed = GetTime(), false
	Listener.lastHeard = now
	Listener:AddPeer(sender)
	if chatType == "WHISPER" and kind == "L" then Listener.pullListings = Listener.pullListings + #data end
	if kind == "L" then
		for _, l in ipairs(data) do
			if chatType ~= "WHISPER" then
				if l.src == "A" then l.name = sender else l.reporter = sender end
			elseif l.src == "A" then
				l.name = Listener:ResolveName(l.name, sender)
			end
			l.reporter = Listener:ResolveName(l.reporter)
			if Listener:Upsert(l, now) then changed = true end
		end
	elseif kind == "X" then
		local src, name, key = data[1], data[2], data[3]
		if src == "A" and name == sender and key then
			Listener:Remove(key, now)
			changed = true
		end
	end
	if changed then Listener.onChanged() end
end

frame:SetScript("OnEvent", function(_, event, ...)
	if event == "ADDON_LOADED" then
		local addonName = (...)
		if type(addonName) == "string"
			and (addonName == "LayerlessBridge" or addonName:sub(1, 16) == "LayerlessBridge-") then
			if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
				pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
			end
			-- Hide chat output for our LayerlessLFG* channels: roster lists,
			-- join/leave notices. Events still fire; only display is filtered.
			local addFilter = ChatFrame_AddMessageEventFilter or (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter)
			if addFilter then
				for _, ev in ipairs({ "CHAT_MSG_CHANNEL", "CHAT_MSG_CHANNEL_NOTICE",
					"CHAT_MSG_CHANNEL_NOTICE_USER", "CHAT_MSG_CHANNEL_JOIN",
					"CHAT_MSG_CHANNEL_LEAVE", "CHAT_MSG_CHANNEL_LIST" }) do
					addFilter(ev, function(_, _, ...)
						if isOurChannel(...) then return true end
						return false
					end)
				end
			end
			-- Our "Q" pull pings whisper roster names; hide the "player not
			-- found" spam for names that turn out to be stale, same as
			-- Layerless LFG does for its own gossip peers.
			local addFilter = ChatFrame_AddMessageEventFilter or (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter)
			local notFound = ERR_CHAT_PLAYER_NOT_FOUND_S or ERR_CHAT_PLAYER_NOT_FOUND
			if addFilter and type(notFound) == "string" then
				local p = notFound:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%s", "(.+)")
				addFilter("CHAT_MSG_SYSTEM", function(_, _, msg)
					local who = type(msg) == "string" and msg:match("^" .. p .. "$")
					if not who then return false end
					who = who:gsub("%-.*$", "")
					if Listener.peers[who] then return true end
					if (Listener.recentPulls[who] or 0) > GetTime() - 15 then return true end
					return false
				end)
			end
		end
	elseif event == "PLAYER_ENTERING_WORLD" then
		Listener.me = playerName()
		if not Listener.pruneTicker and C_Timer and C_Timer.NewTicker then
			Listener.pruneTicker = C_Timer.NewTicker(5, function()
				if Listener:Prune(GetTime()) then Listener.onChanged() end
			end)
		end
	elseif event == "CHAT_MSG_ADDON" then
		onAddonMessage(...)
	elseif event == "CHAT_MSG_CHANNEL_LIST" then
		if isOurChannel(select(2, ...)) then
			local listText = plain((...))
			if type(listText) == "string" then
				Listener.peers, Listener.peerList = {}, {}
				for _, n in ipairs(parseChannelList(listText)) do
					Listener:LearnName(n)
					Listener:AddPeer(n)
				end
				if Listener.onRoster then Listener.onRoster() end
			end
		end
	elseif event == "CHAT_MSG_CHANNEL_JOIN" or event == "CHAT_MSG_CHANNEL_LEAVE" then
		local _, sender = ...
		if isOurChannel(select(3, ...)) then
			sender = strip(sender)
			if sender then
				if event == "CHAT_MSG_CHANNEL_JOIN" then
					Listener:LearnName(sender)
					Listener:AddPeer(sender)
				else
					Listener:RemovePeer(sender)
				end
			end
		end
	elseif event == "LFG_LIST_SEARCH_RESULTS_RECEIVED" then
		Listener:RefreshLocalNames()
		Listener.onChanged()
	end
end)

for _, ev in ipairs({
	"ADDON_LOADED", "PLAYER_ENTERING_WORLD", "CHAT_MSG_ADDON",
	"CHAT_MSG_CHANNEL_LIST", "CHAT_MSG_CHANNEL_JOIN", "CHAT_MSG_CHANNEL_LEAVE",
	"LFG_LIST_SEARCH_RESULTS_RECEIVED",
}) do
	pcall(frame.RegisterEvent, frame, ev)
end
