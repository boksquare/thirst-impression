-- Two simulated clients syncing over a fake channel.
-- Uses the real AceSerializer and LibDeflate; AceComm is replaced by a loopback.
-- Run from the repo root: lua5.1 tests/comm.lua

local clock = 1800000000
local timers = {}

CreateFrame = function()
	return { RegisterEvent = function() end, RegisterUnitEvent = function() end, SetScript = function() end }
end
GetServerTime = function() return clock end
GetTime = function() return clock end
C_Timer = {
	After = function(d, fn) timers[#timers + 1] = { at = clock + d, fn = fn } end,
	NewTicker = function() return {} end,
}
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
GetChannelName = function() return 5 end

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

-- Loopback AceComm: every message reaches every other client.
local clients = {}
local sent = 0
local Fake = LibStub:NewLibrary("AceComm-3.0", 9999)
function Fake.Embed(_, target)
	target.RegisterComm = function() end
	target.SendCommMessage = function(self, prefix, text, dist, chan)
		assert(dist == "CHANNEL" and chan == "5")
		sent = sent + 1
		for _, c in ipairs(clients) do
			if c.ns.Comm ~= self then c.ns.Comm.OnMessage(prefix, text, dist, self.me) end
		end
	end
end

local function Client(name)
	local ns = {}
	for _, path in ipairs({ "Locales/enUS.lua", "Core.lua", "Data.lua", "Comm.lua" }) do
		assert(loadfile(path))("ThirstImpression", ns)
	end
	ns.realm = "R"
	ns.playerKey = name .. "-R"
	ns.db = { reviews = {}, settings = {}, chars = {} }
	ns.Comm.me = ns.playerKey
	local c = { ns = ns }
	clients[#clients + 1] = c
	return c
end

local a, b, c = Client("Alice"), Client("Bob"), Client("Cara")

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

-- Live review reaches everyone.
a.ns.Data.SetMine("Cust-R", 2, "paid 1s, left before port")
a.ns.Comm.SendReview("Cust-R", "Alice-R")
Check(b.ns.Data.Get("Cust-R", "Alice-R") and b.ns.Data.Get("Cust-R", "Alice-R").n == "paid 1s, left before port",
	"live review delivered")
Check(c.ns.Data.IsLow("Cust-R"), "low rating visible to others")

-- Offline catch-up via digest + buckets.
local offline = clients[3]
table.remove(clients, 3)
for i = 1, 120 do
	b.ns.Data.SetMine("Buyer" .. i .. "-R", (i % 5) + 1, ("note %d "):format(i) .. string.rep("x", i % 50))
end
a.ns.Data.SetMine("Cust-R", 1, "edited while Cara offline")
clients[3] = offline

c.ns.Comm.SendHello()
RunTimers(300)
Check(Digest(a) == Digest(c) and Digest(b) == Digest(c), "digests converge after hello")
local e = c.ns.Data.Get("Buyer77-R", "Bob-R")
Check(e and e.r == (77 % 5) + 1, "bucket sync delivered old reviews")
Check(c.ns.Data.Get("Cust-R", "Alice-R").n == "edited while Cara offline", "edit synced")

-- Cara had data the others lack: it should flow back.
table.remove(clients, 1) -- Alice offline
c.ns.Data.SetMine("Only-R", 5, "great")
clients = { b, c, a }
a.ns.Comm.SendHello()
RunTimers(300)
Check(a.ns.Data.Get("Only-R", "Cara-R") ~= nil, "data flows back to hello sender")
Check(Digest(a) == Digest(b) and Digest(b) == Digest(c), "all digests equal")

-- Forged relay of Alice's review is overridden by Alice.
local forged = { "Cust-R", "Alice-R", 5, "forged", clock, clock + 100 }
b.ns.Data.Merge(forged[1], forged[2], { r = 5, n = "forged", c = clock, u = clock + 100 }, "Bob-R")
b.ns.Comm.OnMessage(nil, nil, "CHANNEL", "x") -- garbage payload ignored
b.ns.Comm.SendHello()
RunTimers(300)
c.ns.Comm.SendHello()
RunTimers(300)
Check(b.ns.Data.Get("Cust-R", "Alice-R").n == "edited while Cara offline", "author reasserted over forged copy")
Check(Digest(a) == Digest(b) and Digest(b) == Digest(c), "digests equal after reassert")

-- Deletes (tombstones) sync too.
b.ns.Data.DeleteMine("Buyer5-R")
b.ns.Comm.SendReview("Buyer5-R", "Bob-R")
Check(a.ns.Data.Get("Buyer5-R", "Bob-R").d == true and not a.ns.Data.IsLow("Buyer5-R")
	and select(2, a.ns.Data.Summary("Buyer5-R")) == 0, "delete synced")

-- No traffic when everything matches.
local before = sent
a.ns.Comm.SendHello()
RunTimers(300)
Check(sent - before == 1, "only the hello is sent when in sync (sent " .. (sent - before) .. ")")

print(failed == 0 and "comm: all passed" or ("comm: %d failed"):format(failed))
os.exit(failed == 0 and 0 or 1)
