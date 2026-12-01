local ADDON, S = ...
local L = S.L
local M = {}
S:RegisterModule("loot", M)

-- Loot and merchants: fast loot, selling junk, repairing, the DELETE word, buying full stacks and
-- quality borders on the character slots.

local C = C_Container
local GetItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
local function NumSlots(bag) return C and C.GetContainerNumSlots(bag) or GetContainerNumSlots(bag) end
local function SlotInfo(bag, slot)
	if C and C.GetContainerItemInfo then return C.GetContainerItemInfo(bag, slot) end
	local icon, count, locked, quality, _, _, link, _, noValue, itemID = GetContainerItemInfo(bag, slot)
	if not icon then return nil end
	return { stackCount = count, isLocked = locked, quality = quality, hyperlink = link, hasNoValue = noValue, itemID = itemID }
end
local function UseItem(bag, slot)
	if C and C.UseContainerItem then C.UseContainerItem(bag, slot) else UseContainerItem(bag, slot) end
end
local BACKPACK, LAST_BAG = 0, NUM_BAG_SLOTS or 4

local function Money(copper)
	if GetMoneyString then return GetMoneyString(copper, true) end
	return tostring(copper)
end

------------------------------------------------------------------------
-- Fast loot: take everything the moment the loot window would open (only with auto loot, the
-- modifier key that toggles auto loot still works). Throttled, the event fires twice.
------------------------------------------------------------------------
local lastLoot = 0
local function FastLoot()
	if not S:Get("loot", "fastLoot") then return end
	local auto = GetCVarBool("autoLootDefault")
	if IsModifiedClick and IsModifiedClick("AUTOLOOTTOGGLE") then auto = not auto end
	if not auto then return end
	if GetTime() - lastLoot < 0.25 then return end
	lastLoot = GetTime()
	for i = GetNumLootItems(), 1, -1 do
		LootSlot(i)
	end
end

-- Bind on pickup while looting alone: confirm without the popup
local function BindConfirm(_, slot)
	if not S:Get("loot", "bindConfirm") or IsInGroup() then return end
	ConfirmLootSlot(slot)
	StaticPopup_Hide("LOOT_BIND")
end

------------------------------------------------------------------------
-- Sell junk: grey items with a vendor price, up to 12 per visit (the buyback list holds 12).
------------------------------------------------------------------------
local selling
-- Set by the merchant events themselves: Blizzard's MerchantFrame may not be shown yet when our
-- MERCHANT_SHOW handler runs (or another addon replaces it), so its visibility is no reliable signal.
local merchantOpen = false

local function ItemID(info)
	if info.itemID then return info.itemID end
	return info.hyperlink and tonumber(info.hyperlink:match("item:(%d+)"))
end

-- Junk: a grey item that is not on the keep list, or any item on the own junk list, always with a vendor
-- price (nil for anything else). Both lists are per profile: junkKeep[id], junkMark[id].
local function IsJunkItem(id, quality)
	local loot = S.db.loot
	if loot.junkMark[id] then return true end
	return quality == 0 and not loot.junkKeep[id]
end

local function JunkAt(bag, slot)
	local info = SlotInfo(bag, slot)
	if not info or info.hasNoValue then return nil end
	local id = ItemID(info)
	if not id or not IsJunkItem(id, info.quality) then return nil end
	return info, id
end

-- Shared with the bag slots (coin icon): the same rule as the sale, so the coin shows exactly what is sold.
function M:IsJunk(bag, slot)
	return JunkAt(bag, slot) ~= nil
end

-- Same rule for an item that is only known by its link (the saved bags and banks)
function M:IsJunkLink(link)
	if not link then return false end
	local _, _, quality, _, _, _, _, _, _, _, price = GetItemInfo(link)
	if not quality or not price or price <= 0 then return false end
	local id = tonumber(link:match("item:(%d+)"))
	return id ~= nil and IsJunkItem(id, quality)
end

-- Alt + click on an item: junk becomes "keep", anything else becomes junk (or back again).
function M:ToggleJunk(id, quality)
	local loot = S.db.loot
	local _, link = GetItemInfo(id)
	link = link or L.RESTOCK_ITEM:format(id)
	if loot.junkMark[id] then
		self:SetJunkList("junk", id, nil)
		S.Print(L.JUNK_UNMARKED:format(link))
	elseif quality == 0 and not loot.junkKeep[id] then
		self:SetJunkList("keep", id, true)
		S.Print(L.JUNK_KEEP_ADDED:format(link))
	elseif quality == 0 then
		self:SetJunkList("keep", id, nil)
		S.Print(L.JUNK_KEEP_REMOVED:format(link))
	else
		self:SetJunkList("junk", id, true)
		S.Print(L.JUNK_MARKED:format(link))
	end
end

-- Junk and keep lists for the list window; on = true puts the item on the list, nil takes it off.
-- An item is never on both lists.
function M:SetJunkList(which, id, on)
	local loot = S.db.loot
	local list, other = loot.junkMark, loot.junkKeep
	if which == "keep" then list, other = other, list end
	list[id] = on and true or nil
	if on then other[id] = nil end
	S.Debug("list %s: item %d %s", which, id, on and "added" or "removed")
	S:Apply("bags")
	if S.RestockUI then S.RestockUI:Refresh() end
end

-- Alt + click on a bag slot (hooked in Inventory.lua): left marks junk, right the restock list
function M:BagAltClick(bag, slot, mouse)
	S.Debug("alt click %s on %s:%s, loot module %s", tostring(mouse), tostring(bag), tostring(slot), tostring(S:IsEnabled("loot")))
	if not S:IsEnabled("loot") then return end
	local info = SlotInfo(bag, slot)
	local id = info and ItemID(info)
	if not id then return end
	if mouse == "RightButton" then
		local _, link = GetItemInfo(id)
		link = link or L.RESTOCK_ITEM:format(id)
		if self:RestockList()[id] then
			self:SetRestock(id, nil)
			S.Print(L.RESTOCK_REMOVED:format(link))
		else
			local amount = math.max(tonumber((select(8, GetItemInfo(id)))) or 1, info.stackCount or 1, 1)
			self:SetRestock(id, amount)
			S.Print(L.RESTOCK_ADDED:format(link, amount))
		end
	else
		self:ToggleJunk(id, info.quality)
	end
end

local function JunkList()
	local list = {}
	for bag = BACKPACK, LAST_BAG do
		for slot = 1, NumSlots(bag) do
			local info, id = JunkAt(bag, slot)
			if info and not info.isLocked then
				-- hasNoValue already says the merchant pays for it; the price is only for the chat line and
				-- may still be unknown when the item is not in the cache yet.
				local price = select(11, GetItemInfo(info.hyperlink or id)) or 0
				list[#list + 1] = { bag = bag, slot = slot, id = id, value = price * (info.stackCount or 1) }
			end
		end
	end
	return list
end

local function SellJunk()
	if not S:Get("loot", "sellJunk") or selling or not merchantOpen then return end
	local list = JunkList()
	S.Debug("junk sale: %d items found", #list)
	if #list == 0 then return end
	selling = { total = 0, count = 0 }
	local i = 0
	local function Step()
		if not selling or not merchantOpen then selling = nil return end
		i = i + 1
		local item = list[i]
		if not item or selling.count >= 12 then
			if S.db.loot.junkSummary and selling.count > 0 then
				S.Print(L.JUNK_SOLD:format(selling.count, Money(selling.total)))
			end
			selling = nil
			return
		end
		-- only sell what is still in that slot: the bags may have changed since the list was made
		local info, id = JunkAt(item.bag, item.slot)
		if info and id == item.id and not info.isLocked then
			S.Debug("junk sale: %d:%d item %d", item.bag, item.slot, id)
			UseItem(item.bag, item.slot)
			selling.total = selling.total + item.value
			selling.count = selling.count + 1
		end
		C_Timer.After(0.15, Step)
	end
	Step()
end

function M:JunkCommand(rest)
	local action, item = rest:match("^(%S*)%s*(.-)$")
	action = (action or ""):lower()
	local id = tonumber(item) or (item and tonumber(item:match("item:(%d+)")))
	local keep = S.db.loot.junkKeep
	if action == "add" and id then
		self:SetJunkList("keep", id, true)
		S.Print(L.JUNK_KEEP_ADDED:format(item))
	elseif action == "remove" and id then
		self:SetJunkList("keep", id, nil)
		S.Print(L.JUNK_KEEP_REMOVED:format(item))
	else
		S.Print(L.JUNK_HELP)
		for kept in pairs(keep) do
			local _, link = GetItemInfo(kept)
			print("   " .. (link or kept))
		end
	end
end

------------------------------------------------------------------------
-- Repair: guild bank first when chosen and allowed, otherwise own gold.
------------------------------------------------------------------------
local function Repair()
	if not S:Get("loot", "repair") or not CanMerchantRepair() then return end
	local cost, canRepair = GetRepairAllCost()
	if not canRepair or not cost or cost <= 0 then return end
	if S.db.loot.repairGuild and IsInGuild() and CanGuildBankRepair and CanGuildBankRepair() then
		local limit = GetGuildBankWithdrawMoney and GetGuildBankWithdrawMoney() or 0
		if limit == -1 or limit >= cost then
			RepairAllItems(true)
			S.Print(L.REPAIRED_GUILD:format(Money(cost)))
			return
		end
	end
	if GetMoney() >= cost then
		RepairAllItems()
		S.Print(L.REPAIRED:format(Money(cost)))
	else
		S.Print(L.REPAIR_NO_MONEY:format(Money(cost)))
	end
end

------------------------------------------------------------------------
-- Durability: a warning when the most worn item falls below the chosen percentage (once, until repaired)
------------------------------------------------------------------------
local durabilityWarned
local function CheckDurability()
	local limit = S:Get("loot", "durabilityWarn")
	if not limit or limit <= 0 or not GetInventoryItemDurability then durabilityWarned = nil return end
	local lowest
	for slot = 1, 19 do
		local current, maximum = GetInventoryItemDurability(slot)
		if current and maximum and S.Readable(current, maximum) and maximum > 0 then
			local percent = current / maximum * 100
			if not lowest or percent < lowest then lowest = percent end
		end
	end
	if not lowest or lowest >= limit then durabilityWarned = nil return end
	if durabilityWarned then return end
	durabilityWarned = true
	local text = L.DURABILITY_LOW:format(math.floor(lowest))
	S.Print(text)
	if UIErrorsFrame then UIErrorsFrame:AddMessage(text, 1, 0.5, 0.1) end
end

------------------------------------------------------------------------
-- DELETE: fill in the confirmation word when destroying a good item
------------------------------------------------------------------------
local function FillDelete(popup)
	if not S:Get("loot", "deleteText") then return end
	local box = popup.editBox or (popup.GetEditBox and popup:GetEditBox())
	if box and DELETE_ITEM_CONFIRM_STRING then box:SetText(DELETE_ITEM_CONFIRM_STRING) end
end

local function HookDelete()
	for _, which in ipairs({ "DELETE_GOOD_ITEM", "DELETE_GOOD_QUEST_ITEM" }) do
		local dialog = StaticPopupDialogs[which]
		if dialog and dialog.OnShow then
			hooksecurefunc(dialog, "OnShow", FillDelete)
		end
	end
end

------------------------------------------------------------------------
-- Alt + click on a merchant item buys a full stack (asks above a price)
------------------------------------------------------------------------
local function MerchantInfo(index)
	if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
		local info = C_MerchantFrame.GetItemInfo(index)
		if info then return info.name, info.price, info.stackCount end
	end
	local name, _, price, quantity = GetMerchantItemInfo(index)
	return name, price, quantity
end

StaticPopupDialogs["SUNDRY_BUY_STACK"] = {
	text = L.BUY_STACK_CONFIRM,
	button1 = YES,
	button2 = NO,
	OnAccept = function(_, data) BuyMerchantItem(data.index, data.count) end,
	timeout = 0,
	hideOnEscape = true,
	preferredIndex = 3,
}

local function BuyStack(button, mouse)
	if not S:Get("loot", "stackBuy") or mouse ~= "LeftButton" or not IsAltKeyDown() then return end
	if not (MerchantFrame and MerchantFrame.selectedTab == 1) then return end
	local index = button:GetID()
	local name, price, perBuy = MerchantInfo(index)
	local stack = GetMerchantItemMaxStack(index) or 1
	if not name or stack <= 1 then return end
	perBuy = math.max(perBuy or 1, 1)
	local total = math.floor(stack / perBuy) * (price or 0)
	local limit = (S.db.loot.stackConfirm or 0) * 10000
	if limit > 0 and total >= limit then
		StaticPopup_Show("SUNDRY_BUY_STACK", stack, name, { index = index, count = stack })
	else
		BuyMerchantItem(index, stack)
	end
end

------------------------------------------------------------------------
-- Restock: items on this character's list are bought up to the chosen amount when a merchant sells
-- them (reagents, ammunition, food ...). Only for gold, never for other currencies.
------------------------------------------------------------------------
local GetItemCount = C_Item and C_Item.GetItemCount or GetItemCount
local restocking

local function RestockList()
	S.char.restock = type(S.char.restock) == "table" and S.char.restock or {}
	return S.char.restock
end

local function Restock()
	if not S:Get("loot", "restock") or restocking then return end
	local list = RestockList()
	if not next(list) then return end
	local jobs = {}
	for index = 1, GetMerchantNumItems() do
		local id = GetMerchantItemID and GetMerchantItemID(index)
		local want = id and list[id]
		local costs = GetMerchantItemCostInfo and GetMerchantItemCostInfo(index) or 0
		if want and costs == 0 then
			local need = want - (GetItemCount(id, false) or 0)
			if need > 0 then jobs[#jobs + 1] = { index = index, id = id, need = need } end
		end
	end
	S.Debug("restock: %d items to buy here", #jobs)
	if #jobs == 0 then return end
	restocking = { bought = {}, spent = 0 }
	local j = 0
	local function Step()
		if not restocking or not merchantOpen then restocking = nil return end
		local job = jobs[j]
		if not job or job.need <= 0 then
			j = j + 1
			job = jobs[j]
		end
		if not job then
			local parts = {}
			for _, b in ipairs(restocking.bought) do
				local _, link = GetItemInfo(b.id)
				parts[#parts + 1] = ("%dx %s"):format(b.count, link or b.id)
			end
			if #parts > 0 then S.Print(L.RESTOCKED:format(table.concat(parts, ", "), Money(restocking.spent))) end
			restocking = nil
			return
		end
		local _, price, perBuy = MerchantInfo(job.index)
		perBuy = math.max(perBuy or 1, 1)
		local stack = math.max(GetMerchantItemMaxStack(job.index) or 1, 1)
		local count = math.min(job.need, stack)
		-- items sold in bundles (20 arrows a click) are bought in whole bundles
		count = math.max(perBuy, math.ceil(count / perBuy) * perBuy)
		local cost = math.ceil(count / perBuy) * (price or 0)
		if cost > GetMoney() then
			S.Print(L.RESTOCK_NO_MONEY)
			job.need = 0
		else
			S.Debug("restock: buy %d of item %d (merchant slot %d)", count, job.id, job.index)
			BuyMerchantItem(job.index, count)
			job.need = job.need - count
			restocking.spent = restocking.spent + cost
			local found
			for _, b in ipairs(restocking.bought) do
				if b.id == job.id then b.count = b.count + count found = true end
			end
			if not found then restocking.bought[#restocking.bought + 1] = { id = job.id, count = count } end
		end
		C_Timer.After(0.25, Step)
	end
	j = 1
	Step()
end

-- Running low: a note when an item of the list falls below the chosen share of its amount (once, until it
-- is back above it).
local lowWarned = {}
local function CheckLow()
	local percent = S:Get("loot", "restock") and S.db.loot.restockWarn or 0
	if not percent or percent <= 0 then wipe(lowWarned) return end
	for id, want in pairs(RestockList()) do
		local have = GetItemCount(id, false) or 0
		local limit = math.floor(want * percent / 100)
		if have < limit then
			if not lowWarned[id] then
				lowWarned[id] = true
				local _, link = GetItemInfo(id)
				S.Debug("restock: item %d low, %d of %d", id, have, want)
				local text = L.RESTOCK_LOW:format(have, link or L.RESTOCK_ITEM:format(id), want)
				S.Print(text)
				if UIErrorsFrame then UIErrorsFrame:AddMessage(text, 1, 0.82, 0) end
			end
		else
			lowWarned[id] = nil
		end
	end
end
local lowQueued
local function QueueLow()
	if lowQueued then return end
	lowQueued = true
	C_Timer.After(1, function() lowQueued = nil CheckLow() end)
end

-- The list for the restock window and the commands. amount nil or 0 takes the item off the list.
function M:RestockList()
	return RestockList()
end

function M:SetRestock(id, amount)
	local list = RestockList()
	list[id] = (amount and amount > 0) and math.floor(amount) or nil
	if S.RestockUI then S.RestockUI:Refresh() end
	if list[id] and merchantOpen then C_Timer.After(0.1, Restock) end
end

function M:RestockCommand(rest)
	local action, item = rest:match("^(%S*)%s*(.-)$")
	action = (action or ""):lower()
	local amount = tonumber(item:match("(%d+)%s*$"))
	local itemText = amount and item:gsub("%s*%d+%s*$", "") or item
	local id = tonumber(itemText) or tonumber(itemText:match("item:(%d+)"))
	local list = RestockList()
	if action == "add" and id and amount and amount > 0 then
		self:SetRestock(id, amount)
		S.Print(L.RESTOCK_ADDED:format(itemText, amount))
	elseif action == "remove" and id then
		self:SetRestock(id, nil)
		S.Print(L.RESTOCK_REMOVED:format(itemText))
	elseif action == "" and S.RestockUI then
		S.RestockUI:Toggle()
	else
		S.Print(L.RESTOCK_HELP)
		if not next(list) then print("   " .. L.RESTOCK_EMPTY) end
		for kept, count in pairs(list) do
			local _, link = GetItemInfo(kept)
			print(("   %s: %d"):format(link or kept, count))
		end
	end
end

-- Alt + right click on a merchant item puts it on the restock list (with a full stack), again takes it off.
local function RestockClick(button, mouse)
	if not S:Get("loot", "restock") or mouse ~= "RightButton" or not IsAltKeyDown() then return end
	if not (MerchantFrame and MerchantFrame.selectedTab == 1) then return end
	local index = button:GetID()
	local id = GetMerchantItemID and GetMerchantItemID(index)
	if not id then return end
	local list = RestockList()
	local _, link = GetItemInfo(id)
	if list[id] then
		M:SetRestock(id, nil)
		S.Print(L.RESTOCK_REMOVED:format(link or id))
	else
		local amount = math.max(GetMerchantItemMaxStack(index) or 1, 1)
		M:SetRestock(id, amount)
		S.Print(L.RESTOCK_ADDED:format(link or id, amount))
	end
end

------------------------------------------------------------------------
-- Quality borders on the character slots (Blizzard's own border, coloured by rarity)
------------------------------------------------------------------------
local function SlotQuality(button)
	if not S:Get("loot", "qualityBorders") or not button.IconBorder then return end
	local link = GetInventoryItemLink("player", button:GetID())
	local quality = link and select(3, GetItemInfo(link))
	if quality and quality >= 2 and BAG_ITEM_QUALITY_COLORS and BAG_ITEM_QUALITY_COLORS[quality] then
		local c = BAG_ITEM_QUALITY_COLORS[quality]
		button.IconBorder:SetTexture("Interface\\Common\\WhiteIconFrame")
		button.IconBorder:SetVertexColor(c.r, c.g, c.b)
		button.IconBorder:Show()
	end
end

------------------------------------------------------------------------
-- Durability in percent on the slots of the character window (only on worn items, coloured like
-- Blizzard's armour figure: yellow below 50 %, red below 20 %)
------------------------------------------------------------------------
local function SlotDurability(button)
	if not button or not button.GetID then return end
	local text = button.sundryDurability
	local show = S:Get("loot", "durabilitySlots")
	local current, maximum
	if show and GetInventoryItemDurability then current, maximum = GetInventoryItemDurability(button:GetID()) end
	if not (current and maximum and maximum > 0 and S.Readable(current, maximum)) or current >= maximum then
		if text then text:SetText("") end
		return
	end
	if not text then
		text = button:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
		text:SetPoint("BOTTOM", button, "BOTTOM", 1, 2)
		button.sundryDurability = text
	end
	local percent = math.floor(current / maximum * 100 + 0.5)
	text:SetText(percent .. "%")
	if percent < 20 then
		text:SetTextColor(1, 0.1, 0.1)
	elseif percent < 50 then
		text:SetTextColor(1, 0.82, 0)
	else
		text:SetTextColor(1, 1, 1)
	end
end

local SLOT_NAMES = {
	"Head", "Neck", "Shoulder", "Shirt", "Chest", "Waist", "Legs", "Feet", "Wrist", "Hands", "Finger0", "Finger1",
	"Trinket0", "Trinket1", "Back", "MainHand", "SecondaryHand", "Ranged", "Tabard",
}
local function UpdateDurabilitySlots()
	for _, name in ipairs(SLOT_NAMES) do SlotDurability(_G["Character" .. name .. "Slot"]) end
end

------------------------------------------------------------------------
function M:Init()
	S:On("LOOT_READY", FastLoot)
	S:On("LOOT_OPENED", FastLoot)
	S:On("LOOT_BIND_CONFIRM", BindConfirm)
	S:On("MERCHANT_SHOW", function()
		merchantOpen = true
		-- each on its own, so an error in one never stops the others
		local ok, err = pcall(Repair)
		if not ok then geterrorhandler()(err) end
		C_Timer.After(0.2, SellJunk)
		C_Timer.After(0.5, Restock)
	end)
	S:On("MERCHANT_CLOSED", function() merchantOpen, selling, restocking = false, nil, nil end)
	S:On("BAG_UPDATE_DELAYED", QueueLow)
	S:On("PLAYER_ENTERING_WORLD", function() C_Timer.After(5, QueueLow) end)
	S.Hook("MerchantItemButton_OnModifiedClick", RestockClick)
	HookDelete()
	S.Hook("MerchantItemButton_OnModifiedClick", BuyStack)
	S.Hook("PaperDollItemSlotButton_Update", SlotQuality)
	S.Hook("PaperDollItemSlotButton_Update", SlotDurability)
	S:On("UPDATE_INVENTORY_DURABILITY", UpdateDurabilitySlots)
	S:On("UPDATE_INVENTORY_DURABILITY", CheckDurability)
	S:On("PLAYER_ENTERING_WORLD", function() C_Timer.After(3, CheckDurability) end)
end

function M:Apply()
	UpdateDurabilitySlots()
	if S.RestockUI then S.RestockUI:Refresh() end
end
