local _, ns = ...
local L = ns.L

-- Per-character service totals.
local Stats = {}
ns.Stats = Stats

local function Get()
	local c = ns.CharDB()
	c.stats = c.stats or { customers = 0, ports = 0, water = 0, copper = 0 }
	return c.stats
end

function Stats.Add(session)
	local s = Get()
	s.customers = s.customers + 1
	if session.portal then s.ports = s.ports + 1 end
	if session.water then s.water = s.water + 1 end
	s.copper = s.copper + (session.paid or 0)
end

function Stats.Text(useCoinIcons)
	local s = Get()
	local money = (useCoinIcons and GetCoinTextureString) and GetCoinTextureString(s.copper) or ns.FormatMoney(s.copper)
	return L.STATS:format(s.customers, s.ports, s.water, money)
end
