std = "lua51"
max_line_length = 120
exclude_files = { "Libs/", ".release/" }
ignore = {
	"212", -- unused argument (event handler signatures)
}

-- Globals the addon writes.
globals = {
	"ThirstImpressionDB",
	"ChatTypeInfo", -- channel colors swapped along with channel slots
	"ThirstImpression_OnCompartmentClick",
	"SLASH_THIRSTIMPRESSION1",
	"SLASH_THIRSTIMPRESSION2",
	"SlashCmdList",
	"UISpecialFrames",
}

-- WoW API used by the addon (read-only).
read_globals = {
	"MAX_WOW_CHAT_CHANNELS",
	"C_AddOns", "C_ChatInfo", "C_Map", "C_Spell", "C_Texture", "C_Timer", "GetAddOnMetadata",
	"ChatFontNormal", "ChatFrame_AddMessageEventFilter", "ChatFrame_RemoveChannel", "ChatFrameUtil",
	"CreateDataProvider", "CreateFrame", "CreateScrollBoxListLinearView",
	"DEFAULT_CHAT_FRAME", "ERR_TRADE_COMPLETE", "EventRegistry", "GameTooltip",
	"GameFontHighlightSmall", "GameFontNormalSmall",
	"GetChannelName", "GetCoinTextureString", "GetGameMessageInfo", "GetNormalizedRealmName",
	"GetNumGroupMembers", "GetNumSubgroupMembers", "GetRealmName", "GetRealZoneText", "GetServerTime",
	"GetTargetTradeMoney", "GetTime", "GetTradePlayerItemInfo", "GetTradePlayerItemLink",
	"IsInGroup", "IsInGuild", "IsInRaid", "JoinChannelByName", "LeaveChannelByName",
	"ERR_CHAT_PLAYER_NOT_FOUND_S", "JoinTemporaryChannel", "LibStub",
	"NUM_CHAT_WINDOWS", "PlaySound", "ScrollBoxConstants", "ScrollUtil", "SetItemRef", "Settings", "SOUNDKIT",
	"UIParent", "UNKNOWNOBJECT", "UnitClass", "UnitExists", "UnitIsUnit", "UnitName",
	"date", "hooksecurefunc", "issecretvalue", "strlenutf8", "tinsert",
}

files["tests/"] = {
	globals = {
		"CreateFrame", "GetServerTime", "GetTime", "C_Timer", "DEFAULT_CHAT_FRAME", "UNKNOWNOBJECT",
		"ERR_TRADE_COMPLETE", "UnitExists", "UnitName", "UnitIsUnit", "IsInGroup", "IsInRaid",
		"GetNumSubgroupMembers", "GetNumGroupMembers", "C_Map", "GetTargetTradeMoney",
		"GetTradePlayerItemLink", "GetTradePlayerItemInfo", "C_Spell", "ThirstImpressionDB", "GetChannelName",
		"ERR_CHAT_PLAYER_NOT_FOUND_S", "ChatFrame_AddMessageEventFilter",
	},
}
