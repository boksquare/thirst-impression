local _, ns = ...
local L = ns.L

-- Minimap button (LibDBIcon) + LibDataBroker launcher, so button collectors
-- (One For All, MinimapButtonBag, ...) and broker bars (Titan, ChocolateBar) pick it up.
local MinimapButton = {}
ns.MinimapButton = MinimapButton

MinimapButton.ICON = "Interface\\Icons\\INV_Drink_18" -- same as the toc IconTexture

local LDB = LibStub("LibDataBroker-1.1", true)
local DBIcon = LibStub("LibDBIcon-1.0", true)

local function OpenSettings()
	if Settings and Settings.OpenToCategory and ns.settingsCategory then
		Settings.OpenToCategory(ns.settingsCategory:GetID())
	end
end

function MinimapButton.Init()
	if not LDB then return end
	ns.db.minimap = ns.db.minimap or {}
	local launcher = LDB:NewDataObject("ThirstImpression", {
		type = "launcher",
		text = L.TITLE,
		icon = MinimapButton.ICON,
		OnClick = function(_, button)
			ns.Comm.EnsureJoined() -- clicks are hardware events
			if button == "RightButton" then
				OpenSettings()
			else
				ns.Browser.Toggle()
			end
		end,
		OnTooltipShow = function(tip)
			tip:AddLine(L.TITLE)
			tip:AddLine(L.TIP_LEFT, 1, 1, 1)
			tip:AddLine(L.TIP_RIGHT, 1, 1, 1)
			local n = ns.Pending.Count()
			if n > 0 then tip:AddLine(L.TIP_PENDING:format(n), 1, 0.82, 0) end
			tip:AddLine(ns.Stats.Text(), 0.7, 0.7, 0.7)
		end,
	})
	if DBIcon and launcher then
		DBIcon:Register("ThirstImpression", launcher, ns.db.minimap)
	end
end

function MinimapButton.Toggle()
	if not DBIcon then return end
	ns.db.minimap.hide = not ns.db.minimap.hide
	if ns.db.minimap.hide then
		DBIcon:Hide("ThirstImpression")
	else
		DBIcon:Show("ThirstImpression")
	end
	ns.Print(ns.db.minimap.hide and L.MINIMAP_OFF or L.MINIMAP_ON)
end

table.insert(ns.modules, MinimapButton)
