local ADDON, ns = ...
local L = ns.L

-- Clickable chat links: |Haddon:ThirstImpression:<action>:<Name-Realm>|h[text]|h
local Prompt = {}
ns.Prompt = Prompt
table.insert(ns.modules, Prompt)

function ns.Link(action, key, text)
	return ("|c%s|Haddon:%s:%s:%s|h[%s]|h|r"):format(ns.COLOR, ADDON, action, key, text)
end

function Prompt.Show(key, s)
	local what = {}
	if s.portal then what[#what + 1] = L.PORTAL end
	if s.water then what[#what + 1] = L.WATER end
	ns.Print(L.SERVED:format(ns.Display(key), table.concat(what, " + "), ns.FormatMoney(s.paid))
		.. " " .. ns.Link("rate", key, L.RATE))
end

local lastLink, lastAt = nil, 0

local function Handle(link)
	if type(link) ~= "string" then return end
	local addon, action, key = link:match("^addon:([^:]+):([^:]+):(.+)$")
	if addon ~= ADDON or not ns.Data.ValidKey(key) then return end
	-- Both handlers below may fire for one click.
	local now = GetTime()
	if link == lastLink and now - lastAt < 0.3 then return end
	lastLink, lastAt = link, now

	ns.Comm.EnsureJoined()
	if action == "rate" or action == "view" then
		ns.RateFrame.Open(key)
	end
end

function Prompt.Init()
	if EventRegistry and EventRegistry.RegisterCallback then
		EventRegistry:RegisterCallback("SetItemRef", function(_, link) Handle(link) end, Prompt)
	end
	if SetItemRef then
		hooksecurefunc("SetItemRef", function(link) Handle(link) end)
	end
end
