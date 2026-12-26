-- Simulated clients syncing reviews: custom channels (with hijacks), guild,
-- party and whispers. Uses the real AceSerializer and LibDeflate; AceComm and
-- the chat API are replaced by a small world model.
-- Run from the repo root: lua5.1 tests/comm.lua

local clock = 1800000000
local timers = {}
local building -- client whose files are being loaded

CreateFrame = function()
	local fr = { events = {} }
	function fr:RegisterEvent(e) self.events[e] = true end
	function fr:RegisterUnitEvent(e) self.events[e] = true end
	function fr:SetScript(_, fn) self.onEvent = fn end
	building.frames[#building.frames + 1] = fr
	return fr
end
GetServerTime = function() return clock end
GetTime = function() return clock end
C_Timer = {
	After = function(d, fn) timers[#timers + 1] = { at = clock + d, fn = fn } end,
	NewTicker = function(d, fn)
		local function tick()
			fn()
			timers[#timers + 1] = { at = clock + d, fn = tick }
		end
		timers[#timers + 1] = { at = clock + d, fn = tick }
		return {}
	end,
}
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
ERR_CHAT_PLAYER_NOT_FOUND_S = "No player named '%s' is currently playing."
ChatFrame_AddMessageEventFilter = function(event, fn)
	building.filters[event] = fn
end

local function RunTimers(seconds)
	local stop = clock + seconds
	while true do
		table.sort(timers, function(a, b) return a.at < b.at end)
		local t = timers[1]
		if not t or t.at > stop then break end
		table.remove(timers, 1)
		clock = math.max(clock, t.at)
		t.fn()
	end
	clock = stop
end

assert(loadfile("Libs/LibStub/LibStub.lua"))()
assert(loadfile("Libs/AceSerializer-3.0/AceSerializer-3.0.lua"))()
assert(loadfile("Libs/LibDeflate/LibDeflate.lua"))()

-- World ------------------------------------------------------------------------

local clients, byKey = {}, {}
local channels = {} -- [name] = { password = bool, banned = {}, members = {} }
local stats = { sent = 0, whispers = 0, whisperTo = {}, targets = {} }

local function Chan(name)
	channels[name] = channels[name] or { banned = {}, members = {} }
	return channels[name]
end

local function Fire(c, event, ...)
	for _, fr in ipairs(c.frames) do
		if fr.events[event] and fr.onEvent then fr.onEvent(fr, event, ...) end
	end
end

local function Notice(c, event, notice, name)
	Fire(c, event, notice, "", "", "5. " .. name, "", "", 0, 5, name)
end

local function Deliver(from, c, prefix, text, dist)
	if c ~= from and c.online then c.ns.Comm.OnMessage(prefix, text, dist, from.key) end
end

local Fake = LibStub:NewLibrary("AceComm-3.0", 9999)
function Fake.Embed(_, target)
	target.RegisterComm = function() end
	target.SendCommMessage = function(self, prefix, text, dist, to)
		local from = self.client
		stats.sent = stats.sent + 1
		if dist == "CHANNEL" then
			local name = from.chanByID[tonumber(to)]
			for _, c in ipairs(clients) do
				if Chan(name).members[c.key] then Deliver(from, c, prefix, text, dist) end
			end
		elseif dist == "WHISPER" then
			stats.whispers = stats.whispers + 1
			stats.targets[to] = true
			local key = to:find("-", 1, true) and to or (to .. "-R") -- bare name = same realm
			stats.whisperTo[key] = (stats.whisperTo[key] or 0) + 1
			local c = byKey[key]
			if c and c.online then
				Deliver(from, c, prefix, text, dist)
			else
				from.systemMsgs[#from.systemMsgs + 1] = ERR_CHAT_PLAYER_NOT_FOUND_S:format(to)
			end
		elseif dist == "GUILD" then
			for _, c in ipairs(clients) do
				if from.guild and c.guild == from.guild then Deliver(from, c, prefix, text, dist) end
			end
		elseif dist == "PARTY" or dist == "RAID" then
			for _, c in ipairs(clients) do
				if from.group and c.group == from.group then Deliver(from, c, prefix, text, dist) end
			end
		end
	end
end

local function Client(name, opts)
	opts = opts or {}
	local c = { key = name .. "-R", frames = {}, filters = {}, chanByID = opts.chans or {}, systemMsgs = {}, online = true,
		guild = opts.guild, group = opts.group }
	building = c
	local ns = {}
	for _, path in ipairs({ "Locales/enUS.lua", "Core.lua", "Data.lua", "Comm.lua" }) do
		assert(loadfile(path))("ThirstImpression", ns)
	end
	c.ns = ns
	c.prints = {}
	ns.Print = function(m) c.prints[#c.prints + 1] = m end
	ns.version = opts.version or "1.0.1"
	ns.realm = "R"
	ns.playerKey = c.key
	ns.db = { reviews = {}, settings = {}, chars = {} }
	ns.Comm.client = c
	local api = {
		GetChannelName = function(n)
			if not (c.online and Chan(n).members[c.key]) then return 0 end
			for id, cn in pairs(c.chanByID) do
				if cn == n then return id end
			end
			return 0
		end,
		Join = function(n)
			local ch = Chan(n)
			if ch.password then return Notice(c, "CHAT_MSG_CHANNEL_NOTICE", "WRONG_PASSWORD", n) end
			if ch.banned[c.key] then return Notice(c, "CHAT_MSG_CHANNEL_NOTICE", "BANNED", n) end
			ch.members[c.key] = true
			local id = #c.chanByID + 1
			c.chanByID[id] = n
		end,
		Leave = function(n)
			Chan(n).members[c.key] = nil
		end,
		IsInGuild = function() return c.guild ~= nil end,
		IsInGroup = function() return c.group ~= nil end,
		IsInRaid = function() return false end,
		ChannelAt = function(i) return c.chanByID[i] end,
		Swap = function(i, j)
			c.chanByID[i], c.chanByID[j] = c.chanByID[j], c.chanByID[i]
		end,
	}
	for k, fn in pairs(api) do ns.Comm.api[k] = fn end
	clients[#clients + 1] = c
	byKey[c.key] = c
	ns.Comm.Init()
	building = nil
	return c
end

-- Griefer actions on a channel they own.
local function SetPassword(name)
	Chan(name).password = true
	for _, c in ipairs(clients) do
		if Chan(name).members[c.key] then Notice(c, "CHAT_MSG_CHANNEL_NOTICE_USER", "PASSWORD_CHANGED", name) end
	end
end

local function Kick(name, c, ban)
	Chan(name).members[c.key] = nil
	if ban then Chan(name).banned[c.key] = true end
	Notice(c, "CHAT_MSG_CHANNEL_NOTICE_USER", ban and "PLAYER_BANNED" or "PLAYER_KICKED", name)
end

-- Checks -----------------------------------------------------------------------

local failed = 0
local function Check(cond, msg)
	if not cond then
		failed = failed + 1
		print("FAIL " .. msg)
	end
end

local function Digest(cl)
	cl.ns.Data.ResetCache()
	return table.concat(cl.ns.Data.Digest(), ",")
end

local function AllEqual(list)
	for i = 2, #list do
		if Digest(list[i]) ~= Digest(list[1]) then return false end
	end
	return true
end

local function On(c) return c.ns.Comm.ChannelName() end

-- 1. Healthy channel ------------------------------------------------------------

local a, b, c = Client("Alice"), Client("Bob"), Client("Cara")
RunTimers(60)
Check(On(a) == "ThirstImpression" and a.ns.Comm.ChannelID(), "joined first channel")

a.ns.Data.SetMine("Cust-R", 2, "paid 1s, left before port")
a.ns.Comm.SendReview("Cust-R", "Alice-R")
Check(b.ns.Data.Get("Cust-R", "Alice-R") and b.ns.Data.Get("Cust-R", "Alice-R").n == "paid 1s, left before port",
	"live review delivered")
Check(c.ns.Data.IsLow("Cust-R"), "low rating visible to others")

-- Offline catch-up.
c.online = false
for i = 1, 120 do
	b.ns.Data.SetMine("Buyer" .. i .. "-R", (i % 5) + 1, ("note %d "):format(i) .. string.rep("x", i % 50))
end
a.ns.Data.SetMine("Cust-R", 1, "edited while Cara offline")
c.online = true
c.ns.Comm.SendHello("CHANNEL")
RunTimers(300)
Check(AllEqual({ a, b, c }), "digests converge after hello")
local e = c.ns.Data.Get("Buyer77-R", "Bob-R")
Check(e and e.r == (77 % 5) + 1, "bucket sync delivered old reviews")
Check(c.ns.Data.Get("Cust-R", "Alice-R").n == "edited while Cara offline", "edit synced")

-- Data flows back to the hello sender.
a.online = false
c.ns.Data.SetMine("Only-R", 5, "great")
a.online = true
a.ns.Comm.SendHello("CHANNEL")
RunTimers(300)
Check(a.ns.Data.Get("Only-R", "Cara-R") ~= nil, "data flows back to hello sender")
Check(AllEqual({ a, b, c }), "all digests equal")

-- Forged relay of Alice's review is overridden by Alice.
local now = clock
b.ns.Data.Merge("Cust-R", "Alice-R", { r = 5, n = "forged", c = now, u = now + 100 }, "Bob-R")
b.ns.Comm.OnMessage(nil, nil, "CHANNEL", "x") -- garbage payload ignored
b.ns.Comm.SendHello("CHANNEL")
RunTimers(300)
c.ns.Comm.SendHello("CHANNEL")
RunTimers(300)
Check(b.ns.Data.Get("Cust-R", "Alice-R").n == "edited while Cara offline", "author reasserted over forged copy")
Check(AllEqual({ a, b, c }), "digests equal after reassert")

-- Deletes sync.
b.ns.Data.DeleteMine("Buyer5-R")
b.ns.Comm.SendReview("Buyer5-R", "Bob-R")
Check(a.ns.Data.Get("Buyer5-R", "Bob-R").d == true and select(2, a.ns.Data.Summary("Buyer5-R")) == 0,
	"delete synced")

-- In sync: only hellos are sent, and no whispers on a healthy channel.
local sentBefore, whispersBefore = stats.sent, stats.whispers
RunTimers(1000) -- one full hello round for all three
Check(stats.sent - sentBefore == 3, "only hellos when in sync (sent " .. (stats.sent - sentBefore) .. ")")
Check(stats.whispers == whispersBefore, "no whispers while the channel is healthy")

-- 2. Password set on the channel: everyone moves on together ----------------------

SetPassword("ThirstImpression")
RunTimers(10)
Check(On(a) == "ThirstImpression2" and On(b) == "ThirstImpression2" and On(c) == "ThirstImpression2",
	"all members moved to channel 2")
Check(a.ns.Comm.ChannelID() ~= nil, "joined channel 2")
Check(Chan("ThirstImpression").members["Alice-R"] == nil, "left the hijacked channel")

-- A new user can't get into channel 1 and lands on 2 as well.
local d = Client("Dan")
RunTimers(120)
Check(On(d) == "ThirstImpression2", "new user fails over past the passworded channel")
Check(d.ns.db.comm.bad.ThirstImpression ~= nil, "passworded channel marked bad")
Check(AllEqual({ a, b, c, d }), "new user synced on channel 2")

-- 3. Kicked from channel 2: Bob moves, whispers bridge the split -------------------

Kick("ThirstImpression2", b)
RunTimers(10)
Check(On(b) == "ThirstImpression3", "kicked user moved to channel 3")
Check(On(a) == "ThirstImpression2", "others stay on channel 2")
b.ns.Data.SetMine("Split-R", 1, "after split")
b.ns.Comm.SendReview("Split-R", "Bob-R")
Check(a.ns.Data.Get("Split-R", "Bob-R") == nil, "channel no longer reaches Alice directly")
RunTimers(1000)
Check(a.ns.Data.Get("Split-R", "Bob-R") ~= nil, "whisper sync bridged the split")
Check(AllEqual({ a, b, c, d }), "all converge across split channels")

-- 4. Every channel hijacked: guild still works -------------------------------------

for i = 2, 5 do Chan("ThirstImpression" .. i).password = true end
local g = Client("Gina", { guild = "Mages" })
a.guild = "Mages"
RunTimers(300)
Check(On(g) == nil, "no usable channel")
Check(g.ns.Comm.DebugText():find("whisper%-only") ~= nil, "debug shows whisper-only")
Check(AllEqual({ a, g }), "guild sync works without a channel")
a.guild = nil

-- 5. Party sync ------------------------------------------------------------------

local p = Client("Pat", { group = 1 })
p.ns.Data.SetMine("PartyOnly-R", 4, "")
a.group = 1
Fire(a, "GROUP_ROSTER_UPDATE")
RunTimers(60)
Check(a.ns.Data.Get("PartyOnly-R", "Pat-R") ~= nil, "party hello synced group mates")
a.group = nil

-- 6. Offline peers: error line hidden, peer backed off ------------------------------

local f = Client("Finn")
a.ns.Data.Merge("Seen-R", "Finn-R", { r = 3, n = "", c = clock, u = clock }, "Finn-R")
a.ns.Comm.OnMessage("ThirstImp", nil, "WHISPER", "Finn-R") -- garbage, ignored, not a peer
a.ns.db.comm.peers["Finn-R"] = clock
f.online = false
a.systemMsgs = {}
local before = stats.whisperTo["Finn-R"] or 0
a.ns.Comm.WhisperHellos()
Check((stats.whisperTo["Finn-R"] or 0) == before + 1, "offline peer whispered once")
Check(a.filters.CHAT_MSG_SYSTEM(nil, "CHAT_MSG_SYSTEM", a.systemMsgs[1]) == true, "not-found line hidden")
Check(a.filters.CHAT_MSG_SYSTEM(nil, "CHAT_MSG_SYSTEM", "Some other message") == false, "other lines kept")
a.ns.Comm.WhisperHellos()
Check((stats.whisperTo["Finn-R"] or 0) == before + 1, "offline peer backed off")
Check(stats.targets.Finn and not stats.targets["Finn-R"], "same-realm peer whispered by name only")

-- Each part of a split hello errors, so the same line comes twice.
a.ns.db.comm.peers["Jan-R"] = clock
a.ns.Comm.WhisperHellos()
local odd = "No player named 'Jan' is currently playing."
Check(a.filters.CHAT_MSG_SYSTEM(nil, "CHAT_MSG_SYSTEM", odd) == true, "odd name format hidden")
Check(a.filters.CHAT_MSG_SYSTEM(nil, "CHAT_MSG_SYSTEM", odd) == true, "second part hidden too")
Check(a.filters.CHAT_MSG_SYSTEM(nil, "CHAT_MSG_SYSTEM", "No player named 'Bob' is currently playing.") == false,
	"not-found for someone we didn't whisper is kept")
RunTimers(20)
Check(a.filters.CHAT_MSG_SYSTEM(nil, "CHAT_MSG_SYSTEM", odd) == false, "only within 10s of our whisper")

-- WoW: Forever: no realm name, so keys are "Name-", and names can have a space.
a.ns.realm = nil
a.ns.db.comm.peers["Waterboy Juhsun-"] = clock
a.ns.Comm.WhisperHellos()
Check(stats.targets["Waterboy Juhsun"] and not stats.targets["Waterboy Juhsun-"],
	"realmless key whispered without the trailing hyphen")
Check(a.filters.CHAT_MSG_SYSTEM(nil, "CHAT_MSG_SYSTEM",
	"No player named 'Waterboy Juhsun' is currently playing.") == true, "two-word name hidden")
Check(a.filters.CHAT_MSG_SYSTEM(nil, "CHAT_MSG_SYSTEM",
	"No player named 'Waterboy Juhsun-' is currently playing.") == true, "old trailing-hyphen form hidden")
Check(a.filters.CHAT_MSG_SYSTEM(nil, "CHAT_MSG_SYSTEM",
	"No player named 'Waterboy' is currently playing.") == false, "different player with first word only kept")
a.ns.realm = "R"

-- Hidden channel chatter filtered.
Check(a.filters.CHAT_MSG_CHANNEL_NOTICE(nil, "x", "YOU_JOINED", "", "", "5. ThirstImpression3", "", "", 0, 5,
	"ThirstImpression3") == true, "channel notices hidden")
Check(a.filters.CHAT_MSG_CHANNEL(nil, "x", "hi", "", "", "2. Trade", "", "", 0, 2, "Trade") == false,
	"other channels untouched")

-- Old versions are ignored.
local old = Client("Olaf", { group = 7 })
a.group = 7
RunTimers(60)
local function OldReview(proto)
	old.ns.Comm.PROTOCOL = proto
	old.ns.Data.SetMine("Fake-R", proto, "never served")
	old.ns.Comm.SendReview("Fake-R", "Olaf-R")
	RunTimers(10)
end
OldReview(1)
Check(a.ns.Data.Get("Fake-R", "Olaf-R") == nil, "old protocol review ignored")
Check(a.ns.db.comm.peers["Olaf-R"] == nil, "old protocol sender not a peer")
OldReview(2)
Check(a.ns.Data.Get("Fake-R", "Olaf-R") ~= nil, "same route works on current protocol")
old.online, a.group = false, nil

-- Update notice: needs two players on a newer version, once per session.
local function Says(cl, text)
	for _, m in ipairs(cl.prints) do
		if m:find(text, 1, true) then return true end
	end
	return false
end
local up = Client("Uma", { group = 8 })
local new1 = Client("Ned", { group = 8, version = "1.0.2" })
up.ns.Comm.HelloAll(); new1.ns.Comm.SendHello("PARTY")
RunTimers(10)
Check(not Says(up, "is out"), "one newer player is not enough")
local fake = Client("Fay", { group = 8, version = "9.9.9" })
fake.ns.Comm.SendHello("PARTY")
RunTimers(10)
Check(Says(up, "Version 1.0.2 is out (you have 1.0.1)"), "two newer players: names the version both reached")
local n = #up.prints
Client("Nia", { group = 8, version = "1.0.3" }).ns.Comm.SendHello("PARTY")
RunTimers(10)
Check(#up.prints == n, "shown once per session")
Check(Says(new1, "Version 1.0.3 is out (you have 1.0.2)"), "1.0.2 player told about 1.0.3")
Check(not Says(fake, "is out"), "newest player sees nothing")
local tb = Client("Tess", { group = 8, version = "1.0.1-test" })
Check(#tb.prints == 0, "test builds never show it")
for _, cl in ipairs({ up, new1, fake, tb }) do cl.online, cl.group = false, nil end
byKey["Nia-R"].online, byKey["Nia-R"].group = false, nil

-- 7. Channel numbers: ours never takes /1, /2 ... -------------------------------------

for _, ch in pairs(channels) do ch.password, ch.banned = nil, {} end
local gil = Client("Gil", { chans = { "General", "Trade" } })
RunTimers(60)
Check(gil.chanByID[1] == "General" and gil.chanByID[2] == "Trade" and gil.ns.Comm.ChannelID() == 3,
	"joins after default channels")
gil.chanByID[4] = "LocalDefense" -- a channel joined after ours
Fire(gil, "CHANNEL_UI_UPDATE")
RunTimers(10)
Check(gil.chanByID[3] == "LocalDefense" and gil.ns.Comm.ChannelID() == 4, "moved behind later channel")

-- On the main channel: no whisper hellos, so no "No player named" lines for offline users.
Check(gil.ns.Comm.ChannelName() == "ThirstImpression", "gil on main channel")
gil.ns.db.comm.peers["Gone-R"] = clock
whispersBefore = stats.whispers
gil.ns.Comm.HelloAll()
Check(stats.whispers == whispersBefore, "no whispers while on the main channel")

local h = Client("Hal") -- no default channels: joins after waiting, then moves back
RunTimers(60)
Check(h.ns.Comm.ChannelID() == 1, "joins alone after timeout")
h.chanByID[2], h.chanByID[3] = "General", "Trade"
Fire(h, "CHANNEL_UI_UPDATE")
RunTimers(10)
Check(h.chanByID[1] == "General" and h.chanByID[2] == "Trade" and h.ns.Comm.ChannelID() == 3,
	"gives /1 back to General")
Check(h.ns.Comm.DebugText():find("slots: 1 General, 2 Trade, 3 ThirstImpression; move: moved to 3", 1, true),
	"debug lists slots")

local ivy = Client("Ivy")
RunTimers(60)
ivy.ns.Comm.api.Swap = function() end -- game ignores the swap
ivy.chanByID[2] = "General"
Fire(ivy, "CHANNEL_UI_UPDATE")
RunTimers(10)
Check(ivy.ns.Comm.DebugText():find("move: swap 1>2 had no effect", 1, true), "failed swap reported")

print(failed == 0 and "comm: all passed" or ("comm: %d failed"):format(failed))
os.exit(failed == 0 and 0 or 1)
