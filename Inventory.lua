local ADDON, S = ...
local L = S.L
local M = {}
S:RegisterModule("inventory", M)

-- Bags and bank of every character: Sundry keeps what each character carries and the last state of its
-- bank (read while the bank is open), so the bank can be looked at anywhere and for any character. Built
-- on that: the item count in the tooltip, the gold of all characters, a search over all characters and
-- the item level and a glow for new items on the bag slots. The settings are on the Bags page.
--
-- Saved in SundryDB.inventory (for all characters, not in the settings profiles):
--   chars[Name-Realm] = { name, realm, class, money, bags = { item, ... }, bank = { item, ... },
--                         mail = { item, ... }, equipped = { item, ... },
--                         bagsTime, bankTime, mailTime }    item = { link, count, group }
--   warband = { items = { item, ... }, money, time }   (only where the client has a warband bank)

local C = C_Container
local GetItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
local GetItemInfoInstant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
local BagIndex = Enum and Enum.BagIndex or {}

local function NumSlots(bag)
	local fn = C and C.GetContainerNumSlots or GetContainerNumSlots
	if not fn then return 0 end
	local ok, n = pcall(fn, bag)
	if not ok or type(n) ~= "number" or S.IsSecret(n) then return 0 end
	return n
end

local function SlotItem(bag, slot)
	local link, count
	if C and C.GetContainerItemInfo then
		local info = C.GetContainerItemInfo(bag, slot)
		if not info then return nil end
		link, count = info.hyperlink, info.stackCount
	elseif GetContainerItemInfo then
		local _
		_, count, _, _, _, _, link = GetContainerItemInfo(bag, slot)
	end
	if not link or not S.Readable(link, count) then return nil end
	return link, count or 1
end

local function UseItem(bag, slot)
	if C and C.UseContainerItem then C.UseContainerItem(bag, slot) else UseContainerItem(bag, slot) end
end

local function ItemID(link)
	return link and tonumber(link:match("item:(%-?%d+)"))
end

local function ItemName(link)
	return link and link:match("|h%[(.-)%]|h")
end

local function Money(copper)
	copper = copper or 0
	if GetMoneyString then return GetMoneyString(copper, true) end
	return tostring(copper)
end

------------------------------------------------------------------------
-- Which containers are bags and which are the bank (names that this client does not know are skipped)
------------------------------------------------------------------------
local function BagIDs()
	local list, seen = {}, {}
	local function Add(id)
		if id and not seen[id] then seen[id] = true list[#list + 1] = { id = id } end
	end
	for i = 0, NUM_BAG_SLOTS or 4 do Add(i) end
	Add(BagIndex.ReagentBag)
	Add(BagIndex.Keyring or KEYRING_CONTAINER)
	return list
end

local function BankIDs()
	local list, seen = {}, {}
	local function Add(id, group)
		if id and not seen[id] then seen[id] = true list[#list + 1] = { id = id, group = group } end
	end
	if BagIndex.CharacterBankTab_1 then
		for i = 1, 12 do Add(BagIndex["CharacterBankTab_" .. i], "bank") end
	else
		Add(BagIndex.Bank or BANK_CONTAINER or -1, "bank")
		if BagIndex.BankBag_1 then
			for i = 1, 12 do Add(BagIndex["BankBag_" .. i], "bank") end
		else
			local first = math.max(NUM_BAG_SLOTS or 4, NUM_TOTAL_EQUIPPED_BAG_SLOTS or 0, BagIndex.ReagentBag or 0) + 1
			for i = 0, (NUM_BANKBAGSLOTS or 7) - 1 do Add(first + i, "bank") end
		end
	end
	Add(BagIndex.Reagentbank or REAGENTBANK_CONTAINER, "reagent")
	return list
end

local function AccountIDs()
	local list = {}
	for i = 1, 12 do
		local id = BagIndex["AccountBankTab_" .. i]
		if id then list[#list + 1] = { id = id, group = "warband" } end
	end
	return list
end

-- Items as a list (for counts and search) and slot by slot per container (for the bank view, empty slots too)
local function Read(ids)
	local items, slots, layout = {}, 0, {}
	for _, entry in ipairs(ids) do
		local n = NumSlots(entry.id)
		slots = slots + n
		if n > 0 then
			local bag = { id = entry.id, size = n, slots = {} }
			layout[#layout + 1] = bag
			for slot = 1, n do
				local link, count = SlotItem(entry.id, slot)
				if link then
					items[#items + 1] = { link, count, entry.group }
					bag.slots[slot] = { link, count }
				end
			end
		end
	end
	return items, slots, layout
end

------------------------------------------------------------------------
-- Saved data
------------------------------------------------------------------------
local inv, me
local bankOpen
local index          -- [itemID] = { [charKey] = { bags = n, bank = n, mail = n, equipped = n } }, built when needed
local warbandIndex   -- [itemID] = n
local known = {}     -- links seen in this session (new items without C_NewItems)
local knownReady

local function Changed()
	index, warbandIndex = nil, nil
	if M.view and M.view:IsShown() then M:Refresh() end
end

local function ScanBags()
	if not me then return end
	local bags, _, layout = Read(BagIDs())
	me.bags, me.bagsLayout = bags, layout
	me.bagsTime = time()
	if not knownReady then
		for _, item in ipairs(me.bags) do known[item[1]] = true end
		knownReady = true
	end
	Changed()
end

local function ScanBank()
	if not me or not bankOpen then return end
	local items, slots, layout = Read(BankIDs())
	if slots > 0 then
		me.bank, me.bankLayout = items, layout
		me.bankTime = time()
		for _, item in ipairs(items) do known[item[1]] = true end
	end
	local account = AccountIDs()
	if #account > 0 then
		local warbandItems, warbandSlots, warbandLayout = Read(account)
		if warbandSlots > 0 then
			inv.warband = inv.warband or {}
			inv.warband.items, inv.warband.layout = warbandItems, warbandLayout
			inv.warband.time = time()
		end
	end
	Changed()
end

-- What is equipped (counts in the tooltip like the bags do)
local function ScanEquipped()
	if not me then return end
	local items = {}
	for slot = 1, 19 do
		local link = GetInventoryItemLink("player", slot)
		if link and S.Readable(link) then items[#items + 1] = { link, 1 } end
	end
	me.equipped = items
	Changed()
end

-- Attachments in the mailbox, read while it is open
local function ScanMail()
	if not me or not GetInboxNumItems then return end
	local items = {}
	local per = ATTACHMENTS_MAX_RECEIVE or 16
	for i = 1, GetInboxNumItems() do
		for j = 1, per do
			local link = GetInboxItemLink and GetInboxItemLink(i, j)
			if link and S.Readable(link) then
				local count = select(4, GetInboxItem(i, j))
				items[#items + 1] = { link, (S.Readable(count) and tonumber(count)) or 1 }
			end
		end
	end
	me.mail, me.mailTime = items, time()
	Changed()
end

local function ReadMoney()
	if not me then return end
	local money = GetMoney()
	if not S.IsSecret(money) then me.money = money end
	if C_Bank and C_Bank.FetchDepositedMoney and Enum and Enum.BankType and Enum.BankType.Account then
		local ok, value = pcall(C_Bank.FetchDepositedMoney, Enum.BankType.Account)
		if ok and type(value) == "number" and not S.IsSecret(value) then
			inv.warband = inv.warband or {}
			inv.warband.money = value
		end
	end
end

-- Gold statistics of this character: the change in this session and per day (the last 7 days are kept).
local sessionStart
local function Today() return date("%Y-%m-%d") end

local function TrackMoney()
	local money = GetMoney()
	if S.IsSecret(money) or not S.char then return end
	sessionStart = sessionStart or money
	local days = type(S.char.goldDays) == "table" and S.char.goldDays or {}
	S.char.goldDays = days
	local today = Today()
	local day = days[today]
	if not day then
		day = { first = money }
		days[today] = day
		-- keep a week
		local keys = {}
		for key in pairs(days) do keys[#keys + 1] = key end
		table.sort(keys)
		for i = 1, #keys - 7 do days[keys[i]] = nil end
	end
	day.last = money
end

-- { label, change } lines for the gold tooltip
function M:GoldStats()
	TrackMoney()
	local lines = {}
	local money = GetMoney()
	if S.IsSecret(money) or not sessionStart then return lines end
	lines[#lines + 1] = { L.GOLD_SESSION, money - sessionStart }
	local days = S.char.goldDays or {}
	local today = days[Today()]
	if today then lines[#lines + 1] = { L.GOLD_TODAY, (today.last or money) - today.first } end
	local week = 0
	for _, day in pairs(days) do week = week + ((day.last or day.first) - day.first) end
	lines[#lines + 1] = { L.GOLD_WEEK, week }
	return lines
end

local function Change(value)
	local text = Money(math.abs(value))
	if value > 0 then return "|cff40ff40+|r " .. text end
	if value < 0 then return "|cffff4040-|r " .. text end
	return text
end
M.GoldChange = Change

local function ScanMoney()
	TrackMoney()
	ReadMoney()
	if M.view and M.view:IsShown() then M:Refresh() end
end

-- Several bag events come in a row; scan once a moment after the last one.
local queued = {}
local function Queue(key, fn, delay)
	if queued[key] then return end
	queued[key] = true
	C_Timer.After(delay or 0.3, function()
		queued[key] = nil
		fn()
	end)
end

-- Places that count; mail and equipped items only when their switch is on.
local PLACES = { "bags", "bank", "mail", "equipped" }

local function BuildIndex()
	index, warbandIndex = {}, {}
	for key, char in pairs(inv.chars) do
		for _, place in ipairs(PLACES) do
			for _, item in ipairs(char[place] or {}) do
				local id = ItemID(item[1])
				if id then
					local perItem = index[id] or {}
					index[id] = perItem
					local entry = perItem[key] or { bags = 0, bank = 0, mail = 0, equipped = 0 }
					perItem[key] = entry
					entry[place] = entry[place] + (item[2] or 1)
				end
			end
		end
	end
	for _, item in ipairs(inv.warband and inv.warband.items or {}) do
		local id = ItemID(item[1])
		if id then warbandIndex[id] = (warbandIndex[id] or 0) + (item[2] or 1) end
	end
end

-- Characters in display order: this one first, then the others of this realm, then other realms.
local function Characters()
	local list = {}
	for key, char in pairs(inv.chars) do list[#list + 1] = { key = key, char = char } end
	local realm = GetRealmName()
	table.sort(list, function(a, b)
		if (a.char == me) ~= (b.char == me) then return a.char == me end
		local ar, br = a.char.realm == realm, b.char.realm == realm
		if ar ~= br then return ar end
		return a.key < b.key
	end)
	return list
end

local function CharName(char, key)
	local name = char.name or key
	if char.realm and char.realm ~= GetRealmName() then name = name .. "-" .. char.realm end
	local c = char.class and (C_ClassColor and C_ClassColor.GetClassColor(char.class) or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[char.class]))
	if c then return ("|cff%02x%02x%02x%s|r"):format(c.r * 255, c.g * 255, c.b * 255, name) end
	return name
end

local function Places(entry)
	local parts = {}
	if entry.bags > 0 then parts[#parts + 1] = L.COUNT_BAGS:format(entry.bags) end
	if entry.bank > 0 then parts[#parts + 1] = L.COUNT_BANK:format(entry.bank) end
	if entry.mail > 0 then parts[#parts + 1] = L.COUNT_MAIL:format(entry.mail) end
	if entry.equipped > 0 then parts[#parts + 1] = L.COUNT_EQUIPPED:format(entry.equipped) end
	return table.concat(parts, ", ")
end

------------------------------------------------------------------------
-- Tooltip: how many of the item each character has
------------------------------------------------------------------------
local function AddCounts(tt, id)
	if not inv or not id or S.IsSecret(id) or not S:Get("bags", "tooltipCount") then return end
	if tt ~= GameTooltip and tt ~= ItemRefTooltip then return end
	if not index then BuildIndex() end
	local perItem, warband = index[id], warbandIndex[id]
	if not perItem and not warband then return end
	local rows, total = {}, 0
	local useMail, useEquipped = S:Get("bags", "countMail"), S:Get("bags", "countEquipped")
	for _, entry in ipairs(Characters()) do
		local c = perItem and perItem[entry.key]
		if c then
			local counts = { bags = c.bags, bank = c.bank, mail = useMail and c.mail or 0, equipped = useEquipped and c.equipped or 0 }
			local sum = counts.bags + counts.bank + counts.mail + counts.equipped
			if sum > 0 then
				rows[#rows + 1] = { CharName(entry.char, entry.key), Places(counts), mine = entry.char == me,
					bank = counts.bank + counts.mail, equipped = counts.equipped }
				total = total + sum
			end
		end
	end
	if warband and warband > 0 then
		rows[#rows + 1] = { L.WARBAND, L.COUNT_BANK:format(warband) }
		total = total + warband
	end
	-- nothing worth a line: only what this character carries in its bags or wears
	if #rows == 0 or (#rows == 1 and rows[1].mine and rows[1].bank == 0) then return end
	tt:AddLine(" ")
	for _, row in ipairs(rows) do tt:AddDoubleLine(row[1], row[2], 1, 1, 1, 1, 1, 1) end
	if #rows > 1 then tt:AddDoubleLine(L.COUNT_TOTAL, tostring(total), 1, 0.82, 0, 1, 1, 1) end
	tt:Show()
end

------------------------------------------------------------------------
-- Gold of all characters (tooltip on the money in the bag window and the Gold tab of the bank view)
------------------------------------------------------------------------
function M:GoldRows()
	local rows, total = {}, 0
	for _, entry in ipairs(Characters()) do
		if entry.char.money then
			rows[#rows + 1] = { CharName(entry.char, entry.key), entry.char.money }
			total = total + entry.char.money
		end
	end
	table.sort(rows, function(a, b) return a[2] > b[2] end)
	if inv.warband and inv.warband.money and inv.warband.money > 0 then
		rows[#rows + 1] = { L.WARBAND, inv.warband.money }
		total = total + inv.warband.money
	end
	return rows, total
end

-- What the junk of every character is worth at a merchant (bags and bank, as last seen; the same rule as
-- the sale and the coin). Items the client has not loaded yet count once they are.
local function IsJunkLinkLater(link)
	local loot = S.modules.loot
	return loot and loot.IsJunkLink and loot:IsJunkLink(link) or false
end

function M:JunkRows()
	local rows, total = {}, 0
	for _, entry in ipairs(Characters()) do
		local value = 0
		for _, place in ipairs({ entry.char.bags, entry.char.bank }) do
			for _, item in ipairs(place or {}) do
				if IsJunkLinkLater(item[1]) then
					local price = select(11, GetItemInfo(item[1])) or 0
					value = value + price * (item[2] or 1)
				end
			end
		end
		if value > 0 then
			rows[#rows + 1] = { CharName(entry.char, entry.key), value }
			total = total + value
		end
	end
	table.sort(rows, function(a, b) return a[2] > b[2] end)
	return rows, total
end

local function GoldTooltip(owner)
	if not inv or not S:Get("bags", "goldTooltip") then return end
	ReadMoney()
	if not (GameTooltip:IsShown() and GameTooltip:GetOwner() == owner) then
		GameTooltip:SetOwner(owner, "ANCHOR_TOPRIGHT")
		GameTooltip:ClearLines()
		GameTooltip:AddLine(L.GOLD_TITLE)
	else
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(L.GOLD_TITLE)
	end
	local rows, total = M:GoldRows()
	for _, row in ipairs(rows) do GameTooltip:AddDoubleLine(row[1], Money(row[2]), 1, 1, 1, 1, 1, 1) end
	if #rows > 1 then GameTooltip:AddDoubleLine(L.COUNT_TOTAL, Money(total), 1, 0.82, 0, 1, 1, 1) end
	local junk, junkTotal = M:JunkRows()
	if #junk > 0 then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(L.JUNK_VALUE)
		for _, row in ipairs(junk) do GameTooltip:AddDoubleLine(row[1], Money(row[2]), 1, 1, 1, 1, 1, 1) end
		if #junk > 1 then GameTooltip:AddDoubleLine(L.COUNT_TOTAL, Money(junkTotal), 1, 0.82, 0, 1, 1, 1) end
	end
	if S:Get("bags", "goldStats") then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(L.GOLD_STATS)
		for _, line in ipairs(M:GoldStats()) do
			GameTooltip:AddDoubleLine(line[1], Change(line[2]), 1, 1, 1, 1, 1, 1)
		end
	end
	GameTooltip:Show()
end

local goldHooked = {}
local function HookGold(frame)
	if not frame or goldHooked[frame] then return end
	goldHooked[frame] = true
	local function Enter(self) GoldTooltip(self) end
	local function Leave() GameTooltip:Hide() end
	local targets = { frame }
	local name = frame:GetName()
	for _, part in ipairs({ "GoldButton", "SilverButton", "CopperButton" }) do
		targets[#targets + 1] = frame[part] or (name and _G[name .. part])
	end
	for _, target in ipairs(targets) do
		if target.HookScript then
			if target == frame and not frame:IsMouseEnabled() then frame:EnableMouse(true) end
			target:HookScript("OnEnter", Enter)
			target:HookScript("OnLeave", Leave)
		end
	end
end

local function HookGoldFrames()
	HookGold(ContainerFrameCombinedBags and ContainerFrameCombinedBags.MoneyFrame)
	HookGold(_G.ContainerFrame1MoneyFrame)
	HookGold(_G.ContainerFrame1 and _G.ContainerFrame1.MoneyFrame)
end

------------------------------------------------------------------------
-- Bag slots: item level on equipment, a glow on new items and Blizzard's junk coin on grey items
------------------------------------------------------------------------
local QUALITY_COLORS = BAG_ITEM_QUALITY_COLORS or ITEM_QUALITY_COLORS or {}
local NO_LEVEL = { INVTYPE_BAG = true, INVTYPE_TABARD = true, INVTYPE_BODY = true, INVTYPE_QUIVER = true, INVTYPE_AMMO = true }
local seen = {}      -- bag:slot:link of new items the mouse was over

local function ItemLevel(bag, slot, link)
	local _, _, quality, baseLevel, _, _, _, _, equipLoc, _, _, classID = GetItemInfo(link)
	if not quality then return nil end
	if not (classID == 2 or classID == 4) or not equipLoc or equipLoc == "" or NO_LEVEL[equipLoc] then return nil end
	local level
	if C_Item and C_Item.GetCurrentItemLevel and ItemLocation and ItemLocation.CreateFromBagAndSlot then
		local ok, value = pcall(function() return C_Item.GetCurrentItemLevel(ItemLocation:CreateFromBagAndSlot(bag, slot)) end)
		if ok then level = value end
	end
	if not level then
		local detailed = (C_Item and C_Item.GetDetailedItemLevelInfo) or GetDetailedItemLevelInfo
		if detailed then level = detailed(link) end
	end
	level = level or baseLevel
	if type(level) ~= "number" or S.IsSecret(level) or level <= 1 then return nil end
	return level, quality
end

local function IsNew(bag, slot, link)
	if seen[bag .. ":" .. slot .. ":" .. link] then return false end
	if C_NewItems and C_NewItems.IsNewItem then
		local ok, new = pcall(C_NewItems.IsNewItem, bag, slot)
		return ok and new and true or false
	end
	return knownReady and not known[link]
end

-- The little gold coin Blizzard shows on grey items while a merchant is open (atlas "bags-junkcoin",
-- in the top left corner like Blizzard's JunkIcon). Sundry shows it all the time, on exactly the items
-- the automatic sale would sell: grey, with a vendor price, not on the keep list.
local function JunkCoin(parent, button)
	local coin = parent:CreateTexture(nil, "OVERLAY", nil, 2)
	if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("bags-junkcoin") then
		coin:SetAtlas("bags-junkcoin", true)
	else
		coin:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon")
		coin:SetSize(13, 13)
	end
	local blizzard = button and button.JunkIcon
	if blizzard and blizzard.GetPoint and blizzard:GetNumPoints() > 0 then
		local point, _, relPoint, x, y = blizzard:GetPoint(1)
		coin:SetPoint(point, button, relPoint, x, y)
	else
		coin:SetPoint("TOPLEFT", button or parent, "TOPLEFT", 1, 0)
	end
	coin:Hide()
	return coin
end

local function IsJunkSlot(bag, slot)
	local loot = S.modules.loot
	return loot and loot.IsJunk and loot:IsJunk(bag, slot) or false
end

local function IsJunkLink(link)
	local loot = S.modules.loot
	return loot and loot.IsJunkLink and loot:IsJunkLink(link) or false
end

local function Overlay(button)
	if button.sundryOverlay then return button.sundryOverlay end
	local o = CreateFrame("Frame", nil, button)
	o:SetAllPoints()
	o:SetFrameLevel(button:GetFrameLevel() + 3)
	o.level = o:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
	o.level:SetPoint("TOPLEFT", 2, -2)
	o.glow = o:CreateTexture(nil, "OVERLAY")
	o.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
	o.glow:SetBlendMode("ADD")
	o.glow:SetVertexColor(1, 0.85, 0.2)
	o.glow:SetPoint("CENTER")
	local size = (button:GetWidth() or 37) * 1.8
	o.glow:SetSize(size, size)
	o.glow:Hide()
	o.coin = JunkCoin(o, button)
	button:HookScript("OnEnter", function(self)
		local data = self.sundryOverlay
		if data and data.key then
			seen[data.key] = true
			if data.link then known[data.link] = true end
			data.glow:Hide()
		end
	end)
	button.sundryOverlay = o
	return o
end

local function ButtonPlace(button)
	local slot = button:GetID()
	local bag = button.GetBagID and button:GetBagID()
	if bag == nil then
		local parent = button:GetParent()
		bag = parent and parent:GetID()
	end
	return bag, slot
end

-- Alt + left click marks an item as junk (or keeps a grey one), Alt + right click puts it on the restock
-- list (Loot.lua). Blizzard treats a click with Alt as a modified click, so the item is not used or sold.
local function HookBagClick(button)
	if button.sundryClick then return end
	button.sundryClick = true
	button:HookScript("OnClick", function(self, mouse)
		if not IsAltKeyDown() or IsShiftKeyDown() or IsControlKeyDown() or GetCursorInfo() then return end
		local bag, slot = ButtonPlace(self)
		local loot = S.modules.loot
		if bag and slot and slot > 0 and loot and loot.BagAltClick then loot:BagAltClick(bag, slot, mouse) end
	end)
end

M.ButtonPlace = ButtonPlace

local function ClearOverlay(o)
	o.level:SetText("")
	o.glow:Hide()
	o.coin:Hide()
end

local function UpdateButton(button)
	HookBagClick(button)
	local showLevel, showNew, showJunk = S:Get("bags", "itemLevel"), S:Get("bags", "newGlow"), S:Get("bags", "junkIcon")
	local o = button.sundryOverlay
	if not showLevel and not showNew and not showJunk then
		if o then ClearOverlay(o) end
		return
	end
	local bag, slot = ButtonPlace(button)
	local link = bag and slot and slot > 0 and SlotItem(bag, slot)
	if not link then
		if o then ClearOverlay(o) o.key, o.link = nil, nil end
		return
	end
	o = Overlay(button)
	o.key, o.link = bag .. ":" .. slot .. ":" .. link, link
	local junk = showJunk and IsJunkSlot(bag, slot) or false
	o.coin:SetShown(junk)
	local level, quality = nil, nil
	-- the coin takes the corner where the item level goes; the level of a grey item tells nothing anyway
	if showLevel and not junk then level, quality = ItemLevel(bag, slot, link) end
	if level then
		o.level:SetText(level)
		local c = QUALITY_COLORS[quality]
		if c then o.level:SetTextColor(c.r, c.g, c.b) else o.level:SetTextColor(1, 1, 1) end
	else
		o.level:SetText("")
	end
	o.glow:SetShown(showNew and IsNew(bag, slot, link) and true or false)
end

local function FrameButtons(frame)
	local list = {}
	if frame.EnumerateValidItems then
		for _, button in frame:EnumerateValidItems() do list[#list + 1] = button end
	elseif type(frame.Items) == "table" then
		for _, button in ipairs(frame.Items) do list[#list + 1] = button end
	elseif frame:GetName() then
		for i = 1, 40 do
			local button = _G[frame:GetName() .. "Item" .. i]
			if not button then break end
			list[#list + 1] = button
		end
	end
	return list
end

local function ContainerFrames()
	local list = {}
	if ContainerFrameCombinedBags then list[#list + 1] = ContainerFrameCombinedBags end
	for i = 1, 13 do
		local frame = _G["ContainerFrame" .. i]
		if frame then list[#list + 1] = frame end
	end
	return list
end

local function UpdateFrame(frame)
	if not frame or not frame:IsShown() then return end
	for _, button in ipairs(FrameButtons(frame)) do
		if button:IsShown() then UpdateButton(button) end
	end
end

-- Blizzard's own bank window while it is open: only the coin (item level and glow stay in the bags).
local function BankButtonPlace(button)
	if button.GetBankTabID and button.GetContainerSlotID then
		local ok, bag, slot = pcall(function() return button:GetBankTabID(), button:GetContainerSlotID() end)
		if ok then return bag, slot end
	end
	return ButtonPlace(button)
end

local function UpdateBankSlot(button)
	if not button or not button.GetID then return end
	local show = S:Get("bags", "junkIcon")
	if not show and not button.sundryCoin then return end
	local bag, slot = BankButtonPlace(button)
	local junk = show and bag and slot and slot > 0 and IsJunkSlot(bag, slot) or false
	if junk and not button.sundryCoin then button.sundryCoin = JunkCoin(button, button) end
	if button.sundryCoin then button.sundryCoin:SetShown(junk) end
end

local function UpdateBankFrame()
	if BankPanel and BankPanel.EnumerateValidItems and BankPanel:IsShown() then
		for _, button in BankPanel:EnumerateValidItems() do UpdateBankSlot(button) end
	end
	for i = 1, NUM_BANKGENERIC_SLOTS or 28 do
		local button = _G["BankFrameItem" .. i]
		if not button then break end
		if button:IsVisible() then UpdateBankSlot(button) end
	end
end

local function UpdateAllFrames()
	for _, frame in ipairs(ContainerFrames()) do UpdateFrame(frame) end
	UpdateBankFrame()
end

------------------------------------------------------------------------
-- Small buttons in the bag window, next to the close button: bank view, lists, history
------------------------------------------------------------------------
local TITLE_BUTTONS = {
	{ key = "sundryBank", setting = "bankButton", icon = "Interface\\Icons\\INV_Box_02",
		title = function() return L.BANK_VIEW end, text = function() return L.BANK_BUTTON_TT end,
		click = function() M:Toggle() end },
	{ key = "sundryLists", setting = "listsButton", icon = "Interface\\Icons\\INV_Scroll_03",
		title = function() return L.LISTS_BUTTON_TITLE end, text = function() return L.LISTS_BUTTON_TT end,
		click = function() if S.RestockUI then S.RestockUI:Toggle() end end },
	{ key = "sundryHistory", setting = "historyButton", icon = "Interface\\Icons\\INV_Misc_Book_09",
		title = function() return L.HISTORY_TITLE end, text = function() return L.HISTORY_BUTTON_TT end,
		click = function() if S.History then S.History:Toggle() end end },
}

local function TitleButton(frame, def)
	if frame[def.key] then return frame[def.key] end
	local close = frame.CloseButton or (frame:GetName() and _G[frame:GetName() .. "CloseButton"])
	local b = CreateFrame("Button", nil, frame)
	b:SetSize(18, 18)
	b:SetFrameLevel((close and close:GetFrameLevel() or frame:GetFrameLevel()) + 1)
	b:SetNormalTexture(def.icon)
	b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
	b:SetScript("OnClick", def.click)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip_SetTitle(GameTooltip, def.title())
		GameTooltip:AddLine(def.text(), 1, 1, 1, true)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", GameTooltip_Hide)
	frame[def.key] = b
	return b
end

-- the shown buttons in a row from the close button to the left, without gaps
local function ApplyBankButtons()
	for _, frame in ipairs({ ContainerFrameCombinedBags, _G.ContainerFrame1 }) do
		if frame then
			local close = frame.CloseButton or (frame:GetName() and _G[frame:GetName() .. "CloseButton"])
			local prev
			for _, def in ipairs(TITLE_BUTTONS) do
				if S:Get("bags", def.setting) then
					local b = TitleButton(frame, def)
					b:ClearAllPoints()
					if prev then
						b:SetPoint("RIGHT", prev, "LEFT", -2, 0)
					elseif close then
						b:SetPoint("RIGHT", close, "LEFT", -2, 0)
					else
						b:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -28, -4)
					end
					b:Show()
					prev = b
				elseif frame[def.key] then
					frame[def.key]:Hide()
				end
			end
		end
	end
end

------------------------------------------------------------------------
-- Reagents into the bank when it opens (optional, Shift pauses it)
------------------------------------------------------------------------
local function DepositReagents()
	if not S:Get("bags", "reagentDeposit") or IsShiftKeyDown() then return end
	if DepositReagentBank and (not IsReagentBankUnlocked or IsReagentBankUnlocked()) then
		DepositReagentBank()
		S.Print(L.REAGENTS_DEPOSITED_ALL)
		return
	end
	local bag = BagIndex.ReagentBag
	if not bag then return end
	local list = {}
	for slot = 1, NumSlots(bag) do
		if SlotItem(bag, slot) then list[#list + 1] = slot end
	end
	if #list == 0 then return end
	local i = 0
	local function Step()
		i = i + 1
		local slot = list[i]
		if not slot or not bankOpen then
			if i > 1 then S.Print(L.REAGENTS_DEPOSITED:format(i - 1)) end
			return
		end
		if SlotItem(bag, slot) then UseItem(bag, slot) end
		C_Timer.After(0.1, Step)
	end
	Step()
end

------------------------------------------------------------------------
-- Restock from the bank: when the bank opens, what the restock list is missing in the bags is taken from
-- the bank first (optional, Shift pauses it). The moves are planned once: part stacks are split onto an
-- own stack of the item in the bags or onto a free slot, whole stacks go over with a right click.
------------------------------------------------------------------------
local GetItemCount = C_Item and C_Item.GetItemCount or GetItemCount

local function SlotID(bag, slot)
	if C and C.GetContainerItemID then return C.GetContainerItemID(bag, slot) end
	return ItemID((SlotItem(bag, slot)))
end

local function PickupSlot(bag, slot)
	if C and C.PickupContainerItem then C.PickupContainerItem(bag, slot) else PickupContainerItem(bag, slot) end
end

local function SplitSlot(bag, slot, count)
	if C and C.SplitContainerItem then C.SplitContainerItem(bag, slot, count) else SplitContainerItem(bag, slot, count) end
end

-- A place in the bags for count more of the item: an own stack with room, else an empty slot.
local function BagTarget(id, count, taken)
	local maxStack = tonumber((select(8, GetItemInfo(id)))) or 1
	local empty
	for _, entry in ipairs(BagIDs()) do
		if entry.id ~= BagIndex.Keyring and entry.id ~= KEYRING_CONTAINER then
			for slot = 1, NumSlots(entry.id) do
				local key = entry.id .. ":" .. slot
				if not taken[key] then
					local link, have = SlotItem(entry.id, slot)
					if link and ItemID(link) == id and have + count <= maxStack then
						return entry.id, slot, key
					elseif not link and not empty then
						empty = { entry.id, slot, key }
					end
				end
			end
		end
	end
	if empty then return empty[1], empty[2], empty[3] end
end

local function RestockFromBank()
	if not S:Get("loot", "restock") or not S.db.loot.restockBank or IsShiftKeyDown() then return end
	local list = S.modules.loot and S.modules.loot:RestockList()
	if not list or not next(list) then return end
	local moves, taken, got = {}, {}, {}
	for id, want in pairs(list) do
		local need = want - (GetItemCount(id, false) or 0)
		if need > 0 then
			for _, entry in ipairs(BankIDs()) do
				for slot = 1, NumSlots(entry.id) do
					if need <= 0 then break end
					local link, count = SlotItem(entry.id, slot)
					if link and ItemID(link) == id then
						local take = math.min(count, need)
						local move = { bag = entry.id, slot = slot, id = id, count = take, whole = take == count }
						if not move.whole then
							local tb, ts, key = BagTarget(id, take, taken)
							if tb then
								taken[key] = true
								move.toBag, move.toSlot = tb, ts
							else
								move = nil
							end
						end
						if move then
							moves[#moves + 1] = move
							need = need - take
							got[id] = (got[id] or 0) + take
						end
					end
				end
			end
		end
	end
	S.Debug("bank restock: %d moves planned", #moves)
	if #moves == 0 then return end
	-- splits first: they use the planned slots before whole stacks fill free ones
	table.sort(moves, function(a, b) return (not a.whole) and b.whole end)
	local i = 0
	local function Step()
		i = i + 1
		local move = moves[i]
		if not move or not bankOpen then
			local parts = {}
			for id, count in pairs(got) do
				local _, link = GetItemInfo(id)
				parts[#parts + 1] = ("%dx %s"):format(count, link or id)
			end
			if i > 1 then S.Print(L.RESTOCK_FROM_BANK:format(table.concat(parts, ", "))) end
			return
		end
		if SlotID(move.bag, move.slot) == move.id and not GetCursorInfo() then
			S.Debug("bank restock: %d of item %d from %d:%d%s", move.count, move.id, move.bag, move.slot,
				move.whole and "" or (" to " .. move.toBag .. ":" .. move.toSlot))
			if move.whole then
				UseItem(move.bag, move.slot)
			else
				SplitSlot(move.bag, move.slot, move.count)
				PickupSlot(move.toBag, move.toSlot)
				if GetCursorInfo() then ClearCursor() end
			end
		end
		C_Timer.After(0.2, Step)
	end
	Step()
end

------------------------------------------------------------------------
-- Bank view: the saved bank of every character in a window built from Blizzard's own templates (frame with
-- portrait, item buttons, empty slot art, search box, tabs at the bottom, money frame), so it looks like
-- the bank window. Tabs: Bank, Bags, Warband (only where the client has one) and Gold. The search dims
-- what does not match, like Blizzard's, and names the other characters that have it.
------------------------------------------------------------------------
local COLUMNS, SIZE, GAP = 14, 37, 5
local TABS = { "bank", "bags", "warband", "gold" }

local function Icon(link)
	if GetItemInfoInstant and link then
		local _, _, _, _, icon = GetItemInfoInstant(link)
		if icon then return icon end
	end
	local id = ItemID(link)
	return id and GetItemIcon and GetItemIcon(id) or "Interface\\Icons\\INV_Misc_QuestionMark"
end

local function TryFrame(kind, name, parent, ...)
	for i = 1, select("#", ...) do
		local template = select(i, ...)
		local ok, frame = pcall(CreateFrame, kind, name, parent, template)
		if ok and frame then return frame, template end
	end
	return CreateFrame(kind, name, parent)
end

local function SlotArt(texture)
	if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("bags-item-slot64") then
		texture:SetAtlas("bags-item-slot64")
	else
		texture:SetTexture("Interface\\Buttons\\UI-EmptySlot-Disabled")
		texture:SetTexCoord(0.140625, 0.859375, 0.140625, 0.859375)
	end
end

local function ItemButton(parent)
	local ok, b = pcall(CreateFrame, "ItemButton", nil, parent)
	if not ok or not b then b = TryFrame("Button", nil, parent, "ItemButtonTemplate") end
	b:SetSize(SIZE, SIZE)
	local bg = b:CreateTexture(nil, "BACKGROUND", nil, -1)
	bg:SetAllPoints()
	SlotArt(bg)
	b.sundryBg = bg
	if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
	b:SetScript("OnEnter", function(self)
		if not self.link then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetHyperlink(self.link)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", GameTooltip_Hide)
	b:SetScript("OnClick", function(self)
		if self.link and HandleModifiedItemClick then HandleModifiedItemClick(self.link) end
	end)
	return b
end

local function SetItem(b, link, count, dim)
	b.link = link
	local icon = link and Icon(link) or nil
	if SetItemButtonTexture then SetItemButtonTexture(b, icon) elseif b.icon then b.icon:SetTexture(icon) end
	if SetItemButtonCount then SetItemButtonCount(b, link and count or 0) end
	local quality = link and select(3, GetItemInfo(link)) or nil
	if SetItemButtonQuality then
		pcall(SetItemButtonQuality, b, quality, link)
	elseif b.IconBorder then
		local c = quality and quality >= 2 and QUALITY_COLORS[quality]
		if c then b.IconBorder:SetVertexColor(c.r, c.g, c.b) b.IconBorder:Show() else b.IconBorder:Hide() end
	end
	if SetItemButtonDesaturated then SetItemButtonDesaturated(b, dim and true or false) end
	if not b.sundryCoin then b.sundryCoin = JunkCoin(b, b) end
	b.sundryCoin:SetShown(link and S:Get("bags", "junkIcon") and IsJunkLink(link) or false)
	b:SetAlpha(dim and 0.35 or 1)
	b:Show()
end

local function Title(f, text)
	if f.SetTitle then f:SetTitle(text) return end
	local fs = f.TitleText or (f.TitleContainer and f.TitleContainer.TitleText) or _G[f:GetName() .. "TitleText"]
	if fs then fs:SetText(text) end
end

local function Portrait(f)
	local tex = f.portrait or (f.PortraitContainer and f.PortraitContainer.portrait) or _G[f:GetName() .. "Portrait"]
	if not tex then return end
	if SetPortraitToTexture then
		SetPortraitToTexture(tex, "Interface\\Icons\\INV_Box_02")
	else
		tex:SetTexture("Interface\\Icons\\INV_Box_02")
	end
end

function M:CreateView()
	local f = TryFrame("Frame", "SundryBankFrame", UIParent, "ButtonFrameTemplate", "PortraitFrameTemplate", "BasicFrameTemplateWithInset")
	f:SetSize(COLUMNS * (SIZE + GAP) + 36, 520)
	f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 40, -110)
	-- a normal window like the bags and Blizzard's panels: a click brings it to the front
	f:SetFrameStrata("MEDIUM")
	f:SetToplevel(true)
	f:SetMovable(true)
	f:SetClampedToScreen(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", f.StopMovingOrSizing)
	Portrait(f)
	tinsert(UISpecialFrames, "SundryBankFrame")
	local area = f.Inset or f

	-- character: Blizzard's page arrows next to the portrait
	local function Arrow(dir, delta)
		local b = CreateFrame("Button", nil, f)
		b:SetSize(26, 26)
		b:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. dir .. "Page-Up")
		b:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. dir .. "Page-Down")
		b:SetDisabledTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. dir .. "Page-Disabled")
		b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
		b:SetScript("OnClick", function() M:Step(delta) end)
		return b
	end
	f.prev = Arrow("Prev", -1)
	f.prev:SetPoint("TOPLEFT", 64, -28)
	f.next = Arrow("Next", 1)
	f.next:SetPoint("LEFT", f.prev, "RIGHT", 0, 0)
	f.info = f:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	f.info:SetPoint("LEFT", f.next, "RIGHT", 6, 0)
	f.info:SetJustifyH("LEFT")

	local search = TryFrame("EditBox", nil, f, "SearchBoxTemplate", "InputBoxTemplate")
	search:SetSize(160, 20)
	search:SetPoint("TOPRIGHT", -14, -32)
	search:SetAutoFocus(false)
	search:HookScript("OnTextChanged", function(self)
		M.query = strtrim(self:GetText() or ""):lower()
		M:Refresh()
	end)
	search:HookScript("OnEscapePressed", function(self) self:ClearFocus() end)
	search:HookScript("OnEnterPressed", function(self) self:ClearFocus() end)
	if search.Instructions then search.Instructions:SetText(L.SEARCH_ALL) end
	f.search = search
	f.info:SetPoint("RIGHT", search, "LEFT", -10, 0)

	-- the other characters that have what the search finds
	f.found = f:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	f.found:SetJustifyH("LEFT")

	local scroll = CreateFrame("ScrollFrame", "SundryBankScroll", area, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", area, "TOPLEFT", 6, -6)
	scroll:SetPoint("BOTTOMRIGHT", area, "BOTTOMRIGHT", -26, 6)
	local content = CreateFrame("Frame", nil, scroll)
	content:SetSize(COLUMNS * (SIZE + GAP), 10)
	scroll:SetScrollChild(content)
	f.scroll, f.content = scroll, content
	f.buttons, f.texts = {}, {}
	if not f.Inset then
		scroll:ClearAllPoints()
		scroll:SetPoint("TOPLEFT", 12, -64)
		scroll:SetPoint("BOTTOMRIGHT", -30, 34)
	end
	f.found:SetPoint("BOTTOMLEFT", scroll, "TOPLEFT", 0, 4)

	-- money of the shown character, bottom left like in the bags
	local money = TryFrame("Frame", "SundryBankMoneyFrame", f, "SmallMoneyFrameTemplate")
	money:SetPoint("BOTTOMLEFT", 16, 8)
	if MoneyFrame_SetType then pcall(MoneyFrame_SetType, money, "STATIC") end
	f.money = money

	local forget = TryFrame("Button", nil, f, "UIPanelButtonTemplate")
	forget:SetSize(100, 22)
	forget:SetPoint("BOTTOMRIGHT", -6, 4)
	forget:SetText(L.FORGET_BTN)
	forget:SetScript("OnClick", function()
		local entry = M.chars and M.chars[M.charIndex]
		if entry and entry.char ~= me then
			StaticPopup_Show("SUNDRY_FORGET_CHAR", entry.char.name or entry.key, nil, entry.key)
		end
	end)
	forget:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(L.FORGET_TT, 1, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	forget:SetScript("OnLeave", GameTooltip_Hide)
	f.forget = forget

	-- tabs below the window, like the bank's
	f.Tabs, f.tabOf = {}, {}
	local last
	for i, tab in ipairs(TABS) do
		local b, template = TryFrame("Button", "SundryBankFrameTab" .. i, f, "PanelTabButtonTemplate", "CharacterFrameTabButtonTemplate", "UIPanelButtonTemplate")
		b:SetID(i)
		b:SetText(L["TAB_" .. tab:upper()])
		if template == "UIPanelButtonTemplate" then b:SetSize(90, 22) end
		if PanelTemplates_TabResize and template ~= "UIPanelButtonTemplate" then pcall(PanelTemplates_TabResize, b, 0) end
		f.tabGap = template == "CharacterFrameTabButtonTemplate" and -15 or 3
		if last then
			b:SetPoint("LEFT", last, "RIGHT", f.tabGap, 0)
		else
			b:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 12, 2)
		end
		b:SetScript("OnClick", function()
			M.tab = tab
			M:Refresh()
		end)
		f.Tabs[i], f.tabOf[tab] = b, i
		last = b
	end
	f.numTabs = #TABS
	if PanelTemplates_SetNumTabs then pcall(PanelTemplates_SetNumTabs, f, #TABS) end

	f:SetScript("OnShow", function() M:Refresh() end)
	f:Hide()
	self.view = f
	return f
end

-- Pools of item buttons and text lines in the scroll area
local used = { buttons = 0, texts = 0 }
local function NextButton(f)
	used.buttons = used.buttons + 1
	local b = f.buttons[used.buttons]
	if not b then
		b = ItemButton(f.content)
		f.buttons[used.buttons] = b
	end
	b:ClearAllPoints()
	return b
end
local function NextText(f, font)
	used.texts = used.texts + 1
	local t = f.texts[used.texts]
	if not t then
		t = f.content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		t:SetJustifyH("LEFT")
		f.texts[used.texts] = t
	end
	t:SetFontObject(font or "GameFontHighlight")
	t:ClearAllPoints()
	t:SetTextColor(1, 1, 1)
	t:Show()
	return t
end

local function When(stamp)
	return stamp and date(L.DATE_FORMAT, stamp) or nil
end

local function Matches(link, query)
	if query == "" then return true end
	local name = ItemName(link)
	return name and name:lower():find(query, 1, true) and true or false
end

-- The containers slot by slot (empty slots too), each starting on a new row; returns the new y.
local function Containers(f, y, layout, query)
	for n, bag in ipairs(layout or {}) do
		if n > 1 then y = y - 8 end
		for slot = 1, bag.size do
			local item = bag.slots[slot]
			local b = NextButton(f)
			local col, row = (slot - 1) % COLUMNS, math.floor((slot - 1) / COLUMNS)
			b:SetPoint("TOPLEFT", col * (SIZE + GAP), y - row * (SIZE + GAP))
			SetItem(b, item and item[1], item and item[2], item and not Matches(item[1], query))
		end
		y = y - math.ceil(bag.size / COLUMNS) * (SIZE + GAP)
	end
	return y
end

local function Line(f, y, left, right)
	local t = NextText(f)
	t:SetPoint("TOPLEFT", 4, y)
	t:SetText(left)
	if right then
		local r = NextText(f)
		r:SetPoint("TOPRIGHT", f.content, "TOPRIGHT", -4, y)
		r:SetJustifyH("RIGHT")
		r:SetText(right)
	end
	return y - 20
end

-- Other characters (and the warband bank) that have something matching the search
local function FoundElsewhere(query, shown)
	local parts = {}
	for _, entry in ipairs(Characters()) do
		if entry.char ~= shown then
			local count = 0
			for _, place in ipairs({ "bags", "bank" }) do
				for _, item in ipairs(entry.char[place] or {}) do
					if Matches(item[1], query) then count = count + (item[2] or 1) end
				end
			end
			if count > 0 then parts[#parts + 1] = ("%s (%d)"):format(CharName(entry.char, entry.key), count) end
		end
	end
	local count = 0
	for _, item in ipairs(inv.warband and inv.warband.items or {}) do
		if Matches(item[1], query) then count = count + (item[2] or 1) end
	end
	if count > 0 then parts[#parts + 1] = ("%s (%d)"):format(L.WARBAND, count) end
	return parts
end

function M:Refresh()
	local f = self.view
	if not f or not f:IsShown() or not inv then return end
	used.buttons, used.texts = 0, 0
	self.chars = Characters()
	if not self.charIndex or not self.chars[self.charIndex] then
		self.charIndex = 1
		for i, entry in ipairs(self.chars) do
			if entry.char == me then self.charIndex = i end
		end
	end
	local entry = self.chars[self.charIndex]
	local char = entry and entry.char or {}
	local hasWarband = inv.warband and inv.warband.layout and true or false
	if self.tab == "warband" and not hasWarband then self.tab = nil end
	self.tab = self.tab or "bank"

	Title(f, (self.tab == "warband" and L.WARBAND or L.TAB_BANK) .. " - " .. (entry and CharName(char, entry.key) or ""))
	f.prev:SetEnabled(#self.chars > 1)
	f.next:SetEnabled(#self.chars > 1)
	f.forget:SetEnabled(entry and char ~= me or false)
	-- the warband tab only where the client has a warband bank
	f.Tabs[f.tabOf.warband]:SetShown(hasWarband)
	f.Tabs[f.tabOf.gold]:ClearAllPoints()
	f.Tabs[f.tabOf.gold]:SetPoint("LEFT", f.Tabs[hasWarband and f.tabOf.warband or f.tabOf.bags], "RIGHT", f.tabGap or 3, 0)
	if PanelTemplates_SetTab then
		pcall(PanelTemplates_SetTab, f, f.tabOf[self.tab])
	else
		for tab, i in pairs(f.tabOf) do
			if tab == self.tab then f.Tabs[i]:LockHighlight() else f.Tabs[i]:UnlockHighlight() end
		end
	end
	if MoneyFrame_Update then
		pcall(MoneyFrame_Update, f.money, self.tab == "warband" and (inv.warband.money or 0) or (char.money or 0))
	end

	local query = self.query or ""
	if #query < 2 then query = "" end
	local elsewhere = query ~= "" and FoundElsewhere(query, char) or {}
	f.found:SetText(#elsewhere > 0 and L.FOUND_ALSO:format(table.concat(elsewhere, ", ")) or "")

	local y = 0
	if self.tab == "bank" then
		if char.bankLayout then
			f.info:SetText(L.BANK_STATE:format(When(char.bankTime)))
			y = Containers(f, y, char.bankLayout, query)
		else
			f.info:SetText(L.BANK_NEVER)
		end
	elseif self.tab == "bags" then
		f.info:SetText(char.bagsTime and L.BAGS_STATE:format(When(char.bagsTime)) or "")
		y = Containers(f, y, char.bagsLayout, query)
	elseif self.tab == "warband" then
		f.info:SetText(L.BANK_STATE:format(When(inv.warband.time) or "?"))
		y = Containers(f, y, inv.warband.layout, query)
	else
		ReadMoney()
		local rows, total = self:GoldRows()
		f.info:SetText(L.GOLD_TITLE)
		for _, row in ipairs(rows) do y = Line(f, y, row[1], Money(row[2])) end
		if #rows > 1 then
			y = y - 4
			y = Line(f, y, "|cffffd100" .. L.COUNT_TOTAL .. "|r", Money(total))
		end
		local junk, junkTotal = self:JunkRows()
		if #junk > 0 then
			y = y - 12
			y = Line(f, y, "|cffffd100" .. L.JUNK_VALUE .. "|r", "")
			for _, row in ipairs(junk) do y = Line(f, y, row[1], Money(row[2])) end
			if #junk > 1 then
				y = y - 4
				y = Line(f, y, "|cffffd100" .. L.COUNT_TOTAL .. "|r", Money(junkTotal))
			end
		end
		if S:Get("bags", "goldStats") then
			y = y - 12
			y = Line(f, y, "|cffffd100" .. L.GOLD_STATS .. "|r", "")
			for _, line in ipairs(self:GoldStats()) do y = Line(f, y, line[1], Change(line[2])) end
		end
	end
	for i = used.buttons + 1, #f.buttons do f.buttons[i]:Hide() end
	for i = used.texts + 1, #f.texts do f.texts[i]:Hide() end
	f.content:SetHeight(math.max(-y, 10))
end

function M:Step(delta)
	if not self.chars or #self.chars == 0 then return end
	self.charIndex = ((self.charIndex or 1) - 1 + delta) % #self.chars + 1
	self:Refresh()
end

function M:Toggle(query)
	if not inv then return end
	local f = self.view or self:CreateView()
	if query and query ~= "" then
		f:Show()
		f.search:SetText(query)
		return
	end
	f:SetShown(not f:IsShown())
end

StaticPopupDialogs["SUNDRY_FORGET_CHAR"] = {
	text = L.FORGET_CONFIRM,
	button1 = YES,
	button2 = NO,
	OnAccept = function(_, key)
		if key and inv and inv.chars[key] and inv.chars[key] ~= me then
			inv.chars[key] = nil
			M.charIndex = nil
			Changed()
		end
	end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	preferredIndex = 3,
}

------------------------------------------------------------------------
function M:Init()
	S.root.inventory = S.root.inventory or {}
	inv = S.root.inventory
	inv.chars = inv.chars or {}
	local key = S.CharKey()
	me = inv.chars[key] or {}
	inv.chars[key] = me
	me.name, me.realm = UnitName("player"), GetRealmName()
	me.class = select(2, UnitClass("player"))

	ScanBags()
	ScanMoney()
	ScanEquipped()
	S:On("PLAYER_EQUIPMENT_CHANGED", function() Queue("equipped", ScanEquipped) end)
	S:On("MAIL_INBOX_UPDATE", function() Queue("mail", ScanMail) end)
	S:On("BAG_UPDATE_DELAYED", function()
		Queue("bags", ScanBags)
		if bankOpen then Queue("bank", ScanBank) end
		Queue("slots", UpdateAllFrames, 0.05)
	end)
	S:On("BANKFRAME_OPENED", function()
		bankOpen = true
		Queue("bank", ScanBank)
		ScanMoney()
		C_Timer.After(0.3, DepositReagents)
		C_Timer.After(0.6, RestockFromBank)
	end)
	S:On("BANKFRAME_CLOSED", function() bankOpen = nil end)
	for _, event in ipairs({ "PLAYERBANKSLOTS_CHANGED", "PLAYERREAGENTBANKSLOTS_CHANGED", "PLAYERBANKBAGSLOTS_CHANGED", "PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED" }) do
		S:On(event, function() if bankOpen then Queue("bank", ScanBank) end end)
	end
	S:On("PLAYER_MONEY", ScanMoney)
	S:On("ACCOUNT_MONEY", ScanMoney)
	-- item levels of items whose data was not there yet
	S:On("GET_ITEM_INFO_RECEIVED", function() Queue("slots", UpdateAllFrames, 0.2) end)

	if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data)
			AddCounts(tt, data and data.id)
		end)
	else
		for _, tt in ipairs({ GameTooltip, ItemRefTooltip }) do
			if tt then
				tt:HookScript("OnTooltipSetItem", function(self)
					if self.sundryCounted then return end
					self.sundryCounted = true
					local _, link = self:GetItem()
					AddCounts(self, ItemID(link))
				end)
				tt:HookScript("OnTooltipCleared", function(self) self.sundryCounted = nil end)
			end
		end
	end

	for _, frame in ipairs(ContainerFrames()) do
		if type(frame.UpdateItems) == "function" then hooksecurefunc(frame, "UpdateItems", UpdateFrame) end
		frame:HookScript("OnShow", function(self) C_Timer.After(0, function() UpdateFrame(self) end) end)
	end
	S.Hook("ContainerFrame_Update", UpdateFrame)
	S.Hook("BankFrameItemButton_Update", UpdateBankSlot)
	if BankPanel then
		S.Hook(BankPanel, "RefreshAllItemsForSelectedTab", UpdateBankFrame)
		S.Hook(BankPanel, "GenerateItemSlotsForSelectedTab", UpdateBankFrame)
	end
	HookGoldFrames()
end

function M:Apply()
	ApplyBankButtons()
	UpdateAllFrames()
end
S:AlsoApply("bags", function() M:Apply() end)
