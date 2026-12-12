local ADDON, ns = ...
local L = ns.L

ns.ADDON = ADDON
ns.COLOR = "ff69ccf0"
ns.active = false -- true only on mage characters
ns.modules = {}

-- Events --------------------------------------------------------------------

local handlers = {}
local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, ...)
	local list = handlers[event]
	if not list then return end
	for i = 1, #list do
		local ok, err = pcall(list[i], ...)
		if not ok and ns.debug then ns.Print("|cffff4040" .. tostring(err) .. "|r") end
	end
end)

function ns.On(event, fn)
	local list = handlers[event]
	if not list then
		list = {}
		handlers[event] = list
		pcall(frame.RegisterEvent, frame, event) -- unknown events are skipped, not fatal
	end
	list[#list + 1] = fn
end

-- Helpers -------------------------------------------------------------------

function ns.Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage("|c" .. ns.COLOR .. L.TITLE .. ":|r " .. msg)
end

function ns.Now()
	return GetServerTime()
end

-- Returns nil for Midnight "secret" values so callers never compare them.
function ns.Safe(v)
	if v ~= nil and issecretvalue and issecretvalue(v) then return nil end
	return v
end

local function NormRealm(realm)
	if not realm or realm == "" then return nil end
	return (realm:gsub("[%s%-]", ""))
end

-- "Name-Realm" key used everywhere. Accepts "Name", "Name-Realm" or (name, realm).
function ns.NameKey(name, realm)
	name = ns.Safe(name)
	if type(name) ~= "string" or name == "" then return nil end
	if UNKNOWNOBJECT and name == UNKNOWNOBJECT then return nil end
	local base, r = name:match("^([^%-]+)%-(.+)$")
	if base then
		name, realm = base, r
	end
	realm = NormRealm(ns.Safe(realm)) or ns.realm
	name = name:sub(1, 1):upper() .. name:sub(2)
	return name .. "-" .. (realm or "")
end

function ns.UnitKey(unit)
	if not UnitExists(unit) then return nil end
	return ns.NameKey(UnitName(unit))
end

-- Hides the realm for same-realm names.
function ns.Display(key)
	if not key then return "?" end
	local name, realm = key:match("^([^%-]+)%-(.*)$")
	if not name then return key end
	if realm == ns.realm or realm == "" then return name end
	return key
end

function ns.FormatMoney(copper)
	copper = tonumber(copper) or 0
	local g = math.floor(copper / 10000)
	local s = math.floor((copper % 10000) / 100)
	local c = copper % 100
	local parts = {}
	if g > 0 then parts[#parts + 1] = g .. "g" end
	if s > 0 then parts[#parts + 1] = s .. "s" end
	if c > 0 or #parts == 0 then parts[#parts + 1] = c .. "c" end
	return table.concat(parts, " ")
end

function ns.Plural(n)
	return n == 1 and "" or "s"
end

-- Group members other than the player, as a set of keys.
-- Returns nil if a member name is not loaded yet.
function ns.GroupKeys()
	local keys = {}
	if not IsInGroup() then return keys end
	local raid = IsInRaid()
	local n = raid and GetNumGroupMembers() or GetNumSubgroupMembers()
	for i = 1, n do
		local unit = (raid and "raid" or "party") .. i
		if not UnitIsUnit(unit, "player") then
			if UnitExists(unit) then
				local key = ns.UnitKey(unit)
				if not key then return nil end
				keys[key] = true
			end
		end
	end
	return keys
end

-- Database ------------------------------------------------------------------

local function InitDB()
	ThirstImpressionDB = ThirstImpressionDB or {}
	local db = ThirstImpressionDB
	db.version = 1
	db.reviews = db.reviews or {}
	db.settings = db.settings or {}
	if db.settings.anywhere == nil then db.settings.anywhere = false end
	db.chars = db.chars or {}
	ns.db = db
end

function ns.CharDB()
	local c = ns.db.chars[ns.playerKey]
	if not c then
		c = {}
		ns.db.chars[ns.playerKey] = c
	end
	return c
end

-- Settings panel ------------------------------------------------------------

local function InitSettings()
	if not (Settings and Settings.RegisterVerticalLayoutCategory) then return end
	pcall(function()
		local category = Settings.RegisterVerticalLayoutCategory(L.TITLE)
		local setting = Settings.RegisterAddOnSetting(category, "ThirstImpression_Anywhere", "anywhere",
			ns.db.settings, type(false), L.ANYWHERE, false)
		Settings.CreateCheckbox(category, setting, L.ANYWHERE_TIP)
		Settings.RegisterAddOnCategory(category)
		ns.settingsCategory = category
	end)
end

-- Slash ---------------------------------------------------------------------

local function Slash(msg)
	if not ns.active then
		ns.Print(L.MAGE_ONLY)
		return
	end
	if ns.Comm then ns.Comm.EnsureJoined() end -- slash is a hardware event
	local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
	cmd = (cmd or ""):lower()

	if cmd == "" then
		ns.Browser.Toggle()
	elseif cmd == "rate" then
		local key = ns.NameKey(rest)
		if not key then return ns.Print(L.NEED_NAME) end
		ns.RateFrame.Open(key)
	elseif cmd == "stats" then
		ns.Print(ns.Stats.Text())
	elseif cmd == "anywhere" then
		ns.db.settings.anywhere = not ns.db.settings.anywhere
		ns.Print(ns.db.settings.anywhere and L.ANYWHERE_ON or L.ANYWHERE_OFF)
	elseif cmd == "minimap" then
		ns.MinimapButton.Toggle()
	elseif cmd == "debug" then
		ns.debug = true
		ns.Print(ns.Detect.DebugText())
		for line in ns.Comm.DebugText():gmatch("[^\n]+") do ns.Print(line) end
	elseif cmd == "sim" then
		local key = ns.NameKey(rest)
		if not key then return ns.Print(L.NEED_NAME) end
		ns.Detect.Simulate(key)
	else
		ns.Print(L.USAGE)
	end
end

function ThirstImpression_OnCompartmentClick()
	Slash("")
end

-- Startup -------------------------------------------------------------------

ns.On("ADDON_LOADED", function(name)
	if name == ADDON then InitDB() end
end)

ns.On("PLAYER_LOGIN", function()
	SLASH_THIRSTIMPRESSION1 = "/ti"
	SLASH_THIRSTIMPRESSION2 = "/thirst"
	SlashCmdList.THIRSTIMPRESSION = Slash

	local _, class = UnitClass("player")
	if class ~= "MAGE" then return end

	ns.realm = NormRealm(GetNormalizedRealmName and GetNormalizedRealmName() or GetRealmName())
	ns.playerKey = ns.NameKey(UnitName("player"))
	ns.active = true
	InitSettings()
	for _, m in ipairs(ns.modules) do
		if m.Init then m.Init() end
	end
end)
