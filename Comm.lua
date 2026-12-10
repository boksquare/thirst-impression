local _, ns = ...

-- Sharing reviews between addon users over a hidden custom chat channel.
--   R  one review, sent when a mage saves/edits/deletes.
--   H  digest of all reviews in 64 buckets, sent on join and every 15 min.
--   B  full contents of one bucket, sent in reply to a differing digest.
-- Every client merges what it hears, so all copies converge.

local Comm = {}
ns.Comm = Comm
table.insert(ns.modules, Comm)

Comm.PREFIX = "ThirstImp"
Comm.CHANNEL = "ThirstImpression"
Comm.PROTOCOL = 1
Comm.HELLO_INTERVAL = 900
Comm.BUCKET_COOLDOWN = 60 -- don't resend the same bucket more often than this
Comm.ROWS_PER_MSG = 30

local AceComm = LibStub("AceComm-3.0")
local Serializer = LibStub("AceSerializer-3.0")
local Deflate = LibStub("LibDeflate")
AceComm:Embed(Comm)

local pending = {}  -- [bucket] = true, buckets we should send
local lastSent = {} -- [bucket] = GetTime()
local seen = {}     -- [bucket] = { h = digest value, at = GetTime() } from others' B messages
local flushQueued = false
local helloTicker

-- Channel -------------------------------------------------------------------

function Comm.ChannelID()
	local id = GetChannelName(Comm.CHANNEL)
	id = ns.Safe(id)
	return (type(id) == "number" and id > 0) and id or nil
end

local function HideChannel()
	local remove = (ChatFrameUtil and ChatFrameUtil.RemoveChannel) or ChatFrame_RemoveChannel
	if not remove then return end
	for i = 1, (NUM_CHAT_WINDOWS or 10) do
		local cf = _G["ChatFrame" .. i]
		if cf then pcall(remove, cf, Comm.CHANNEL) end
	end
end

local function ChannelFilter(_, _, _, _, _, _, _, _, _, _, channelBaseName)
	channelBaseName = ns.Safe(channelBaseName)
	return type(channelBaseName) == "string" and channelBaseName:lower() == Comm.CHANNEL:lower()
end

local function AddFilters()
	local add = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
	if not add then return end
	for _, ev in ipairs({ "CHAT_MSG_CHANNEL", "CHAT_MSG_CHANNEL_NOTICE", "CHAT_MSG_CHANNEL_NOTICE_USER",
		"CHAT_MSG_CHANNEL_JOIN", "CHAT_MSG_CHANNEL_LEAVE" }) do
		pcall(add, ev, ChannelFilter)
	end
end

-- Joins the channel if not joined. Call from clicks too: Forever may require a
-- hardware event to join channels.
function Comm.EnsureJoined()
	if Comm.ChannelID() then return true end
	local join = JoinTemporaryChannel or JoinChannelByName
	pcall(join, Comm.CHANNEL)
	C_Timer.After(2, Comm.OnJoined)
	return false
end

function Comm.OnJoined()
	if not Comm.ChannelID() then return end
	HideChannel()
	if not helloTicker then
		C_Timer.After(30, Comm.SendHello)
		helloTicker = C_Timer.NewTicker(Comm.HELLO_INTERVAL, Comm.SendHello)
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

local function Send(msg, prio)
	local id = Comm.ChannelID()
	if not id or Locked() then return false end
	msg.v = Comm.PROTOCOL
	Comm:SendCommMessage(Comm.PREFIX, Encode(msg), "CHANNEL", tostring(id), prio or "BULK")
	return true
end

function Comm.SendReview(customer, author)
	local e = ns.Data.Get(customer, author)
	if not e then return end
	Send({ t = "R", row = { customer, author, e.r, e.n, e.c, e.u, e.d and 1 or nil } }, "NORMAL")
end

function Comm.SendHello()
	Send({ t = "H", d = ns.Data.Digest() })
end

local function SendBucket(b)
	local rows = ns.Data.BucketRows(b)
	local h = ns.Data.Digest()[b]
	lastSent[b] = GetTime()
	for i = 1, #rows, Comm.ROWS_PER_MSG do
		local chunk = {}
		for j = i, math.min(i + Comm.ROWS_PER_MSG - 1, #rows) do
			chunk[#chunk + 1] = rows[j]
		end
		Send({ t = "B", b = b, h = h, rows = chunk })
	end
end

local function Flush()
	flushQueued = false
	local now = GetTime()
	local digest = ns.Data.Digest()
	local again = false
	for b in pairs(pending) do
		local s = seen[b]
		if s and s.h == digest[b] and now - s.at < 15 then
			pending[b] = nil -- someone already sent what we have
		elseif lastSent[b] and now - lastSent[b] < Comm.BUCKET_COOLDOWN then
			again = true
		else
			pending[b] = nil
			SendBucket(b)
		end
	end
	if again then Comm.QueueFlush(Comm.BUCKET_COOLDOWN) end
end

function Comm.QueueFlush(minDelay)
	if flushQueued then return end
	flushQueued = true
	C_Timer.After((minDelay or 0) + 2 + math.random() * 8, Flush)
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

function Comm.OnMessage(_, payload, distribution, sender)
	if distribution ~= "CHANNEL" then return end
	sender = ns.NameKey(sender)
	if not sender or sender == ns.playerKey then return end
	local msg = Decode(payload)
	if not msg then return end

	if msg.t == "R" then
		MergeRow(msg.row, sender)
	elseif msg.t == "H" and type(msg.d) == "table" then
		local mine = ns.Data.Digest()
		local differs = false
		for b = 1, ns.Data.BUCKETS do
			if tonumber(msg.d[b]) ~= mine[b] then
				pending[b] = true
				differs = true
			end
		end
		if differs then Comm.QueueFlush() end
	elseif msg.t == "B" and type(msg.rows) == "table" then
		local b = tonumber(msg.b)
		if not b or b < 1 or b > ns.Data.BUCKETS then return end
		for _, row in ipairs(msg.rows) do MergeRow(row, sender) end
		seen[b] = { h = msg.h, at = GetTime() }
		if ns.Data.Digest()[b] ~= msg.h then
			pending[b] = true -- we have something they don't
			Comm.QueueFlush()
		end
	end
end

function Comm.DebugText()
	local customers, reviews = ns.Data.Count()
	return ("channel %s, customers %d, reviews %d"):format(
		tostring(Comm.ChannelID() or "not joined"), customers, reviews)
end

function Comm.Init()
	Comm:RegisterComm(Comm.PREFIX, Comm.OnMessage)
	AddFilters()
	ns.On("CHANNEL_UI_UPDATE", Comm.OnJoined)
	C_Timer.After(5, Comm.EnsureJoined)
end
