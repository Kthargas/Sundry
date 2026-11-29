local ADDON, ns = ...

------------------------------------------------------------------------
-- Kit: the shared groundwork of Fray, Mundi and Sundry. The same file ships in all three addons
-- (each copy lives in its own addon table, so different versions never clash):
--   * profiles with names: switch, create, copy, delete, export and import as text
--   * a welcome window on the first start and a "What's new" window after an update
--   * other addons that do the same job: matching settings are paused once, with a note in chat
--   * the classic minimap button
-- Everything is built from Blizzard's own frame templates and art.
-- Keep the copies identical: edit it in one addon and copy it to the other two.
------------------------------------------------------------------------
local Kit = {}
ns.Kit = Kit
Kit.REVISION = 1

------------------------------------------------------------------------
-- Texts (English, German on deDE clients)
------------------------------------------------------------------------
local KL = {
	PROFILE = "Profile",
	PROFILE_TT = "Settings of this character. Characters with the same profile share their settings. Switching takes effect at once.",
	PROFILES = "Profiles",
	MANAGE = "Manage profiles",
	MANAGE_TT = "Create, copy, delete, export and import profiles.",
	ACTIVE = "active",
	USED_BY = "Used by %d |4character:characters;",
	USE = "Use",
	NEW = "New",
	DELETE = "Delete",
	EXPORT = "Export",
	IMPORT = "Import",
	NEW_PROMPT = "Name of the new profile.\nIt starts as a copy of \"%s\".",
	IMPORT_NAME = "Name for the imported profile:",
	DELETE_CONFIRM = "Delete the profile \"%s\"?\nCharacters that use it go back to \"%s\".",
	NAME_TAKEN = "A profile with this name already exists.",
	NAME_EMPTY = "Please enter a name.",
	CANT_DELETE = "The profile in use and the default profile cannot be deleted.",
	EXPORT_HINT = "Select all (Ctrl+A), copy (Ctrl+C) and share it. Others add it with \"Import\".",
	IMPORT_HINT = "Paste an exported profile (Ctrl+V), then press \"Import\".",
	IMPORT_BAD = "This text is not a %s profile.",
	IMPORTED = "Profile \"%s\" imported.",
	SWITCHED = "Profile \"%s\" is now in use.",
	WELCOME_TITLE = "Welcome to %s",
	STEP = "Step %d of %d",
	BACK = "Back",
	NEXT = "Next",
	DONE = "Done",
	NEWS_TITLE = "New in %s %s",
	NEWS_SHOW = "Show what's new after updates",
	NEWS_SHOW_TT = "After an update a small window lists what changed.",
	SETUP = "Setup",
	SETUP_TT = "Opens the welcome window with the most important choices again.",
	CONFLICT = "%s is loaded and does the same, so %s turned this off: %s. You can turn it back on in the options.",
	CONFLICT_ADDON = "%s and %s both change the minimap. Mundi stays active; turn one of them off if the minimap looks wrong.",
	DEFAULT = "Default",
}

if GetLocale and GetLocale() == "deDE" then
	KL.PROFILE = "Profil"
	KL.PROFILE_TT = "Einstellungen dieses Charakters. Charaktere mit demselben Profil teilen sich ihre Einstellungen. Ein Wechsel wirkt sofort."
	KL.PROFILES = "Profile"
	KL.MANAGE = "Profile verwalten"
	KL.MANAGE_TT = "Profile anlegen, kopieren, löschen, exportieren und importieren."
	KL.ACTIVE = "aktiv"
	KL.USED_BY = "Genutzt von %d |4Charakter:Charakteren;"
	KL.USE = "Verwenden"
	KL.NEW = "Neu"
	KL.DELETE = "Löschen"
	KL.EXPORT = "Exportieren"
	KL.IMPORT = "Importieren"
	KL.NEW_PROMPT = "Name des neuen Profils.\nEs beginnt als Kopie von \"%s\"."
	KL.IMPORT_NAME = "Name für das importierte Profil:"
	KL.DELETE_CONFIRM = "Das Profil \"%s\" löschen?\nCharaktere, die es nutzen, wechseln zurück zu \"%s\"."
	KL.NAME_TAKEN = "Ein Profil mit diesem Namen gibt es schon."
	KL.NAME_EMPTY = "Bitte gib einen Namen ein."
	KL.CANT_DELETE = "Das aktive Profil und das Standardprofil können nicht gelöscht werden."
	KL.EXPORT_HINT = "Alles markieren (Strg+A), kopieren (Strg+C) und teilen. Andere fügen es mit \"Importieren\" hinzu."
	KL.IMPORT_HINT = "Ein exportiertes Profil einfügen (Strg+V) und \"Importieren\" drücken."
	KL.IMPORT_BAD = "Dieser Text ist kein %s-Profil."
	KL.IMPORTED = "Profil \"%s\" importiert."
	KL.SWITCHED = "Profil \"%s\" ist jetzt aktiv."
	KL.WELCOME_TITLE = "Willkommen bei %s"
	KL.STEP = "Schritt %d von %d"
	KL.BACK = "Zurück"
	KL.NEXT = "Weiter"
	KL.DONE = "Fertig"
	KL.NEWS_TITLE = "Neu in %s %s"
	KL.NEWS_SHOW = "Neuigkeiten nach Updates zeigen"
	KL.NEWS_SHOW_TT = "Nach einem Update zeigt ein kleines Fenster, was sich geändert hat."
	KL.SETUP = "Einrichtung"
	KL.SETUP_TT = "Öffnet das Willkommensfenster mit den wichtigsten Entscheidungen noch einmal."
	KL.CONFLICT = "%s ist geladen und macht dasselbe, deshalb hat %s das hier ausgeschaltet: %s. Du kannst es in den Optionen wieder einschalten."
	KL.CONFLICT_ADDON = "%s und %s verändern beide die Minimap. Mundi bleibt aktiv; schalte eins davon aus, falls die Minimap falsch aussieht."
	KL.DEFAULT = "Standard"
end
Kit.L = KL

------------------------------------------------------------------------
-- Text format for profiles: a small serializer (no loadstring, so imported text can never run code)
-- and Base64, so the text survives chat, forums and the "|" escapes of edit boxes.
------------------------------------------------------------------------
local MAX_DEPTH = 24

local function SerializeValue(v, out, depth)
	local t = type(v)
	if t == "string" then
		out[#out + 1] = "s" .. #v .. ":" .. v
	elseif t == "number" then
		if v ~= v or v == math.huge or v == -math.huge then v = 0 end
		if v == math.floor(v) and math.abs(v) < 2 ^ 53 then
			out[#out + 1] = ("n%d;"):format(v)
		else
			out[#out + 1] = ("n%.17g;"):format(v)
		end
	elseif t == "boolean" then
		out[#out + 1] = v and "T" or "F"
	elseif t == "table" then
		if depth > MAX_DEPTH then error("table too deep") end
		out[#out + 1] = "{"
		for k, val in pairs(v) do
			local kt, vt = type(k), type(val)
			if (kt == "string" or kt == "number" or kt == "boolean")
				and (vt == "string" or vt == "number" or vt == "boolean" or vt == "table") then
				SerializeValue(k, out, depth + 1)
				SerializeValue(val, out, depth + 1)
			end
		end
		out[#out + 1] = "}"
	else
		out[#out + 1] = "F"
	end
end

function Kit.Serialize(v)
	local out = {}
	SerializeValue(v, out, 0)
	return table.concat(out)
end

-- Returns the value, or nil and an error text.
function Kit.Deserialize(str)
	if type(str) ~= "string" then return nil, "no text" end
	local pos, len = 1, #str
	local function read(depth)
		if depth > MAX_DEPTH then error("too deep", 0) end
		local c = str:sub(pos, pos)
		if c == "s" then
			local colon = str:find(":", pos, true)
			local n = colon and tonumber(str:sub(pos + 1, colon - 1))
			if not n or n < 0 or colon + n > len then error("bad string", 0) end
			local s = str:sub(colon + 1, colon + n)
			pos = colon + n + 1
			return s
		elseif c == "n" then
			local semi = str:find(";", pos, true)
			local n = semi and tonumber(str:sub(pos + 1, semi - 1))
			if not n then error("bad number", 0) end
			pos = semi + 1
			return n
		elseif c == "T" or c == "F" then
			pos = pos + 1
			return c == "T"
		elseif c == "{" then
			pos = pos + 1
			local t = {}
			while true do
				if pos > len then error("open table", 0) end
				if str:sub(pos, pos) == "}" then
					pos = pos + 1
					return t
				end
				local k = read(depth + 1)
				if type(k) == "table" then error("bad key", 0) end
				t[k] = read(depth + 1)
			end
		end
		error("bad value", 0)
	end
	local ok, value = pcall(read, 0)
	if not ok then return nil, value end
	if pos <= len then return nil, "trailing data" end
	return value
end

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local B64DEC = {}
for i = 1, 64 do B64DEC[B64:byte(i)] = i - 1 end

function Kit.Base64Encode(s)
	local out = {}
	for i = 1, #s, 3 do
		local a, b, c = s:byte(i, i + 2)
		local n = a * 65536 + (b or 0) * 256 + (c or 0)
		local c1 = math.floor(n / 262144) % 64
		local c2 = math.floor(n / 4096) % 64
		local c3 = math.floor(n / 64) % 64
		local c4 = n % 64
		out[#out + 1] = B64:sub(c1 + 1, c1 + 1) .. B64:sub(c2 + 1, c2 + 1)
			.. (b and B64:sub(c3 + 1, c3 + 1) or "=") .. (c and B64:sub(c4 + 1, c4 + 1) or "=")
	end
	return table.concat(out)
end

function Kit.Base64Decode(s)
	s = s:gsub("[^%w%+/=]", "")
	if #s % 4 ~= 0 then return nil end
	local out = {}
	for i = 1, #s, 4 do
		local q = { s:byte(i, i + 3) }
		local pad = 0
		local n = 0
		for j = 1, 4 do
			local v
			if q[j] == 61 then   -- "="
				v = 0
				pad = pad + 1
			else
				v = B64DEC[q[j]]
				if not v or pad > 0 then return nil end
			end
			n = n * 64 + v
		end
		local a, b, c = math.floor(n / 65536) % 256, math.floor(n / 256) % 256, n % 256
		if pad == 0 then
			out[#out + 1] = string.char(a, b, c)
		elseif pad == 1 then
			out[#out + 1] = string.char(a, b)
		elseif pad == 2 then
			out[#out + 1] = string.char(a)
		else
			return nil
		end
	end
	return table.concat(out)
end

-- "!Fray:1!<base64>": the addon name keeps a Mundi profile out of Fray.
function Kit.Encode(addon, value)
	return "!" .. addon .. ":1!" .. Kit.Base64Encode(Kit.Serialize(value))
end

function Kit.Decode(addon, text)
	if type(text) ~= "string" then return nil end
	text = text:gsub("^%s+", ""):gsub("%s+$", "")
	local head, body = text:match("^!([%w_]+:%d+)!(.+)$")
	if head ~= addon .. ":1" then return nil end
	local raw = Kit.Base64Decode(body)
	if not raw then return nil end
	local value = Kit.Deserialize(raw)
	if type(value) ~= "table" then return nil end
	return value
end

local function DeepCopy(t)
	if type(t) ~= "table" then return t end
	local c = {}
	for k, v in pairs(t) do c[k] = DeepCopy(v) end
	return c
end
Kit.DeepCopy = DeepCopy

------------------------------------------------------------------------
-- Setup. cfg:
--   title, icon         addon name and logo for windows and chat
--   root, char          saved tables: root.profiles[name] = settings, char = this character's record
--   charKey             "Name-Realm"
--   shared              name of the default profile ("Default")
--   activate(name)      makes root.profiles[name] the live settings (without a reload)
--   version             addon version (for "What's new")
--   fresh               true when the addon starts for the very first time (shows the welcome window)
--   news                list of lines for this version, welcome = list of pages, conflicts = list
--   onOpen              opens the addon's options
------------------------------------------------------------------------
function Kit.Setup(cfg)
	Kit.cfg = cfg
	local root = cfg.root
	root.kit = type(root.kit) == "table" and root.kit or {}
	Kit.store = root.kit
	if Kit.store.news == nil then Kit.store.news = true end
	root.profiles = root.profiles or {}
	if type(root.profiles[cfg.shared]) ~= "table" then root.profiles[cfg.shared] = {} end
end

-- Name of the profile a character uses. Older versions only knew "shared" or "own copy" (char.own).
function Kit.ProfileFor(root, char, charKey, shared)
	if type(char.profile) ~= "string" then
		char.profile = char.own and charKey or shared
		char.own = nil
	end
	if type(root.profiles[char.profile]) ~= "table" then
		-- the profile was deleted on another character
		char.profile = shared
	end
	return char.profile
end

function Kit.Active()
	return Kit.cfg.char.profile or Kit.cfg.shared
end

function Kit.DisplayName(name)
	if name == Kit.cfg.shared then return KL.DEFAULT end
	return name
end

function Kit.List()
	local list = {}
	for name, v in pairs(Kit.cfg.root.profiles) do
		if type(v) == "table" then list[#list + 1] = name end
	end
	local shared = Kit.cfg.shared
	table.sort(list, function(a, b)
		if a == shared or b == shared then return a == shared end
		return a:lower() < b:lower()
	end)
	return list
end

-- How many characters use a profile (characters that never chose one use the default).
function Kit.UsedBy(name)
	local n = 0
	for key, char in pairs(Kit.cfg.root.chars or {}) do
		if type(char) == "table" then
			local p = char.profile or (char.own and key) or Kit.cfg.shared
			if p == name then n = n + 1 end
		end
	end
	return n
end

local function Changed()
	if Kit.cfg.onProfilesChanged then pcall(Kit.cfg.onProfilesChanged) end
	if Kit.manager and Kit.manager:IsShown() then Kit.UpdateManager() end
end

function Kit.Use(name)
	if InCombatLockdown() then
		UIErrorsFrame:AddMessage(ERR_NOT_IN_COMBAT or "Not in combat", 1, 0.1, 0.1)
		return false
	end
	local root = Kit.cfg.root
	if type(root.profiles[name]) ~= "table" then root.profiles[name] = {} end
	Kit.cfg.char.profile = name
	local ok, err = pcall(Kit.cfg.activate, name)
	if not ok then geterrorhandler()(err) end
	Kit.Print(KL.SWITCHED:format(Kit.DisplayName(name)))
	Changed()
	return true
end

function Kit.Create(name, from)
	local root = Kit.cfg.root
	root.profiles[name] = DeepCopy(root.profiles[from or Kit.Active()] or {})
	Changed()
end

function Kit.Delete(name)
	if name == Kit.cfg.shared or name == Kit.Active() then
		Kit.Print(KL.CANT_DELETE)
		return
	end
	Kit.cfg.root.profiles[name] = nil
	for _, char in pairs(Kit.cfg.root.chars or {}) do
		if type(char) == "table" and char.profile == name then char.profile = Kit.cfg.shared end
	end
	Changed()
end

function Kit.Export(name)
	return Kit.Encode(ADDON, Kit.cfg.root.profiles[name] or {})
end

function Kit.Print(msg)
	print("|cffffd100" .. Kit.cfg.title .. ":|r " .. msg)
end

local function ValidName(name)
	name = name and name:gsub("^%s+", ""):gsub("%s+$", "") or ""
	if name == "" then return nil, KL.NAME_EMPTY end
	if Kit.cfg.root.profiles[name] or name == KL.DEFAULT then return nil, KL.NAME_TAKEN end
	return name
end

-- Values for a settings dropdown (Settings.CreateDropdown): every profile, the default one first.
function Kit.DropdownOptions()
	local container = Settings.CreateControlTextContainer()
	for _, name in ipairs(Kit.List()) do container:Add(name, Kit.DisplayName(name)) end
	return container:GetData()
end

-- Dropdown "Profile" for the addon's main settings page; returns the setting and its initializer.
function Kit.ProfileSetting(category, variable)
	local setting = Settings.RegisterProxySetting(category, variable, Settings.VarType.String, KL.PROFILE, Kit.cfg.shared,
		function() return Kit.Active() end,
		function(value)
			if value ~= Kit.Active() then Kit.Use(value) end
		end)
	return setting, Settings.CreateDropdown(category, setting, Kit.DropdownOptions, KL.PROFILE_TT)
end

function Kit.NewsSetting(category, variable)
	local setting = Settings.RegisterProxySetting(category, variable, Settings.VarType.Boolean, KL.NEWS_SHOW, true,
		function() return Kit.store.news ~= false end,
		function(value) Kit.store.news = value and true or false end)
	return setting, Settings.CreateCheckbox(category, setting, KL.NEWS_SHOW_TT)
end

------------------------------------------------------------------------
-- Windows from Blizzard's ButtonFrameTemplate with the addon logo as portrait
------------------------------------------------------------------------
local function SetTitle(f, text)
	if f.SetTitle then f:SetTitle(text) return end
	local fs = f.TitleText or (f.TitleContainer and f.TitleContainer.TitleText)
	if fs then fs:SetText(text) end
end

local function SetPortrait(f, icon)
	local tex = f.portrait or (f.PortraitContainer and f.PortraitContainer.portrait)
	if not tex then return end
	if SetPortraitToTexture then
		pcall(SetPortraitToTexture, tex, icon)
	else
		tex:SetTexture(icon)
	end
end

function Kit.Window(suffix, title, w, h)
	local name = ADDON .. suffix
	local f = CreateFrame("Frame", name, UIParent, "ButtonFrameTemplate")
	-- the content starts below the round logo in the top left corner, so the logo never covers text
	if f.Inset then
		f.Inset:ClearAllPoints()
		f.Inset:SetPoint("TOPLEFT", f, "TOPLEFT", 4, -60)
		f.Inset:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -6, 26)
	end
	SetPortrait(f, Kit.cfg.icon)
	SetTitle(f, title)
	f:SetSize(w, h)
	f:SetPoint("CENTER")
	f:SetFrameStrata("DIALOG")
	f:SetToplevel(true)
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", f.StopMovingOrSizing)
	f:HookScript("OnShow", function() PlaySound(SOUNDKIT.IG_MAINMENU_OPEN) end)
	f:HookScript("OnHide", function() PlaySound(SOUNDKIT.IG_MAINMENU_CLOSE) end)
	f:Hide()
	tinsert(UISpecialFrames, name)
	f.SetWindowTitle = SetTitle
	return f
end

function Kit.Button(parent, text, w)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(w or 110, 22)
	b:SetText(text)
	return b
end

------------------------------------------------------------------------
-- Name prompts and confirmations (StaticPopup with an edit box)
------------------------------------------------------------------------
local function PopupEditBox(popup)
	return popup.editBox or popup.EditBox or (popup.GetEditBox and popup:GetEditBox())
end

local POPUP_NAME = ADDON:upper() .. "_KIT_NAME"
local POPUP_DELETE = ADDON:upper() .. "_KIT_DELETE"

StaticPopupDialogs[POPUP_NAME] = {
	text = "%s",
	button1 = ACCEPT,
	button2 = CANCEL,
	hasEditBox = 1,
	maxLetters = 40,
	OnShow = function(self, data)
		local box = PopupEditBox(self)
		if box then
			box:SetText(data and data.suggest or "")
			box:HighlightText()
			box:SetFocus()
		end
	end,
	OnAccept = function(self, data)
		local box = PopupEditBox(self)
		local name, err = ValidName(box and box:GetText())
		if not name then
			Kit.Print(err)
			return
		end
		if data and data.onName then data.onName(name) end
	end,
	EditBoxOnEnterPressed = function(self)
		local popup = self:GetParent()
		local which = StaticPopupDialogs[POPUP_NAME]
		which.OnAccept(popup, popup.data)
		popup:Hide()
	end,
	EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	preferredIndex = 3,
}

StaticPopupDialogs[POPUP_DELETE] = {
	text = "%s",
	button1 = YES,
	button2 = NO,
	OnAccept = function(_, data) Kit.Delete(data) end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	preferredIndex = 3,
}

local function AskName(text, suggest, onName)
	StaticPopup_Show(POPUP_NAME, text, nil, { suggest = suggest, onName = onName })
end

local function FreeName(base)
	local name, i = base, 2
	while Kit.cfg.root.profiles[name] do
		name = base .. " " .. i
		i = i + 1
	end
	return name
end

------------------------------------------------------------------------
-- Export / import window
------------------------------------------------------------------------
local function TextWindow()
	if Kit.textWindow then return Kit.textWindow end
	local f = Kit.Window("KitText", KL.EXPORT, 520, 380)
	local hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	hint:SetPoint("TOPLEFT", f.Inset, "TOPLEFT", 8, -8)
	hint:SetPoint("TOPRIGHT", f.Inset, "TOPRIGHT", -8, -8)
	hint:SetJustifyH("LEFT")
	f.hint = hint
	local scroll = CreateFrame("ScrollFrame", nil, f.Inset, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", hint, "BOTTOMLEFT", 0, -8)
	scroll:SetPoint("BOTTOMRIGHT", f.Inset, "BOTTOMRIGHT", -26, 8)
	local box = CreateFrame("EditBox", nil, scroll)
	box:SetMultiLine(true)
	box:SetAutoFocus(false)
	box:SetFontObject(ChatFontNormal)
	box:SetWidth(460)
	box:SetMaxLetters(0)
	box:SetScript("OnEscapePressed", function() f:Hide() end)
	scroll:SetScrollChild(box)
	scroll:EnableMouse(true)
	scroll:SetScript("OnMouseDown", function() box:SetFocus() end)
	f.box = box
	local import = Kit.Button(f, KL.IMPORT, 120)
	import:SetPoint("BOTTOMRIGHT", -6, 4)
	import:SetScript("OnClick", function()
		local value = Kit.Decode(ADDON, box:GetText())
		if not value then
			Kit.Print(KL.IMPORT_BAD:format(Kit.cfg.title))
			return
		end
		AskName(KL.IMPORT_NAME, FreeName(KL.IMPORT), function(name)
			Kit.cfg.root.profiles[name] = value
			Kit.Print(KL.IMPORTED:format(name))
			f:Hide()
			Changed()
		end)
	end)
	f.import = import
	if ButtonFrameTemplate_ShowButtonBar then ButtonFrameTemplate_ShowButtonBar(f) end
	Kit.textWindow = f
	return f
end

function Kit.ShowExport(name)
	local f = TextWindow()
	f:SetWindowTitle(KL.EXPORT .. ": " .. Kit.DisplayName(name))
	f.hint:SetText(KL.EXPORT_HINT)
	f.import:Hide()
	f:Show()
	f.box:SetText(Kit.Export(name))
	f.box:SetFocus()
	f.box:HighlightText()
end

function Kit.ShowImport()
	local f = TextWindow()
	f:SetWindowTitle(KL.IMPORT)
	f.hint:SetText(KL.IMPORT_HINT)
	f.import:Show()
	f:Show()
	f.box:SetText("")
	f.box:SetFocus()
end

------------------------------------------------------------------------
-- Profile manager
------------------------------------------------------------------------
function Kit.ShowManager()
	if not Kit.manager then Kit.CreateManager() end
	Kit.manager.selected = Kit.Active()
	Kit.manager:Show()
	Kit.UpdateManager()
end

function Kit.CreateManager()
	local f = Kit.Window("KitProfiles", Kit.cfg.title .. ": " .. KL.PROFILES, 360, 480)

	local scrollBox = CreateFrame("Frame", nil, f, "WowScrollBoxList")
	scrollBox:SetPoint("TOPLEFT", f.Inset, "TOPLEFT", 4, -4)
	scrollBox:SetPoint("BOTTOMRIGHT", f.Inset, "BOTTOMRIGHT", -20, 66)
	local scrollBar = CreateFrame("EventFrame", nil, f, "MinimalScrollBar")
	scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 6, 0)
	scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 6, 0)

	local view = CreateScrollBoxListLinearView()
	view:SetElementExtent(36)
	view:SetElementInitializer("Button", function(row, entry)
		local name = entry.name
		if not row.text then
			row:SetHeight(36)
			local hl = row:CreateTexture(nil, "HIGHLIGHT")
			hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
			hl:SetBlendMode("ADD")
			hl:SetAllPoints()
			row.sel = row:CreateTexture(nil, "BACKGROUND")
			row.sel:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
			row.sel:SetBlendMode("ADD")
			row.sel:SetVertexColor(1, 0.82, 0.2, 0.9)
			row.sel:SetAllPoints()
			row.text = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
			row.text:SetPoint("TOPLEFT", 10, -5)
			row.text:SetPoint("RIGHT", -70, 0)
			row.text:SetJustifyH("LEFT")
			row.text:SetWordWrap(false)
			row.sub = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
			row.sub:SetPoint("TOPLEFT", row.text, "BOTTOMLEFT", 0, -2)
			row.tag = row:CreateFontString(nil, "OVERLAY", "GameFontGreenSmall")
			row.tag:SetPoint("RIGHT", -10, 0)
			row:SetScript("OnClick", function(self)
				f.selected = self.name
				PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
				Kit.UpdateManager()
			end)
			row:SetScript("OnDoubleClick", function(self) Kit.Use(self.name) end)
		end
		row.name = name
		row.text:SetText(Kit.DisplayName(name))
		row.sub:SetText(KL.USED_BY:format(Kit.UsedBy(name)))
		row.tag:SetText(name == Kit.Active() and KL.ACTIVE or "")
		row.sel:SetShown(name == f.selected)
	end)
	ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)
	f.scrollBox = scrollBox

	local function Selected() return f.selected or Kit.Active() end
	local use = Kit.Button(f, KL.USE, 104)
	use:SetPoint("BOTTOMLEFT", f.Inset, "BOTTOMLEFT", 8, 36)
	use:SetScript("OnClick", function() Kit.Use(Selected()) end)
	local new = Kit.Button(f, KL.NEW, 104)
	new:SetPoint("LEFT", use, "RIGHT", 6, 0)
	new:SetScript("OnClick", function()
		local from = Selected()
		AskName(KL.NEW_PROMPT:format(Kit.DisplayName(from)), FreeName(Kit.cfg.charKey), function(name)
			Kit.Create(name, from)
			f.selected = name
			Kit.UpdateManager()
		end)
	end)
	local delete = Kit.Button(f, KL.DELETE, 104)
	delete:SetPoint("LEFT", new, "RIGHT", 6, 0)
	delete:SetScript("OnClick", function()
		local name = Selected()
		StaticPopup_Show(POPUP_DELETE, KL.DELETE_CONFIRM:format(Kit.DisplayName(name), KL.DEFAULT), nil, name)
	end)
	local export = Kit.Button(f, KL.EXPORT, 157)
	export:SetPoint("TOPLEFT", use, "BOTTOMLEFT", 0, -6)
	export:SetScript("OnClick", function() Kit.ShowExport(Selected()) end)
	local import = Kit.Button(f, KL.IMPORT, 157)
	import:SetPoint("LEFT", export, "RIGHT", 6, 0)
	import:SetScript("OnClick", function() Kit.ShowImport() end)
	f.use, f.delete = use, delete
	Kit.manager = f
end

function Kit.UpdateManager()
	local f = Kit.manager
	if not f then return end
	if not f.selected or not Kit.cfg.root.profiles[f.selected] then f.selected = Kit.Active() end
	local list = {}
	for _, name in ipairs(Kit.List()) do list[#list + 1] = { name = name } end
	f.scrollBox:SetDataProvider(CreateDataProvider(list), ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition)
	f.use:SetEnabled(f.selected ~= Kit.Active())
	f.delete:SetEnabled(f.selected ~= Kit.Active() and f.selected ~= Kit.cfg.shared)
end

------------------------------------------------------------------------
-- Welcome window. A page: { title, text, items, compact, preview(on) }
-- An item: { label, desc, icon, get(), click() }: get() tells whether it is chosen (a check mark), click()
-- changes the setting. Or a choice from a list: { label, icon, values = { { key, label }, ... }, value(),
-- set(key) } shows a dropdown instead of the check box.
-- preview(true) runs when the page opens and preview(false) when it is left, so the addon can show
-- what the page changes (test enemies, the header ...) while it is open.
------------------------------------------------------------------------
-- Dropdown of a list item (Blizzard's menu dropdown; a button that steps through the list on old clients)
local function ItemDropdown(row)
	if row.dropdown then return row.dropdown end
	local ok, dd = pcall(CreateFrame, "DropdownButton", nil, row, "WowStyle1DropdownTemplate")
	if ok and dd and dd.SetupMenu then
		dd:SetWidth(170)
		dd:SetupMenu(function(_, root)
			local item = row.item
			if not (item and item.values) then return end
			for _, v in ipairs(item.values) do
				root:CreateRadio(v[2], function() return item.value() == v[1] end, function()
					local okSet, err = pcall(item.set, v[1])
					if not okSet then geterrorhandler()(err) end
					C_Timer.After(0, Kit.UpdateWelcome)
				end, v[1])
			end
		end)
		dd.Refresh = function(self) if self.GenerateMenu then self:GenerateMenu() end end
	else
		dd = Kit.Button(row, "", 170)
		dd:SetScript("OnClick", function()
			local item = row.item
			local current, nextKey = item.value(), item.values[1][1]
			for i, v in ipairs(item.values) do
				if v[1] == current then nextKey = (item.values[i + 1] or item.values[1])[1] end
			end
			item.set(nextKey)
			Kit.UpdateWelcome()
		end)
		dd.Refresh = function(self)
			local item = row.item
			for _, v in ipairs(item.values) do
				if v[1] == item.value() then self:SetText(v[2]) end
			end
		end
	end
	dd:SetPoint("RIGHT", -6, 0)
	row.dropdown = dd
	return dd
end

local function CreateItemRow(parent)
	local row = CreateFrame("Button", nil, parent)
	local hl = row:CreateTexture(nil, "HIGHLIGHT")
	hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
	hl:SetBlendMode("ADD")
	hl:SetAllPoints()
	row.sel = row:CreateTexture(nil, "BACKGROUND")
	row.sel:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
	row.sel:SetBlendMode("ADD")
	row.sel:SetVertexColor(1, 0.82, 0.2, 0.55)
	row.sel:SetAllPoints()
	row.box = row:CreateTexture(nil, "ARTWORK")
	row.box:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
	row.box:SetSize(26, 26)
	row.box:SetPoint("RIGHT", -6, 0)
	row.check = row:CreateTexture(nil, "OVERLAY")
	row.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
	row.check:SetAllPoints(row.box)
	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetPoint("LEFT", 6, 0)
	row.label = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	row.label:SetJustifyH("LEFT")
	row.desc = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.desc:SetJustifyH("LEFT")
	row.desc:SetPoint("RIGHT", row.box, "LEFT", -8, 0)
	row:SetScript("OnClick", function(self)
		if self.item and self.item.values then return end
		if self.item and self.item.click then
			local ok, err = pcall(self.item.click)
			if not ok then geterrorhandler()(err) end
		end
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		Kit.UpdateWelcome()
	end)
	return row
end

function Kit.CreateWelcome()
	local f = Kit.Window("KitWelcome", KL.WELCOME_TITLE:format(Kit.cfg.title), 500, 420)
	-- an addon can put the window aside so its preview stays visible
	if Kit.cfg.welcomePoint then
		f:ClearAllPoints()
		f:SetPoint(unpack(Kit.cfg.welcomePoint))
	end
	local area = f.Inset
	f.title = area:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	f.title:SetPoint("TOPLEFT", 14, -14)
	f.title:SetPoint("TOPRIGHT", -14, -14)
	f.title:SetJustifyH("LEFT")
	f.text = area:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	f.text:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -8)
	f.text:SetPoint("RIGHT", area, "RIGHT", -14, 0)
	f.text:SetJustifyH("LEFT")
	f.text:SetSpacing(2)
	f.rows = {}
	f.step = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	f.step:SetPoint("BOTTOMLEFT", 14, 9)
	f.next = Kit.Button(f, KL.NEXT, 110)
	f.next:SetPoint("BOTTOMRIGHT", -6, 4)
	f.next:SetScript("OnClick", function()
		if f.page < #f.pages then
			Kit.SetPage(f.page + 1)
		else
			f:Hide()
		end
	end)
	f.back = Kit.Button(f, KL.BACK, 110)
	f.back:SetPoint("RIGHT", f.next, "LEFT", -4, 0)
	f.back:SetScript("OnClick", function()
		Kit.SetPage(math.max(1, f.page - 1))
	end)
	if ButtonFrameTemplate_ShowButtonBar then ButtonFrameTemplate_ShowButtonBar(f) end
	f:HookScript("OnHide", function()
		Kit.store.welcomed = true
		Kit.Preview(nil)
	end)
	Kit.welcome = f
end

-- Ends the preview of the page that was open and starts the one of the new page.
function Kit.Preview(page)
	local f = Kit.welcome
	local old = f and f.previewing
	if old == page then return end
	f.previewing = page
	if old and old.preview then
		local ok, err = pcall(old.preview, false)
		if not ok then geterrorhandler()(err) end
	end
	if page and page.preview then
		local ok, err = pcall(page.preview, true)
		if not ok then geterrorhandler()(err) end
	end
end

function Kit.SetPage(n)
	local f = Kit.welcome
	f.page = n
	Kit.Preview(f.pages[n])
	Kit.UpdateWelcome()
end

function Kit.UpdateWelcome()
	local f = Kit.welcome
	if not f or not f:IsShown() then return end
	local page = f.pages[f.page]
	f.title:SetText(page.title or "")
	f.text:SetText(page.text or "")
	local items = page.items or {}
	local h = page.compact and 34 or 46
	local iconSize = page.compact and 22 or 34
	local prev
	for i = 1, math.max(#items, #f.rows) do
		local item, row = items[i], f.rows[i]
		if item then
			if not row then
				row = CreateItemRow(f.Inset)
				f.rows[i] = row
			end
			row.item = item
			row:SetHeight(h)
			row:ClearAllPoints()
			if prev then
				row:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -2)
				row:SetPoint("TOPRIGHT", prev, "BOTTOMRIGHT", 0, -2)
			else
				row:SetPoint("TOPLEFT", f.text, "BOTTOMLEFT", -6, -12)
				row:SetPoint("RIGHT", f.Inset, "RIGHT", -8, 0)
			end
			row.icon:SetSize(iconSize, iconSize)
			if item.atlas then row.icon:SetAtlas(item.atlas) else row.icon:SetTexture(item.icon or Kit.cfg.icon) end
			if not item.atlas then row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93) end
			local right = row.box
			if item.values then
				right = ItemDropdown(row)
				right:Show()
				right:Refresh()
			elseif row.dropdown then
				row.dropdown:Hide()
			end
			row.label:ClearAllPoints()
			row.label:SetPoint("LEFT", row.icon, "RIGHT", 10, 0)
			row.label:SetPoint("RIGHT", right, "LEFT", -8, 0)
			if item.desc and not page.compact then
				row.label:SetPoint("TOP", row, "TOP", 0, -7)
				row.desc:ClearAllPoints()
				row.desc:SetPoint("TOPLEFT", row.label, "BOTTOMLEFT", 0, -3)
				row.desc:SetPoint("RIGHT", right, "LEFT", -8, 0)
				row.desc:SetText(item.desc)
				row.desc:Show()
			else
				row.desc:Hide()
			end
			row.label:SetText(item.label)
			local on = false
			if item.get then
				local ok, v = pcall(item.get)
				on = ok and v and true or false
			end
			row.check:SetShown(on)
			row.sel:SetShown(on)
			row.box:SetShown(item.get ~= nil and not item.values)
			row:Show()
			prev = row
		elseif row then
			row:Hide()
		end
	end
	-- the window grows with the page (long lists, long texts)
	local need = 156 + (f.text:GetStringHeight() or 0) + #items * (h + 2)
	f:SetHeight(math.max(456, need))
	f.step:SetText(KL.STEP:format(f.page, #f.pages))
	f.back:SetEnabled(f.page > 1)
	f.next:SetText(f.page < #f.pages and KL.NEXT or KL.DONE)
end

function Kit.ShowWelcome()
	local pages = Kit.cfg.welcome
	if type(pages) == "function" then pages = pages() end
	if not pages or #pages == 0 then return end
	if not Kit.welcome then Kit.CreateWelcome() end
	Kit.welcome.pages = pages
	Kit.welcome:Show()
	Kit.SetPage(1)
end

------------------------------------------------------------------------
-- What's new
------------------------------------------------------------------------
function Kit.ShowNews()
	local lines = Kit.cfg.news
	if not lines or #lines == 0 then return end
	if not Kit.news then
		local f = Kit.Window("KitNews", "", 440, 360)
		f.text = f.Inset:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		f.text:SetPoint("TOPLEFT", 14, -14)
		f.text:SetPoint("RIGHT", f.Inset, "RIGHT", -14, 0)
		f.text:SetJustifyH("LEFT")
		f.text:SetSpacing(4)
		local ok = Kit.Button(f, OKAY or "OK", 110)
		ok:SetPoint("BOTTOMRIGHT", -6, 4)
		ok:SetScript("OnClick", function() f:Hide() end)
		local check = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
		check:SetSize(24, 24)
		check:SetPoint("BOTTOMLEFT", 8, 3)
		local label = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		label:SetPoint("LEFT", check, "RIGHT", 2, 0)
		label:SetText(KL.NEWS_SHOW)
		check:SetScript("OnClick", function(self) Kit.store.news = self:GetChecked() and true or false end)
		f.check = check
		if ButtonFrameTemplate_ShowButtonBar then ButtonFrameTemplate_ShowButtonBar(f) end
		Kit.news = f
	end
	local f = Kit.news
	f:SetWindowTitle(KL.NEWS_TITLE:format(Kit.cfg.title, Kit.cfg.version or ""))
	local text = {}
	for _, line in ipairs(lines) do text[#text + 1] = "|cffffd100•|r " .. line end
	f.text:SetText(table.concat(text, "\n"))
	f:SetHeight(math.max(220, f.text:GetStringHeight() + 130))
	f.check:SetChecked(Kit.store.news ~= false)
	f:Show()
end

------------------------------------------------------------------------
-- Other addons that do the same job. A conflict: { addons = { "Bagnon", ... }, label = "...",
-- settings = { { section, field }, ... } } turns those settings off once per addon, or { addons, warn = true }
-- only prints a note. Each case is handled one time, so a setting turned back on stays on.
------------------------------------------------------------------------
local function Loaded(name)
	return C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded(name) and true or false
end

function Kit.CheckConflicts(db)
	local list = Kit.cfg.conflicts
	if not list then return end
	Kit.store.conflicts = type(Kit.store.conflicts) == "table" and Kit.store.conflicts or {}
	local done = Kit.store.conflicts
	for _, c in ipairs(list) do
		for _, other in ipairs(c.addons) do
			local key = other .. ":" .. (c.id or c.label or "")
			if Loaded(other) and not done[key] then
				done[key] = true
				if c.warn then
					Kit.Print(KL.CONFLICT_ADDON:format(other, Kit.cfg.title))
				else
					local changed = false
					for _, s in ipairs(c.settings or {}) do
						local section = db[s[1]]
						if type(section) == "table" and section[s[2]] then
							section[s[2]] = false
							changed = true
						end
					end
					if changed then Kit.Print(KL.CONFLICT:format(other, Kit.cfg.title, c.label)) end
				end
				break
			end
		end
	end
end

------------------------------------------------------------------------
-- Start: call from PLAYER_LOGIN after the modules are set up.
------------------------------------------------------------------------
local function AfterCombat(fn)
	if not InCombatLockdown() then fn() return end
	local w = CreateFrame("Frame")
	w:RegisterEvent("PLAYER_REGEN_ENABLED")
	w:SetScript("OnEvent", function(self)
		self:UnregisterAllEvents()
		fn()
	end)
end

function Kit.Start()
	local cfg, store = Kit.cfg, Kit.store
	local last = store.version
	store.version = cfg.version
	local showWelcome = cfg.fresh and not store.welcomed
	local showNews = not cfg.fresh and last ~= cfg.version and store.news ~= false and cfg.news and #cfg.news > 0
	if not showWelcome and not showNews then return end
	C_Timer.After(3, function()
		AfterCombat(function()
			if showWelcome then Kit.ShowWelcome() else Kit.ShowNews() end
		end)
	end)
end

------------------------------------------------------------------------
-- Classic minimap button (the same frame as Mundi's addon button). opts:
--   name, icon, db = { hide, angle }, defaultAngle, onClick(button), lines = { tooltip lines }
------------------------------------------------------------------------
function Kit.MinimapButton(opts)
	local function Place(btn)
		local angle = math.rad(opts.db().angle or opts.defaultAngle or 215)
		local x, y = math.cos(angle), math.sin(angle)
		local w = Minimap:GetWidth() / 2 + 5
		local h = Minimap:GetHeight() / 2 + 5
		local shape = GetMinimapShape and GetMinimapShape() or "ROUND"
		btn:ClearAllPoints()
		if shape == "SQUARE" then
			-- same maths LibDBIcon uses for square minimaps
			local diagW, diagH = math.sqrt(2 * w * w) - 10, math.sqrt(2 * h * h) - 10
			x = math.max(-w, math.min(x * diagW, w))
			y = math.max(-h, math.min(y * diagH, h))
			btn:SetPoint("CENTER", Minimap, "CENTER", x, y)
		else
			btn:SetPoint("CENTER", Minimap, "CENTER", x * w, y * h)
		end
	end
	local function DragUpdate(btn)
		local mx, my = Minimap:GetCenter()
		local scale = Minimap:GetEffectiveScale()
		local cx, cy = GetCursorPosition()
		opts.db().angle = math.deg(math.atan2(cy / scale - my, cx / scale - mx)) % 360
		Place(btn)
	end

	local btn = CreateFrame("Button", opts.name, Minimap)
	btn:SetSize(31, 31)
	btn:SetFrameStrata("MEDIUM")
	btn:SetFrameLevel(8)
	btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	btn:RegisterForDrag("LeftButton")
	btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
	local border = btn:CreateTexture(nil, "OVERLAY")
	border:SetSize(50, 50)
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	border:SetPoint("TOPLEFT")
	local background = btn:CreateTexture(nil, "BACKGROUND")
	background:SetSize(24, 24)
	background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	background:SetPoint("CENTER")
	local icon = btn:CreateTexture(nil, "ARTWORK")
	icon:SetSize(20, 20)
	icon:SetPoint("CENTER")
	icon:SetTexture(opts.icon)
	btn.icon = icon

	btn:SetScript("OnMouseDown", function(self) self.icon:SetPoint("CENTER", 1, -1) end)
	btn:SetScript("OnMouseUp", function(self) self.icon:SetPoint("CENTER", 0, 0) end)
	btn:SetScript("OnClick", function(_, button)
		GameTooltip:Hide()
		opts.onClick(button)
	end)
	btn:SetScript("OnDragStart", function(self)
		self:LockHighlight()
		self:SetScript("OnUpdate", DragUpdate)
		GameTooltip:Hide()
	end)
	btn:SetScript("OnDragStop", function(self)
		self:SetScript("OnUpdate", nil)
		self:UnlockHighlight()
	end)
	btn:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip_SetTitle(GameTooltip, opts.title)
		for _, line in ipairs(opts.lines) do GameTooltip:AddLine(line, 0.8, 0.8, 0.8) end
		GameTooltip:Show()
	end)
	btn:SetScript("OnLeave", GameTooltip_Hide)

	function btn:Refresh()
		Place(self)
		self:SetShown(not opts.db().hide)
	end
	btn:Refresh()
	return btn
end
