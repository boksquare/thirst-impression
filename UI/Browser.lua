local _, ns = ...
local L = ns.L
local W = ns.W

-- Searchable, sortable list of all rated customers + this character's stats.
local Browser = {}
ns.Browser = Browser

local f, provider
local sortKey, sortDesc = "last", true
local search = ""

local COLS = {
	{ key = "name", text = L.COL_NAME, x = 8, w = 170 },
	{ key = "avg", text = L.COL_RATING, x = 180, w = 60 },
	{ key = "count", text = L.COL_COUNT, x = 242, w = 60 },
	{ key = "last", text = L.COL_UPDATED, x = 304, w = 100 },
}

local function Rows()
	local rows = {}
	local needle = search:lower()
	for _, row in ipairs(ns.Data.Customers()) do
		row.name = ns.Display(row.key)
		if needle == "" or row.name:lower():find(needle, 1, true) then
			rows[#rows + 1] = row
		end
	end
	table.sort(rows, function(a, b)
		local x, y = a[sortKey], b[sortKey]
		if x == y then return a.name < b.name end
		if sortDesc then return x > y end
		return x < y
	end)
	return rows
end

local function Refresh()
	if not (f and f:IsShown()) then return end
	local rows = Rows()
	provider = CreateDataProvider(rows)
	f.scroll:SetDataProvider(provider, ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition)
	f.empty:SetShown(#rows == 0)
	f.stats:SetText(ns.Stats.Text(true))
end

local function InitRow(button, row)
	if not button.cells then
		button:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
		button.cells = {}
		for i, col in ipairs(COLS) do
			local fs = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			fs:SetPoint("LEFT", col.x, 0)
			fs:SetWidth(col.w)
			fs:SetJustifyH("LEFT")
			fs:SetWordWrap(false)
			button.cells[i] = fs
		end
		button:SetScript("OnClick", function(self) ns.RateFrame.Open(self.key) end)
	end
	button.key = row.key
	button.cells[1]:SetText(row.name)
	button.cells[2]:SetText(W.RatingText(row.avg))
	button.cells[3]:SetText(row.count)
	button.cells[4]:SetText(W.Date(row.last))
end

local function Build()
	f = W.Window("ThirstImpressionBrowser", 460, 460, L.TITLE)

	local searchBox = CreateFrame("EditBox", nil, f, "SearchBoxTemplate")
	searchBox:SetSize(200, 20)
	searchBox:SetPoint("TOPLEFT", 26, -40)
	searchBox:HookScript("OnTextChanged", function(self)
		search = self:GetText() or ""
		Refresh()
	end)

	for _, col in ipairs(COLS) do
		local h = CreateFrame("Button", nil, f)
		h:SetSize(col.w, 18)
		h:SetPoint("TOPLEFT", 20 + col.x, -70)
		h:SetNormalFontObject(GameFontNormalSmall)
		h:SetHighlightFontObject(GameFontHighlightSmall)
		h:SetText(col.text)
		h:GetFontString():SetPoint("LEFT")
		h:SetScript("OnClick", function()
			if sortKey == col.key then
				sortDesc = not sortDesc
			else
				sortKey, sortDesc = col.key, col.key ~= "name"
			end
			Refresh()
		end)
	end

	local box = W.Box(f)
	box:SetPoint("TOPLEFT", 20, -90)
	box:SetPoint("BOTTOMRIGHT", -20, 44)

	f.scroll = CreateFrame("Frame", nil, box, "WowScrollBoxList")
	f.scroll:SetPoint("TOPLEFT", 4, -4)
	f.scroll:SetPoint("BOTTOMRIGHT", -22, 4)

	local bar = CreateFrame("EventFrame", nil, box, "MinimalScrollBar")
	bar:SetPoint("TOPLEFT", f.scroll, "TOPRIGHT", 4, 0)
	bar:SetPoint("BOTTOMLEFT", f.scroll, "BOTTOMRIGHT", 4, 0)

	local view = CreateScrollBoxListLinearView()
	view:SetElementExtent(20)
	view:SetElementInitializer("Button", InitRow)
	ScrollUtil.InitScrollBoxListWithScrollBar(f.scroll, bar, view)

	f.empty = box:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	f.empty:SetPoint("CENTER")
	f.empty:SetText(L.EMPTY)

	f.stats = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.stats:SetPoint("BOTTOM", 0, 22)

	f:SetScript("OnShow", Refresh)
end

function Browser.Toggle()
	if not f then Build() end
	f:SetShown(not f:IsShown())
end

function Browser.Init()
	local queued = false
	ns.Data.OnChange(function()
		if queued or not (f and f:IsShown()) then return end
		queued = true
		C_Timer.After(0.5, function()
			queued = false
			Refresh()
		end)
	end)
end
table.insert(ns.modules, Browser)
