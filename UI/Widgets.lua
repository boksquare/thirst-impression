local _, ns = ...

-- Small shared UI helpers.
local W = {}
ns.W = W

local BACKDROP = {
	bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
	edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
	tile = true, tileSize = 32, edgeSize = 32,
	insets = { left = 11, right = 12, top = 12, bottom = 11 },
}

local BOX = {
	bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
	edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
	tile = true, tileSize = 16, edgeSize = 16,
	insets = { left = 4, right = 4, top = 4, bottom = 4 },
}

local STAR_ATLAS = "PetJournal-FavoritesIcon"
local STAR_FILE = "Interface\\Common\\ReputationStar"

function W.Window(name, width, height, title)
	local f = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
	f:SetSize(width, height)
	f:SetPoint("CENTER")
	f:SetBackdrop(BACKDROP)
	f:SetFrameStrata("DIALOG")
	f:SetToplevel(true)
	f:SetClampedToScreen(true)
	f:EnableMouse(true)
	f:SetMovable(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", f.StopMovingOrSizing)
	f:Hide()
	tinsert(UISpecialFrames, name) -- Esc closes

	f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	f.title:SetPoint("TOP", 0, -16)
	f.title:SetText(title)

	local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -6, -6)
	return f
end

function W.Box(parent)
	local b = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	b:SetBackdrop(BOX)
	b:SetBackdropColor(0, 0, 0, 0.6)
	b:SetBackdropBorderColor(0.4, 0.4, 0.4)
	return b
end

function W.Button(parent, text, width)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(width or 120, 22)
	b:SetText(text)
	return b
end

local hasAtlas
function W.SetStar(tex, filled)
	if hasAtlas == nil then
		hasAtlas = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(STAR_ATLAS) ~= nil
	end
	if hasAtlas then
		tex:SetAtlas(STAR_ATLAS)
	else
		tex:SetTexture(STAR_FILE)
		tex:SetTexCoord(0, 0.5, 0, 0.5)
	end
	tex:SetDesaturated(not filled)
	tex:SetAlpha(filled and 1 or 0.35)
end

-- "4.3" coloured red/yellow/green.
function W.RatingText(avg)
	if not avg then return "|cff808080-|r" end
	local color = avg < 3 and "ffff4040" or (avg < 4 and "ffffd100" or "ff40ff40")
	return ("|c%s%.1f|r"):format(color, avg)
end

function W.Date(ts)
	return date("%d %b %Y", ts)
end

-- "14:05" for today, "11 Dec" otherwise.
function W.When(ts)
	if date("%Y%m%d", ts) == date("%Y%m%d", ns.Now()) then return date("%H:%M", ts) end
	return date("%d %b", ts)
end

-- "Portal", "Water" or "Portal + Water".
function W.ServiceText(s)
	local what = {}
	if s.portal then what[#what + 1] = ns.L.PORTAL end
	if s.water then what[#what + 1] = ns.L.WATER end
	return table.concat(what, " + ")
end
