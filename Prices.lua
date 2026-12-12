local ADDON, S = ...
local L = S.L
local M = {}
S:RegisterModule("prices", M)

-- Auction prices and quest experience in tooltips.
-- * Auction price: the lowest buyout Sundry has seen at the auction house for an item, with how long ago,
--   in the item's tooltip (times the stack when there is one). Prices are noted while you browse or search
--   the auction house, per realm and faction; nothing is bought, posted or scanned on its own. With
--   Auctionator installed, its price is used when it knows the item.
-- * Quest experience: the quest log's tooltip of a quest shows the experience it gives and what share of
--   your level that is, and the experience of all quests in your log together.
-- Settings live on the tooltip page (S.db.tooltip.auctionPrice, S.db.tooltip.questXP).

local MAX_AGE = 14 * 24 * 3600   -- older prices are forgotten

local function Store()
	S.root.prices = S.root.prices or {}
	local key = (GetRealmName() or "?") .. "-" .. (UnitFactionGroup("player") or "?")
	S.root.prices[key] = S.root.prices[key] or {}
	return S.root.prices[key]
end

local function Note(itemID, price)
	if not (itemID and price) or S.IsSecret(itemID) or S.IsSecret(price) then return end
	if type(itemID) ~= "number" or type(price) ~= "number" or price <= 0 then return end
	local list = Store()
	local now = time()
	local old = list[itemID]
	-- a new browse replaces the price; within a minute the lowest one counts (several results of one search)
	if old and now - old[2] < 60 and old[1] <= price then return end
	list[itemID] = { price, now }
end

local function Money(copper)
	if GetMoneyString then return GetMoneyString(copper, true) end
	return tostring(copper)
end

local function Ago(seconds)
	if seconds < 3600 then return L.PRICE_NOW end
	if seconds < 86400 then return L.PRICE_HOURS:format(math.floor(seconds / 3600)) end
	return L.PRICE_DAYS:format(math.floor(seconds / 86400))
end

------------------------------------------------------------------------
-- Noting prices at the auction house (the game's auction house of this client)
------------------------------------------------------------------------
local function OnBrowse()
	if not (C_AuctionHouse and C_AuctionHouse.GetBrowseResults) then return end
	local ok, results = pcall(C_AuctionHouse.GetBrowseResults)
	if not ok or type(results) ~= "table" then return end
	for _, r in ipairs(results) do
		if r.itemKey and r.minPrice then Note(r.itemKey.itemID, r.minPrice) end
	end
end

local function OnItemResults(itemKey)
	if not (itemKey and C_AuctionHouse and C_AuctionHouse.GetItemSearchResultInfo) then return end
	local ok, info = pcall(C_AuctionHouse.GetItemSearchResultInfo, itemKey, 1)
	if ok and info and info.buyoutAmount then Note(itemKey.itemID, info.buyoutAmount) end
end

local function OnCommodityResults(itemID)
	if not (itemID and C_AuctionHouse and C_AuctionHouse.GetCommoditySearchResultInfo) then return end
	local ok, info = pcall(C_AuctionHouse.GetCommoditySearchResultInfo, itemID, 1)
	if ok and info and info.unitPrice then Note(itemID, info.unitPrice) end
end

------------------------------------------------------------------------
-- Tooltip line
------------------------------------------------------------------------
local function AuctionatorPrice(id)
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	if not (api and api.GetAuctionPriceByItemID) then return end
	local ok, price = pcall(api.GetAuctionPriceByItemID, ADDON, id)
	if ok and type(price) == "number" and price > 0 then return price end
end

local function StackCount(tt)
	local owner = tt.GetOwner and tt:GetOwner()
	local count = owner and (owner.count or (owner.GetItemCount and owner:GetItemCount()))
	if type(count) == "number" and count > 1 and not S.IsSecret(count) then return count end
end

local function AddPrice(tt, id)
	if not S:Get("tooltip", "auctionPrice") or not id or S.IsSecret(id) then return end
	if tt ~= GameTooltip and tt ~= ItemRefTooltip then return end
	local price, age = AuctionatorPrice(id), nil
	if not price then
		local entry = S.root and S.root.prices and Store()[id]
		if not entry then return end
		price, age = entry[1], time() - entry[2]
	end
	local text = Money(price)
	local count = StackCount(tt)
	if count then text = L.PRICE_STACK:format(Money(price * count), count) end
	if age then text = text .. " |cff999999(" .. Ago(age) .. ")|r" end
	tt:AddDoubleLine(L.PRICE_AUCTION, text, 1, 0.82, 0, 1, 1, 1)
	tt:Show()
end

------------------------------------------------------------------------
-- Quest experience in the quest log's tooltips
------------------------------------------------------------------------
local function QuestXP(questID)
	if not (questID and GetQuestLogRewardXP) then return end
	local ok, xp = pcall(GetQuestLogRewardXP, questID)
	if ok and type(xp) == "number" and not S.IsSecret(xp) and xp > 0 then return xp end
end

local function AllQuestsXP()
	local total = 0
	if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo) then return total end
	for i = 1, C_QuestLog.GetNumQuestLogEntries() do
		local info = C_QuestLog.GetInfo(i)
		if info and not info.isHeader and info.questID then total = total + (QuestXP(info.questID) or 0) end
	end
	return total
end

local function Share(xp)
	local max = UnitXPMax("player")
	if type(max) ~= "number" or S.IsSecret(max) or max <= 0 then return "" end
	return (" |cff999999(%d%%)|r"):format(math.floor(xp / max * 100 + 0.5))
end

local function AtMaxLevel()
	local level, max = UnitLevel("player"), GetMaxLevelForPlayerExpansion and GetMaxLevelForPlayerExpansion()
	return type(level) == "number" and type(max) == "number" and level >= max
end

local function OnQuestEnter(button)
	if not S:Get("tooltip", "questXP") or AtMaxLevel() or not GameTooltip:IsOwned(button) then return end
	local xp = QuestXP(button.questID)
	if not xp then return end
	GameTooltip:AddLine(" ")
	GameTooltip:AddDoubleLine(L.QUEST_XP, BreakUpLargeNumbers(xp) .. Share(xp), 1, 0.82, 0, 1, 1, 1)
	local all = AllQuestsXP()
	if all > xp then
		GameTooltip:AddDoubleLine(L.QUEST_XP_ALL, BreakUpLargeNumbers(all) .. Share(all), 1, 0.82, 0, 1, 1, 1)
	end
	GameTooltip:Show()
end

local hooked = {}
local function HookQuestButtons()
	local pool = QuestScrollFrame and QuestScrollFrame.titleFramePool
	if not (pool and pool.EnumerateActive) then return end
	for button in pool:EnumerateActive() do
		if not hooked[button] then
			hooked[button] = true
			button:HookScript("OnEnter", OnQuestEnter)
		end
	end
end

------------------------------------------------------------------------
function M:Init()
	S:On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", OnBrowse)
	S:On("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", OnBrowse)
	S:On("ITEM_SEARCH_RESULTS_UPDATED", function(_, itemKey) OnItemResults(itemKey) end)
	S:On("COMMODITY_SEARCH_RESULTS_UPDATED", function(_, itemID) OnCommodityResults(itemID) end)

	-- forget old prices
	local now = time()
	for _, list in pairs(S.root.prices or {}) do
		for id, entry in pairs(list) do
			if now - (entry[2] or 0) > MAX_AGE then list[id] = nil end
		end
	end

	if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data)
			AddPrice(tt, data and data.id)
		end)
	end

	if QuestLogQuests_Update then
		S.Hook("QuestLogQuests_Update", HookQuestButtons)
	end
end
