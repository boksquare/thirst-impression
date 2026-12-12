local _, ns = ...

-- Customers served but not rated yet (per character), so prompts lost in
-- busy chat can be rated later from the "To Rate" tab.
-- Also the served list (per account): only customers you served can be rated.
local Pending = {}
ns.Pending = Pending
table.insert(ns.modules, Pending)

Pending.MAX = 100
Pending.SERVED_MAX = 5000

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

local function Served()
	ns.db.served = ns.db.served or {}
	return ns.db.served
end

-- Keeps the newest n entries of a { [key] = { t = time } } or { [key] = time } table.
local function Trim(list, n, time)
	local keys = {}
	for k in pairs(list) do keys[#keys + 1] = k end
	if #keys <= n then return end
	table.sort(keys, function(a, b) return time(list[a]) > time(list[b]) end)
	for i = n + 1, #keys do list[keys[i]] = nil end
end

function Pending.MarkServed(key)
	Served()[key] = ns.Now()
	Trim(Served(), Pending.SERVED_MAX, function(t) return t end)
end

-- True if any of your characters served this customer (or already reviewed them).
function Pending.WasServed(key)
	return Served()[key] ~= nil or ns.Data.Mine(key) ~= nil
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
	Trim(list, Pending.MAX, function(e) return e.t end)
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

-- Customers served before the served list existed: anyone your characters
-- reviewed or still have on their To Rate list.
function Pending.Seed()
	local served = Served()
	if ns.db.servedSeeded then return end
	for customer, byAuthor in pairs(ns.db.reviews) do
		for author, e in pairs(byAuthor) do
			if ns.db.chars[author] and not e.d then served[customer] = served[customer] or e.c end
		end
	end
	for _, c in pairs(ns.db.chars) do
		for key, e in pairs(c.pending or {}) do served[key] = served[key] or e.t end
	end
	ns.db.servedSeeded = true
end

function Pending.Init()
	Pending.Seed()
	-- Saving a rating for a customer takes them off the list.
	ns.Data.OnChange(function(customer)
		if List()[customer] and ns.Data.Mine(customer) then Pending.Remove(customer) end
	end)
end
