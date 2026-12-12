local _, ns = ...
local L = ns.L
local W = ns.W

-- Main window. Three tabs:
--   My Reviews         customers this character has reviewed
--   Community Reviews  every rated customer, from all users
--   To Rate            customers you served but haven't rated yet
-- Footer: this character's stats.
local Browser = {}
ns.Browser = Browser

local f
local mode = "mine"
local search = ""
local TAB_ORDER = { "mine", "customers", "pending" }

local MODES = {
	mine = {
		cols = {
			{ key = "name", text = L.COL_NAME, x = 8, w = 160 },
			{ key = "mine", text = L.COL_MINE, x = 170, w = 70 },
			{ key = "avg", text = L.COL_AVG, x = 242, w = 60 },
			{ key = "reviewed", text = L.COL_REVIEWED, x = 304, w = 100 },
		},
		sortKey = "reviewed", sortDesc = true,
		empty = L.EMPTY_MINE,
	},
	customers = {
		cols = {
			{ key = "name", text = L.COL_NAME, x = 8, w = 170 },
			{ key = "avg", text = L.COL_RATING, x = 180, w = 60 },
			{ key = "count", text = L.COL_COUNT, x = 242, w = 60 },
			{ key = "last", text = L.COL_UPDATED, x = 304, w = 100 },
		},
		sortKey = "last", sortDesc = true,
		empty = L.EMPTY,
	},
	pending = {
		cols = {
			{ key = "name", text = L.COL_NAME, x = 8, w = 170 },
			{ key = "service", text = L.COL_SERVICE, x = 180, w = 90 },
			{ key = "paid", text = L.COL_PAID, x = 272, w = 70 },
			{ key = "t", text = L.COL_WHEN, x = 344, w = 70 },
		},
		sortKey = "t", sortDesc = true,
		empty = L.EMPTY_PENDING,
	},
}

local function Rows()
	local m = MODES[mode]
	local source = mode == "pending" and ns.Pending.Rows() or ns.Data.Customers()
	local rows = {}
	local needle = search:lower()
	for _, row in ipairs(source) do
		row.name = ns.Display(row.key)
		local keep = true
		if mode == "pending" then
			row.service = W.ServiceText(row)
		elseif mode == "mine" then
			local e = ns.Data.Mine(row.key)
			keep = e ~= nil
			if e then row.mine, row.reviewed = e.r, e.u end
		end
		if keep and (needle == "" or row.name:lower():find(needle, 1, true)) then
			rows[#rows + 1] = row
		end
	end
	local key, desc = m.sortKey, m.sortDesc
	table.sort(rows, function(a, b)
		local x, y = a[key], b[key]
		if x == y then return a.name < b.name end
		if desc then return x > y end
		return x < y
	end)
	return rows
end

local function UpdateTabs()
	local n = ns.Pending.Count()
	f.tabs.pending:SetText(L.TAB_PENDING:format(n))
	-- Selected tab: lit with white text. Other tab: dimmed text.
	for m, tab in pairs(f.tabs) do
		local fs = tab:GetFontString()
		if m == mode then
			tab:LockHighlight()
			fs:SetTextColor(1, 1, 1)
		else
			tab:UnlockHighlight()
			fs:SetTextColor(0.6, 0.6, 0.6)
		end
	end
end

local function Refresh()
	if not (f and f:IsShown()) then return end
	local m = MODES[mode]
	for i, col in ipairs(m.cols) do
		local h = f.headers[i]
		h:SetText(col.text)
		h:SetWidth(col.w)
		h:ClearAllPoints()
		h:SetPoint("TOPLEFT", 20 + col.x, -96)
	end
	UpdateTabs()
	local rows = Rows()
	f.scroll:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition)
	f.empty:SetText(m.empty)
	f.empty:SetShown(#rows == 0)
	f.stats:SetText(ns.Stats.Text(true))
end

local function SetMode(m)
	mode = m
	Refresh()
end

local function RowEnter(self)
	if mode ~= "pending" then return end
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:AddLine(ns.Display(self.key))
	GameTooltip:AddLine(L.PENDING_TIP, 1, 1, 1)
	GameTooltip:Show()
end

local function InitRow(button, row)
	if not button.cells then
		button:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
		button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		button.cells = {}
		for i = 1, 4 do
			local fs = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			fs:SetJustifyH("LEFT")
			fs:SetWordWrap(false)
			button.cells[i] = fs
		end
		button:SetScript("OnClick", function(self, mouse)
			if mode == "pending" and mouse == "RightButton" then
				ns.Pending.Remove(self.key)
			else
				ns.RateFrame.Open(self.key)
			end
		end)
		button:SetScript("OnEnter", RowEnter)
		button:SetScript("OnLeave", function() GameTooltip:Hide() end)
	end
	for i, col in ipairs(MODES[mode].cols) do
		local fs = button.cells[i]
		fs:ClearAllPoints()
		fs:SetPoint("LEFT", col.x, 0)
		fs:SetWidth(col.w)
	end
	button.key = row.key
	button.cells[1]:SetText(row.name)
	if mode == "pending" then
		button.cells[2]:SetText(row.service)
		button.cells[3]:SetText(ns.FormatMoney(row.paid))
		button.cells[4]:SetText(W.When(row.t))
	elseif mode == "mine" then
		button.cells[2]:SetText(W.RatingText(row.mine))
		button.cells[3]:SetText(W.RatingText(row.avg))
		button.cells[4]:SetText(W.Date(row.reviewed))
	else
		button.cells[2]:SetText(W.RatingText(row.avg))
		button.cells[3]:SetText(row.count)
		button.cells[4]:SetText(W.Date(row.last))
	end
end

local function Build()
	f = W.Window("ThirstImpressionBrowser", 460, 480, L.TITLE)

	f.tabs = {}
	local labels = { mine = L.TAB_MINE, customers = L.TAB_CUSTOMERS, pending = "" }
	local prev
	for _, m in ipairs(TAB_ORDER) do
		local tab = W.Button(f, labels[m], 134)
		if prev then
			tab:SetPoint("LEFT", prev, "RIGHT", 6, 0)
		else
			tab:SetPoint("TOPLEFT", 24, -40)
		end
		tab:SetScript("OnClick", function() SetMode(m) end)
		f.tabs[m] = tab
		prev = tab
	end

	local searchBox = CreateFrame("EditBox", nil, f, "SearchBoxTemplate")
	searchBox:SetSize(180, 20)
	searchBox:SetPoint("TOPLEFT", 30, -70)
	searchBox:HookScript("OnTextChanged", function(self)
		search = self:GetText() or ""
		Refresh()
	end)

	f.headers = {}
	for i = 1, 4 do
		local h = CreateFrame("Button", nil, f)
		h:SetHeight(18)
		h:SetNormalFontObject(GameFontNormalSmall)
		h:SetHighlightFontObject(GameFontHighlightSmall)
		h:SetText(" ")
		h:GetFontString():SetPoint("LEFT")
		h:SetScript("OnClick", function()
			local m = MODES[mode]
			local key = m.cols[i].key
			if m.sortKey == key then
				m.sortDesc = not m.sortDesc
			else
				m.sortKey, m.sortDesc = key, key ~= "name"
			end
			Refresh()
		end)
		f.headers[i] = h
	end

	local box = W.Box(f)
	box:SetPoint("TOPLEFT", 20, -116)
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

	f.stats = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.stats:SetPoint("BOTTOM", 0, 22)

	f:SetScript("OnShow", Refresh)
end

-- Opens on "To Rate" when someone is waiting for a rating, else on My Reviews.
function Browser.Toggle()
	if not f then Build() end
	if f:IsShown() then
		f:Hide()
		return
	end
	mode = ns.Pending.Count() > 0 and "pending" or "mine"
	f:Show()
end

function Browser.Init()
	local queued = false
	local function Queue()
		if queued or not (f and f:IsShown()) then return end
		queued = true
		C_Timer.After(0.5, function()
			queued = false
			Refresh()
		end)
	end
	ns.Data.OnChange(Queue)
	ns.Pending.OnChange(Queue)
end
table.insert(ns.modules, Browser)
