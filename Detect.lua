local _, ns = ...

-- Service detection.
-- A service = the customer paid money by trade AND (got conjured food/water OR was in
-- the party when the mage cast a Portal). Free water/ports never count.

local Detect = {}
ns.Detect = Detect
table.insert(ns.modules, Detect)

Detect.SESSION_TTL = 600   -- forget a customer after 10 min of no activity
Detect.PORTAL_TIMEOUT = 300 -- prompt 5 min after the portal if they never leave the party

-- uiMapIDs of capital cities. Check with /ti debug in-game; PRs welcome.
Detect.CAPITAL_MAPS = {
	[84] = true, -- Stormwind City
	[87] = true, -- Ironforge
	[89] = true, -- Darnassus
	[85] = true, -- Orgrimmar
	[88] = true, -- Thunder Bluff
	[90] = true, -- Undercity
	[1453] = true, [1455] = true, [1457] = true, -- Classic IDs: Stormwind, Ironforge, Darnassus
	[1454] = true, [1456] = true, [1458] = true, -- Classic IDs: Orgrimmar, Thunder Bluff, Undercity
}
-- Fallback if map IDs differ on Forever.
Detect.CAPITAL_NAMES = {
	["Stormwind City"] = true, ["Stormwind"] = true, ["Ironforge"] = true, ["Darnassus"] = true,
	["Orgrimmar"] = true, ["Thunder Bluff"] = true, ["Undercity"] = true,
}

-- Mage portal spell IDs. Spell names starting with "Portal:" also match.
Detect.PORTAL_SPELLS = {
	[10059] = true, [11416] = true, [11419] = true, -- Stormwind, Ironforge, Darnassus
	[11417] = true, [11418] = true, [11420] = true, -- Orgrimmar, Undercity, Thunder Bluff
	[32266] = true, [32267] = true, [33691] = true, [35717] = true, -- Exodar, Silvermoon, Shattrath
	[49360] = true, [49361] = true, [53142] = true, -- Theramore, Stonard, Dalaran
}

-- Conjured food/water item IDs. Item names starting with "Conjured" also match.
Detect.CONJURED_ITEMS = {
	[5350] = true, [2288] = true, [2136] = true, [3772] = true, -- water
	[8077] = true, [8078] = true, [8079] = true, [30703] = true,
	[5349] = true, [1113] = true, [1114] = true, [1487] = true, -- food
	[8075] = true, [8076] = true, [22895] = true, [22019] = true,
	[34062] = true, [43518] = true, [43523] = true, [65499] = true, [65500] = true, -- mana biscuits/strudels
}

local sessions = {} -- [customerKey] = { paid, water, portal, portalAt, t }
local roster = {}   -- current group keys
local trade = {}    -- snapshot of the open/last trade

Detect.sessions = sessions -- exposed for tests

-- Zone ----------------------------------------------------------------------

function Detect.MapID()
	return C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
end

function Detect.InCapital()
	local id = Detect.MapID()
	if id and Detect.CAPITAL_MAPS[id] then return true end
	local info = id and C_Map.GetMapInfo and C_Map.GetMapInfo(id)
	if info and Detect.CAPITAL_NAMES[info.name] then return true end
	local zone = GetRealZoneText and GetRealZoneText()
	return zone ~= nil and Detect.CAPITAL_NAMES[zone] == true
end

function Detect.ZoneOK()
	return ns.db.settings.anywhere or Detect.InCapital()
end

-- Sessions ------------------------------------------------------------------

local function Session(key)
	local s = sessions[key]
	if not s then
		s = { paid = 0 }
		sessions[key] = s
	end
	s.t = ns.Now()
	return s
end

local function Done(s)
	return s.paid > 0 and (s.water or s.portal)
end

local function Complete(key, s)
	sessions[key] = nil
	if not s.sim then ns.Stats.Add(s) end
	if s.sim or not ns.Data.Mine(key) then
		ns.Pending.Add(key, s)
		ns.Prompt.Show(key, s)
	end
end

-- Prompt now if the service is done and the customer is not in our group.
local function Evaluate(key)
	local s = sessions[key]
	if s and Done(s) and not roster[key] then Complete(key, s) end
end

function Detect.Purge()
	local now = ns.Now()
	for key, s in pairs(sessions) do
		if roster[key] and s.portalAt and Done(s) and now - s.portalAt >= Detect.PORTAL_TIMEOUT then
			Complete(key, s)
		elseif not roster[key] and now - s.t > Detect.SESSION_TTL then
			sessions[key] = nil
		end
	end
end

-- Trade ---------------------------------------------------------------------

local function IsConjured(slot)
	local link = GetTradePlayerItemLink and GetTradePlayerItemLink(slot)
	local id = link and tonumber(link:match("item:(%d+)"))
	if id and Detect.CONJURED_ITEMS[id] then return true end
	local name = GetTradePlayerItemInfo(slot)
	name = ns.Safe(name)
	return type(name) == "string" and name:find("^Conjured") ~= nil
end

local function Snapshot()
	if not trade.partner then return end
	trade.money = tonumber(GetTargetTradeMoney()) or 0
	local water = false
	for slot = 1, 6 do
		if IsConjured(slot) then
			water = true
			break
		end
	end
	trade.water = water
	trade.at = GetTime()
end

-- Once either side accepts, the contents are final (any change resets accepts).
-- The game empties the window before "Trade complete.", so keep this copy.
local function OnAcceptUpdate(playerAccepted, targetAccepted)
	Snapshot()
	if not trade.partner then return end
	if ns.Safe(playerAccepted) == 1 or ns.Safe(targetAccepted) == 1 then
		trade.locked = { money = trade.money, water = trade.water, at = trade.at }
	end
end

function Detect.OnTradeShow()
	trade = { partner = ns.UnitKey("NPC") }
	Snapshot()
	if trade.partner then ns.Warning.Check(trade.partner) end
end

function Detect.OnTradeComplete(partner, money, gaveWater)
	if not partner or not Detect.ZoneOK() then return end
	local s = Session(partner)
	s.paid = s.paid + (money or 0)
	if gaveWater then s.water = true end
	Evaluate(partner)
end

local function OnInfoMessage(msgType, msg)
	msgType, msg = ns.Safe(msgType), ns.Safe(msg)
	local isComplete = (ERR_TRADE_COMPLETE and msg == ERR_TRADE_COMPLETE)
	if not isComplete and GetGameMessageInfo then
		isComplete = GetGameMessageInfo(msgType) == "ERR_TRADE_COMPLETE"
	end
	if not isComplete then return end
	local final = trade.locked or trade
	if trade.partner and final.at and GetTime() - final.at < 120 then
		Detect.lastTrade = ("%s, %s, water %s"):format(ns.Display(trade.partner),
			ns.FormatMoney(final.money), final.water and "yes" or "no")
		if ns.debug then ns.Print("Trade: " .. Detect.lastTrade) end
		Detect.OnTradeComplete(trade.partner, final.money, final.water)
	end
	trade = {}
end

-- Portal --------------------------------------------------------------------

function Detect.IsPortal(spellID)
	if Detect.PORTAL_SPELLS[spellID] then return true end
	local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spellID)
	name = ns.Safe(name)
	return type(name) == "string" and name:find("^Portal:") ~= nil
end

function Detect.OnPortal()
	if not Detect.ZoneOK() then return end
	local now = ns.Now()
	for key in pairs(roster) do
		local s = Session(key)
		s.portal = true
		s.portalAt = now
	end
	C_Timer.After(Detect.PORTAL_TIMEOUT + 1, Detect.Purge)
end

local function OnSpell(unit, _, spellID)
	if unit ~= "player" then return end
	spellID = ns.Safe(spellID)
	if spellID and Detect.IsPortal(spellID) then Detect.OnPortal() end
end

-- Group ---------------------------------------------------------------------

-- Diffs the roster: warns on joins, prompts on leaves.
function Detect.OnRoster(silent)
	local now = ns.GroupKeys()
	if not now then
		C_Timer.After(1, function() Detect.OnRoster(silent) end)
		return
	end
	local old = roster
	roster = now
	for key in pairs(now) do
		if not old[key] and not silent then ns.Warning.Check(key) end
	end
	for key in pairs(old) do
		if not now[key] then Evaluate(key) end
	end
end

-- Test helper: fakes a finished port sale.
function Detect.Simulate(key)
	Complete(key, { paid = 25000, portal = true, sim = true })
	ns.Warning.Check(key, true)
end

function Detect.DebugText()
	return ("map %s, capital %s, anywhere %s, sessions %d, last trade: %s"):format(
		tostring(Detect.MapID()), tostring(Detect.InCapital()),
		tostring(ns.db.settings.anywhere), (function()
			local n = 0
			for _ in pairs(sessions) do n = n + 1 end
			return n
		end)(), Detect.lastTrade or "none")
end

function Detect.Init()
	ns.On("TRADE_SHOW", Detect.OnTradeShow)
	ns.On("TRADE_ACCEPT_UPDATE", OnAcceptUpdate)
	ns.On("TRADE_MONEY_CHANGED", Snapshot)
	ns.On("TRADE_TARGET_ITEM_CHANGED", Snapshot)
	ns.On("TRADE_PLAYER_ITEM_CHANGED", Snapshot)
	ns.On("UI_INFO_MESSAGE", OnInfoMessage)
	local spellFrame = CreateFrame("Frame")
	spellFrame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
	spellFrame:SetScript("OnEvent", function(_, _, ...) OnSpell(...) end)
	ns.On("GROUP_ROSTER_UPDATE", function() Detect.OnRoster(false) end)
	Detect.OnRoster(true)
	C_Timer.NewTicker(60, Detect.Purge)
end
