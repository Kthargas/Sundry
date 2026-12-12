local ADDON, S = ...
local L = S.L

-- List window with three tabs (the logic behind them is in Loot.lua):
--   Restock  the items this character buys up to an amount at merchants
--   Junk     items of any quality that are sold like grey ones (Alt + left click in the bags)
--   Keep     grey items that are never sold
-- Built like Blizzard's own windows: ButtonFrameTemplate with the Sundry logo (Kit.Window), a scroll list in
-- the inset, item buttons, InputBoxTemplate edit boxes, panel buttons and tabs below the window.
--   * drag an item from the bags or a merchant onto the slot at the bottom (or anywhere on the list)
--   * or type an ID / shift click an item link into the box (with an amount for restock) and press Add
--   * restock amounts are changed in place, 0 or the red X takes an item off the list
--   * the restock list of another character can be taken over

local UI = {}
S.RestockUI = UI

local GetItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
local GetItemInfoInstant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
local GetItemCount = C_Item and C_Item.GetItemCount or GetItemCount
local GetItemIcon = C_Item and C_Item.GetItemIconByID or GetItemIcon
local QUALITY_COLORS = BAG_ITEM_QUALITY_COLORS or ITEM_QUALITY_COLORS or {}
local ROW_HEIGHT, ADD_AREA = 44, 84

local function Loot() return S.modules.loot end

local TABS = { "restock", "junk", "keep" }
UI.tab = "restock"

-- The list of the shown tab: restock { [id] = amount }, junk and keep { [id] = true }
local function List(tab)
	tab = tab or UI.tab
	if tab == "junk" then return S.db.loot.junkMark end
	if tab == "keep" then return S.db.loot.junkKeep end
	return Loot():RestockList()
end

local function Link(id)
	local _, link = GetItemInfo(id)
	return link or L.RESTOCK_ITEM:format(id)
end

-- Put an item on the shown list (amount only for restock) or take it off (amount false).
local function Set(id, amount)
	if UI.tab == "restock" then
		Loot():SetRestock(id, amount or nil)
	else
		Loot():SetJunkList(UI.tab, id, amount and true or nil)
	end
end

local function Remove(id)
	Set(id, false)
	if UI.tab == "restock" then
		S.Print(L.RESTOCK_REMOVED:format(Link(id)))
	elseif UI.tab == "junk" then
		S.Print(L.JUNK_UNMARKED:format(Link(id)))
	else
		S.Print(L.JUNK_KEEP_REMOVED:format(Link(id)))
	end
end

local function ItemID(value)
	if type(value) == "number" then return value end
	if type(value) ~= "string" then return nil end
	value = strtrim(value)
	local id = tonumber(value) or tonumber(value:match("item:(%d+)"))
	if id then return id end
	if value == "" then return nil end
	-- a name works for items the client knows (in the bags or seen this session)
	if GetItemInfoInstant then
		local found = GetItemInfoInstant(value)
		if found then return found end
	end
	local _, link = GetItemInfo(value)
	return link and tonumber(link:match("item:(%d+)"))
end

local function StackSize(id)
	local stack = select(8, GetItemInfo(id))
	return math.max(tonumber(stack) or 1, 1)
end

local function Icon(id)
	if GetItemInfoInstant then
		local _, _, _, _, icon = GetItemInfoInstant(id)
		if icon then return icon end
	end
	return GetItemIcon and GetItemIcon(id) or "Interface\\Icons\\INV_Misc_QuestionMark"
end

local function RequestItem(id)
	if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
end

local function SlotArt(texture)
	if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("bags-item-slot64") then
		texture:SetAtlas("bags-item-slot64")
	else
		texture:SetTexture("Interface\\Buttons\\UI-EmptySlot-Disabled")
		texture:SetTexCoord(0.140625, 0.859375, 0.140625, 0.859375)
	end
end

-- Blizzard's item button (drawn for 37 px); smaller ones are scaled, so the art keeps its proportions
local function ItemButton(parent, size)
	local ok, b = pcall(CreateFrame, "ItemButton", nil, parent)
	if not ok or not b then
		ok, b = pcall(CreateFrame, "Button", nil, parent, "ItemButtonTemplate")
		if not ok or not b then b = CreateFrame("Button", nil, parent) end
	end
	b:SetSize(37, 37)
	if size ~= 37 then b:SetScale(size / 37) end
	if not b.icon and not b.Icon then
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetAllPoints()
	end
	return b
end

local function SetIcon(b, texture)
	if SetItemButtonTexture then
		SetItemButtonTexture(b, texture)
	else
		(b.icon or b.Icon):SetTexture(texture)
	end
end

local function SetQuality(b, quality, id)
	if SetItemButtonQuality then
		pcall(SetItemButtonQuality, b, quality, id)
	elseif b.IconBorder then
		local c = quality and quality >= 2 and QUALITY_COLORS[quality]
		if c then b.IconBorder:SetVertexColor(c.r, c.g, c.b) b.IconBorder:Show() else b.IconBorder:Hide() end
	end
end

local function ItemTooltip(owner, id)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	if GameTooltip.SetItemByID then GameTooltip:SetItemByID(id) else GameTooltip:SetHyperlink("item:" .. id) end
	GameTooltip:Show()
end

-- Amount boxes: Blizzard's InputBoxTemplate, digits only
local function NumberBox(parent, width)
	local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
	box:SetSize(width, 20)
	box:SetAutoFocus(false)
	box:SetNumeric(true)
	box:SetMaxLetters(5)
	box:SetJustifyH("CENTER")
	box:SetScript("OnEscapePressed", function(self)
		self.cancel = true
		self:ClearFocus()
	end)
	box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	return box
end

------------------------------------------------------------------------
-- Adding: from the cursor (drag and drop), from the box
------------------------------------------------------------------------
function UI:Add(id, amount, quiet)
	if not id then return end
	local list = List()
	if list[id] and not amount then
		-- already there: just show it
		self.highlight = id
		self:Refresh(id)
		return
	end
	if self.tab == "restock" then
		amount = amount or StackSize(id)
	else
		amount = true
	end
	Set(id, amount)
	self.highlight = id
	PlaySound(SOUNDKIT.IG_ABILITY_ICON_DROP or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	if not quiet and self.tab == "restock" then
		S.Print(L.RESTOCK_ADDED:format(Link(id), amount))
	end
	self:Refresh(id)
end

-- What is on the cursor: an item from the bags (or a link) or a merchant's ware.
local function CursorItem()
	local kind, a, b = GetCursorInfo()
	if kind == "item" then
		return tonumber(a) or ItemID(b), nil
	elseif kind == "merchant" and GetMerchantItemID then
		local id = GetMerchantItemID(a)
		local stack = id and GetMerchantItemMaxStack and GetMerchantItemMaxStack(a) or nil
		return id, stack and math.max(stack, 1) or nil
	end
end

local function TakeFromCursor()
	local id, amount = CursorItem()
	if not id then return false end
	ClearCursor()
	if List()[id] then amount = nil end
	UI:Add(id, amount, true)
	return true
end

local function DropTarget(frame)
	frame:SetScript("OnReceiveDrag", TakeFromCursor)
	frame:HookScript("OnMouseUp", function() if GetCursorInfo() then TakeFromCursor() end end)
end

------------------------------------------------------------------------
-- The rows
------------------------------------------------------------------------
local function SaveAmount(box)
	local row = box:GetParent()
	if box.cancel or not row.id then
		box.cancel = nil
		box:SetText(row.amount and tostring(row.amount) or "")
		return
	end
	local value = tonumber(box:GetText())
	if value == row.amount then return end
	if not value or value <= 0 then
		Remove(row.id)
	else
		Loot():SetRestock(row.id, value)
	end
end

local function CreateRow(row)
	row:SetHeight(ROW_HEIGHT)
	local hl = row:CreateTexture(nil, "HIGHLIGHT")
	hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
	hl:SetBlendMode("ADD")
	hl:SetAlpha(0.5)
	hl:SetAllPoints()
	row.flash = row:CreateTexture(nil, "BACKGROUND")
	row.flash:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
	row.flash:SetBlendMode("ADD")
	row.flash:SetVertexColor(1, 0.82, 0.2, 0.9)
	row.flash:SetAllPoints()
	row.flash:Hide()

	row.item = ItemButton(row, 34)
	row.item:SetPoint("LEFT", 6 * 37 / 34, 0)
	row.item:SetScript("OnEnter", function(self) ItemTooltip(self, self:GetParent().id) end)
	row.item:SetScript("OnLeave", GameTooltip_Hide)
	row.item:SetScript("OnClick", function(self)
		local _, link = GetItemInfo(self:GetParent().id)
		if link and HandleModifiedItemClick then HandleModifiedItemClick(link) end
	end)
	DropTarget(row.item)

	row.remove = CreateFrame("Button", nil, row)
	row.remove:SetSize(20, 20)
	row.remove:SetPoint("RIGHT", -6, 0)
	row.remove:SetNormalTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up")
	row.remove:SetPushedTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Down")
	row.remove:SetHighlightTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Highlight", "ADD")
	row.remove:SetScript("OnClick", function(self)
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
		Remove(self:GetParent().id)
	end)
	row.remove:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip_SetTitle(GameTooltip, L.RESTOCK_REMOVE)
		GameTooltip:Show()
	end)
	row.remove:SetScript("OnLeave", GameTooltip_Hide)

	row.amountBox = NumberBox(row, 44)
	row.amountBox:SetPoint("RIGHT", row.remove, "LEFT", -10, 0)
	row.amountBox:SetScript("OnEditFocusLost", SaveAmount)
	row.amountBox:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip_SetTitle(GameTooltip, L.RESTOCK_LIST)
		GameTooltip:AddLine(L.RESTOCK_AMOUNT_TT, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	row.amountBox:SetScript("OnLeave", GameTooltip_Hide)

	row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	row.name:SetPoint("TOPLEFT", row.item, "TOPRIGHT", 8, -2)
	row.name:SetJustifyH("LEFT")
	row.name:SetWordWrap(false)
	row.have = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.have:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -4)
	row.have:SetJustifyH("LEFT")

	DropTarget(row)
end

local function InitRow(row, entry)
	if not row.item then CreateRow(row) end
	local id = entry.id
	row.id, row.amount = id, entry.amount
	local name, _, quality = GetItemInfo(id)
	if not name then RequestItem(id) end
	SetIcon(row.item, Icon(id))
	SetQuality(row.item, quality, id)
	row.name:SetText(name or L.RESTOCK_ITEM:format(id))
	local c = quality and QUALITY_COLORS[quality]
	if c then row.name:SetTextColor(c.r, c.g, c.b) else row.name:SetTextColor(NORMAL_FONT_COLOR:GetRGB()) end
	local have = GetItemCount(id, false) or 0
	row.have:SetText(L.RESTOCK_HAVE:format(have))
	local restock = UI.tab == "restock"
	if restock and have >= entry.amount then
		row.have:SetTextColor(GREEN_FONT_COLOR:GetRGB())
	else
		row.have:SetTextColor(HIGHLIGHT_FONT_COLOR:GetRGB())
	end
	row.amountBox:SetShown(restock)
	row.name:SetPoint("RIGHT", restock and row.amountBox or row.remove, "LEFT", -10, 0)
	if restock and not row.amountBox:HasFocus() then row.amountBox:SetText(tostring(entry.amount)) end
	row.flash:SetShown(UI.highlight == id)
end

------------------------------------------------------------------------
-- The window
------------------------------------------------------------------------
function UI:Create()
	local f = S.Kit.Window("Restock", L.RESTOCK_LIST, 380, 500)
	-- opened from the bag window: the same window layer as the bags (Kit windows are DIALOG)
	f:SetFrameStrata("MEDIUM")
	self.frame = f
	f:HookScript("OnDragStop", function() f.moved = true end)

	-- take over another character's restock list (Blizzard's menu)
	local copy = S.Kit.Button(f, L.RESTOCK_COPY, 110)
	copy:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -30)
	copy:SetScript("OnClick", function(self) UI:CopyMenu(self) end)
	copy:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip_SetTitle(GameTooltip, L.RESTOCK_COPY)
		GameTooltip:AddLine(L.RESTOCK_COPY_TT, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	copy:SetScript("OnLeave", GameTooltip_Hide)
	f.copy = copy

	local intro = f:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	intro:SetPoint("TOPLEFT", f, "TOPLEFT", 64, -30)
	intro:SetPoint("BOTTOMRIGHT", f.Inset, "TOPRIGHT", -4, 4)
	intro:SetJustifyH("LEFT")
	intro:SetJustifyV("MIDDLE")
	f.intro = intro

	-- list
	local scrollBox = CreateFrame("Frame", nil, f, "WowScrollBoxList")
	scrollBox:SetPoint("TOPLEFT", f.Inset, "TOPLEFT", 4, -4)
	scrollBox:SetPoint("BOTTOMRIGHT", f.Inset, "BOTTOMRIGHT", -20, ADD_AREA)
	local scrollBar = CreateFrame("EventFrame", nil, f, "MinimalScrollBar")
	scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 6, 0)
	scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 6, 0)
	local view = CreateScrollBoxListLinearView()
	view:SetElementExtent(ROW_HEIGHT)
	view:SetElementInitializer("Button", InitRow)
	ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)
	scrollBox:EnableMouse(true)
	DropTarget(scrollBox)
	f.scrollBox = scrollBox

	f.empty = f:CreateFontString(nil, "ARTWORK", "GameFontDisable")
	f.empty:SetPoint("TOPLEFT", scrollBox, "TOPLEFT", 24, -40)
	f.empty:SetPoint("RIGHT", scrollBox, "RIGHT", -4, 0)
	f.empty:SetJustifyH("CENTER")

	-- add area: a divider, the drop slot, the item box with its amount and the Add button
	local divider = f:CreateTexture(nil, "ARTWORK")
	divider:SetTexture("Interface\\Common\\UI-TooltipDivider-Transparent")
	divider:SetHeight(8)
	divider:SetPoint("BOTTOMLEFT", f.Inset, "BOTTOMLEFT", 8, ADD_AREA - 6)
	divider:SetPoint("BOTTOMRIGHT", f.Inset, "BOTTOMRIGHT", -8, ADD_AREA - 6)

	local slot = ItemButton(f, 37)
	slot:SetPoint("BOTTOMLEFT", f.Inset, "BOTTOMLEFT", 12, 38)
	local bg = slot:CreateTexture(nil, "BACKGROUND", nil, -1)
	bg:SetAllPoints()
	SlotArt(bg)
	SetIcon(slot, nil)
	if slot.RegisterForClicks then slot:RegisterForClicks("LeftButtonUp") end
	slot:SetScript("OnClick", TakeFromCursor)
	slot:SetScript("OnReceiveDrag", TakeFromCursor)
	slot:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip_SetTitle(GameTooltip, L.RESTOCK_DROP)
		GameTooltip:AddLine(L.RESTOCK_DROP_HINT, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	slot:SetScript("OnLeave", GameTooltip_Hide)

	local dropText = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	dropText:SetPoint("TOPLEFT", slot, "TOPRIGHT", 10, -2)
	dropText:SetPoint("RIGHT", f.Inset, "RIGHT", -10, 0)
	dropText:SetJustifyH("LEFT")
	dropText:SetText(L.RESTOCK_DROP)
	local dropHint = f:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	dropHint:SetPoint("TOPLEFT", dropText, "BOTTOMLEFT", 0, -3)
	dropHint:SetPoint("RIGHT", f.Inset, "RIGHT", -10, 0)
	dropHint:SetJustifyH("LEFT")
	dropHint:SetText(L.RESTOCK_DROP_HINT)

	local itemBox = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
	itemBox:SetSize(178, 20)
	itemBox:SetAutoFocus(false)
	itemBox:SetPoint("BOTTOMLEFT", f.Inset, "BOTTOMLEFT", 18, 10)
	itemBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	local hint = itemBox:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	hint:SetPoint("LEFT", 2, 0)
	hint:SetText(L.RESTOCK_ITEM_HINT)
	itemBox:HookScript("OnTextChanged", function(self) hint:SetShown(self:GetText() == "") end)
	f.itemBox = itemBox

	local amountBox = NumberBox(f, 44)
	f.amountBox = amountBox
	amountBox:SetPoint("LEFT", itemBox, "RIGHT", 12, 0)
	amountBox:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(L.RESTOCK_AMOUNT_TT, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	amountBox:SetScript("OnLeave", GameTooltip_Hide)
	amountBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

	local add = S.Kit.Button(f, L.RESTOCK_ADD, 90)
	add:SetPoint("LEFT", amountBox, "RIGHT", 6, 0)
	local function AddTyped()
		local text = itemBox:GetText()
		if text == "" then return end
		local id = ItemID(text)
		if not id then
			S.Print(L.RESTOCK_UNKNOWN:format(text))
			return
		end
		local amount = tonumber(amountBox:GetText())
		if UI.tab == "restock" then
			UI:Add(id, (amount and amount > 0) and amount or (List()[id] or StackSize(id)), true)
		else
			UI:Add(id, true, true)
		end
		itemBox:SetText("")
		amountBox:SetText("")
		itemBox:ClearFocus()
		amountBox:ClearFocus()
	end
	add:SetScript("OnClick", AddTyped)
	itemBox:SetScript("OnEnterPressed", AddTyped)
	amountBox:SetScript("OnEnterPressed", AddTyped)
	itemBox:SetScript("OnTabPressed", function() amountBox:SetFocus() end)
	amountBox:SetScript("OnTabPressed", function() itemBox:SetFocus() end)

	-- the restock switch itself, below the inset like the check boxes of Blizzard's windows
	local check = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
	check:SetSize(24, 24)
	check:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 6, 1)
	local label = check.Text or check.text or check:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	label:SetFontObject("GameFontNormalSmall")
	label:ClearAllPoints()
	label:SetPoint("LEFT", check, "RIGHT", 2, 1)
	check:SetScript("OnClick", function(self)
		local field = UI.tab == "restock" and "restock" or "sellJunk"
		S.db.loot[field] = self:GetChecked() and true or false
		PlaySound(S.db.loot[field] and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
		S:Apply("loot")
		if S.modules.options and S.modules.options.Refresh then S.modules.options:Refresh() end
		UI:Refresh()
	end)
	check:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		local restock = UI.tab == "restock"
		GameTooltip_SetTitle(GameTooltip, restock and L.RESTOCK or L.SELL_JUNK)
		GameTooltip:AddLine(not S:IsEnabled("loot") and L.RESTOCK_OFF or restock and L.RESTOCK_TT or L.SELL_JUNK_TT, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	check:SetScript("OnLeave", GameTooltip_Hide)
	f.check, f.checkLabel = check, label

	-- tabs below the window, like the bank's
	f.Tabs = {}
	local last
	for i, tab in ipairs(TABS) do
		local ok, b = pcall(CreateFrame, "Button", "SundryRestockTab" .. i, f, "PanelTabButtonTemplate")
		if not ok or not b then
			b = CreateFrame("Button", "SundryRestockTab" .. i, f, "UIPanelButtonTemplate")
			b:SetSize(100, 22)
		end
		b:SetID(i)
		b:SetText(L["LIST_TAB_" .. tab:upper()])
		if PanelTemplates_TabResize then pcall(PanelTemplates_TabResize, b, 0) end
		if last then b:SetPoint("LEFT", last, "RIGHT", 3, 0) else b:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 12, 2) end
		b:SetScript("OnClick", function()
			PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			UI:SetTab(tab)
		end)
		f.Tabs[i] = b
		last = b
	end
	f.numTabs = #TABS
	if PanelTemplates_SetNumTabs then pcall(PanelTemplates_SetNumTabs, f, #TABS) end

	f:HookScript("OnShow", function()
		-- next to the merchant when it is open and the window was not moved
		if not f.moved and MerchantFrame and MerchantFrame:IsShown() then
			f:ClearAllPoints()
			f:SetPoint("TOPLEFT", MerchantFrame, "TOPRIGHT", 12, 0)
		end
		UI:Refresh()
	end)
	f:HookScript("OnHide", function() UI.highlight = nil end)
end

function UI:Refresh(scrollTo)
	local f = self.frame
	if not f or not f:IsShown() then return end
	local entries = {}
	for id, amount in pairs(List()) do
		entries[#entries + 1] = { id = id, amount = tonumber(amount) or 0, name = GetItemInfo(id) or "" }
	end
	table.sort(entries, function(a, b)
		if a.name ~= b.name then return a.name < b.name end
		return a.id < b.id
	end)
	f.scrollBox:SetDataProvider(CreateDataProvider(entries), ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition)
	f.empty:SetShown(#entries == 0)
	if scrollTo and f.scrollBox.ScrollToElementDataByPredicate then
		pcall(f.scrollBox.ScrollToElementDataByPredicate, f.scrollBox, function(e) return e.id == scrollTo end)
	end
	local restock = self.tab == "restock"
	local key = self.tab:upper()
	f:SetWindowTitle(L["LIST_TITLE_" .. key])
	f.intro:SetText(L["LIST_INTRO_" .. key])
	f.empty:SetText(L["LIST_EMPTY_" .. key])
	f.copy:SetShown(restock)
	f.intro:SetPoint("BOTTOMRIGHT", f.Inset, "TOPRIGHT", restock and -116 or -4, 4)
	f.amountBox:SetShown(restock)
	f.checkLabel:SetText(restock and L.RESTOCK or L.SELL_JUNK)
	for i, tab in ipairs(TABS) do
		if PanelTemplates_SetTab and tab == self.tab then pcall(PanelTemplates_SetTab, f, i) end
	end
	local moduleOn = S:IsEnabled("loot")
	f.check:SetChecked(S.db.loot[restock and "restock" or "sellJunk"] and true or false)
	f.check:SetEnabled(moduleOn)
	if moduleOn then f.checkLabel:SetFontObject("GameFontNormalSmall") else f.checkLabel:SetFontObject("GameFontDisableSmall") end
end

function UI:SetTab(tab)
	self.tab = tab
	self.highlight = nil
	self:Refresh()
end

-- Menu with the other characters that have a restock list; the chosen one's items are added (amounts of
-- items already on this list stay).
function UI:CopyMenu(owner)
	local others = {}
	for key, char in pairs(S.root.chars or {}) do
		if char ~= S.char and type(char.restock) == "table" and next(char.restock) then
			local n = 0
			for _ in pairs(char.restock) do n = n + 1 end
			others[#others + 1] = { key = key, list = char.restock, count = n }
		end
	end
	table.sort(others, function(a, b) return a.key < b.key end)
	if #others == 0 then
		S.Print(L.RESTOCK_COPY_NONE)
		return
	end
	local function Copy(entry)
		local mine, added = List("restock"), 0
		for id, amount in pairs(entry.list) do
			if not mine[id] then
				mine[id] = amount
				added = added + 1
			end
		end
		S.Print(L.RESTOCK_COPIED:format(added, entry.key))
		UI:Refresh()
	end
	local entries = {}
	for _, entry in ipairs(others) do
		entries[#entries + 1] = { text = L.RESTOCK_COPY_ENTRY:format(entry.key, entry.count), func = function() Copy(entry) end }
	end
	S.Menu(owner, { { title = L.RESTOCK_COPY, entries = entries } })
end

function UI:Show(tab)
	if tab then self.tab = tab end
	if not self.frame then self:Create() end
	self.frame:Show()
	self.frame:Raise()
end

function UI:Toggle(tab)
	if self.frame and self.frame:IsShown() and (not tab or tab == self.tab) then self.frame:Hide() else self:Show(tab) end
end

------------------------------------------------------------------------
-- Shift click on an item while the item box has the focus puts its link there (like the chat box)
------------------------------------------------------------------------
local function InsertLink(link)
	local f = UI.frame
	if f and f:IsShown() and f.itemBox:HasFocus() and type(link) == "string" and link:find("item:") then
		f.itemBox:SetText(link)
		f.itemBox:SetCursorPosition(0)
	end
end
S.Hook("ChatEdit_InsertLink", InsertLink)
if ChatFrameUtil then S.Hook(ChatFrameUtil, "InsertLink", InsertLink) end

-- counts and names that come in later
local function Later() if UI.frame and UI.frame:IsShown() then UI:Refresh() end end
S:On("BAG_UPDATE_DELAYED", Later)
S:On("GET_ITEM_INFO_RECEIVED", function()
	if UI.frame and UI.frame:IsShown() and not UI.pending then
		UI.pending = true
		C_Timer.After(0.2, function() UI.pending = nil Later() end)
	end
end)
