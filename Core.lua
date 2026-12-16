local ADDON, S = ...
local L = S.L
_G.Sundry = S

-- Sundry: many small tweaks in one addon. Every feature lives in a module (one file per settings page),
-- has its own switch and only touches Blizzard's UI through post-hooks (hooksecurefunc / HookScript),
-- so nothing of Blizzard's own code is replaced.

S.version = C_AddOns and C_AddOns.GetAddOnMetadata(ADDON, "Version") or "1.1.0"
S.modules = {}
S.order = {}
S.ICON = "Interface\\AddOns\\Sundry\\Textures\\Icon"

-- Every module has a switch in S.db.modules and its own settings table S.db[name].
-- Comfort features are on by default, everything that acts on its own (automation) is off.
local defaults = {
	modules = { loot = true, windows = true, bags = true, bars = true, tooltip = true, chat = true, auto = true, misc = true },
	minimap = { hide = false, angle = 195 },
	loot = {
		fastLoot = true, bindConfirm = false,
		sellJunk = true, junkSummary = true, junkKeep = {}, junkMark = {}, restock = true, restockBank = true, restockWarn = 25,
		durabilitySlots = true, history = true, tradeReport = true,
		repair = true, repairGuild = false, durabilityWarn = 25,
		deleteText = true,
		stackBuy = true, stackConfirm = 10,
		qualityBorders = true,
	},
	windows = {
		move = true, modifier = "NONE", remember = "ACCOUNT", scale = true, clamp = true,
	},
	bags = {
		fillTop = true, reagentDock = true, itemLevel = true, newGlow = true, junkIcon = true, sortJunk = true,
		bankButton = true, listsButton = true, historyButton = true, tooltipCount = true, countMail = true, countEquipped = true, goldTooltip = true, goldStats = true, reagentDeposit = false,
		bagFrame = true, bagFade = false, bagAlpha = 0, bagCollapse = true,
		bagDirection = "BLIZZARD",
	},
	bars = {
		microFrame = true, microOrder = "BLIZZARD", microSpacing = 0,
		microFade = false, microAlpha = 0, microHide = {},
		hotkeys = true, macroNames = true,
		barArt = true,
		rangeColor = false,
	},
	tooltip = {
		cursor = false, combatHide = false, combatModifier = "SHIFT",
		classColor = true, target = true, healthBar = true, ids = false,
		classColors = false, hitText = true, auctionPrice = true, questXP = true,
	},
	chat = {
		arrowKeys = true, keepHistory = true, historySize = 50,
		urls = true, shortChannels = false, hideButtons = false, editTop = false,
		lines = 128, copy = true,
		keywordAlert = true, keywords = {}, alertName = true, alertSound = true, spamFilter = false, spamGold = false,
		errors = "COMBAT",
	},
	auto = {
		questAccept = false, questTurnIn = false, questReward = "SKIP",
		questNormal = true, questRepeat = false, questTrivial = false, questGroup = false, questDungeon = false,
		questPvP = false, questTimed = false, questEscort = false, questShared = false,
		gossip = false, declineDuels = false, declineGuild = false,
		acceptInvites = false, acceptRes = false, openMail = true, mailSummary = true, mailRecipients = true, trainAll = true,
	},
	misc = {
		camera = false, cameraFactor = 2.6, reload = true, levelShot = false, mute = false, muted = {},
		flightBar = true, reminder = false, reminderOff = true,
	},
}
S.defaults = defaults

local function Merge(dst, src)
	for k, v in pairs(src) do
		if type(v) == "table" then
			if type(dst[k]) ~= "table" then dst[k] = {} end
			-- lists (empty tables in the defaults) are filled by the user, never merged into
			if next(v) then Merge(dst[k], v) end
		elseif dst[k] == nil then
			dst[k] = v
		end
	end
end

function S.Print(...)
	print("|cffffd100" .. L.TITLE .. ":|r", ...)
end

-- Trace for the self test (/sundry test): the last steps of Sundry's own actions. Only written while the
-- trace is on (/sundry debug, or always in a test build whose version ends in "-test").
S.trace = {}
function S.Debug(fmt, ...)
	if not S.debugOn then return end
	local ok, text = pcall(string.format, fmt, ...)
	if not ok then text = tostring(fmt) end
	table.insert(S.trace, date("%H:%M:%S") .. ("  %.1f  "):format(GetTime() % 1000) .. text)
	if #S.trace > 400 then table.remove(S.trace, 1) end
end

-- Values the client hides (Forever / newer clients: "secret" values) must never be compared or
-- concatenated; every feature that reads names, text or numbers checks them first.
function S.IsSecret(v)
	return type(issecretvalue) == "function" and issecretvalue(v) and true or false
end

function S.Readable(...)
	for i = 1, select("#", ...) do
		if S.IsSecret((select(i, ...))) then return false end
	end
	return true
end

------------------------------------------------------------------------
-- Events: several handlers per event; unknown events (other client build) are ignored.
------------------------------------------------------------------------
local handlers = {}
local eventFrame = CreateFrame("Frame")
eventFrame:SetScript("OnEvent", function(_, event, ...)
	local list = handlers[event]
	if list then
		for i = 1, #list do
			local ok, err = pcall(list[i], event, ...)
			if not ok then geterrorhandler()(err) end
		end
	end
end)

function S:On(event, fn)
	if not handlers[event] then
		handlers[event] = {}
		pcall(eventFrame.RegisterEvent, eventFrame, event)
	end
	table.insert(handlers[event], fn)
end

-- Code that touches Blizzard frames waits for the end of combat when the frame is protected.
local afterCombat = {}
function S.AfterCombat(key, fn)
	if not InCombatLockdown() then fn() return end
	afterCombat[key] = fn
end
S:On("PLAYER_REGEN_ENABLED", function()
	for key, fn in pairs(afterCombat) do
		afterCombat[key] = nil
		local ok, err = pcall(fn)
		if not ok then geterrorhandler()(err) end
	end
end)

-- Run fn once a Blizzard load-on-demand addon is there (at once when it already is).
local waiting = {}
function S.OnAddonLoaded(name, fn)
	local loaded = C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded(name)
	if loaded then fn() return end
	waiting[name] = waiting[name] or {}
	table.insert(waiting[name], fn)
end
S:On("ADDON_LOADED", function(_, name)
	local list = waiting[name]
	if not list then return end
	waiting[name] = nil
	for _, fn in ipairs(list) do
		local ok, err = pcall(fn)
		if not ok then geterrorhandler()(err) end
	end
end)

-- Hook a global function or a method once; missing functions (other client build) are skipped.
function S.Hook(tbl, name, fn)
	if type(tbl) == "string" then
		tbl, name, fn = _G, tbl, name
	end
	if type(tbl) == "table" and type(tbl[name]) == "function" then
		hooksecurefunc(tbl, name, fn)
		return true
	end
	return false
end

------------------------------------------------------------------------
-- A menu at a button, from Blizzard's menu system (MenuUtil) or the older drop down menus.
-- groups = { { title = "...", entries = { { text = "...", func = fn }, ... } }, ... }; empty groups are left out.
------------------------------------------------------------------------
function S.Menu(owner, groups)
	if MenuUtil and MenuUtil.CreateContextMenu then
		MenuUtil.CreateContextMenu(owner, function(_, root)
			for _, group in ipairs(groups) do
				if #group.entries > 0 then
					if group.title then root:CreateTitle(group.title) end
					for _, entry in ipairs(group.entries) do root:CreateButton(entry.text, entry.func) end
				end
			end
		end)
	elseif UIDropDownMenu_Initialize and ToggleDropDownMenu then
		S.menuFrame = S.menuFrame or CreateFrame("Frame", "SundryMenu", UIParent, "UIDropDownMenuTemplate")
		UIDropDownMenu_Initialize(S.menuFrame, function()
			for _, group in ipairs(groups) do
				if #group.entries > 0 then
					if group.title then
						local info = UIDropDownMenu_CreateInfo()
						info.text, info.isTitle, info.notCheckable = group.title, true, true
						UIDropDownMenu_AddButton(info)
					end
					for _, entry in ipairs(group.entries) do
						local info = UIDropDownMenu_CreateInfo()
						info.text, info.notCheckable, info.func = entry.text, true, entry.func
						UIDropDownMenu_AddButton(info)
					end
				end
			end
		end, "MENU")
		ToggleDropDownMenu(1, nil, S.menuFrame, owner, 0, 0)
	end
end

-- "Name" in class colour (class is the English class token)
function S.ClassName(name, class)
	local c = class and (C_ClassColor and C_ClassColor.GetClassColor(class) or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]))
	if c and c.WrapTextInColorCode then return c:WrapTextInColorCode(name) end
	if c then return ("|cff%02x%02x%02x%s|r"):format(c.r * 255, c.g * 255, c.b * 255, name) end
	return name
end

------------------------------------------------------------------------
-- Modules
------------------------------------------------------------------------
function S:RegisterModule(name, mod)
	mod.name = name
	self.modules[name] = mod
	table.insert(self.order, name)
end

function S:IsEnabled(name)
	return self.db and self.db.modules[name] and true or false
end

-- Setting of an enabled module (nil while the module is off)
function S:Get(module, key)
	if not self:IsEnabled(module) then return nil end
	return self.db[module][key]
end

-- Apply a module again after one of its settings changed.
function S:Apply(name)
	local m = self.modules[name]
	if m and m.Apply then
		local ok, err = pcall(m.Apply, m)
		if not ok then geterrorhandler()(err) end
	end
	for _, fn in ipairs(self.alsoApply[name] or {}) do
		local ok, err = pcall(fn)
		if not ok then geterrorhandler()(err) end
	end
end

-- Code of one file that uses the settings of another module (for example the bag bar in Bars.lua, set on
-- the Bags page) runs again when that module is applied.
S.alsoApply = {}
function S:AlsoApply(name, fn)
	self.alsoApply[name] = self.alsoApply[name] or {}
	table.insert(self.alsoApply[name], fn)
end

------------------------------------------------------------------------
-- Profiles: shared by all characters unless a character has its own copy (same as Fray and Mundi)
------------------------------------------------------------------------
S.SHARED = "Default"

function S.CharKey()
	return (UnitName("player") or "?") .. "-" .. (GetRealmName() or "?")
end

-- Old settings from test versions before the release, moved to where they belong now.
local function Migrate(db)
	-- one switch for accepting and turning in quests (test versions before the release)
	if type(db.auto) == "table" and db.auto.quests ~= nil then
		db.auto.questAccept = db.auto.quests or nil
		db.auto.questTurnIn = db.auto.quests or nil
		db.auto.quests = nil
	end
	-- settings that moved to the page they belong to (test versions before the release)
	for _, move in ipairs({
		{ "bars", "bags", { "bagFrame", "bagFade", "bagAlpha", "bagCollapse" } },
		{ "bars", "chat", { "errors" } },
		{ "bars", "tooltip", { "classColors", "hitText" } },
	}) do
		local from = db[move[1]]
		if type(from) == "table" then
			db[move[2]] = type(db[move[2]]) == "table" and db[move[2]] or {}
			for _, field in ipairs(move[3]) do
				if from[field] ~= nil then
					if db[move[2]][field] == nil then db[move[2]][field] = from[field] end
					from[field] = nil
				end
			end
		end
	end
	-- 1.4.2: the buff reminder starts off (it was on in 1.4.0); switched off once in profiles from before,
	-- reminderOff marks that this was done, so a reminder switched on again stays on.
	if type(db.misc) == "table" and not db.misc.reminderOff then
		db.misc.reminder = false
		db.misc.reminderOff = true
	end
	if type(db.bars) == "table" then db.bars.microStyle = nil end
	if type(db.bags) == "table" then db.bags.bagStyle = nil end
	Merge(db, defaults)
	return db
end

-- Make another profile the live settings at once (no reload): every module applies its settings again.
function S.ActivateProfile(name)
	S.db = Migrate(S.root.profiles[name])
	for _, mname in ipairs(S.order) do S:Apply(mname) end
	if S.modules.options and S.modules.options.Refresh then S.modules.options:Refresh() end
end

function S.ResetAll()
	if InCombatLockdown() then S.Print(L.NOT_IN_COMBAT) return end
	wipe(S.db)
	S.root.windows = {}
	S.char.windows = {}
	ReloadUI()
end

StaticPopupDialogs["SUNDRY_RESET_ALL"] = {
	text = L.RESET_CONFIRM,
	button1 = YES,
	button2 = NO,
	OnAccept = function() S.ResetAll() end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	preferredIndex = 3,
}

------------------------------------------------------------------------
-- Start
------------------------------------------------------------------------
local boot = CreateFrame("Frame")
boot:RegisterEvent("ADDON_LOADED")
boot:RegisterEvent("PLAYER_LOGIN")
boot:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" and arg1 == ADDON then
		local fresh = SundryDB == nil
		SundryDB = SundryDB or {}
		local root = SundryDB
		root.profiles = root.profiles or {}
		root.chars = root.chars or {}
		root.windows = root.windows or {}
		local shared = root.profiles[S.SHARED] or {}
		root.profiles[S.SHARED] = shared
		local key = S.CharKey()
		local char = root.chars[key] or {}
		root.chars[key] = char
		char.windows = char.windows or {}
		char.chatHistory = char.chatHistory or {}
		-- 1.2.0: profiles have names; "own settings for this character" becomes a profile named after it.
		if char.own and type(root.profiles[key]) ~= "table" then root.profiles[key] = CopyTable(shared) end
		local name = S.Kit.ProfileFor(root, char, key, S.SHARED)
		local db = Migrate(root.profiles[name])
		S.root, S.char, S.db = root, char, db
		S.debugOn = root.debug or (S.version or ""):find("test", 1, true) ~= nil
		S.Kit.Setup({
			title = L.TITLE, icon = S.ICON, root = root, char = char, charKey = key, shared = S.SHARED,
			version = S.version, fresh = fresh, news = L.NEWS, welcome = S.WelcomePages,
			conflicts = S.CONFLICTS, activate = S.ActivateProfile,
		})
	elseif event == "PLAYER_LOGIN" then
		-- other addons that do the same job: their part of Sundry pauses once (Kit)
		S.Kit.CheckConflicts(S.db)
		for _, name in ipairs(S.order) do
			local m = S.modules[name]
			local ok, err = pcall(function()
				if m.Init then m:Init() end
				if m.Apply then m:Apply() end
			end)
			if not ok then geterrorhandler()(err) end
		end
		S.ready = true
		S.Kit.Start()
	end
end)

function S.OpenOptions()
	local o = S.modules.options
	if o and o.Open then o:Open() end
end

------------------------------------------------------------------------
-- Inspect: lists the frame under the mouse and its textures, to find the names of Blizzard's art in
-- this client (for example the micro menu backgrounds).
------------------------------------------------------------------------
local function Describe(region)
	local name = region.GetDebugName and region:GetDebugName() or region:GetName() or "?"
	local info = name .. " (" .. region:GetObjectType() .. ")"
	if region.GetAtlas and region:GetAtlas() then
		info = info .. " atlas=" .. tostring(region:GetAtlas())
	elseif region.GetTexture and region:GetTexture() then
		info = info .. " texture=" .. tostring(region:GetTexture())
	end
	if region.IsShown then info = info .. (region:IsShown() and "" or " [hidden]") end
	if region.GetAlpha then info = info .. (" a=%.2f"):format(region:GetAlpha()) end
	return info
end

function S.Inspect()
	local focus
	if GetMouseFoci then
		focus = GetMouseFoci()[1]
	elseif GetMouseFocus then
		focus = GetMouseFocus()
	end
	if not focus or focus == WorldFrame then
		S.Print(L.INSPECT_NONE)
	else
		S.Print(Describe(focus))
		S.InspectFrame(focus)
	end
	S.InspectArt()
end

-- Art under the mouse that does not take clicks (frames and textures GetMouseFoci does not report)
function S.InspectArt()
	if not EnumerateFrames then return end
	local found = 0
	local frame = EnumerateFrames()
	while frame and found < 25 do
		if frame ~= UIParent and frame ~= WorldFrame and not frame:IsForbidden() and frame:IsVisible()
			and frame:GetEffectiveAlpha() > 0 and frame:IsMouseOver() and not frame:IsMouseEnabled() then
			for _, region in ipairs({ frame:GetRegions() }) do
				if region:GetObjectType() == "Texture" and region:IsVisible() and region:GetAlpha() > 0
					and region.IsMouseOver and region:IsMouseOver() then
					if found == 0 then S.Print(L.INSPECT_ART) end
					print("   " .. Describe(region))
					found = found + 1
				end
			end
		end
		frame = EnumerateFrames(frame)
	end
end

function S.InspectFrame(focus)
	for _, region in ipairs({ focus:GetRegions() }) do
		print("   " .. Describe(region))
	end
	for _, child in ipairs({ focus:GetChildren() }) do
		print("   child: " .. Describe(child))
	end
	local parent, depth = focus:GetParent(), 0
	while parent and parent ~= UIParent and depth < 6 do
		print("   parent: " .. Describe(parent))
		parent, depth = parent:GetParent(), depth + 1
	end
end

------------------------------------------------------------------------
-- Slash commands
------------------------------------------------------------------------
local COMMANDS = {
	{ "", L.CMD_OPTIONS },
	{ "bank", L.CMD_BANK },
	{ "search <text>", L.CMD_SEARCH },
	{ "windows reset", L.CMD_WINDOWS_RESET },
	{ "junk add | remove <item>", L.CMD_JUNK },
	{ "restock [add <item> <count> | remove <item> | list]", L.CMD_RESTOCK },
	{ "lists", L.CMD_LISTS },
	{ "history [text]", L.CMD_HISTORY },
	{ "alert [add | remove <word>]", L.CMD_ALERT },
	{ "mute | unmute <sound id>", L.CMD_MUTE },
	{ "copy", L.CMD_COPY },
	{ "flights", L.CMD_FLIGHTS },
	{ "inspect", L.CMD_INSPECT },
	{ "profiles", L.CMD_PROFILES },
	{ "setup", L.CMD_SETUP },
	{ "test", L.CMD_TEST },
	{ "reset", L.CMD_RESET },
}

local function Help()
	S.Print(L.HELP_TITLE)
	for _, c in ipairs(COMMANDS) do
		print(("  |cffffd100/sundry%s|r - %s"):format(c[1] ~= "" and " " .. c[1] or "", c[2]))
	end
	if S:Get("misc", "reload") then print("  |cffffd100/rl|r - " .. L.CMD_RL) end
end

SLASH_SUNDRY1 = "/sundry"
SlashCmdList.SUNDRY = function(msg)
	if not S.db then return end
	msg = strtrim(msg or "")
	local cmd, rest = msg:match("^(%S*)%s*(.-)$")
	cmd = (cmd or ""):lower()
	if cmd == "" or cmd == "options" or cmd == "config" then
		S.OpenOptions()
	elseif cmd == "bank" or cmd == "gold" then
		S.modules.inventory:Toggle()
	elseif cmd == "search" then
		S.modules.inventory:Toggle(rest ~= "" and rest or nil)
	elseif cmd == "windows" and rest:lower() == "reset" then
		S.modules.windows:ResetAll()
	elseif cmd == "junk" and rest ~= "" then
		S.modules.loot:JunkCommand(rest)
	elseif cmd == "restock" then
		S.modules.loot:RestockCommand(rest)
	elseif cmd == "lists" or (cmd == "junk" and rest == "") then
		S.RestockUI:Toggle("junk")
	elseif cmd == "history" or cmd == "log" then
		S.History:Toggle(rest)
	elseif cmd == "alert" or cmd == "keywords" then
		S.modules.chat:KeywordCommand(rest)
	elseif cmd == "test" then
		S.SelfTest()
	elseif cmd == "debug" then
		S.root.debug = not S.root.debug
		S.debugOn = S.root.debug or (S.version or ""):find("test", 1, true) ~= nil
		S.Print("trace " .. (S.debugOn and "on" or "off"))
	elseif cmd == "mute" or cmd == "unmute" then
		S.modules.misc:MuteCommand(cmd, rest)
	elseif cmd == "copy" then
		S.modules.chat:ShowCopy(DEFAULT_CHAT_FRAME)
	elseif cmd == "flights" then
		S.modules.flight:Export()
	elseif cmd == "inspect" then
		S.Inspect()
	elseif cmd == "profiles" or cmd == "profile" then
		S.Kit.ShowManager()
	elseif cmd == "setup" or cmd == "welcome" then
		S.Kit.ShowWelcome()
	elseif cmd == "news" then
		S.Kit.ShowNews()
	elseif cmd == "reset" then
		StaticPopup_Show("SUNDRY_RESET_ALL")
	else
		Help()
	end
end

-- Addon compartment entry (## AddonCompartmentFunc in the TOC), like Fray's and Mundi's
function Sundry_OnAddonCompartmentClick()
	S.OpenOptions()
end

function Sundry_OnAddonCompartmentEnter(addonName, menuButton)
	GameTooltip:SetOwner(menuButton, "ANCHOR_LEFT")
	GameTooltip_SetTitle(GameTooltip, L.TITLE)
	GameTooltip:AddLine(L.TT_LEFT, 1, 1, 1)
	GameTooltip:Show()
end

function Sundry_OnAddonCompartmentLeave()
	GameTooltip:Hide()
end
