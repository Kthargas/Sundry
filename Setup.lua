local ADDON, S = ...
local L = S.L

-- The welcome window (Kit) and the addons Sundry steps aside for.

------------------------------------------------------------------------
-- Other addons that do the same job. When one of them is loaded, Sundry turns the matching settings off
-- once and says so in chat; turned back on in the options, they stay on.
------------------------------------------------------------------------
S.CONFLICTS = {
	{ id = "bagwindow", label = L.CONFLICT_BAGWINDOW,
		addons = { "Bagnon", "Baganator", "AdiBags", "ArkInventory", "BetterBags", "Combuctor", "ElvUI" },
		settings = { { "bags", "fillTop" }, { "bags", "reagentDock" }, { "bags", "itemLevel" }, { "bags", "newGlow" } } },
	{ id = "counts", label = L.CONFLICT_COUNTS,
		addons = { "Bagnon", "Baganator", "ArkInventory", "Altoholic", "DataStore", "BagSync" },
		settings = { { "bags", "tooltipCount" } } },
	{ id = "bars", label = L.CONFLICT_BARS,
		addons = { "Bartender4", "Dominos", "ElvUI" },
		settings = { { "bars", "microFrame" }, { "bars", "barArt" }, { "bags", "bagFrame" } } },
	{ id = "windows", label = L.CONFLICT_WINDOWS,
		addons = { "BlizzMove", "MoveAny" },
		settings = { { "windows", "move" } } },
	{ id = "tooltip", label = L.CONFLICT_TOOLTIP,
		addons = { "TipTac", "TinyTooltip", "ElvUI" },
		settings = { { "tooltip", "cursor" }, { "tooltip", "healthBar" } } },
	{ id = "chat", label = L.CONFLICT_CHAT,
		addons = { "Prat-3.0", "Chattynator", "ElvUI" },
		settings = { { "chat", "urls" }, { "chat", "shortChannels" }, { "chat", "hideButtons" }, { "chat", "editTop" } } },
	{ id = "names", label = L.CONFLICT_NAMES,
		addons = { "ForeverFriendlyNames", "ForeverNameplates", "Plater", "Kui_Nameplates", "ElvUI", "EllesmereUI" },
		settings = { { "tooltip", "nameColors" }, { "tooltip", "nameOnly" } } },
	{ id = "quests", label = L.CONFLICT_QUESTS,
		addons = { "AutoTurnIn", "QuickQuest" },
		settings = { { "auto", "questAccept" }, { "auto", "questTurnIn" } } },
}

------------------------------------------------------------------------
-- Welcome window
------------------------------------------------------------------------
local MODULES = {
	{ "loot", L.PAGE_LOOT, "Interface\\Icons\\INV_Misc_Coin_02" },
	{ "windows", L.PAGE_WINDOWS, "Interface\\Icons\\INV_Misc_Map_01" },
	{ "bags", L.PAGE_BAGS, "Interface\\Icons\\INV_Misc_Bag_08" },
	{ "bars", L.PAGE_BARS, "Interface\\Icons\\INV_Misc_Gear_01" },
	{ "tooltip", L.PAGE_TOOLTIP, "Interface\\Icons\\INV_Misc_Note_02" },
	{ "chat", L.PAGE_CHAT, "Interface\\Icons\\INV_Letter_15" },
	{ "auto", L.PAGE_AUTO, "Interface\\Icons\\Trade_Engineering" },
	{ "misc", L.PAGE_MISC, "Interface\\Icons\\Ability_Mount_Gryphon_01" },
}

local FAVOURITES = {
	{ "loot", "fastLoot", L.FAST_LOOT, "Interface\\Icons\\INV_Misc_Bag_10" },
	{ "loot", "sellJunk", L.SELL_JUNK, "Interface\\Icons\\INV_Misc_Coin_04" },
	{ "loot", "repair", L.REPAIR, "Interface\\Icons\\Trade_BlackSmithing" },
	{ "windows", "move", L.MOVE, "Interface\\Icons\\Ability_Rogue_Sprint" },
	{ "tooltip", "cursor", L.TT_CURSOR, "Interface\\Icons\\INV_Misc_Spyglass_02" },
	{ "chat", "arrowKeys", L.ARROW_KEYS, "Interface\\Icons\\INV_Letter_15" },
	{ "auto", "questAccept", L.QUEST_ACCEPT, "Interface\\Icons\\INV_Misc_Note_06" },
	{ "auto", "questTurnIn", L.QUEST_TURNIN, "Interface\\Icons\\INV_Misc_Note_04" },
	{ "misc", "flightBar", L.FLIGHT_BAR, "Interface\\Icons\\Ability_Mount_Gryphon_01" },
}

local function Refresh(section)
	S:Apply(section)
	local o = S.modules.options
	if o and o.Refresh then o:Refresh() end
end

function S.WelcomePages()
	local modules, favourites = {}, {}
	for _, m in ipairs(MODULES) do
		local name = m[1]
		modules[#modules + 1] = { label = m[2], icon = m[3],
			get = function() return S.db.modules[name] end,
			click = function()
				S.db.modules[name] = not S.db.modules[name]
				Refresh(name)
			end }
	end
	for _, f in ipairs(FAVOURITES) do
		local section, field = f[1], f[2]
		favourites[#favourites + 1] = { label = f[3], icon = f[4],
			get = function() return S.db.modules[section] and S.db[section][field] end,
			click = function()
				local on = not (S.db.modules[section] and S.db[section][field])
				S.db[section][field] = on
				if on then S.db.modules[section] = true end
				Refresh(section)
			end }
	end
	return {
		{ title = L.WELCOME_MODULES, text = L.WELCOME_MODULES_TEXT, items = modules, compact = true },
		{ title = L.WELCOME_FAVOURITES, text = L.WELCOME_FAVOURITES_TEXT, items = favourites, compact = true },
		{ title = L.WELCOME_FINISH, text = L.WELCOME_FINISH_TEXT, items = {
			{ label = L.BANK_VIEW, desc = L.WELCOME_BANK_TT, icon = "Interface\\Icons\\INV_Box_02",
				click = function() S.modules.inventory:Toggle() end },
			{ label = L.MINIMAP_BUTTON, desc = L.WELCOME_MINIMAP_TT, icon = S.ICON,
				get = function() return not S.db.minimap.hide end,
				click = function()
					S.db.minimap.hide = not S.db.minimap.hide
					S.modules.minimap:Refresh()
				end },
			{ label = L.WELCOME_OPTIONS, desc = L.WELCOME_OPTIONS_TT, icon = "Interface\\Icons\\INV_Misc_Wrench_01",
				click = function()
					if S.Kit.welcome then S.Kit.welcome:Hide() end
					S.OpenOptions()
				end },
		} },
	}
end
