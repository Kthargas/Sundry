local ADDON, S = ...

-- Self test (/sundry test): checks what Sundry needs from this client (functions, frames, templates, art),
-- looks at the bags, lists, windows and settings without changing anything, and adds the trace of
-- Sundry's last actions and any Lua errors Sundry caused. The result opens in a window to copy and is also
-- kept in SundryDB.selftest (WTF\Account\<account>\SavedVariables\Sundry.lua).
-- Texts are English only: the log is meant to be sent to the author.

local C = C_Container
local GetItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
local GetItemCount = C_Item and C_Item.GetItemCount or GetItemCount

local lines, counts

local function Add(status, text)
	lines[#lines + 1] = ("[%s] %s"):format(status, text)
	counts[status] = (counts[status] or 0) + 1
end
local function OK(text) Add("OK", text) end
local function WARN(text) Add("WARN", text) end
local function FAIL(text) Add("FAIL", text) end
local function INFO(text) Add("INFO", text) end
local function Section(title)
	lines[#lines + 1] = ""
	lines[#lines + 1] = "== " .. title .. " =="
end

local function Try(name, fn)
	local ok, err = pcall(fn)
	if not ok then FAIL(name .. ": Lua error: " .. tostring(err)) end
end

local function Resolve(path)
	local value = _G
	for part in path:gmatch("[^%.]+") do
		if type(value) ~= "table" then return nil end
		value = value[part]
	end
	return value
end

local function Plain(link)
	if type(link) ~= "string" then return tostring(link) end
	return (link:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", ""))
end

------------------------------------------------------------------------
-- Lua errors that mention Sundry, collected from the start (only while the trace is on)
------------------------------------------------------------------------
S.errors = {}
local function CatchErrors()
	if S.errorsHooked or not seterrorhandler or not geterrorhandler then return end
	S.errorsHooked = true
	local old = geterrorhandler()
	seterrorhandler(function(msg, ...)
		local text = tostring(msg)
		if text:find("Sundry", 1, true) and #S.errors < 50 then
			local stack = debugstack and debugstack(2, 6, 0) or ""
			S.errors[#S.errors + 1] = date("%H:%M:%S") .. "  " .. text .. "\n" .. stack
		end
		if old then return old(msg, ...) end
	end)
end
S:On("PLAYER_LOGIN", function() if S.debugOn then CatchErrors() end end)

------------------------------------------------------------------------
-- The checks
------------------------------------------------------------------------
local API = {
	-- name, needed by
	{ "C_Container.GetContainerItemInfo", "bags, junk, coin" },
	{ "C_Container.GetContainerNumSlots", "bags" },
	{ "C_Container.UseContainerItem", "junk sale, history" },
	{ "C_Container.PickupContainerItem", "junk sorting, bank restock" },
	{ "C_Container.SplitContainerItem", "bank restock" },
	{ "C_Container.SortBags", "junk sorting (hook)" },
	{ "C_Container.GetSortBagsRightToLeft", "junk sorting (direction without grey items)" },
	{ "C_Container.GetBackpackAutosortDisabled", "junk sorting (ignored bags)" },
	{ "C_Container.GetBagSlotFlag", "junk sorting (ignored bags)" },
	{ "C_Container.GetContainerNumFreeSlots", "junk sorting (profession bags)" },
	{ "C_Item.GetItemInfo", "everything with items" },
	{ "C_Item.GetItemCount", "restock" },
	{ "C_Item.RequestLoadItemDataByID", "list window names" },
	{ "GetCursorInfo", "drag and drop" },
	{ "GetMerchantItemID", "restock, drag from merchant" },
	{ "GetMerchantItemLink", "history" },
	{ "GetMerchantItemMaxStack", "restock" },
	{ "BuyMerchantItem", "restock, history" },
	{ "RepairAllItems", "repair, history" },
	{ "GetInventoryItemDurability", "durability" },
	{ "PaperDollItemSlotButton_Update", "durability on the slots (hook)" },
	{ "GetTradePlayerItemLink", "trade report" },
	{ "GetTradeTargetItemLink", "trade report" },
	{ "GetPlayerTradeMoney", "trade report" },
	{ "GetTargetTradeMoney", "trade report" },
	{ "ERR_TRADE_COMPLETE", "trade report" },
	{ "TakeInboxItem", "history (mail)" },
	{ "TakeInboxMoney", "history (mail)" },
	{ "AutoLootMailItem", "history (mail)" },
	{ "SendMail", "history (mail)" },
	{ "GetInboxItemLink", "history (mail)" },
	{ "GetSendMailItemLink", "history (mail)" },
	{ "C_FriendList.GetNumFriends", "mail recipients" },
	{ "C_FriendList.GetFriendInfoByIndex", "mail recipients" },
	{ "MenuUtil.CreateContextMenu", "menus (or the old drop down menus)" },
	{ "UIDropDownMenu_Initialize", "menus (fallback)" },
	{ "ChatFrame_AddMessageEventFilter", "keyword alert, spam filter" },
	{ "ChatFrameUtil.AddMessageEventFilter", "keyword alert (newer clients)" },
	{ "FlashClientIcon", "keyword alert blink" },
	{ "ChatEdit_InsertLink", "shift click into the list window" },
	{ "CreateSettingsButtonInitializer", "buttons on the options pages" },
	{ "CreateScrollBoxListLinearView", "list, history and keyword windows" },
	{ "ScrollUtil.InitScrollBoxListWithScrollBar", "list, history and keyword windows" },
	{ "PanelTemplates_SetTab", "window tabs" },
	{ "SetItemButtonTexture", "item buttons" },
	{ "SOUNDKIT.TELL_MESSAGE", "keyword alert sound" },
}

local TEMPLATES = {
	{ "Frame", "ButtonFrameTemplate" }, { "Button", "PanelTabButtonTemplate" }, { "Frame", "WowScrollBoxList" },
	{ "EventFrame", "MinimalScrollBar" }, { "EditBox", "InputBoxTemplate" }, { "EditBox", "SearchBoxTemplate" },
	{ "CheckButton", "UICheckButtonTemplate" }, { "Button", "UIPanelButtonTemplate" }, { "ItemButton", nil },
}

local FRAMES = {
	"ContainerFrameCombinedBags", "ContainerFrame1", "BankFrame", "BankFrameItem1", "BankPanel", "MerchantFrame",
	"SendMailNameEditBox", "SendMailSubjectEditBox", "InboxFrame", "CharacterHeadSlot", "CharacterMainHandSlot",
	"GameTooltip", "UIErrorsFrame",
}

local function Environment()
	Section("Client")
	local version, build, date_, toc = GetBuildInfo()
	INFO(("Client %s (%s, %s), interface %s, locale %s"):format(tostring(version), tostring(build), tostring(date_), tostring(toc), GetLocale()))
	INFO(("Sundry %s, profile %s, trace %s"):format(tostring(S.version), tostring(S.Kit and S.Kit.Active and S.Kit.Active()), S.debugOn and "on" or "off"))
	local mods = {}
	for _, name in ipairs(S.order) do
		if S.db.modules[name] ~= nil then mods[#mods + 1] = name .. "=" .. (S.db.modules[name] and "on" or "off") end
	end
	INFO("Modules: " .. table.concat(mods, ", "))
	local get = C_AddOns and C_AddOns.GetNumAddOns
	if get then
		local loaded = {}
		for i = 1, get() do
			local name = C_AddOns.GetAddOnInfo(i)
			if name and C_AddOns.IsAddOnLoaded(i) and name ~= ADDON then loaded[#loaded + 1] = name end
		end
		INFO("Other addons loaded: " .. (#loaded > 0 and table.concat(loaded, ", ") or "none"))
	end
	INFO(("In combat: %s"):format(tostring(InCombatLockdown())))
end

local function Apis()
	Section("Game functions")
	local missing = {}
	for _, entry in ipairs(API) do
		if Resolve(entry[1]) == nil then missing[#missing + 1] = entry[1] .. " (" .. entry[2] .. ")" end
	end
	if #missing == 0 then
		OK(("all %d functions and values there"):format(#API))
	else
		OK(("%d of %d there"):format(#API - #missing, #API))
		for _, text in ipairs(missing) do WARN("missing: " .. text) end
	end

	Section("Templates and art")
	local parent = CreateFrame("Frame")
	parent:Hide()
	for _, entry in ipairs(TEMPLATES) do
		local ok, frame = pcall(CreateFrame, entry[1], nil, parent, entry[2])
		if ok and frame then OK(("%s %s"):format(entry[1], entry[2] or "")) else WARN(("%s %s: %s"):format(entry[1], entry[2] or "", tostring(frame))) end
	end
	for _, atlas in ipairs({ "bags-junkcoin", "bags-item-slot64", "Options_HorizontalDivider" }) do
		local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas)
		if info then OK(("atlas %s (%dx%d)"):format(atlas, info.width or 0, info.height or 0)) else WARN("atlas missing: " .. atlas .. " (a fallback texture is used)") end
	end

	Section("Blizzard frames")
	local there, gone = {}, {}
	for _, name in ipairs(FRAMES) do
		if _G[name] then there[#there + 1] = name else gone[#gone + 1] = name end
	end
	OK("there: " .. table.concat(there, ", "))
	if #gone > 0 then INFO("not there (now): " .. table.concat(gone, ", ")) end
end

local function Bags()
	Section("Bags and junk")
	local loot = S.modules.loot
	local junk, items, slots = 0, 0, 0
	local junkList = {}
	for bag = 0, NUM_BAG_SLOTS or 4 do
		local n = C.GetContainerNumSlots(bag) or 0
		slots = slots + n
		for slot = 1, n do
			local info = C.GetContainerItemInfo(bag, slot)
			if info then
				items = items + 1
				if loot:IsJunk(bag, slot) then
					junk = junk + 1
					junkList[#junkList + 1] = ("%d:%d %s (q%s)"):format(bag, slot, Plain(info.hyperlink), tostring(info.quality))
				end
			end
		end
	end
	local marked, kept = 0, 0
	for _ in pairs(S.db.loot.junkMark) do marked = marked + 1 end
	for _ in pairs(S.db.loot.junkKeep) do kept = kept + 1 end
	INFO(("%d slots, %d items, %d junk now; junk list %d items, keep list %d items"):format(slots, items, junk, marked, kept))
	for _, text in ipairs(junkList) do INFO("junk: " .. text) end
	INFO(("settings: coin=%s, sort junk=%s, sell junk=%s, fill from top=%s"):format(tostring(S:Get("bags", "junkIcon")),
		tostring(S:Get("bags", "sortJunk")), tostring(S:Get("loot", "sellJunk")), tostring(S:Get("bags", "fillTop"))))

	-- the bag window: is every button hooked, does the coin match the rule, does the button show its slot?
	local frames = { ContainerFrameCombinedBags }
	for i = 1, 13 do frames[#frames + 1] = _G["ContainerFrame" .. i] end
	local shown, hooked, coinOK, coinBad, placeBad = 0, 0, 0, {}, {}
	local place = S.modules.inventory and S.modules.inventory.ButtonPlace
	for _, frame in ipairs(frames) do
		if frame and frame:IsShown() then
			local buttons = {}
			if frame.EnumerateValidItems then
				for _, b in frame:EnumerateValidItems() do buttons[#buttons + 1] = b end
			elseif type(frame.Items) == "table" then
				for _, b in ipairs(frame.Items) do buttons[#buttons + 1] = b end
			end
			for _, b in ipairs(buttons) do
				if b:IsShown() then
					shown = shown + 1
					if b.sundryClick then hooked = hooked + 1 end
					local bag, slot
					if place then bag, slot = place(b) end
					if bag and slot and slot > 0 then
						local info = C.GetContainerItemInfo(bag, slot)
						local want = S:Get("bags", "junkIcon") and info and loot:IsJunk(bag, slot) or false
						local has = b.sundryOverlay and b.sundryOverlay.coin and b.sundryOverlay.coin:IsShown() or false
						if want == has then coinOK = coinOK + 1 else coinBad[#coinBad + 1] = ("%d:%d want %s, shows %s"):format(bag, slot, tostring(want), tostring(has)) end
						local icon = b.icon or b.Icon or (b.GetName and b:GetName() and _G[b:GetName() .. "IconTexture"])
						if info and icon and icon.GetTexture and info.iconFileID and icon:GetTexture() ~= info.iconFileID then
							placeBad[#placeBad + 1] = ("%d:%d button icon %s, slot icon %s"):format(bag, slot, tostring(icon:GetTexture()), tostring(info.iconFileID))
						end
					else
						placeBad[#placeBad + 1] = "button without bag/slot: " .. tostring(b:GetName())
					end
				end
			end
		end
	end
	if shown == 0 then
		WARN("bag window closed: open the bags before /sundry test to check the coin and the Alt clicks")
	else
		if hooked == shown then OK(("Alt click hooked on all %d buttons"):format(shown)) else FAIL(("Alt click hooked on %d of %d buttons"):format(hooked, shown)) end
		if #coinBad == 0 then OK(("coin right on all %d buttons"):format(coinOK)) else FAIL(("coin wrong on %d buttons"):format(#coinBad)) end
		for i = 1, math.min(#coinBad, 15) do INFO("coin: " .. coinBad[i]) end
		if #placeBad == 0 then OK("every button maps to its bag slot") else FAIL(("%d buttons map to the wrong slot"):format(#placeBad)) end
		for i = 1, math.min(#placeBad, 15) do INFO("slot: " .. placeBad[i]) end
	end

	Section("Junk sorting (dry run, nothing is moved)")
	local plan = S.modules.bags and S.modules.bags.PlanJunkSort
	if not plan then FAIL("PlanJunkSort missing") return end
	local moves, info = plan()
	INFO(("%d sort slots, junk list items in bags %s, reversed %s (from %s), first grey at %s"):format(info.slots or 0,
		tostring(info.junk), tostring(info.reversed), tostring(info.how), tostring(info.firstGrey)))
	for bag = 1, NUM_BAG_SLOTS or 4 do
		if S.modules.bags.SpecialBag and S.modules.bags.SpecialBag(bag) then INFO(("bag %d is a profession bag, left out"):format(bag)) end
	end
	if C.GetSortBagsRightToLeft then INFO("Blizzard sort right to left: " .. tostring(C.GetSortBagsRightToLeft())) end
	if C.GetBackpackAutosortDisabled then INFO("backpack ignored by sort: " .. tostring(C.GetBackpackAutosortDisabled())) end
	INFO(("%d moves would be made"):format(#moves))
	for i = 1, math.min(#moves, 20) do
		local m = moves[i]
		INFO(("move %d:%d -> %d:%d"):format(m[1].bag, m[1].slot, m[2].bag, m[2].slot))
	end
end

local function Restock()
	Section("Restock")
	local list = S.modules.loot:RestockList()
	local n = 0
	for id, want in pairs(list) do
		n = n + 1
		local name = GetItemInfo(id)
		local bags = GetItemCount(id, false) or 0
		local all = GetItemCount(id, true) or 0
		INFO(("%s (%d): want %d, bags %d, with bank %d"):format(tostring(name), id, want, bags, all))
	end
	INFO(("%d items; restock=%s, from bank=%s, warn at %s %%"):format(n, tostring(S:Get("loot", "restock")),
		tostring(S.db.loot.restockBank), tostring(S.db.loot.restockWarn)))
	local others = 0
	for _, char in pairs(S.root.chars or {}) do
		if char ~= S.char and type(char.restock) == "table" and next(char.restock) then others = others + 1 end
	end
	INFO(("%d other characters have a restock list"):format(others))
end

local function Windows()
	Section("Windows (opened and closed again)")
	Try("list window", function()
		local ui = S.RestockUI
		for _, tab in ipairs({ "restock", "junk", "keep" }) do
			ui:Show(tab)
			if not (ui.frame and ui.frame:IsShown()) then error("not shown on tab " .. tab) end
		end
		ui.frame:Hide()
		ui.tab = "restock"
		OK("list window: all three tabs")
	end)
	Try("history window", function()
		S.History:Show()
		if not S.History.frame:IsShown() then error("not shown") end
		S.History.frame:Hide()
		OK("history window")
	end)
	Try("keyword window", function()
		S.modules.chat:ShowKeywords()
		if not S.modules.chat.keywords:IsShown() then error("not shown") end
		S.modules.chat.keywords:Hide()
		OK("keyword window")
	end)
	Try("options", function()
		local o = S.modules.options
		if o and o.category then OK("options registered (" .. #o.settings .. " settings)") else WARN("options not registered") end
	end)
end

local function History()
	Section("History")
	local list = S.root.history or {}
	local kinds = {}
	for _, e in ipairs(list) do kinds[e.k] = (kinds[e.k] or 0) + 1 end
	local parts = {}
	for k, v in pairs(kinds) do parts[#parts + 1] = k .. "=" .. v end
	INFO(("%d entries (%s); history=%s, trade report=%s"):format(#list, table.concat(parts, ", "),
		tostring(S:Get("loot", "history")), tostring(S:Get("loot", "tradeReport"))))
	for i = math.max(#list - 9, 1), #list do
		local e = list[i]
		INFO(("%s %s %s %s, %d items, %d copper"):format(date("%d.%m. %H:%M", e.t), tostring(e.c), e.k, tostring(e.w), #(e.i or {}), e.m or 0))
	end
end

local function Chat()
	Section("Chat")
	local chat = S.modules.chat
	INFO(("keyword alert=%s, own name=%s, sound=%s, %d words; spam repeat=%s, gold=%s"):format(
		tostring(S:Get("chat", "keywordAlert")), tostring(S.db.chat.alertName), tostring(S.db.chat.alertSound),
		#S.db.chat.keywords, tostring(S:Get("chat", "spamFilter")), tostring(S:Get("chat", "spamGold"))))
	Try("highlight", function()
		local found, text = chat.Highlight("LFM Kloster heal |cffffffff|Hitem:6948::|h[Kloster]|h|r", { "kloster" })
		if found and text:find("|Hitem:6948::|h[Kloster]|h", 1, true) then OK("keywords coloured, links untouched") else FAIL("highlight result: " .. tostring(text)) end
	end)
end

local function Mail()
	Section("Mail")
	local auto = S.modules.auto
	Try("recipients", function()
		local own, recent, friends = auto.Recipients()
		INFO(("recipients: %d own characters, %d recent group members, %d friends; button %s"):format(#own, #recent, #friends,
			auto.recipientButton and "created" or "not created yet (open the mailbox once)"))
	end)
end

local SLOTS = { "Head", "Shoulder", "Chest", "Waist", "Legs", "Feet", "Wrist", "Hands", "MainHand", "SecondaryHand", "Ranged" }
local function Durability()
	Section("Durability")
	local parts = {}
	for _, name in ipairs(SLOTS) do
		local button = _G["Character" .. name .. "Slot"]
		if button then
			local cur, max = GetInventoryItemDurability(button:GetID())
			local text = button.sundryDurability and button.sundryDurability:GetText() or "-"
			if cur then parts[#parts + 1] = ("%s %d/%d shows '%s'"):format(name, cur, max, text ~= "" and text or "-") end
		end
	end
	INFO(("setting=%s"):format(tostring(S:Get("loot", "durabilitySlots"))))
	for _, text in ipairs(parts) do INFO(text) end
	if #parts > 0 and not (CharacterFrame and CharacterFrame:IsShown()) then INFO("(the numbers on the slots update when the character window is opened)") end
end

function S.SelfTest()
	lines, counts = {}, {}
	lines[1] = "Sundry self test " .. date("%Y-%m-%d %H:%M:%S")
	lines[2] = "Tip: open the bags first; sell, sort, open the bank or trade before the test to see those steps in the trace."
	for _, step in ipairs({ Environment, Apis, Bags, Restock, Windows, History, Chat, Mail, Durability }) do
		local ok, err = pcall(step)
		if not ok then FAIL("test step failed: " .. tostring(err)) end
	end
	Section("Lua errors caused by Sundry")
	if not S.debugOn then
		INFO("trace is off: /sundry debug turns it on (a test build has it on)")
	elseif #S.errors == 0 then
		OK("none since login")
	else
		for _, text in ipairs(S.errors) do FAIL(text) end
	end
	Section("Trace (last steps)")
	if #S.trace == 0 then INFO("empty") end
	for i = math.max(#S.trace - 199, 1), #S.trace do lines[#lines + 1] = S.trace[i] end
	table.insert(lines, 2, ("Result: %d OK, %d WARN, %d FAIL"):format(counts.OK or 0, counts.WARN or 0, counts.FAIL or 0))
	local text = table.concat(lines, "\n")
	S.root.selftest = text
	S.Print(("Self test: %d OK, %d warnings, %d errors. Copy the text with Ctrl + C."):format(counts.OK or 0, counts.WARN or 0, counts.FAIL or 0))
	S.modules.chat:ShowText("Sundry self test", text)
end
