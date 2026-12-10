local _, ns = ...
local L = ns.L
local W = ns.W

-- Popup + chat line when a low-rated customer joins the party or opens a trade.
local Warning = {}
ns.Warning = Warning

Warning.COOLDOWN = 600 -- seconds before the same name warns again

local f, current
local lastWarned = {}

local function Build()
	f = W.Window("ThirstImpressionWarning", 340, 190, "|cffff4040" .. L.LOW_RATING .. "|r")
	f:SetPoint("CENTER", 0, 180)

	f.name = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
	f.name:SetPoint("TOP", 0, -40)

	f.summary = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	f.summary:SetPoint("TOP", f.name, "BOTTOM", 0, -4)

	f.latestLabel = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	f.latestLabel:SetPoint("TOPLEFT", 24, -86)

	f.latest = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.latest:SetPoint("TOPLEFT", f.latestLabel, "BOTTOMLEFT", 0, -4)
	f.latest:SetWidth(292)
	f.latest:SetJustifyH("LEFT")
	f.latest:SetMaxLines(3)

	local view = W.Button(f, L.VIEW_REVIEWS, 130)
	view:SetPoint("BOTTOMLEFT", 24, 20)
	view:SetScript("OnClick", function()
		f:Hide()
		ns.RateFrame.Open(current)
	end)

	local close = W.Button(f, L.CLOSE, 100)
	close:SetPoint("BOTTOMRIGHT", -24, 20)
	close:SetScript("OnClick", function() f:Hide() end)
end

-- force: ignore the cooldown (used by /ti sim).
function Warning.Check(key, force)
	if not key or not ns.Data.IsLow(key) then return end
	local now = ns.Now()
	if not force and lastWarned[key] and now - lastWarned[key] < Warning.COOLDOWN then return end
	lastWarned[key] = now

	local avg, count, latest, author = ns.Data.Summary(key)
	local name = ns.Display(key)
	ns.Print(L.WARN_CHAT:format(name, avg, count, ns.Plural(count)) .. " " .. ns.Link("view", key, L.VIEW))

	if not f then Build() end
	current = key
	f.name:SetText(name)
	f.summary:SetText(W.RatingText(avg) .. " / 5  (" .. count .. ")")
	local hasNote = latest and latest.n ~= ""
	f.latestLabel:SetShown(hasNote)
	f.latest:SetShown(hasNote)
	if hasNote then
		f.latestLabel:SetText(L.WARN_LATEST:format(ns.Display(author)))
		f.latest:SetText(latest.n)
	end
	f:Show()
	f:Raise()
	if SOUNDKIT and SOUNDKIT.RAID_WARNING then PlaySound(SOUNDKIT.RAID_WARNING) end
end
