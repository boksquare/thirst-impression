local _, ns = ...
local L = ns.L

-- Sharing reviews between addon users.
--   R  one review, sent when a mage saves/edits/deletes.
--   H  digest of all reviews in 64 buckets.
--   B  full contents of one bucket, sent in reply to a differing digest.
-- Every message also carries the protocol (v) and addon version (av); older
-- clients ignore fields they don't know.
-- Every client merges what it hears, so all copies converge.
--
-- Routes: a hidden custom channel (realm-wide), plus guild, party/raid and
-- whispers to known peers. Custom channels can be taken over by whoever owns
-- them, so a hijacked channel is marked bad and the next one is used, and
-- peers that the channel can't reach are synced by whisper.

local Comm = {}
ns.Comm = Comm
table.insert(ns.modules, Comm)

Comm.PREFIX = "ThirstImp"
Comm.CHANNELS = {
	"ThirstImpression", "ThirstImpression2", "ThirstImpression3", "ThirstImpression4", "ThirstImpression5",
}
Comm.PROTOCOL = 2
Comm.MIN_PROTOCOL = 2   -- 1 = betas without the served-customer check; ignored
Comm.UPDATE_PLAYERS = 2 -- players on a newer version before we say so
Comm.HELLO_INTERVAL = 900
Comm.BUCKET_COOLDOWN = 60    -- don't resend the same bucket on the same route more often than this
Comm.ROWS_PER_MSG = 30
Comm.BAD_RETRY = 86400       -- retry a hijacked channel after a day
Comm.PEER_TTL = 30 * 86400
Comm.PEER_MAX = 300
Comm.WHISPER_PEERS = 5       -- peers whispered per hello round
Comm.CHANNEL_FRESH = 1800    -- peers heard on the channel this recently aren't whispered
Comm.OFFLINE_BACKOFF = 3600
Comm.GROUP_HELLO_COOLDOWN = 60

-- Notices that mean someone hostile controls the channel.
local HIJACK_NOTICES = { WRONG_PASSWORD = true, BANNED = true, PLAYER_KICKED = true, PLAYER_BANNED = true }

local AceComm = LibStub("AceComm-3.0")
local Serializer = LibStub("AceSerializer-3.0")
local Deflate = LibStub("LibDeflate")
AceComm:Embed(Comm)

-- Game API, swappable for tests.
Comm.api = {
	GetChannelName = function(...) return GetChannelName(...) end,
	Join = function(name) return (JoinTemporaryChannel or JoinChannelByName)(name) end,
	Leave = function(name) return LeaveChannelByName(name) end,
	IsInGuild = function() return IsInGuild() end,
	IsInGroup = function() return IsInGroup() end,
	IsInRaid = function() return IsInRaid() end,
	-- Name of the channel at a chat index (1-20), or nil if the slot is empty.
	ChannelAt = function(i)
		local _, name = GetChannelName(i)
		return name
	end,
	Swap = C_ChatInfo and C_ChatInfo.SwapChatChannelsByChannelIndex
		and function(a, b) return C_ChatInfo.SwapChatChannelsByChannelIndex(a, b) end,
	MAX_CHANNELS = MAX_WOW_CHAT_CHANNELS or 20,
}
local api = Comm.api

local channel           -- name of the channel in use (or being joined)
local pending = {}      -- [route] = { [bucket] = true }
local lastSent = {}     -- [route .. "#" .. bucket] = GetTime()
local seen = {}         -- [route] = { [bucket] = { h = digest, at = GetTime() } }
local heardOnChannel = {} -- [peer] = GetTime()
local whispered = {}    -- [peer] = GetTime() of our last whisper hello
local offlineUntil = {} -- [peer] = GetTime()
local lastGroupHello = -math.huge
local lastChannelHello = -math.huge
local flushQueued = false

local function CDB()
	local db = ns.db.comm
	if not db then
		db = { bad = {}, peers = {} }
		ns.db.comm = db
	end
	return db
end

local function Lower(s)
	return type(s) == "string" and s:lower() or nil
end

local OURS = {}
for _, name in ipairs(Comm.CHANNELS) do OURS[name:lower()] = name end

-- Channel -------------------------------------------------------------------

function Comm.ChannelName()
	return channel
end

function Comm.ChannelID()
	if not channel then return nil end
	local id = ns.Safe(api.GetChannelName(channel))
	return (type(id) == "number" and id > 0) and id or nil
end

local function IsBad(name)
	local t = CDB().bad[name]
	return t ~= nil and ns.Now() - t < Comm.BAD_RETRY
end

local function PickChannel()
	for _, name in ipairs(Comm.CHANNELS) do
		if not IsBad(name) then return name end
	end
end

local function HideChannel()
	local remove = (ChatFrameUtil and ChatFrameUtil.RemoveChannel) or ChatFrame_RemoveChannel
	if not (remove and channel) then return end
	for i = 1, (NUM_CHAT_WINDOWS or 10) do
		local cf = _G["ChatFrame" .. i]
		if cf then pcall(remove, cf, channel) end
	end
end

-- Moves our channel after every other joined channel, one slot per step,
-- so General, Trade etc. keep their usual /1, /2 ... numbers. Steps are spaced
-- out so it works whether the game applies a swap at once or a moment later.
local move = { note = "none", queued = false, blockedUntil = 0 }

local function NextOccupied(id)
	for i = id + 1, api.MAX_CHANNELS do
		if ns.Safe(api.ChannelAt(i)) then return i end
	end
end

-- Chat colors are keyed by slot; keep them with their channel, like Blizzard's chat settings do.
local function SwapColors(i, j)
	if type(ChatTypeInfo) ~= "table" then return end
	local a, b = "CHANNEL" .. i, "CHANNEL" .. j
	ChatTypeInfo[a], ChatTypeInfo[b] = ChatTypeInfo[b], ChatTypeInfo[a]
end

local function MoveStep()
	move.queued = false
	local id = Comm.ChannelID()
	local last = move.last
	move.last = nil
	if last then
		if id ~= last.to then
			move.note = ("swap %d>%d had no effect"):format(last.from, last.to)
			move.blockedUntil = GetTime() + 60
			return
		end
		SwapColors(last.from, last.to)
	end
	if not id then return end
	local nextId = NextOccupied(id)
	if not nextId then
		if last then move.note = "moved to " .. id end
		return
	end
	if not api.Swap then move.note = "no swap API"; return end
	local ok, err = pcall(api.Swap, id, nextId)
	if not ok then
		move.note = "swap error: " .. tostring(err)
		move.blockedUntil = GetTime() + 60
		return
	end
	move.last = { from = id, to = nextId }
	Comm.MoveToEnd()
end

function Comm.MoveToEnd()
	if move.queued or GetTime() < move.blockedUntil then return end
	move.queued = true
	C_Timer.After(1, MoveStep)
end

-- True once any channel other than ours is joined (default channels are in).
local function OthersJoined()
	for i = 1, api.MAX_CHANNELS do
		local name = ns.Safe(api.ChannelAt(i))
		if type(name) == "string" and not OURS[name:lower()] then return true end
	end
	return false
end

-- Base channel name from a chat event's channelString ("5. Name") / baseName args.
local function EventChannel(channelString, baseName)
	baseName = Lower(ns.Safe(baseName))
	if baseName and baseName ~= "" then return OURS[baseName] end
	channelString = ns.Safe(channelString)
	if type(channelString) ~= "string" then return nil end
	return OURS[channelString:gsub("^%d+%.%s*", ""):lower()]
end

local function ChannelFilter(_, _, _, _, _, channelString, _, _, _, _, baseName)
	return EventChannel(channelString, baseName) ~= nil
end

-- Hides "No player named X is currently playing." for our own whisper hellos:
-- the name (without any "-Realm") is compared with players whispered in the
-- last 10s. Names can contain spaces on WoW: Forever ("Waterboy Juhsun").
local notFoundPattern
local function SystemFilter(_, _, msg)
	msg = ns.Safe(msg)
	if type(msg) ~= "string" or not ERR_CHAT_PLAYER_NOT_FOUND_S then return false end
	if not notFoundPattern then
		notFoundPattern = "^" .. ERR_CHAT_PLAYER_NOT_FOUND_S:gsub("([%^%$%(%)%.%[%]%*%+%-%?])", "%%%1")
			:gsub("%%s", "(.+)") .. "$"
	end
	local name = msg:match(notFoundPattern)
	local base = name and name:match("^[^%-]+")
	if not base then return false end
	base = base:lower()
	local hit = false
	for key, at in pairs(whispered) do
		if GetTime() - at <= 10 and key:match("^[^%-]+"):lower() == base then
			offlineUntil[key] = GetTime() + Comm.OFFLINE_BACKOFF
			hit = true
		end
	end
	return hit
end

local function AddFilters()
	local add = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
	if not add then return end
	for _, ev in ipairs({ "CHAT_MSG_CHANNEL", "CHAT_MSG_CHANNEL_NOTICE", "CHAT_MSG_CHANNEL_NOTICE_USER",
		"CHAT_MSG_CHANNEL_JOIN", "CHAT_MSG_CHANNEL_LEAVE" }) do
		pcall(add, ev, ChannelFilter)
	end
	pcall(add, "CHAT_MSG_SYSTEM", SystemFilter)
end

-- Joins the best channel if not in one. Also called from clicks and /ti:
-- Forever may require a hardware event to join channels.
function Comm.EnsureJoined()
	if Comm.ChannelID() then return true end
	channel = PickChannel()
	if not channel then return false end -- every channel hijacked: whispers/guild/party only
	pcall(api.Join, channel)
	C_Timer.After(2, Comm.OnJoined)
	return false
end

function Comm.OnJoined()
	if not Comm.ChannelID() then return end
	HideChannel()
	Comm.MoveToEnd()
	if GetTime() - lastChannelHello > Comm.BUCKET_COOLDOWN then
		lastChannelHello = GetTime()
		C_Timer.After(10, function() Comm.SendHello("CHANNEL") end)
	end
end

-- Marks a channel bad and moves on to the next one.
function Comm.Hijacked(name, leave)
	CDB().bad[name] = ns.Now()
	if name ~= channel then return end
	channel = nil
	heardOnChannel = {} -- peers on the old channel may now need whispers
	if leave then pcall(api.Leave, name) end
	C_Timer.After(1, Comm.EnsureJoined)
end

local function OnNotice(notice, _, _, channelString, _, _, _, _, baseName)
	local name = EventChannel(channelString, baseName)
	notice = ns.Safe(notice)
	if notice == "YOU_JOINED" or notice == "YOU_CHANGED" then Comm.MoveToEnd() end
	if not name or name ~= channel then return end
	if notice == "PASSWORD_CHANGED" then
		-- New users can no longer join: everyone moves on together.
		Comm.Hijacked(name, true)
	elseif HIJACK_NOTICES[notice] then
		-- Only act if we actually lost the channel.
		C_Timer.After(1, function()
			if channel == name and not Comm.ChannelID() then Comm.Hijacked(name, false) end
		end)
	end
end

-- Sending -------------------------------------------------------------------

local function Locked()
	if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown then
		local ok, locked = pcall(C_ChatInfo.InChatMessagingLockdown)
		return ok and ns.Safe(locked) == true
	end
	return false
end

local function Encode(msg)
	return Deflate:EncodeForWoWAddonChannel(Deflate:CompressDeflate(Serializer:Serialize(msg)))
end

local function Decode(payload)
	if type(payload) ~= "string" or #payload > 200000 then return nil end
	local ok, msg = pcall(function()
		local raw = Deflate:DecodeForWoWAddonChannel(payload)
		raw = raw and Deflate:DecompressDeflate(raw)
		if not raw then return nil end
		local good, data = Serializer:Deserialize(raw)
		return good and data or nil
	end)
	if ok and type(msg) == "table" then return msg end
end

-- Same-realm players are whispered by name only. WoW: Forever gives no realm
-- name, so keys look like "Name-"; whispering that (with the "-") always fails.
local function WhisperTarget(key)
	local name, realm = key:match("^([^%-]+)%-(.*)$")
	if name and (realm == "" or realm == ns.realm) then return name end
	return key
end

local function IsWhisper(route)
	return route:sub(1, 2) == "W:"
end

-- route: "CHANNEL", "GUILD", "PARTY", "RAID" or "W:<Name-Realm>"
local function Send(msg, prio, route)
	if Locked() then return false end
	local dist, target
	if route == "CHANNEL" then
		local id = Comm.ChannelID()
		if not id then return false end
		dist, target = "CHANNEL", tostring(id)
	elseif IsWhisper(route) then
		dist, target = "WHISPER", WhisperTarget(route:sub(3))
	elseif route == "GUILD" or route == "PARTY" or route == "RAID" then
		dist = route
	else
		return false
	end
	msg.v = Comm.PROTOCOL
	msg.av = ns.version
	Comm:SendCommMessage(Comm.PREFIX, Encode(msg), dist, target, prio or "BULK")
	return true
end

local function GroupRoute()
	if not api.IsInGroup() then return nil end
	return api.IsInRaid() and "RAID" or "PARTY"
end

-- Live update: every broadcast route we have.
function Comm.SendReview(customer, author)
	local e = ns.Data.Get(customer, author)
	if not e then return end
	local msg = { t = "R", row = { customer, author, e.r, e.n, e.c, e.u, e.d and 1 or nil } }
	Send(msg, "NORMAL", "CHANNEL")
	if api.IsInGuild() then Send(msg, "NORMAL", "GUILD") end
	local group = GroupRoute()
	if group then Send(msg, "NORMAL", group) end
end

function Comm.SendHello(route)
	return Send({ t = "H", d = ns.Data.Digest() }, "BULK", route or "CHANNEL")
end

local function PrunePeers()
	local peers = CDB().peers
	local now = ns.Now()
	local list = {}
	for key, t in pairs(peers) do
		if now - t > Comm.PEER_TTL then
			peers[key] = nil
		else
			list[#list + 1] = key
		end
	end
	if #list > Comm.PEER_MAX then
		table.sort(list, function(a, b) return peers[a] > peers[b] end)
		for i = Comm.PEER_MAX + 1, #list do peers[list[i]] = nil end
	end
end

-- Whispers a hello to recently seen peers the channel isn't reaching.
function Comm.WhisperHellos()
	-- Only when the main channel isn't usable (taken over, or we were kicked).
	-- On it, online users are reached there, and whispers would mostly hit
	-- offline players and show "No player named ..." lines.
	local onChannel = Comm.ChannelID() ~= nil
	if onChannel and channel == Comm.CHANNELS[1] then return end
	local peers = CDB().peers
	local now = GetTime()
	local list = {}
	for key in pairs(peers) do
		local fresh = onChannel and heardOnChannel[key] and now - heardOnChannel[key] < Comm.CHANNEL_FRESH
		local offline = offlineUntil[key] and offlineUntil[key] > now
		if not fresh and not offline and key ~= ns.playerKey then list[#list + 1] = key end
	end
	table.sort(list, function(a, b) return peers[a] > peers[b] end)
	for i = 1, math.min(#list, Comm.WHISPER_PEERS) do
		whispered[list[i]] = now
		Comm.SendHello("W:" .. list[i])
	end
end

function Comm.HelloAll()
	PrunePeers()
	if Comm.ChannelID() then
		lastChannelHello = GetTime()
		Comm.SendHello("CHANNEL")
	end
	if api.IsInGuild() then Comm.SendHello("GUILD") end
	Comm.WhisperHellos()
end

local function OnGroupChanged()
	local route = GroupRoute()
	if not route or GetTime() - lastGroupHello < Comm.GROUP_HELLO_COOLDOWN then return end
	lastGroupHello = GetTime()
	C_Timer.After(5, function()
		local r = GroupRoute()
		if r then Comm.SendHello(r) end
	end)
end

local function SendBucket(b, route)
	local rows = ns.Data.BucketRows(b)
	local h = ns.Data.Digest()[b]
	lastSent[route .. "#" .. b] = GetTime()
	for i = 1, math.max(#rows, 1), Comm.ROWS_PER_MSG do
		local chunk = {}
		for j = i, math.min(i + Comm.ROWS_PER_MSG - 1, #rows) do
			chunk[#chunk + 1] = rows[j]
		end
		Send({ t = "B", b = b, h = h, rows = chunk }, "BULK", route)
	end
end

local function Flush()
	flushQueued = false
	local now = GetTime()
	local digest = ns.Data.Digest()
	local again = false
	for route, buckets in pairs(pending) do
		for b in pairs(buckets) do
			local s = seen[route] and seen[route][b]
			local sentAt = lastSent[route .. "#" .. b]
			if s and s.h == digest[b] and now - s.at < 15 then
				buckets[b] = nil -- someone already sent what we have
			elseif sentAt and now - sentAt < Comm.BUCKET_COOLDOWN then
				again = true
			else
				buckets[b] = nil
				SendBucket(b, route)
			end
		end
		if next(buckets) == nil then pending[route] = nil end
	end
	if again then Comm.QueueFlush(Comm.BUCKET_COOLDOWN) end
end

function Comm.QueueFlush(minDelay)
	if flushQueued then return end
	flushQueued = true
	C_Timer.After((minDelay or 0) + 2 + math.random() * 8, Flush)
end

local function MarkPending(route, b)
	pending[route] = pending[route] or {}
	pending[route][b] = true
end

-- Receiving -----------------------------------------------------------------

local function MergeRow(row, sender)
	if type(row) ~= "table" then return end
	local customer, author = row[1], row[2]
	local result = ns.Data.Merge(customer, author,
		{ r = row[3], n = row[4], c = row[5], u = row[6], d = row[7] == 1 }, sender)
	if result == "reassert" then
		Comm.SendReview(customer, author)
	end
end

-- Update notice ---------------------------------------------------------------

-- "1.2.3" -> { 1, 2, 3 }. Anything else (test builds, junk) -> nil.
local function ParseVersion(v)
	if type(v) ~= "string" or #v > 20 then return nil end
	local a, b, c = v:match("^(%d+)%.(%d+)%.(%d+)$")
	if a then return { tonumber(a), tonumber(b), tonumber(c) } end
end

local function Newer(x, y)
	for i = 1, 3 do
		if x[i] ~= y[i] then return x[i] > y[i] end
	end
	return false
end

local newerBy = {} -- [sender] = { v = "1.2.3", p = parsed }, players on a newer version
local newerCount = 0
local updateShown = false

-- Says once per session that an update is out, when at least UPDATE_PLAYERS
-- different players are on a newer version. Names the version that many players
-- have reached, so one player claiming a fake version changes nothing.
local function NoteVersion(av, sender)
	if updateShown then return end
	local mine, theirs = ParseVersion(ns.version), ParseVersion(av)
	if not (mine and theirs and Newer(theirs, mine)) then return end
	if not newerBy[sender] then
		if newerCount >= 50 then return end
		newerCount = newerCount + 1
	end
	newerBy[sender] = { v = av, p = theirs }
	if newerCount < Comm.UPDATE_PLAYERS then return end
	local list = {}
	for _, e in pairs(newerBy) do list[#list + 1] = e end
	table.sort(list, function(a, b) return Newer(a.p, b.p) end)
	updateShown = true
	ns.Print(L.UPDATE:format(list[Comm.UPDATE_PLAYERS].v, ns.version))
end

local ROUTES = { CHANNEL = true, GUILD = true, PARTY = true, RAID = true }

function Comm.OnMessage(_, payload, distribution, sender)
	sender = ns.NameKey(sender)
	if not sender or sender == ns.playerKey then return end
	local route
	if distribution == "WHISPER" then
		route = "W:" .. sender
	elseif ROUTES[distribution] then
		route = distribution
	else
		return
	end
	local msg = Decode(payload)
	if not msg or (tonumber(msg.v) or 0) < Comm.MIN_PROTOCOL then return end
	NoteVersion(msg.av, sender)

	CDB().peers[sender] = ns.Now()
	offlineUntil[sender] = nil
	if route == "CHANNEL" then heardOnChannel[sender] = GetTime() end

	if msg.t == "R" then
		MergeRow(msg.row, sender)
	elseif msg.t == "H" and type(msg.d) == "table" then
		local mine = ns.Data.Digest()
		local differs = false
		for b = 1, ns.Data.BUCKETS do
			if tonumber(msg.d[b]) ~= mine[b] then
				MarkPending(route, b)
				differs = true
			end
		end
		if differs then Comm.QueueFlush() end
	elseif msg.t == "B" and type(msg.rows) == "table" then
		local b = tonumber(msg.b)
		if not b or b < 1 or b > ns.Data.BUCKETS then return end
		for _, row in ipairs(msg.rows) do MergeRow(row, sender) end
		if not IsWhisper(route) then
			seen[route] = seen[route] or {}
			seen[route][b] = { h = msg.h, at = GetTime() }
		end
		if ns.Data.Digest()[b] ~= msg.h then
			MarkPending(route, b) -- we have something they don't
			Comm.QueueFlush()
		end
	end
end

function Comm.DebugText()
	local customers, reviews = ns.Data.Count()
	local peers = 0
	for _ in pairs(CDB().peers) do peers = peers + 1 end
	local where = Comm.ChannelID() and (channel .. " (" .. Comm.ChannelID() .. ")")
		or (PickChannel() and "not joined" or "whisper-only")
	local slots = {}
	for i = 1, api.MAX_CHANNELS do
		local name = ns.Safe(api.ChannelAt(i))
		if type(name) == "string" then slots[#slots + 1] = i .. " " .. name end
	end
	return ("channel %s, peers %d, customers %d, reviews %d\nslots: %s; move: %s"):format(where, peers,
		customers, reviews, #slots > 0 and table.concat(slots, ", ") or "none", move.note)
end

function Comm.Init()
	CDB()
	Comm:RegisterComm(Comm.PREFIX, Comm.OnMessage)
	AddFilters()
	ns.On("CHANNEL_UI_UPDATE", Comm.OnJoined)
	ns.On("CHAT_MSG_CHANNEL_NOTICE", OnNotice)
	ns.On("CHAT_MSG_CHANNEL_NOTICE_USER", OnNotice)
	ns.On("GROUP_ROSTER_UPDATE", OnGroupChanged)
	ns.On("PLAYER_ENTERING_WORLD", function() C_Timer.After(10, Comm.MoveToEnd) end)
	-- Join after the default channels so ours doesn't take /1. Gives up waiting after 30s.
	local waited = 0
	local function FirstJoin()
		waited = waited + 5
		if OthersJoined() or waited >= 30 then Comm.EnsureJoined()
		else C_Timer.After(5, FirstJoin) end
	end
	C_Timer.After(5, FirstJoin)
	C_Timer.After(30, Comm.HelloAll)
	C_Timer.NewTicker(Comm.HELLO_INTERVAL, Comm.HelloAll)
end
