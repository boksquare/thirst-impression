local _, ns = ...

-- Customers served but not rated yet (per character), so prompts lost in
-- busy chat can be rated later from the "To rate" tab.
local Pending = {}
ns.Pending = Pending
table.insert(ns.modules, Pending)

Pending.MAX = 100

local listeners = {}

function Pending.OnChange(fn)
	listeners[#listeners + 1] = fn
end

local function Changed()
	for i = 1, #listeners do listeners[i]() end
end

local function List()
	local c = ns.CharDB()
	c.pending = c.pending or {}
	return c.pending
end

function Pending.Add(key, s)
	local list = List()
	local old = list[key]
	list[key] = {
		t = ns.Now(),
		paid = (old and old.paid or 0) + (s.paid or 0),
		portal = (s.portal or (old and old.portal)) and true or nil,
		water = (s.water or (old and old.water)) and true or nil,
	}
	-- Keep the newest MAX entries.
	local keys = {}
	for k in pairs(list) do keys[#keys + 1] = k end
	if #keys > Pending.MAX then
		table.sort(keys, function(a, b) return list[a].t > list[b].t end)
		for i = Pending.MAX + 1, #keys do list[keys[i]] = nil end
	end
	Changed()
end

function Pending.Remove(key)
	local list = List()
	if not list[key] then return end
	list[key] = nil
	Changed()
end

function Pending.Count()
	local n = 0
	for _ in pairs(List()) do n = n + 1 end
	return n
end

-- { key, t, paid, portal, water } rows.
function Pending.Rows()
	local rows = {}
	for key, e in pairs(List()) do
		rows[#rows + 1] = { key = key, t = e.t, paid = e.paid or 0, portal = e.portal, water = e.water }
	end
	return rows
end

function Pending.Init()
	-- Saving a rating for a customer takes them off the list.
	ns.Data.OnChange(function(customer)
		if List()[customer] and ns.Data.Mine(customer) then Pending.Remove(customer) end
	end)
end
