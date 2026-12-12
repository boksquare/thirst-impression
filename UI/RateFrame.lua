local _, ns = ...
local L = ns.L
local W = ns.W

-- Rate / edit window with every review for one customer (oldest first).
local RateFrame = {}
ns.RateFrame = RateFrame

local f, current, rating

local function SetRating(r)
	rating = r
	for i = 1, 5 do W.SetStar(f.stars[i].tex, rating and i <= rating) end
end

local function RefreshList()
	local avg, count = ns.Data.Summary(current)
	f.summary:SetText(avg and L.AVG:format(avg, count, ns.Plural(count)) or L.NO_REVIEWS)

	local lines = {}
	for _, e in ipairs(ns.Data.List(current)) do
		local edited = e.u > e.c and (" (" .. L.EDITED .. ")") or ""
		lines[#lines + 1] = ("|cffffd100%s|r  %d/5  |cff808080%s%s|r"):format(
			ns.Display(e.author), e.r, W.Date(e.c), edited)
		if e.n ~= "" then lines[#lines + 1] = e.n end
		lines[#lines + 1] = " "
	end
	f.list:SetText(table.concat(lines, "\n"))
	f.listChild:SetHeight(math.max(f.list:GetStringHeight() + 4, 1))
end

local function LoadMine()
	local mine = ns.Data.Mine(current)
	SetRating(mine and mine.r)
	f.note:SetText(mine and mine.n or "")
	f.delete:SetShown(mine ~= nil)
	f.delete:SetText(L.DELETE)
	f.delete.armed = false
end

local function Save()
	if not ns.Pending.WasServed(current) then return ns.Print(L.NOT_SERVED) end
	if not rating then return ns.Print(L.PICK_STARS) end
	ns.Data.SetMine(current, rating, f.note:GetText())
	ns.Comm.SendReview(current, ns.playerKey)
	ns.Print(L.SAVED:format(ns.Display(current)))
	f.note:ClearFocus()
	LoadMine()
end

local function Delete(self)
	if not self.armed then
		self.armed = true
		self:SetText(L.CONFIRM)
		C_Timer.After(3, function()
			if self.armed then
				self.armed = false
				self:SetText(L.DELETE)
			end
		end)
		return
	end
	if ns.Data.DeleteMine(current) then
		ns.Comm.SendReview(current, ns.playerKey)
		ns.Print(L.DELETED:format(ns.Display(current)))
	end
	LoadMine()
end

local function Build()
	f = W.Window("ThirstImpressionRateFrame", 380, 470, L.TITLE)

	f.name = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
	f.name:SetPoint("TOP", 0, -42)

	f.summary = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.summary:SetPoint("TOP", f.name, "BOTTOM", 0, -4)

	-- Rating controls; hidden for customers you haven't served.
	local ed = CreateFrame("Frame", nil, f)
	ed:SetAllPoints()
	f.editor = ed

	f.locked = f:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	f.locked:SetPoint("TOP", 0, -140)
	f.locked:SetText(L.NOT_SERVED)

	local label = ed:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	label:SetPoint("TOPLEFT", 24, -90)
	label:SetText(L.YOUR_RATING)

	f.stars = {}
	for i = 1, 5 do
		local b = CreateFrame("Button", nil, ed)
		b:SetSize(26, 26)
		b:SetPoint("LEFT", label, "RIGHT", 8 + (i - 1) * 28, 0)
		b.tex = b:CreateTexture(nil, "ARTWORK")
		b.tex:SetAllPoints()
		b:SetScript("OnClick", function() SetRating(i) end)
		b:SetScript("OnEnter", function()
			for j = 1, 5 do W.SetStar(f.stars[j].tex, j <= i) end
		end)
		b:SetScript("OnLeave", function() SetRating(rating) end)
		f.stars[i] = b
	end

	local noteLabel = ed:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	noteLabel:SetPoint("TOPLEFT", 24, -122)
	noteLabel:SetText(L.NOTE)

	f.counter = ed:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	f.counter:SetPoint("TOPRIGHT", -24, -122)

	local box = W.Box(ed)
	box:SetPoint("TOPLEFT", 20, -136)
	box:SetPoint("TOPRIGHT", -20, -136)
	box:SetHeight(64)

	f.note = CreateFrame("EditBox", nil, box)
	f.note:SetMultiLine(true)
	f.note:SetMaxLetters(ns.Data.NOTE_MAX)
	f.note:SetAutoFocus(false)
	f.note:SetFontObject(ChatFontNormal)
	f.note:SetPoint("TOPLEFT", 8, -8)
	f.note:SetPoint("BOTTOMRIGHT", -8, 8)
	f.note:SetScript("OnEscapePressed", f.note.ClearFocus)
	f.note:SetScript("OnTextChanged", function(self)
		f.counter:SetText(("%d/%d"):format(strlenutf8(self:GetText()), ns.Data.NOTE_MAX))
	end)
	box:EnableMouse(true)
	box:SetScript("OnMouseDown", function() f.note:SetFocus() end)

	local save = W.Button(ed, L.SAVE, 100)
	save:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -6)
	save:SetScript("OnClick", Save)

	f.delete = W.Button(ed, L.DELETE, 150)
	f.delete:SetPoint("TOPRIGHT", box, "BOTTOMRIGHT", 0, -6)
	f.delete:SetScript("OnClick", Delete)

	local listLabel = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	listLabel:SetPoint("TOPLEFT", 24, -238)
	listLabel:SetText(L.REVIEWS)

	local listBox = W.Box(f)
	listBox:SetPoint("TOPLEFT", 20, -252)
	listBox:SetPoint("BOTTOMRIGHT", -20, 20)

	local scroll = CreateFrame("ScrollFrame", nil, listBox, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 8, -8)
	scroll:SetPoint("BOTTOMRIGHT", -28, 8)

	f.listChild = CreateFrame("Frame", nil, scroll)
	f.listChild:SetSize(290, 1)
	scroll:SetScrollChild(f.listChild)

	f.list = f.listChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.list:SetPoint("TOPLEFT")
	f.list:SetWidth(290)
	f.list:SetJustifyH("LEFT")
	f.list:SetJustifyV("TOP")
	f.list:SetSpacing(2)
end

function RateFrame.Open(key)
	if not f then Build() end
	current = key
	f.name:SetText(ns.Display(key))
	local canRate = ns.Pending.WasServed(key)
	f.editor:SetShown(canRate)
	f.locked:SetShown(not canRate)
	LoadMine()
	RefreshList()
	f:Show()
	f:Raise()
end

function RateFrame.Init()
	ns.Data.OnChange(function(customer)
		if f and f:IsShown() and customer == current then RefreshList() end
	end)
end
table.insert(ns.modules, RateFrame)
