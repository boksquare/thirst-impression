local _, ns = ...

-- Review store.
-- ns.db.reviews[customer][author] = { r = 1..5, n = note, c = created, u = updated, d = deleted }
-- customer and author are "Name-Realm" keys. Times are server time (GetServerTime).

local Data = {}
ns.Data = Data

Data.NOTE_MAX = 200
Data.FUTURE_SLACK = 600 -- reject timestamps further ahead than this (seconds)
Data.LOW = 3            -- warn below this average
Data.BUCKETS = 64

local listeners = {}
local digestCache

function Data.OnChange(fn)
	listeners[#listeners + 1] = fn
end

local function Changed(customer)
	digestCache = nil
	for i = 1, #listeners do listeners[i](customer) end
end

-- Notes ---------------------------------------------------------------------

-- Trims to NOTE_MAX characters (UTF-8 aware) and strips escape codes.
function Data.CleanNote(s)
	if type(s) ~= "string" then return "" end
	s = s:gsub("|", ""):gsub("[%c]", " "):gsub("^%s+", ""):gsub("%s+$", "")
	local out, count = {}, 0
	for ch in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
		count = count + 1
		if count > Data.NOTE_MAX then break end
		out[count] = ch
	end
	return table.concat(out)
end

-- Validation ----------------------------------------------------------------

local function ValidKey(k)
	return type(k) == "string" and #k >= 3 and #k <= 64 and k:find("^[^%-]+%-[^%-]*$") ~= nil
end
Data.ValidKey = ValidKey

-- Returns a clean copy of an incoming entry, or nil if invalid.
local function Sanitize(e)
	if type(e) ~= "table" then return nil end
	local c, u = tonumber(e.c), tonumber(e.u)
	if not c or not u or c <= 0 or u <= 0 then return nil end
	if u > ns.Now() + Data.FUTURE_SLACK then return nil end
	if c > u then c = u end
	if e.d then
		return { c = c, u = u, d = true }
	end
	local r = tonumber(e.r)
	if not r or r ~= math.floor(r) or r < 1 or r > 5 then return nil end
	return { r = r, n = Data.CleanNote(e.n), c = c, u = u }
end
Data.Sanitize = Sanitize

local function Same(a, b)
	return a.u == b.u and a.c == b.c and (a.d or false) == (b.d or false) and a.r == b.r and (a.n or "") == (b.n or "")
end

-- Deterministic tiebreak for equal timestamps so every client keeps the same copy.
local function Fingerprint(e)
	return (e.d and "1" or "0") .. tostring(e.r or 0) .. (e.n or "")
end

-- Reads ---------------------------------------------------------------------

function Data.Get(customer, author)
	local t = ns.db.reviews[customer]
	return t and t[author]
end

function Data.Mine(customer)
	local e = Data.Get(customer, ns.playerKey)
	if e and not e.d then return e end
end

-- avg, count, latest review (most recently updated, preferring one with a note)
function Data.Summary(customer)
	local t = ns.db.reviews[customer]
	if not t then return nil, 0 end
	local sum, count = 0, 0
	local latest, latestAuthor, latestNoted, latestNotedAuthor
	for author, e in pairs(t) do
		if not e.d then
			sum = sum + e.r
			count = count + 1
			if not latest or e.u > latest.u then latest, latestAuthor = e, author end
			if e.n ~= "" and (not latestNoted or e.u > latestNoted.u) then
				latestNoted, latestNotedAuthor = e, author
			end
		end
	end
	if count == 0 then return nil, 0 end
	if latestNoted then latest, latestAuthor = latestNoted, latestNotedAuthor end
	return sum / count, count, latest, latestAuthor
end

function Data.IsLow(customer)
	local avg = Data.Summary(customer)
	return avg ~= nil and avg < Data.LOW
end

-- Reviews in display order: first written first.
function Data.List(customer)
	local list = {}
	local t = ns.db.reviews[customer]
	if not t then return list end
	for author, e in pairs(t) do
		if not e.d then
			list[#list + 1] = { author = author, r = e.r, n = e.n, c = e.c, u = e.u }
		end
	end
	table.sort(list, function(a, b)
		if a.c ~= b.c then return a.c < b.c end
		return a.author < b.author
	end)
	return list
end

-- One row per customer with at least one live review.
function Data.Customers()
	local rows = {}
	for customer in pairs(ns.db.reviews) do
		local avg, count, latest = Data.Summary(customer)
		if avg then
			local last = 0
			for _, e in pairs(ns.db.reviews[customer]) do
				if not e.d and e.u > last then last = e.u end
			end
			rows[#rows + 1] = { key = customer, avg = avg, count = count, last = last, latest = latest }
		end
	end
	return rows
end

-- Writes --------------------------------------------------------------------

local function Store(customer, author, e)
	local t = ns.db.reviews[customer]
	if not t then
		t = {}
		ns.db.reviews[customer] = t
	end
	t[author] = e
	Changed(customer)
end

function Data.SetMine(customer, rating, note)
	local now = ns.Now()
	local old = Data.Get(customer, ns.playerKey)
	local e = {
		r = rating,
		n = Data.CleanNote(note),
		c = (old and not old.d) and old.c or now,
		u = old and math.max(now, old.u + 1) or now,
	}
	Store(customer, ns.playerKey, e)
	return e
end

function Data.DeleteMine(customer)
	local old = Data.Get(customer, ns.playerKey)
	if not old or old.d then return nil end
	local e = { c = old.c, u = math.max(ns.Now(), old.u + 1), d = true }
	Store(customer, ns.playerKey, e)
	return e
end

-- Merges an entry received from another player.
-- sender: who sent it. A copy sent by its own author always wins.
-- Returns "stored", "reassert" (someone relayed a different copy of our own review), or nil.
function Data.Merge(customer, author, entry, sender)
	if not ValidKey(customer) or not ValidKey(author) then return nil end
	local e = Sanitize(entry)
	if not e then return nil end
	local old = Data.Get(customer, author)

	if author == ns.playerKey then
		-- Our own review: our local copy is the truth. Only restore if we lost it.
		if not old then
			Store(customer, author, e)
			return "stored"
		end
		if not Same(old, e) then
			old.u = math.max(ns.Now(), e.u + 1, old.u)
			Changed(customer)
			return "reassert"
		end
		return nil
	end

	if not old then
		Store(customer, author, e)
		return "stored"
	end
	if Same(old, e) then return nil end
	if sender == author or e.u > old.u
		or (e.u == old.u and Fingerprint(e) > Fingerprint(old)) then
		Store(customer, author, e)
		return "stored"
	end
	return nil
end

-- Sync digest ---------------------------------------------------------------

function Data.Bucket(customer)
	local h = 5381
	for i = 1, #customer do
		h = (h * 33 + customer:byte(i)) % 4294967296
	end
	return h % Data.BUCKETS + 1
end

local function EntryValue(e)
	return (e.u + (e.r or 0) * 7919 + (e.d and 104729 or 0) + #(e.n or "") * 31)
end

function Data.ResetCache()
	digestCache = nil
end

function Data.Digest()
	if digestCache then return digestCache end
	local d = {}
	for i = 1, Data.BUCKETS do d[i] = 0 end
	for customer, t in pairs(ns.db.reviews) do
		local b = Data.Bucket(customer)
		for author, e in pairs(t) do
			local v = (EntryValue(e) + Data.Bucket(author) * 13) % 2147483647
			d[b] = (d[b] + v) % 2147483647
		end
	end
	digestCache = d
	return d
end

-- All entries in one bucket as flat rows: { customer, author, r, n, c, u, d }
function Data.BucketRows(b)
	local rows = {}
	for customer, t in pairs(ns.db.reviews) do
		if Data.Bucket(customer) == b then
			for author, e in pairs(t) do
				rows[#rows + 1] = { customer, author, e.r, e.n, e.c, e.u, e.d and 1 or nil }
			end
		end
	end
	return rows
end

function Data.Count()
	local customers, reviews = 0, 0
	for _, t in pairs(ns.db.reviews) do
		customers = customers + 1
		for _, e in pairs(t) do
			if not e.d then reviews = reviews + 1 end
		end
	end
	return customers, reviews
end
