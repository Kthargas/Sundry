local ADDON, S = ...
local L = S.L

-- History: what was sold and bought at merchants, repaired, traded with other players and sent or taken by
-- mail, for every character, in a window to look it up later (/sundry history). After a trade one line in
-- the chat says what was given and what was got.
--
-- Saved in SundryDB.history (all characters, not in the settings profiles), newest last, at most MAX:
--   { t = time, c = "Name-Realm", k = kind, w = who, m = money (+ got, - paid), i = { { link, count }, ... } }
--   kind: "sell", "buy", "repair", "trade", "mailin", "mailout"
-- Sales and purchases at the same merchant within a few seconds become one entry.

local H = {}
S.History = H

local GetItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
local GetItemInfoInstant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
local C = C_Container
local MAX, MERGE = 2000, 8
local KINDS = { "all", "sell", "buy", "trade", "mail", "repair" }

local function Enabled() return S.db and S.db.loot.history end

local function Store()
	S.root.history = type(S.root.history) == "table" and S.root.history or {}
	return S.root.history
end

local function Money(copper)
	if GetMoneyString then return GetMoneyString(math.abs(copper), true) end
	return tostring(math.abs(copper))
end

local function Readable(...) return S.Readable(...) end

-- Add an entry (or add to the last one of the same kind and merchant, when it is only seconds old).
function H.Add(kind, who, money, items)
	if not Enabled() then return end
	S.Debug("history: %s %s, %d items, %d copper", kind, tostring(who), #(items or {}), money or 0)
	local list = Store()
	local now, char = time(), S.CharKey()
	local last = list[#list]
	if last and (kind == "sell" or kind == "buy") and last.k == kind and last.c == char and last.w == who and now - last.t <= MERGE then
		last.t = now
		last.m = (last.m or 0) + (money or 0)
		for _, item in ipairs(items or {}) do
			local merged
			for _, have in ipairs(last.i) do
				if have[1] == item[1] then have[2] = have[2] + item[2] merged = true break end
			end
			if not merged then last.i[#last.i + 1] = item end
		end
	else
		list[#list + 1] = { t = now, c = char, k = kind, w = who, m = money or 0, i = items or {} }
		while #list > MAX do table.remove(list, 1) end
	end
	if H.frame and H.frame:IsShown() then H:Refresh() end
end

------------------------------------------------------------------------
-- Merchants
------------------------------------------------------------------------
local merchantOpen, merchantName = false, nil

local function NpcName()
	local name = UnitName("npc")
	if name and Readable(name) then return name end
end

local function SlotInfo(bag, slot)
	if C and C.GetContainerItemInfo then return C.GetContainerItemInfo(bag, slot) end
	local _, count, _, _, _, _, link, _, noValue = GetContainerItemInfo(bag, slot)
	return link and { stackCount = count, hyperlink = link, hasNoValue = noValue }
end

-- A right click on a bag item while a merchant is open sells it (Sundry's own sale too). The hook runs
-- right after the click; the item is still in its slot until the server answers.
local function OnUseItem(bag, slot)
	if not merchantOpen or not Enabled() then return end
	local info = SlotInfo(bag, slot)
	if not info or not info.hyperlink or info.hasNoValue or not Readable(info.hyperlink) then return end
	local price = select(11, GetItemInfo(info.hyperlink)) or 0
	local count = info.stackCount or 1
	H.Add("sell", merchantName, price * count, { { info.hyperlink, count } })
end

local function MerchantPrice(index)
	if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
		local info = C_MerchantFrame.GetItemInfo(index)
		if info then return info.price, info.stackCount, info.hasExtendedCost end
	end
	local _, _, price, quantity, _, _, extended = GetMerchantItemInfo(index)
	return price, quantity, extended
end

local function OnBuy(index, quantity)
	if not Enabled() then return end
	local link = GetMerchantItemLink and GetMerchantItemLink(index)
	if not link then return end
	local price, perBuy, extended = MerchantPrice(index)
	perBuy = math.max(perBuy or 1, 1)
	quantity = quantity or perBuy
	local cost = extended and 0 or math.floor((price or 0) / perBuy * quantity + 0.5)
	H.Add("buy", merchantName, -cost, { { link, quantity } })
end

local function OnRepair(guild)
	if not Enabled() then return end
	local cost = GetRepairAllCost and GetRepairAllCost() or 0
	if cost and cost > 0 then H.Add("repair", guild and L.HISTORY_GUILD_BANK or merchantName, guild and 0 or -cost, {}) end
end

------------------------------------------------------------------------
-- Trade: the last state of both sides while the window is open, kept when the trade completes
------------------------------------------------------------------------
local trade

local function TradeItems(linkFn, infoFn)
	local items = {}
	for i = 1, (MAX_TRADABLE_ITEMS or 6) do
		local link = linkFn and linkFn(i)
		if link and Readable(link) then
			local _, _, count = infoFn(i)
			items[#items + 1] = { link, count or 1 }
		end
	end
	return items
end

local function TradeSnapshot()
	if not trade then return end
	trade.gave = TradeItems(GetTradePlayerItemLink, GetTradePlayerItemInfo)
	trade.got = TradeItems(GetTradeTargetItemLink, GetTradeTargetItemInfo)
	trade.gaveMoney = tonumber(GetPlayerTradeMoney and GetPlayerTradeMoney()) or 0
	trade.gotMoney = tonumber(GetTargetTradeMoney and GetTargetTradeMoney()) or 0
end

local function ItemsText(items)
	local parts = {}
	for _, item in ipairs(items) do
		parts[#parts + 1] = item[2] > 1 and ("%dx %s"):format(item[2], item[1]) or item[1]
	end
	return table.concat(parts, ", ")
end

local function TradeDone()
	local done = trade
	trade = nil
	if not done then return end
	-- the state both sides accepted (the slots may already be empty when the message comes)
	if done.final then done = done.final end
	local who = done.who or "?"
	local items = {}
	for _, item in ipairs(done.got) do items[#items + 1] = { item[1], item[2], true } end
	for _, item in ipairs(done.gave) do items[#items + 1] = { item[1], item[2], false } end
	H.Add("trade", who, done.gotMoney - done.gaveMoney, items)
	if not S.db.loot.tradeReport then return end
	local got, gave = ItemsText(done.got), ItemsText(done.gave)
	if done.gotMoney > 0 then got = got ~= "" and (Money(done.gotMoney) .. ", " .. got) or Money(done.gotMoney) end
	if done.gaveMoney > 0 then gave = gave ~= "" and (Money(done.gaveMoney) .. ", " .. gave) or Money(done.gaveMoney) end
	if got == "" and gave == "" then return end
	S.Print(L.TRADE_REPORT:format(who, gave ~= "" and gave or L.HISTORY_NOTHING, got ~= "" and got or L.HISTORY_NOTHING))
end

------------------------------------------------------------------------
-- Mail: attachments and gold taken from the mailbox, letters sent
------------------------------------------------------------------------
local function Sender(index)
	local _, _, sender = GetInboxHeaderInfo(index)
	if sender and Readable(sender) then return sender end
end

local function InboxItem(index, attachment)
	local link = GetInboxItemLink and GetInboxItemLink(index, attachment)
	if not link or not Readable(link) then return nil end
	local _, _, _, count = GetInboxItem(index, attachment)
	return { link, count or 1 }
end

local function OnTakeItem(index, attachment)
	if not Enabled() then return end
	local items = {}
	if attachment then
		items[1] = InboxItem(index, attachment)
	else
		for a = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do items[#items + 1] = InboxItem(index, a) end
	end
	if #items > 0 then H.Add("mailin", Sender(index), 0, items) end
end

local function OnTakeMoney(index)
	if not Enabled() then return end
	local _, _, _, _, money = GetInboxHeaderInfo(index)
	if money and Readable(money) and money > 0 then H.Add("mailin", Sender(index), money, {}) end
end

local function OnAutoLoot(index)
	OnTakeMoney(index)
	OnTakeItem(index)
end

local function OnSendMail(recipient)
	if not Enabled() then return end
	local items = {}
	for i = 1, (ATTACHMENTS_MAX_SEND or 12) do
		local link = GetSendMailItemLink and GetSendMailItemLink(i)
		if link and Readable(link) then
			local _, _, _, count = GetSendMailItem(i)
			items[#items + 1] = { link, count or 1 }
		end
	end
	local money = GetSendMailMoney and GetSendMailMoney() or 0
	if #items == 0 and money <= 0 then return end
	H.Add("mailout", recipient, -money, items)
end

------------------------------------------------------------------------
-- Window: Blizzard's ButtonFrameTemplate (Kit.Window), tabs below the window for the kinds, a search box,
-- "only this character" and a scroll list.
------------------------------------------------------------------------
local ROW = 40

local function Icon(link)
	if GetItemInfoInstant and link then
		local _, _, _, _, icon = GetItemInfoInstant(link)
		if icon then return icon end
	end
	return "Interface\\Icons\\INV_Misc_QuestionMark"
end

local KIND_ICON = {
	sell = "Interface\\Icons\\INV_Misc_Coin_02", buy = "Interface\\Icons\\INV_Misc_Bag_10",
	repair = "Interface\\Icons\\Trade_BlackSmithing", trade = "Interface\\Icons\\INV_Misc_Note_02",
	mailin = "Interface\\Icons\\INV_Letter_15", mailout = "Interface\\Icons\\INV_Letter_15",
}

local function Matches(entry, query)
	if H.kind ~= "all" then
		local kind = entry.k
		if H.kind == "mail" then
			if kind ~= "mailin" and kind ~= "mailout" then return false end
		elseif kind ~= H.kind then
			return false
		end
	end
	if H.onlyMe and entry.c ~= S.CharKey() then return false end
	if query == "" then return true end
	if entry.w and entry.w:lower():find(query, 1, true) then return true end
	if entry.c and entry.c:lower():find(query, 1, true) then return true end
	for _, item in ipairs(entry.i or {}) do
		local name = item[1]:match("|h%[(.-)%]|h")
		if name and name:lower():find(query, 1, true) then return true end
	end
	return false
end

local function Title(entry)
	local who = entry.w or "?"
	if entry.k == "trade" then return L.HISTORY_TRADE:format(who) end
	if entry.k == "mailin" then return L.HISTORY_MAILIN:format(who) end
	if entry.k == "mailout" then return L.HISTORY_MAILOUT:format(who) end
	if entry.k == "repair" then return L.HISTORY_REPAIR:format(who) end
	if entry.k == "buy" then return L.HISTORY_BUY:format(who) end
	return L.HISTORY_SELL:format(who)
end

local function Details(entry)
	local gave, got = {}, {}
	for _, item in ipairs(entry.i or {}) do
		local text = item[2] > 1 and ("%dx %s"):format(item[2], item[1]) or item[1]
		if entry.k == "trade" and item[3] == false then gave[#gave + 1] = text else got[#got + 1] = text end
	end
	if entry.k == "trade" then
		local parts = {}
		if #gave > 0 then parts[#parts + 1] = L.HISTORY_GAVE:format(table.concat(gave, ", ")) end
		if #got > 0 then parts[#parts + 1] = L.HISTORY_GOT:format(table.concat(got, ", ")) end
		return table.concat(parts, "  ")
	end
	return table.concat(got, ", ")
end

local function InitRow(row, entry)
	if not row.title then
		row:SetHeight(ROW)
		local hl = row:CreateTexture(nil, "HIGHLIGHT")
		hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
		hl:SetBlendMode("ADD")
		hl:SetAlpha(0.5)
		hl:SetAllPoints()
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(30, 30)
		row.icon:SetPoint("LEFT", 6, 0)
		row.title = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		row.title:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, -1)
		row.title:SetJustifyH("LEFT")
		row.when = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		row.when:SetPoint("LEFT", row.title, "RIGHT", 8, 0)
		row.money = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		row.money:SetPoint("TOPRIGHT", -8, -5)
		row.details = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.details:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -3)
		row.details:SetPoint("RIGHT", -8, 0)
		row.details:SetJustifyH("LEFT")
		row.details:SetWordWrap(false)
		row:SetScript("OnEnter", function(self)
			local e = self.entry
			if not e then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip_SetTitle(GameTooltip, Title(e))
			GameTooltip:AddLine(date("%d.%m.%Y %H:%M", e.t) .. "  " .. (e.c or ""), 0.6, 0.6, 0.6)
			for _, item in ipairs(e.i or {}) do
				local prefix = (e.k == "trade" and (item[3] == false and "- " or "+ ")) or ""
				GameTooltip:AddLine(prefix .. (item[2] > 1 and ("%dx %s"):format(item[2], item[1]) or item[1]), 1, 1, 1)
			end
			if e.m and e.m ~= 0 then GameTooltip:AddLine((e.m > 0 and "+ " or "- ") .. Money(e.m), 1, 1, 1) end
			GameTooltip:Show()
		end)
		row:SetScript("OnLeave", GameTooltip_Hide)
		row:SetScript("OnClick", function(self)
			local first = self.entry and self.entry.i and self.entry.i[1]
			if first and HandleModifiedItemClick then HandleModifiedItemClick(first[1]) end
		end)
	end
	row.entry = entry
	local first = entry.i and entry.i[1]
	row.icon:SetTexture(first and Icon(first[1]) or KIND_ICON[entry.k])
	row.title:SetText(Title(entry))
	local who = (not H.onlyMe and entry.c ~= S.CharKey()) and ("  " .. (entry.c or ""):match("^[^-]+")) or ""
	row.when:SetText(date("%d.%m. %H:%M", entry.t) .. who)
	if entry.m and entry.m ~= 0 then
		row.money:SetText((entry.m > 0 and "|cff20ff20+|r " or "|cffff2020-|r ") .. Money(entry.m))
	else
		row.money:SetText("")
	end
	row.details:SetText(Details(entry))
end

function H:Create()
	local f = S.Kit.Window("History", L.HISTORY_TITLE, 540, 520)
	-- opened from the bag window: the same window layer as the bags (Kit windows are DIALOG)
	f:SetFrameStrata("MEDIUM")
	self.frame = f

	local search
	local ok, box = pcall(CreateFrame, "EditBox", nil, f, "SearchBoxTemplate")
	if ok and box then search = box else search = CreateFrame("EditBox", nil, f, "InputBoxTemplate") end
	search:SetSize(180, 20)
	search:SetPoint("TOPRIGHT", -14, -34)
	search:SetAutoFocus(false)
	search:HookScript("OnTextChanged", function() H:Refresh() end)
	search:HookScript("OnEscapePressed", function(self) self:ClearFocus() end)
	search:HookScript("OnEnterPressed", function(self) self:ClearFocus() end)
	if search.Instructions then search.Instructions:SetText(L.HISTORY_SEARCH) end
	f.search = search

	f.sum = f:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	f.sum:SetPoint("TOPLEFT", f, "TOPLEFT", 64, -38)
	f.sum:SetPoint("RIGHT", search, "LEFT", -10, 0)
	f.sum:SetJustifyH("LEFT")

	local scrollBox = CreateFrame("Frame", nil, f, "WowScrollBoxList")
	scrollBox:SetPoint("TOPLEFT", f.Inset, "TOPLEFT", 4, -4)
	scrollBox:SetPoint("BOTTOMRIGHT", f.Inset, "BOTTOMRIGHT", -20, 4)
	local scrollBar = CreateFrame("EventFrame", nil, f, "MinimalScrollBar")
	scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 6, 0)
	scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 6, 0)
	local view = CreateScrollBoxListLinearView()
	view:SetElementExtent(ROW)
	view:SetElementInitializer("Button", InitRow)
	ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)
	f.scrollBox = scrollBox
	f.empty = f:CreateFontString(nil, "ARTWORK", "GameFontDisable")
	f.empty:SetPoint("TOP", scrollBox, "TOP", 0, -40)
	f.empty:SetText(L.HISTORY_EMPTY)

	local check = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
	check:SetSize(24, 24)
	check:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 6, 1)
	local label = check.Text or check.text or check:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	label:SetFontObject("GameFontNormalSmall")
	label:ClearAllPoints()
	label:SetPoint("LEFT", check, "RIGHT", 2, 1)
	label:SetText(L.HISTORY_ONLY_ME)
	check:SetScript("OnClick", function(self)
		H.onlyMe = self:GetChecked() and true or false
		H:Refresh()
	end)
	f.check = check

	f.Tabs = {}
	local last
	for i, kind in ipairs(KINDS) do
		local okTab, b = pcall(CreateFrame, "Button", "SundryHistoryTab" .. i, f, "PanelTabButtonTemplate")
		if not okTab or not b then
			b = CreateFrame("Button", "SundryHistoryTab" .. i, f, "UIPanelButtonTemplate")
			b:SetSize(80, 22)
		end
		b:SetID(i)
		b:SetText(L["HISTORY_TAB_" .. kind:upper()])
		if PanelTemplates_TabResize then pcall(PanelTemplates_TabResize, b, 0) end
		if last then b:SetPoint("LEFT", last, "RIGHT", 3, 0) else b:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 12, 2) end
		b:SetScript("OnClick", function()
			PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			H.kind = kind
			H:Refresh()
		end)
		f.Tabs[i] = b
		last = b
	end
	f.numTabs = #KINDS
	if PanelTemplates_SetNumTabs then pcall(PanelTemplates_SetNumTabs, f, #KINDS) end
	f:HookScript("OnShow", function() H:Refresh() end)
end

function H:Refresh()
	local f = self.frame
	if not f or not f:IsShown() then return end
	self.kind = self.kind or "all"
	local query = strtrim(f.search:GetText() or ""):lower()
	local entries, gained, spent = {}, 0, 0
	local list = Store()
	for i = #list, 1, -1 do
		local entry = list[i]
		if Matches(entry, query) then
			entries[#entries + 1] = entry
			if (entry.m or 0) > 0 then gained = gained + entry.m else spent = spent - (entry.m or 0) end
		end
	end
	f.scrollBox:SetDataProvider(CreateDataProvider(entries), ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition)
	f.empty:SetShown(#entries == 0)
	f.empty:SetText(Enabled() and L.HISTORY_EMPTY or L.HISTORY_OFF)
	f.sum:SetText(L.HISTORY_SUM:format(#entries, Money(gained), Money(spent)))
	f.check:SetChecked(self.onlyMe and true or false)
	for i, kind in ipairs(KINDS) do
		if PanelTemplates_SetTab and kind == self.kind then pcall(PanelTemplates_SetTab, f, i) end
	end
end

function H:Show(query)
	if not self.frame then self:Create() end
	self.frame:Show()
	self.frame:Raise()
	if query and query ~= "" then self.frame.search:SetText(query) end
end

function H:Toggle(query)
	if self.frame and self.frame:IsShown() and not (query and query ~= "") then self.frame:Hide() else self:Show(query) end
end

function H:Clear()
	S.root.history = {}
	self:Refresh()
end

StaticPopupDialogs["SUNDRY_CLEAR_HISTORY"] = {
	text = L.HISTORY_CLEAR_CONFIRM,
	button1 = YES,
	button2 = NO,
	OnAccept = function() H:Clear() end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	preferredIndex = 3,
}

------------------------------------------------------------------------
-- Hooks (they only record; nothing of Blizzard's is changed)
------------------------------------------------------------------------
S:On("MERCHANT_SHOW", function()
	merchantOpen = true
	merchantName = NpcName() or merchantName
end)
S:On("MERCHANT_CLOSED", function() merchantOpen = false end)
if C and C.UseContainerItem then S.Hook(C, "UseContainerItem", OnUseItem) else S.Hook("UseContainerItem", OnUseItem) end
S.Hook("BuyMerchantItem", OnBuy)
S.Hook("RepairAllItems", OnRepair)

S:On("TRADE_SHOW", function()
	local who = UnitName("NPC")
	trade = { who = who and Readable(who) and who or nil, gave = {}, got = {}, gaveMoney = 0, gotMoney = 0 }
end)
for _, event in ipairs({ "TRADE_PLAYER_ITEM_CHANGED", "TRADE_TARGET_ITEM_CHANGED", "TRADE_MONEY_CHANGED" }) do
	S:On(event, TradeSnapshot)
end
S:On("TRADE_ACCEPT_UPDATE", function(_, playerAccepted, targetAccepted)
	if not trade then return end
	TradeSnapshot()
	if playerAccepted == 1 or targetAccepted == 1 then
		trade.final = { who = trade.who, gave = trade.gave, got = trade.got, gaveMoney = trade.gaveMoney, gotMoney = trade.gotMoney }
	end
end)
S:On("UI_INFO_MESSAGE", function(_, a, b)
	if trade and ERR_TRADE_COMPLETE and (a == ERR_TRADE_COMPLETE or b == ERR_TRADE_COMPLETE) then TradeDone() end
end)
-- a closed window without "trade complete" was cancelled; the message can come right after the close
S:On("TRADE_CLOSED", function()
	local closing = trade
	C_Timer.After(1, function() if trade == closing then trade = nil end end)
end)

S.Hook("TakeInboxItem", OnTakeItem)
S.Hook("TakeInboxMoney", OnTakeMoney)
S.Hook("AutoLootMailItem", OnAutoLoot)
S.Hook("SendMail", OnSendMail)
