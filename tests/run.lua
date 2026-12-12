-- Offline tests for the pure logic (Data, Detect, name keys).
-- Run from the repo root: lua5.1 tests/run.lua

local clock = 1800000000
local printed, prompts, warnings = {}, {}, {}
local frames, timers = {}, {}

-- WoW API stubs ----------------------------------------------------------------

local function NewFrame()
	local fr = { events = {}, scripts = {} }
	function fr:RegisterEvent(e) self.events[e] = true end
	function fr:RegisterUnitEvent(e) self.events[e] = true end
	function fr:SetScript(k, fn) self.scripts[k] = fn end
	frames[#frames + 1] = fr
	return fr
end

local function Fire(event, ...)
	for _, fr in ipairs(frames) do
		if fr.events[event] and fr.scripts.OnEvent then fr.scripts.OnEvent(fr, event, ...) end
	end
end

CreateFrame = NewFrame
GetServerTime = function() return clock end
GetTime = function() return clock end
C_Timer = {
	After = function(d, fn) timers[#timers + 1] = { at = clock + d, fn = fn } end,
	NewTicker = function() return {} end,
}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) printed[#printed + 1] = m end }
UNKNOWNOBJECT = "Unknown"
ERR_TRADE_COMPLETE = "Trade complete."

local state = { map = 84, group = {}, npc = nil, money = 0, items = {} }

UnitExists = function(unit)
	if unit == "player" then return true end
	if unit == "NPC" then return state.npc ~= nil end
	local i = tonumber(unit:match("%d+"))
	return i and state.group[i] ~= nil
end
UnitName = function(unit)
	if unit == "player" then return "Mage" end
	if unit == "NPC" then return state.npc end
	local i = tonumber(unit:match("%d+"))
	return i and state.group[i]
end
UnitIsUnit = function(a, b) return a == b end
IsInGroup = function() return #state.group > 0 end
IsInRaid = function() return false end
GetNumSubgroupMembers = function() return #state.group end
GetNumGroupMembers = function() return #state.group + 1 end
C_Map = {
	GetBestMapForUnit = function() return state.map end,
	GetMapInfo = function() return nil end,
}
GetTargetTradeMoney = function() return state.money end
GetTradePlayerItemLink = function(slot)
	local id = state.items[slot]
	return id and ("|Hitem:" .. id .. "::::|h[x]|h")
end
GetTradePlayerItemInfo = function() return nil end

-- Load addon files ----------------------------------------------------------------

local ns = {}
local function Load(path)
	local chunk = assert(loadfile(path))
	chunk("ThirstImpression", ns)
end
Load("Locales/enUS.lua")
Load("Core.lua")
Load("Data.lua")
Load("Stats.lua")
Load("Pending.lua")
Load("Detect.lua")

ns.Prompt = { Show = function(key, s) prompts[#prompts + 1] = { key = key, s = s } end }
ns.Warning = { Check = function(key) warnings[#warnings + 1] = key end }

Fire("ADDON_LOADED", "ThirstImpression")
ns.realm = "MyRealm"
ns.playerKey = "Mage-MyRealm"
ns.active = true
ns.Detect.Init()
ns.Pending.Init()

-- Test harness ----------------------------------------------------------------

local passed, failed = 0, 0
local function Reset()
	ThirstImpressionDB = nil
	Fire("ADDON_LOADED", "ThirstImpression")
	ns.Data.ResetCache()
	for k in pairs(ns.Detect.sessions) do ns.Detect.sessions[k] = nil end
	state.map, state.group, state.npc, state.money, state.items = 84, {}, nil, 0, {}
	ns.Detect.OnRoster(true)
	prompts, warnings, timers = {}, {}, {}
end

local function Test(name, fn)
	Reset()
	local ok, err = pcall(fn)
	if ok then
		passed = passed + 1
	else
		failed = failed + 1
		print("FAIL " .. name .. "\n  " .. tostring(err))
	end
end

local function Eq(a, b, msg)
	if a ~= b then error((msg or "") .. " expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end

local Data, Detect = ns.Data, ns.Detect

-- Name keys --------------------------------------------------------------------

Test("name keys", function()
	Eq(ns.NameKey("bob"), "Bob-MyRealm")
	Eq(ns.NameKey("Bob", "Argent Dawn"), "Bob-ArgentDawn")
	Eq(ns.NameKey("Bob-Other"), "Bob-Other")
	Eq(ns.NameKey(""), nil)
	Eq(ns.NameKey("Unknown"), nil)
	Eq(ns.Display("Bob-MyRealm"), "Bob")
	Eq(ns.Display("Bob-Other"), "Bob-Other")
end)

Test("money format", function()
	Eq(ns.FormatMoney(25000), "2g 50s")
	Eq(ns.FormatMoney(5), "5c")
	Eq(ns.FormatMoney(0), "0c")
end)

-- Data -----------------------------------------------------------------------

Test("note cleaning", function()
	Eq(Data.CleanNote("  hi |cffff0000red|r\nline "), "hi cffff0000redr line")
	local long = string.rep("é", 250)
	Eq(#Data.CleanNote(long), 400, "200 two-byte chars")
	Eq(Data.CleanNote(nil), "")
end)

Test("set, edit, average, order", function()
	Data.SetMine("Cust-MyRealm", 4, "ok")
	local e = Data.Mine("Cust-MyRealm")
	Eq(e.r, 4)
	local created = e.c
	clock = clock + 100
	Data.SetMine("Cust-MyRealm", 2, "edited")
	e = Data.Mine("Cust-MyRealm")
	Eq(e.c, created, "created kept")
	Eq(e.u, clock, "updated bumped")
	local old = created - 50
	Data.Merge("Cust-MyRealm", "Other-MyRealm", { r = 5, n = "first", c = old, u = old }, "Other-MyRealm")
	local avg, count, latest, author = Data.Summary("Cust-MyRealm")
	Eq(avg, 3.5)
	Eq(count, 2)
	Eq(author, "Mage-MyRealm", "latest note")
	Eq(latest.n, "edited")
	local list = Data.List("Cust-MyRealm")
	Eq(list[1].author, "Other-MyRealm", "first written shown first")
	Eq(list[2].author, "Mage-MyRealm")
end)

Test("single rating shows as is", function()
	Data.SetMine("Solo-MyRealm", 3, "")
	Eq(Data.Summary("Solo-MyRealm"), 3)
	Eq(Data.IsLow("Solo-MyRealm"), false)
	Data.SetMine("Solo-MyRealm", 2, "")
	Eq(Data.IsLow("Solo-MyRealm"), true)
end)

Test("delete leaves a tombstone", function()
	Data.SetMine("Cust-MyRealm", 1, "bad")
	clock = clock + 1
	Data.DeleteMine("Cust-MyRealm")
	Eq(Data.Mine("Cust-MyRealm"), nil)
	Eq(Data.Get("Cust-MyRealm", "Mage-MyRealm").d, true)
	Eq(select(2, Data.Summary("Cust-MyRealm")), 0)
end)

Test("merge rules", function()
	local C, A = "Cust-MyRealm", "Other-MyRealm"
	Eq(Data.Merge(C, A, { r = 3, n = "a", c = clock, u = clock }, "Relay-MyRealm"), "stored")
	Eq(Data.Merge(C, A, { r = 1, n = "older", c = clock, u = clock - 10 }, "Relay-MyRealm"), nil, "older relay")
	Eq(Data.Merge(C, A, { r = 4, n = "newer", c = clock, u = clock + 10 }, "Relay-MyRealm"), "stored", "newer relay")
	Eq(Data.Merge(C, A, { r = 2, n = "author", c = clock, u = clock + 5 }, A), "stored", "author wins")
	Eq(Data.Get(C, A).n, "author")
	Eq(Data.Merge(C, A, { r = 5, c = clock, u = clock + 10000 }, A), nil, "future rejected")
	Eq(Data.Merge(C, A, { r = 6, c = clock, u = clock + 20 }, A), nil, "bad rating")
	Eq(Data.Merge(C, A, { r = 2.5, c = clock, u = clock + 20 }, A), nil, "fractional rating")
	Eq(Data.Merge("bad", A, { r = 2, c = clock, u = clock + 20 }, A), nil, "bad key")
	Eq(Data.Merge(C, A, { d = true, c = clock, u = clock + 30 }, "Relay-MyRealm"), "stored", "tombstone")
	Eq(select(2, Data.Summary(C)), 0)
end)

Test("equal timestamps converge", function()
	local C, A = "Cust-MyRealm", "Other-MyRealm"
	local x = { r = 2, n = "x", c = clock, u = clock }
	local y = { r = 4, n = "y", c = clock, u = clock }
	Data.Merge(C, A, x, "R1-MyRealm")
	Data.Merge(C, A, y, "R2-MyRealm")
	local first = Data.Get(C, A).n
	ThirstImpressionDB = nil
	Fire("ADDON_LOADED", "ThirstImpression")
	Data.Merge(C, A, y, "R2-MyRealm")
	Data.Merge(C, A, x, "R1-MyRealm")
	Eq(Data.Get(C, A).n, first)
end)

Test("relayed change to own review is reasserted", function()
	Data.SetMine("Cust-MyRealm", 5, "mine")
	local u = Data.Mine("Cust-MyRealm").u
	Eq(Data.Merge("Cust-MyRealm", "Mage-MyRealm", { r = 1, n = "forged", c = u, u = u + 50 }, "Bad-MyRealm"), "reassert")
	local e = Data.Mine("Cust-MyRealm")
	Eq(e.n, "mine")
	Eq(e.u > u + 50, true, "bumped past forged copy")
end)

Test("lost own review is restored", function()
	Eq(Data.Merge("Cust-MyRealm", "Mage-MyRealm", { r = 4, n = "back", c = clock, u = clock }, "Relay-MyRealm"), "stored")
	Eq(Data.Mine("Cust-MyRealm").n, "back")
end)

Test("digests match after full exchange", function()
	local function Rows()
		local all = {}
		for b = 1, Data.BUCKETS do
			for _, r in ipairs(Data.BucketRows(b)) do all[#all + 1] = r end
		end
		return all
	end
	local function Apply(rows)
		for _, r in ipairs(rows) do
			Data.Merge(r[1], r[2], { r = r[3], n = r[4], c = r[5], u = r[6], d = r[7] == 1 }, "Relay-MyRealm")
		end
	end
	-- Client A
	Data.Merge("C1-MyRealm", "M1-MyRealm", { r = 5, n = "a", c = clock, u = clock }, "M1-MyRealm")
	Data.Merge("C2-MyRealm", "M2-MyRealm", { r = 2, n = "old", c = clock, u = clock }, "M2-MyRealm")
	local dbA = ThirstImpressionDB
	local rowsA = Rows()
	-- Client B
	ThirstImpressionDB = nil
	Fire("ADDON_LOADED", "ThirstImpression")
	Data.ResetCache()
	Data.Merge("C3-MyRealm", "M3-MyRealm", { r = 1, n = "b", c = clock, u = clock }, "M3-MyRealm")
	Data.Merge("C2-MyRealm", "M2-MyRealm", { r = 3, n = "new", c = clock, u = clock + 5 }, "M2-MyRealm")
	Apply(rowsA)
	local rowsB = Rows()
	local digestB = { unpack(Data.Digest()) }
	-- Back to A
	ThirstImpressionDB = dbA
	Fire("ADDON_LOADED", "ThirstImpression")
	Data.ResetCache()
	Apply(rowsB)
	local digestA = Data.Digest()
	for b = 1, Data.BUCKETS do Eq(digestA[b], digestB[b], "bucket " .. b) end
	Eq(Data.Get("C2-MyRealm", "M2-MyRealm").n, "new")
end)

-- Detection --------------------------------------------------------------------

local function Trade(name, money, water)
	state.npc = name
	state.money = money
	state.items = water and { 8079 } or {}
	Fire("TRADE_SHOW")
	Fire("TRADE_ACCEPT_UPDATE", 1, 0)
	Fire("TRADE_ACCEPT_UPDATE", 1, 1)
	-- The game empties the trade window before "Trade complete." arrives.
	state.money, state.items = 0, {}
	Fire("TRADE_PLAYER_ITEM_CHANGED", 1)
	Fire("TRADE_MONEY_CHANGED")
	Fire("TRADE_ACCEPT_UPDATE", 0, 0)
	Fire("UI_INFO_MESSAGE", 0, ERR_TRADE_COMPLETE)
	state.npc = nil
end

local function SetGroup(names)
	state.group = names
	Fire("GROUP_ROSTER_UPDATE")
end

local function Cast(spellID)
	for _, fr in ipairs(frames) do
		if fr.events.UNIT_SPELLCAST_SUCCEEDED then
			fr.scripts.OnEvent(fr, "UNIT_SPELLCAST_SUCCEEDED", "player", "guid", spellID)
		end
	end
end

Test("water for money prompts once", function()
	Trade("Buyer", 500, true)
	Eq(#prompts, 1)
	Eq(prompts[1].key, "Buyer-MyRealm")
	Eq(prompts[1].s.water, true)
	Eq(ns.CharDB().stats.copper, 500)
	Trade("Buyer", 0, false)
	Eq(#prompts, 1, "no second prompt")
end)

Test("money then water in separate trades", function()
	Trade("Buyer", 500, false)
	Eq(#prompts, 0)
	Trade("Buyer", 0, true)
	Eq(#prompts, 1)
end)

Test("contents changed after an accept use the final offer", function()
	state.npc, state.money, state.items = "Buyer", 500, { 8079 }
	Fire("TRADE_SHOW")
	Fire("TRADE_ACCEPT_UPDATE", 1, 0)
	state.items = {} -- mage pulls the water back out; accepts reset
	Fire("TRADE_PLAYER_ITEM_CHANGED", 1)
	Fire("TRADE_ACCEPT_UPDATE", 0, 0)
	Fire("TRADE_ACCEPT_UPDATE", 1, 1)
	state.money = 0
	Fire("TRADE_MONEY_CHANGED")
	Fire("UI_INFO_MESSAGE", 0, ERR_TRADE_COMPLETE)
	Eq(#prompts, 0, "no water in the final trade")
	Eq(Detect.sessions["Buyer-MyRealm"].paid, 500, "money from the final trade kept")
end)

Test("money only is not a service", function()
	Trade("Friend", 10000, false)
	Eq(#prompts, 0)
end)

Test("free water is not a service", function()
	Trade("Friend", 0, true)
	Eq(#prompts, 0)
end)

Test("paid port prompts when customer leaves", function()
	SetGroup({ "Porter" })
	Eq(warnings[1], "Porter-MyRealm", "join checked for warning")
	Trade("Porter", 2000, false)
	Eq(#prompts, 0, "still in group")
	Cast(10059)
	Eq(#prompts, 0, "waits for leave")
	SetGroup({})
	Eq(#prompts, 1)
	Eq(prompts[1].s.portal, true)
	Eq(ns.CharDB().stats.ports, 1)
end)

Test("port detected by spell name", function()
	C_Spell = { GetSpellName = function(id) return id == 99999 and "Portal: Somewhere" or "Frostbolt" end }
	SetGroup({ "Porter" })
	Trade("Porter", 2000, false)
	Cast(116)
	SetGroup({})
	Eq(#prompts, 0, "frostbolt is not a portal")
	SetGroup({ "Porter2" })
	Trade("Porter2", 2000, false)
	Cast(99999)
	SetGroup({})
	Eq(#prompts, 1)
	C_Spell = nil
end)

Test("free port is not a service", function()
	SetGroup({ "Friend" })
	Cast(10059)
	SetGroup({})
	Eq(#prompts, 0)
end)

Test("port timeout prompts if customer stays", function()
	SetGroup({ "Porter" })
	Trade("Porter", 2000, false)
	Cast(10059)
	clock = clock + Detect.PORTAL_TIMEOUT + 1
	Detect.Purge()
	Eq(#prompts, 1)
end)

Test("already rated: no prompt, stats still count", function()
	Data.SetMine("Buyer-MyRealm", 4, "")
	Trade("Buyer", 500, true)
	Eq(#prompts, 0)
	Eq(ns.CharDB().stats.customers, 1)
end)

Test("outside capitals unless anywhere", function()
	state.map = 1
	Trade("Buyer", 500, true)
	Eq(#prompts, 0)
	ns.db.settings.anywhere = true
	Trade("Buyer2", 500, true)
	Eq(#prompts, 1)
end)

Test("trade partner gets low-rating check", function()
	Trade("Someone", 0, false)
	Eq(warnings[1], "Someone-MyRealm")
end)

Test("sessions expire", function()
	Trade("Buyer", 500, false)
	clock = clock + Detect.SESSION_TTL + 1
	Detect.Purge()
	Trade("Buyer", 0, true)
	Eq(#prompts, 0)
end)

-- To Rate list -------------------------------------------------------------------

local Pending = ns.Pending

Test("unrated service goes on the to-rate list", function()
	Trade("Buyer", 500, true)
	Eq(Pending.Count(), 1)
	local row = Pending.Rows()[1]
	Eq(row.key, "Buyer-MyRealm")
	Eq(row.paid, 500)
	Eq(row.water, true)
end)

Test("repeat purchase before rating adds up", function()
	Trade("Buyer", 500, true)
	clock = clock + 60
	Trade("Buyer", 300, true)
	Eq(Pending.Count(), 1)
	Eq(Pending.Rows()[1].paid, 800)
end)

Test("rating takes them off the list", function()
	Trade("Buyer", 500, true)
	Trade("Other", 500, true)
	Data.SetMine("Buyer-MyRealm", 4, "")
	Eq(Pending.Count(), 1)
	Eq(Pending.Rows()[1].key, "Other-MyRealm")
end)

Test("someone else's review doesn't clear your list", function()
	Trade("Buyer", 500, true)
	Data.Merge("Buyer-MyRealm", "Other-MyRealm", { r = 5, n = "", c = clock, u = clock }, "Other-MyRealm")
	Eq(Pending.Count(), 1)
end)

Test("already rated customers are not added", function()
	Data.SetMine("Buyer-MyRealm", 4, "")
	Trade("Buyer", 500, true)
	Eq(Pending.Count(), 0)
end)

Test("remove and cap", function()
	Trade("Buyer", 500, true)
	Pending.Remove("Buyer-MyRealm")
	Eq(Pending.Count(), 0)
	for i = 1, Pending.MAX + 5 do
		clock = clock + 1
		Pending.Add("C" .. i .. "-MyRealm", { paid = 1, water = true })
	end
	Eq(Pending.Count(), Pending.MAX)
	local keep = {}
	for _, r in ipairs(Pending.Rows()) do keep[r.key] = true end
	Eq(keep["C1-MyRealm"], nil, "oldest dropped")
	Eq(keep["C" .. (Pending.MAX + 5) .. "-MyRealm"], true, "newest kept")
end)

-- Served customers ---------------------------------------------------------------

Test("only served customers can be rated", function()
	Eq(Pending.WasServed("Buyer-MyRealm"), false)
	Trade("Buyer", 500, true)
	Eq(Pending.WasServed("Buyer-MyRealm"), true)
	Data.SetMine("Buyer-MyRealm", 4, "") -- rated: still served after leaving the To Rate list
	Eq(Pending.WasServed("Buyer-MyRealm"), true)
end)

Test("repeat buyer you already rated stays served", function()
	Data.SetMine("Buyer-MyRealm", 4, "")
	Trade("Buyer", 500, true)
	Eq(ns.db.served["Buyer-MyRealm"] ~= nil, true)
end)

Test("a trade without a service doesn't count", function()
	Trade("Buyer", 500, false)
	Eq(Pending.WasServed("Buyer-MyRealm"), false)
end)

Test("reviews and To Rate lists from before the update count as served", function()
	ns.db.chars["Alt-MyRealm"] = { pending = { ["Waiting-MyRealm"] = { t = clock, paid = 1 } } }
	Data.Merge("Old-MyRealm", "Alt-MyRealm", { r = 2, n = "", c = clock, u = clock }, "Alt-MyRealm")
	Data.Merge("Stranger-MyRealm", "Other-MyRealm", { r = 5, n = "", c = clock, u = clock }, "Other-MyRealm")
	Pending.Seed()
	Eq(Pending.WasServed("Waiting-MyRealm"), true)
	Eq(Pending.WasServed("Old-MyRealm"), true, "alt's review")
	Eq(Pending.WasServed("Stranger-MyRealm"), false, "someone else's review")
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
