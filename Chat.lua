local ADDON, S = ...
local L = S.L
local M = {}
S:RegisterModule("chat", M)

-- Chat: arrow keys walk through what you sent (without Alt), the sent lines survive a reload or
-- logout, clickable links, short channel names, hidden chat buttons, the input box above the chat,
-- more lines per window and a window to copy the chat.
--
-- In instances the client may hide chat text (secret values); links, short channel names and the copy
-- window then leave those lines untouched.

local function ChatFrames()
	local list = {}
	for i = 1, (NUM_CHAT_WINDOWS or 10) do
		local f = _G["ChatFrame" .. i]
		if f then list[#list + 1] = f end
	end
	return list
end

local function EditBox(frame)
	return frame.editBox or _G[frame:GetName() .. "EditBox"]
end

------------------------------------------------------------------------
-- Arrow keys and kept history
--
-- Sundry keeps its own list of sent lines and walks through it with Up and Down, so it works whatever
-- the client does with its own history (which needs Alt, or does not react at all). Lines are caught
-- from the input box itself (its text just before Enter), so nothing of Blizzard's is needed for it.
------------------------------------------------------------------------
local session = {}
local function History()
	if S:Get("chat", "keepHistory") then return S.char.chatHistory end
	return session
end

local function Remember(text)
	if type(text) ~= "string" or S.IsSecret(text) then return end
	text = strtrim(text)
	if text == "" then return end
	local list = History()
	for i = #list, 1, -1 do
		if list[i] == text then table.remove(list, i) end
	end
	list[#list + 1] = text
	local max = S.db.chat.historySize or 50
	while #list > max do table.remove(list, 1) end
end

local function Browse(box, step)
	local list = History()
	if #list == 0 then return end
	local index = box.sundryIndex
	if not index then
		if step > 0 then return end
		box.sundryDraft = box:GetText()
		index = #list + 1
	end
	index = index + step
	if index < 1 then index = 1 end
	box.sundryBrowsing = true
	if index > #list then
		box.sundryIndex = nil
		box:SetText(box.sundryDraft or "")
	else
		box.sundryIndex = index
		box:SetText(list[index])
	end
	box:SetCursorPosition(#box:GetText())
	box.sundryBrowsing = nil
end

local function OnArrow(box, key)
	if not S:Get("chat", "arrowKeys") or IsAltKeyDown() then return end
	-- the key can reach both handlers below; act once per key press
	local now = GetTime()
	if box.sundryKeyTime == now and box.sundryKey == key then return end
	box.sundryKeyTime, box.sundryKey = now, key
	if key == "UP" then Browse(box, -1) elseif key == "DOWN" then Browse(box, 1) end
end

local function SetupEditBox(box)
	if box.sundry then return end
	box.sundry = true
	box:HookScript("OnKeyDown", function(self, key) OnArrow(self, key) end)
	box:HookScript("OnArrowPressed", function(self, key) OnArrow(self, key) end)
	box:HookScript("OnTextChanged", function(self, userInput)
		if self.sundryBrowsing then return end
		local text = self:GetText()
		if not S.IsSecret(text) and text ~= "" then self.sundryLast = text end
		if userInput then self.sundryIndex = nil end
	end)
	-- Enter: Blizzard has sent the line and cleared the box by now; the last text is what was sent
	box:HookScript("OnEnterPressed", function(self)
		if self.sundryLast then Remember(self.sundryLast) end
		self.sundryLast, self.sundryIndex, self.sundryDraft = nil, nil, nil
	end)
	box:HookScript("OnEscapePressed", function(self)
		self.sundryLast, self.sundryIndex, self.sundryDraft = nil, nil, nil
	end)
end

local function ApplyEditBoxes()
	local db = S.db.chat
	local on = S:IsEnabled("chat")
	for _, frame in ipairs(ChatFrames()) do
		local box = EditBox(frame)
		if box then
			SetupEditBox(box)
			-- without Alt mode the box keeps Left/Right for the cursor; Up/Down are Sundry's
			if on and db.arrowKeys and box.SetAltArrowKeyMode then box:SetAltArrowKeyMode(false) end
			if on and db.editTop then
				box.sundryMoved = true
				box:ClearAllPoints()
				box:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", -5, 22)
				box:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", 5, 22)
			elseif box.sundryMoved then
				box.sundryMoved = nil
				box:ClearAllPoints()
				box:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", -5, -2)
				box:SetPoint("TOPRIGHT", frame, "BOTTOMRIGHT", 5, -2)
			end
		end
	end
end

------------------------------------------------------------------------
-- Links: web addresses become clickable and open a box to copy them
------------------------------------------------------------------------
local LINK = "|cff7fbfff|Haddon:Sundry:url:%s|h[%s]|h|r"
local PATTERNS = {
	"(https?://[%w%-%.:]+[%w/%%%?%-%._~:#&=+]*)",
	"(www%.[%w%-]+%.[%w%-%.]+[%w/%%%?%-%._~:#&=+]*)",
}

local function Linkify(text)
	for _, pattern in ipairs(PATTERNS) do
		text = text:gsub(pattern, function(url)
			return LINK:format(url, url)
		end)
	end
	return text
end

local function UrlFilter(_, _, message, ...)
	if not S:Get("chat", "urls") or type(message) ~= "string" or S.IsSecret(message) then return false end
	if not (message:find("://", 1, true) or message:find("www.", 1, true)) then return false end
	-- leave messages with links (items, spells ...) alone, their text must stay as it is
	if message:find("|H", 1, true) then return false end
	return false, Linkify(message), ...
end

local URL_EVENTS = {
	"CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_GUILD", "CHAT_MSG_OFFICER", "CHAT_MSG_PARTY",
	"CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_INSTANCE_CHAT",
	"CHAT_MSG_INSTANCE_CHAT_LEADER", "CHAT_MSG_WHISPER", "CHAT_MSG_WHISPER_INFORM", "CHAT_MSG_BN_WHISPER",
	"CHAT_MSG_BN_WHISPER_INFORM", "CHAT_MSG_CHANNEL", "CHAT_MSG_COMMUNITIES_CHANNEL", "CHAT_MSG_EMOTE",
}

local function AddFilter(event, fn)
	if ChatFrame_AddMessageEventFilter then
		ChatFrame_AddMessageEventFilter(event, fn)
	elseif ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter then
		ChatFrameUtil.AddMessageEventFilter(event, fn)
	end
end

StaticPopupDialogs["SUNDRY_COPY_URL"] = {
	text = L.COPY_URL,
	button1 = CLOSE or OKAY,
	hasEditBox = true,
	editBoxWidth = 320,
	OnShow = function(self, data)
		local box = self.editBox or (self.GetEditBox and self:GetEditBox())
		if box then
			box:SetText(data or "")
			box:HighlightText()
			box:SetFocus()
		end
	end,
	EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
	EditBoxOnEnterPressed = function(self) self:GetParent():Hide() end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	preferredIndex = 3,
}

local function OnLink(link)
	if type(link) ~= "string" then return end
	local url = link:match("^addon:Sundry:url:(.+)$")
	if url then StaticPopup_Show("SUNDRY_COPY_URL", nil, nil, url) end
end

------------------------------------------------------------------------
-- Short channel names: "[1. General - Elwynn Forest]" becomes "[1]". The chat windows' AddMessage is
-- wrapped only once this option is switched on.
------------------------------------------------------------------------
local function Shorten(text)
	return (text:gsub("|Hchannel:(.-)|h%[(%d+)%. .-%]|h", "|Hchannel:%1|h[%2]|h"))
end

local function HookAddMessage(frame)
	if frame.sundryAddMessage or frame == ChatFrame2 then return end
	frame.sundryAddMessage = true
	local original = frame.AddMessage
	frame.AddMessage = function(self, text, ...)
		if type(text) == "string" and S:Get("chat", "shortChannels") and not S.IsSecret(text) then
			text = Shorten(text)
		end
		return original(self, text, ...)
	end
end

------------------------------------------------------------------------
-- Chat buttons, lines per window
------------------------------------------------------------------------
local function ChatButtons()
	local list = {}
	for _, name in ipairs({ "ChatFrameMenuButton", "ChatFrameChannelButton", "ChatFrameToggleVoiceDeafenButton",
		"ChatFrameToggleVoiceMuteButton", "QuickJoinToastButton" }) do
		if _G[name] then list[#list + 1] = _G[name] end
	end
	for _, frame in ipairs(ChatFrames()) do
		local bf = _G[frame:GetName() .. "ButtonFrame"]
		if bf then list[#list + 1] = bf end
	end
	return list
end

local function ApplyButtons()
	local hide = S:Get("chat", "hideButtons")
	for _, b in ipairs(ChatButtons()) do
		b:SetAlpha(hide and 0 or 1)
		if not InCombatLockdown() and b.EnableMouse and b:IsMouseEnabled() ~= not hide then
			b:EnableMouse(not hide)
		end
	end
end

local function ApplyLines()
	local lines = S:Get("chat", "lines")
	if not lines then return end
	for _, frame in ipairs(ChatFrames()) do
		-- SetMaxLines empties the window, so only when the number really changes
		if frame.GetMaxLines and frame:GetMaxLines() ~= lines then frame:SetMaxLines(lines) end
	end
end

------------------------------------------------------------------------
-- Copy window: the chat window's lines in a box to select and copy
------------------------------------------------------------------------
local copyFrame
local function CopyFrame()
	if copyFrame then return copyFrame end
	local f = CreateFrame("Frame", "SundryCopyFrame", UIParent, "BasicFrameTemplateWithInset")
	f:SetSize(560, 400)
	f:SetPoint("CENTER")
	f:SetFrameStrata("DIALOG")
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", f.StopMovingOrSizing)
	if f.TitleText then f.TitleText:SetText(L.COPY_TITLE) end
	local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 12, -30)
	scroll:SetPoint("BOTTOMRIGHT", -32, 10)
	local box = CreateFrame("EditBox", nil, scroll)
	box:SetMultiLine(true)
	if box.SetMaxLetters then box:SetMaxLetters(0) end
	box:SetAutoFocus(false)
	box:SetFontObject(ChatFontNormal)
	box:SetWidth(510)
	box:SetScript("OnEscapePressed", function() f:Hide() end)
	scroll:SetScrollChild(box)
	f.box = box
	tinsert(UISpecialFrames, "SundryCopyFrame")
	copyFrame = f
	return f
end

-- Any text in the copy window (for example Sundry's flight time export)
function M:ShowText(title, text)
	local f = CopyFrame()
	if f.TitleText then f.TitleText:SetText(title) end
	f.box:SetText(text)
	f:Show()
	f.box:SetFocus()
	f.box:HighlightText()
end

function M:ShowCopy(frame)
	frame = frame or DEFAULT_CHAT_FRAME
	if not frame or not frame.GetNumMessages then return end
	local lines = {}
	for i = 1, frame:GetNumMessages() do
		local text = frame:GetMessageInfo(i)
		if type(text) == "string" and not S.IsSecret(text) then
			-- remove colours, links and textures so the text can be pasted anywhere
			text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", ""):gsub("|A.-|a", "")
			lines[#lines + 1] = text
		end
	end
	self:ShowText(L.COPY_TITLE, table.concat(lines, "\n"))
end

local function CopyButton(frame)
	if frame.sundryCopy then return frame.sundryCopy end
	local b = CreateFrame("Button", nil, frame)
	b:SetSize(18, 18)
	b:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
	b:SetNormalTexture("Interface\\Buttons\\UI-GuildButton-PublicNote-Up")
	b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
	b:SetAlpha(0)
	b:SetScript("OnClick", function() M:ShowCopy(frame) end)
	b:SetScript("OnEnter", function(self)
		self:SetAlpha(1)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText(L.COPY_TITLE)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function(self)
		self:SetAlpha(0)
		GameTooltip:Hide()
	end)
	frame.sundryCopy = b
	return b
end

local function ApplyCopy()
	local on = S:Get("chat", "copy")
	for _, frame in ipairs(ChatFrames()) do
		if on then CopyButton(frame):Show() elseif frame.sundryCopy then frame.sundryCopy:Hide() end
	end
end

------------------------------------------------------------------------
-- Keyword alert: your name or a word of your list in a chat line is coloured, with a sound and a blink
-- of the game's icon in the task bar. Spam filter: the same line of the same player again within a minute
-- and gold seller adverts are hidden. A line is shown in several chat windows and runs the filters once per
-- window, so every decision is kept per line ID.
------------------------------------------------------------------------
local ALERT_EVENTS = {
	"CHAT_MSG_CHANNEL", "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_GUILD", "CHAT_MSG_OFFICER",
	"CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER",
	"CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER", "CHAT_MSG_COMMUNITIES_CHANNEL",
}
local SPAM_EVENTS = { CHAT_MSG_CHANNEL = true, CHAT_MSG_SAY = true, CHAT_MSG_YELL = true }
local HIGHLIGHT = "|cffff7f00%s|r"
local GOLD_SPAM = {
	{ "gold", "www" }, { "gold", "%.com" }, { "gold", "dot com" }, { "gold", "%.net" }, { "gold", "cheap" },
	{ "gold", "delivery" }, { "power ?level", "www" }, { "power ?level", "%.com" },
}

local decided = {}      -- [lineID] = { hide, text } for the other chat windows of the same line
local recent = {}       -- [author .. text] = time of the last time it was shown
local lastSound = 0

local function Literal(word)
	-- a case-insensitive Lua pattern for the word, magic characters escaped
	return (word:gsub("(%W)", "%%%1"):gsub("%a", function(c) return "[" .. c:lower() .. c:upper() .. "]" end))
end

local function Keywords()
	local words = {}
	for _, word in ipairs(S.db.chat.keywords) do
		if word ~= "" then words[#words + 1] = word end
	end
	if S.db.chat.alertName then
		local name = UnitName("player")
		if name and S.Readable(name) then words[#words + 1] = name end
	end
	return words
end

-- Colour the words in the plain parts of the line; links (items, players ...) stay as they are.
local function Highlight(text, words)
	local found = false
	local out, pos = {}, 1
	while pos <= #text do
		local s, e = text:find("|H.-|h.-|h", pos)
		local plain = text:sub(pos, (s or #text + 1) - 1)
		for _, word in ipairs(words) do
			local pattern = Literal(word)
			if plain:find(pattern) then
				found = true
				plain = plain:gsub(pattern, function(m) return HIGHLIGHT:format(m) end)
			end
		end
		out[#out + 1] = plain
		if not s then break end
		out[#out + 1] = text:sub(s, e)
		pos = e + 1
	end
	return found, table.concat(out)
end

M.Highlight = Highlight

local function IsGoldSpam(text)
	local lower = text:lower()
	for _, rule in ipairs(GOLD_SPAM) do
		if lower:find(rule[1]) and lower:find(rule[2]) then return true end
	end
	return false
end

local function Alert()
	if not S.db.chat.alertSound or GetTime() - lastSound < 3 then return end
	lastSound = GetTime()
	PlaySound(SOUNDKIT.TELL_MESSAGE or 3081, "Master")
	if FlashClientIcon then FlashClientIcon() end
end

local function Decide(event, text, author, lineID)
	local me = UnitName("player")
	local short = author and author:match("^[^-]+")
	local own = short and short == me
	if not own and SPAM_EVENTS[event] then
		if S:Get("chat", "spamGold") and IsGoldSpam(text) then S.Debug("spam: gold advert hidden") return true end
		if S:Get("chat", "spamFilter") and author then
			local key = author .. "\0" .. text
			local now = GetTime()
			if recent[key] and now - recent[key] < 60 then S.Debug("spam: repeat hidden") return true end
			recent[key] = now
		end
	end
	if S:Get("chat", "keywordAlert") and not own then
		local words = Keywords()
		if #words > 0 then
			local found, colored = Highlight(text, words)
			if found then
				S.Debug("keyword alert in %s", event)
				Alert()
				return false, colored
			end
		end
	end
	return false
end

local function AlertFilter(_, event, message, author, ...)
	if type(message) ~= "string" or S.IsSecret(message) or S.IsSecret(author) then return false end
	if not (S:Get("chat", "keywordAlert") or S:Get("chat", "spamFilter") or S:Get("chat", "spamGold")) then return false end
	local lineID = select(9, ...)
	local cached = lineID and not S.IsSecret(lineID) and decided[lineID]
	if not cached then
		local hide, text = Decide(event, message, author, lineID)
		cached = { hide = hide, text = text }
		if lineID and not S.IsSecret(lineID) then decided[lineID] = cached end
	end
	if cached.hide then return true end
	if cached.text then return false, cached.text, author, ... end
	return false
end

-- forget old decisions now and then
C_Timer.NewTicker(120, function()
	wipe(decided)
	local now = GetTime()
	for key, at in pairs(recent) do
		if now - at > 60 then recent[key] = nil end
	end
end)

-- The keyword window: Blizzard's ButtonFrameTemplate (Kit.Window), a scroll list of the words with the red
-- X, a box to add one and the two switches.
function M:CreateKeywords()
	local f = S.Kit.Window("Keywords", L.KEYWORDS_TITLE, 340, 420)
	self.keywords = f
	local intro = f:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	intro:SetPoint("TOPLEFT", f, "TOPLEFT", 64, -30)
	intro:SetPoint("BOTTOMRIGHT", f.Inset, "TOPRIGHT", -4, 4)
	intro:SetJustifyH("LEFT")
	intro:SetJustifyV("MIDDLE")
	intro:SetText(L.KEYWORDS_INTRO)

	local scrollBox = CreateFrame("Frame", nil, f, "WowScrollBoxList")
	scrollBox:SetPoint("TOPLEFT", f.Inset, "TOPLEFT", 4, -4)
	scrollBox:SetPoint("BOTTOMRIGHT", f.Inset, "BOTTOMRIGHT", -20, 98)
	local scrollBar = CreateFrame("EventFrame", nil, f, "MinimalScrollBar")
	scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 6, 0)
	scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 6, 0)
	local view = CreateScrollBoxListLinearView()
	view:SetElementExtent(24)
	view:SetElementInitializer("Button", function(row, entry)
		if not row.text then
			row:SetHeight(24)
			local hl = row:CreateTexture(nil, "HIGHLIGHT")
			hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
			hl:SetBlendMode("ADD")
			hl:SetAlpha(0.5)
			hl:SetAllPoints()
			row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			row.text:SetPoint("LEFT", 10, 0)
			row.text:SetPoint("RIGHT", -34, 0)
			row.text:SetJustifyH("LEFT")
			row.remove = CreateFrame("Button", nil, row)
			row.remove:SetSize(18, 18)
			row.remove:SetPoint("RIGHT", -6, 0)
			row.remove:SetNormalTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up")
			row.remove:SetPushedTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Down")
			row.remove:SetHighlightTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Highlight", "ADD")
			row.remove:SetScript("OnClick", function(self)
				PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
				table.remove(S.db.chat.keywords, self:GetParent().index)
				M:RefreshKeywords()
			end)
		end
		row.index = entry.index
		row.text:SetText(HIGHLIGHT:format(entry.word))
	end)
	ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)
	f.scrollBox = scrollBox
	f.empty = f:CreateFontString(nil, "ARTWORK", "GameFontDisable")
	f.empty:SetPoint("TOPLEFT", scrollBox, "TOPLEFT", 20, -30)
	f.empty:SetPoint("RIGHT", scrollBox, "RIGHT", -4, 0)
	f.empty:SetText(L.KEYWORDS_EMPTY)

	local box = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
	box:SetSize(190, 20)
	box:SetAutoFocus(false)
	box:SetMaxLetters(40)
	box:SetPoint("BOTTOMLEFT", f.Inset, "BOTTOMLEFT", 18, 66)
	box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	local add = S.Kit.Button(f, L.RESTOCK_ADD, 90)
	add:SetPoint("LEFT", box, "RIGHT", 8, 0)
	local function Add()
		local word = strtrim(box:GetText() or "")
		box:SetText("")
		box:ClearFocus()
		if word == "" then return end
		for _, have in ipairs(S.db.chat.keywords) do
			if have:lower() == word:lower() then return end
		end
		table.insert(S.db.chat.keywords, word)
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		M:RefreshKeywords()
	end
	add:SetScript("OnClick", Add)
	box:SetScript("OnEnterPressed", Add)

	local function Check(field, text, y)
		local check = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
		check:SetSize(24, 24)
		check:SetPoint("BOTTOMLEFT", f.Inset, "BOTTOMLEFT", 10, y)
		local label = check.Text or check.text or check:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
		label:SetFontObject("GameFontNormalSmall")
		label:ClearAllPoints()
		label:SetPoint("LEFT", check, "RIGHT", 2, 1)
		label:SetText(text)
		check:SetScript("OnClick", function(self)
			S.db.chat[field] = self:GetChecked() and true or false
			PlaySound(S.db.chat[field] and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
			if S.modules.options and S.modules.options.Refresh then S.modules.options:Refresh() end
		end)
		check.field = field
		return check
	end
	f.checks = {
		Check("alertName", L.KEYWORD_NAME, 34),
		Check("alertSound", L.KEYWORD_SOUND, 8),
	}
	local main = Check("keywordAlert", L.KEYWORD_ALERT, 0)
	main:ClearAllPoints()
	main:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 6, 1)
	f.checks[#f.checks + 1] = main
	f:HookScript("OnShow", function() M:RefreshKeywords() end)
end

function M:RefreshKeywords()
	local f = self.keywords
	if not f or not f:IsShown() then return end
	local entries = {}
	for i, word in ipairs(S.db.chat.keywords) do entries[#entries + 1] = { index = i, word = word } end
	f.scrollBox:SetDataProvider(CreateDataProvider(entries), ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition)
	f.empty:SetShown(#entries == 0)
	for _, check in ipairs(f.checks) do check:SetChecked(S.db.chat[check.field] and true or false) end
end

function M:ShowKeywords()
	if not self.keywords then self:CreateKeywords() end
	self.keywords:Show()
	self.keywords:Raise()
end

function M:KeywordCommand(rest)
	local action, word = rest:match("^(%S*)%s*(.-)$")
	action = (action or ""):lower()
	word = strtrim(word or "")
	if action == "add" and word ~= "" then
		table.insert(S.db.chat.keywords, word)
		S.Print(L.KEYWORD_ADDED:format(word))
	elseif action == "remove" and word ~= "" then
		for i = #S.db.chat.keywords, 1, -1 do
			if S.db.chat.keywords[i]:lower() == word:lower() then table.remove(S.db.chat.keywords, i) end
		end
		S.Print(L.KEYWORD_REMOVED:format(word))
	else
		self:ShowKeywords()
	end
	self:RefreshKeywords()
end

------------------------------------------------------------------------
function M:Init()
	for _, event in ipairs(URL_EVENTS) do AddFilter(event, UrlFilter) end
	for _, event in ipairs(ALERT_EVENTS) do AddFilter(event, AlertFilter) end
	S.Hook("SetItemRef", OnLink)
	S.Hook("FCF_OpenTemporaryWindow", function() M:Apply() end)
end

function M:Apply()
	if S:Get("chat", "shortChannels") then
		for _, frame in ipairs(ChatFrames()) do HookAddMessage(frame) end
	end
	ApplyEditBoxes()
	ApplyButtons()
	ApplyLines()
	ApplyCopy()
end
