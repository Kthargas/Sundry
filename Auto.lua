local ADDON, S = ...
local L = S.L
local M = {}
S:RegisterModule("auto", M)

-- Automation: quests, gossip, declining duels and guild invites, accepting invites from friends and
-- resurrections, taking all mail and learning everything at a trainer. Everything that acts on its own
-- is off by default, and holding Shift pauses it.

local function Paused() return IsShiftKeyDown() end
local function On(key) return S:Get("auto", key) and not Paused() end

------------------------------------------------------------------------
-- Quests: accepting and turning in are two switches; which kinds of quests are accepted is chosen
-- per kind. A quest that belongs to several kinds is only accepted when all of them are allowed.
------------------------------------------------------------------------
local TAG_GROUP = { [1] = true }                                   -- Enum.QuestTag.Group
local TAG_DUNGEON = { [81] = true, [85] = true, [98] = true }      -- dungeon, heroic, scenario
local TAG_RAID = { [62] = true, [88] = true, [89] = true }         -- raid, raid (10), raid (25)
local TAG_PVP = { [41] = true }

-- Words in the quest text (English and German) for the kinds the client has no flag for.
local WORDS = {
	timed = { "time limit", "within %d+ minutes", "minutes to", "zeitlimit", "innerhalb von %d+ minuten", "minuten zeit" },
	escort = { "escort", "protect .- as", "safely to", "eskort", "begleit", "geleit", "beschütz", "sicher zu" },
}

local function TextHas(kind)
	local text = ((GetObjectiveText and GetObjectiveText() or "") .. " " .. (GetQuestText and GetQuestText() or ""))
	if S.IsSecret(text) then return false end
	text = text:lower()
	for _, word in ipairs(WORDS[kind]) do
		if text:find(word) then return true end
	end
	return false
end

local function Call(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, result = pcall(fn, ...)
	if ok then return result end
end

-- The kinds of the quest shown in the quest window (QUEST_DETAIL).
local function DetailKinds()
	local kinds = {}
	local questID = Call(GetQuestID)
	local Q = C_QuestLog or {}
	if Call(QuestIsDaily) or Call(QuestIsWeekly) or (questID and Call(Q.IsRepeatableQuest, questID)) then
		kinds.questRepeat = true
	end
	if questID and Call(Q.IsQuestTrivial, questID) then kinds.questTrivial = true end
	if (Call(GetSuggestedGroupSize) or 0) > 1 then kinds.questGroup = true end
	local tag = questID and Call(Q.GetQuestTagInfo, questID)
	local tagID = type(tag) == "table" and tag.tagID
	if tagID then
		if TAG_GROUP[tagID] then kinds.questGroup = true end
		if TAG_DUNGEON[tagID] or TAG_RAID[tagID] then kinds.questDungeon = true end
		if TAG_PVP[tagID] then kinds.questPvP = true end
	end
	if (questID and (Call(Q.GetTimeAllowed, questID) or 0) > 0) or TextHas("timed") then kinds.questTimed = true end
	if TextHas("escort") then kinds.questEscort = true end
	return kinds
end

local function KindsAllowed(kinds)
	local any = false
	for key in pairs(kinds) do
		any = true
		if not S.db.auto[key] then return false end
	end
	return any or S.db.auto.questNormal
end

-- Pre-check in gossip and greeting lists (the full check runs when the quest window opens).
local function ListAllowed(isTrivial, frequency, isRepeatable)
	local kinds = {}
	if isTrivial then kinds.questTrivial = true end
	if (frequency and frequency > 0) or isRepeatable then kinds.questRepeat = true end
	return KindsAllowed(kinds)
end

local function OnQuestDetail()
	if not On("questAccept") then return end
	if QuestGetAutoAccept and QuestGetAutoAccept() then
		if AcknowledgeAutoAcceptQuest then AcknowledgeAutoAcceptQuest() end
		return
	end
	if KindsAllowed(DetailKinds()) then AcceptQuest() end
end

-- A quest a group member shares (escorts and group events start like this too)
local function OnQuestAcceptConfirm()
	if not On("questAccept") or not S.db.auto.questShared then return end
	if ConfirmAcceptQuest then
		ConfirmAcceptQuest()
		StaticPopup_Hide("QUEST_ACCEPT")
	end
end

local function OnQuestProgress()
	if On("questTurnIn") and IsQuestCompletable() then CompleteQuest() end
end

-- Sell value of a reward the player can choose (nil while the item is not known to the client yet)
local function ChoiceValue(i)
	local link = GetQuestItemLink and GetQuestItemLink("choice", i)
	if not link then return nil end
	local _, _, count = GetQuestItemInfo("choice", i)
	local GetInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	local price = select(11, GetInfo(link))
	if not price then return nil end
	return price * math.max(count or 1, 1)
end

local function OnQuestComplete()
	if not On("questTurnIn") then return end
	if GetQuestMoneyToGet and (GetQuestMoneyToGet() or 0) > 0 then return end
	local choices = GetNumQuestChoices()
	if choices <= 1 then
		GetQuestReward(choices)
		return
	end
	if S.db.auto.questReward ~= "VALUE" then return end
	local best, bestValue = nil, -1
	for i = 1, choices do
		local value = ChoiceValue(i)
		if not value then return end   -- not all rewards known yet: leave it to the player
		if value > bestValue then best, bestValue = i, value end
	end
	if best then GetQuestReward(best) end
end

local function OnQuestGreeting()
	if On("questTurnIn") then
		for i = 1, GetNumActiveQuests() do
			local _, complete = GetActiveTitle(i)
			if complete then SelectActiveQuest(i) return end
		end
	end
	if On("questAccept") then
		for i = 1, GetNumAvailableQuests() do
			local isTrivial, frequency, isRepeatable = nil, nil, nil
			if GetAvailableQuestInfo then isTrivial, frequency, isRepeatable = GetAvailableQuestInfo(i) end
			if ListAllowed(isTrivial, frequency, isRepeatable) then SelectAvailableQuest(i) return end
		end
	end
end

------------------------------------------------------------------------
-- Gossip: quests first (when quest automation is on), then the only option of a vendor, flight
-- master, innkeeper, trainer or banker
------------------------------------------------------------------------
-- Gossip icons of service NPCs (file IDs of Blizzard's gossip icons)
local SERVICE_ICONS = {
	[132050] = true, -- banker
	[132052] = true, -- innkeeper
	[132057] = true, -- flight master
	[132058] = true, -- trainer
	[132060] = true, -- vendor
}

local function OnGossipShow()
	local G = C_GossipInfo
	if not G or Paused() then return end
	if S:Get("auto", "questTurnIn") then
		for _, quest in ipairs(G.GetActiveQuests() or {}) do
			if quest.isComplete then G.SelectActiveQuest(quest.questID) return end
		end
	end
	if S:Get("auto", "questAccept") then
		for _, quest in ipairs(G.GetAvailableQuests() or {}) do
			if ListAllowed(quest.isTrivial, quest.frequency, quest.repeatable) then
				G.SelectAvailableQuest(quest.questID)
				return
			end
		end
	end
	if not S:Get("auto", "gossip") then return end
	if #(G.GetActiveQuests() or {}) > 0 or #(G.GetAvailableQuests() or {}) > 0 then return end
	local options = G.GetOptions() or {}
	local only = options[1]
	if #options == 1 and only.gossipOptionID and SERVICE_ICONS[only.icon] then
		G.SelectOption(only.gossipOptionID)
	end
end

------------------------------------------------------------------------
-- Decline duels, guild invites and guild charters
------------------------------------------------------------------------
local function OnDuel()
	if not S:Get("auto", "declineDuels") then return end
	CancelDuel()
	StaticPopup_Hide("DUEL_REQUESTED")
end

local function OnGuildInvite()
	if not S:Get("auto", "declineGuild") then return end
	DeclineGuild()
	StaticPopup_Hide("GUILD_INVITE")
end

local function OnPetition()
	if not S:Get("auto", "declineGuild") then return end
	-- only charters offered by someone else, never your own
	local _, _, _, _, originator, isOriginator = GetPetitionInfo()
	if originator and not isOriginator then ClosePetition() end
end

------------------------------------------------------------------------
-- Accept group invites from friends and guild members
------------------------------------------------------------------------
local function IsFriendGUID(guid)
	if not guid or S.IsSecret(guid) then return false end
	if C_FriendList and C_FriendList.IsFriend and C_FriendList.IsFriend(guid) then return true end
	if IsGuildMember and IsGuildMember(guid) then return true end
	if C_BattleNet and C_BattleNet.GetAccountInfoByGUID and C_BattleNet.GetAccountInfoByGUID(guid) then return true end
	return false
end

local function OnPartyInvite(_, name, _, _, _, _, _, guid)
	if not On("acceptInvites") then return end
	if IsFriendGUID(guid) then
		AcceptGroup()
		StaticPopup_Hide("PARTY_INVITE")
		S.Print(L.INVITE_ACCEPTED:format(S.IsSecret(name) and "?" or tostring(name)))
	end
end

------------------------------------------------------------------------
-- Accept resurrections (not while the player who casts it is still fighting)
------------------------------------------------------------------------
local function CasterInCombat(name)
	if not name or S.IsSecret(name) then return false end
	local prefix, count = IsInRaid() and "raid" or "party", GetNumGroupMembers()
	for i = 1, count do
		local unit = prefix .. i
		if UnitExists(unit) and UnitName(unit) == name then return UnitAffectingCombat(unit) end
	end
	return false
end

local function OnResurrect(_, name)
	if not On("acceptRes") or CasterInCombat(name) then return end
	C_Timer.After(0.5, function()
		AcceptResurrect()
		for _, which in ipairs({ "RESURRECT", "RESURRECT_NO_SICKNESS", "RESURRECT_NO_TIMER" }) do
			StaticPopup_Hide(which)
		end
	end)
end

------------------------------------------------------------------------
-- Mail: "Take all" button (only when the client has no own button for it)
------------------------------------------------------------------------
local taking
local function TakeStep()
	if not taking or not (InboxFrame and InboxFrame:IsVisible()) then taking = nil return end
	for i = GetInboxNumItems(), 1, -1 do
		local _, _, _, _, money, cod, _, hasItem, _, _, _, _, isGM = GetInboxHeaderInfo(i)
		if not isGM and (cod or 0) == 0 then
			if money and money > 0 then
				TakeInboxMoney(i)
				C_Timer.After(0.3, TakeStep)
				return
			elseif hasItem then
				for a = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do
					if GetInboxItem(i, a) then
						TakeInboxItem(i, a)
						C_Timer.After(0.3, TakeStep)
						return
					end
				end
			end
		end
	end
	taking = nil
	S.Print(L.MAIL_DONE)
end

local function CreateMailButton()
	if M.mailButton or not InboxFrame or OpenAllMail then return end
	local b = CreateFrame("Button", "SundryTakeAllButton", InboxFrame, "UIPanelButtonTemplate")
	b:SetSize(120, 24)
	b:SetPoint("BOTTOM", InboxFrame, "BOTTOM", -10, 100)
	b:SetText(L.MAIL_TAKE_ALL)
	b:SetScript("OnClick", function()
		if taking then return end
		taking = true
		TakeStep()
	end)
	M.mailButton = b
end

-- Recipients: a button next to the name box lists your characters on this realm, players you were in a
-- group with lately and your friends; a click fills in the name.
local RECENT_MAX = 30

local function RememberGroup()
	if not IsInGroup() then return end
	local realm = GetRealmName()
	S.root.recentPlayers = S.root.recentPlayers or {}
	local list = S.root.recentPlayers[realm] or {}
	S.root.recentPlayers[realm] = list
	local prefix = IsInRaid() and "raid" or "party"
	local count = IsInRaid() and GetNumGroupMembers() or GetNumSubgroupMembers()
	local now = time()
	for i = 1, count do
		local unit = prefix .. i
		if UnitExists(unit) and UnitIsPlayer(unit) and not UnitIsUnit(unit, "player") then
			local name, server = UnitName(unit)
			local _, class = UnitClass(unit)
			if name and S.Readable(name, server, class) and name ~= UNKNOWNOBJECT then
				if server and server ~= "" and server ~= realm then name = name .. "-" .. server end
				list[name] = { class = class, time = now }
			end
		end
	end
	-- keep the most recent ones
	local names = {}
	for name, entry in pairs(list) do names[#names + 1] = { name, entry.time or 0 } end
	if #names > RECENT_MAX then
		table.sort(names, function(a, b) return a[2] > b[2] end)
		for i = RECENT_MAX + 1, #names do list[names[i][1]] = nil end
	end
end

local function Recipients()
	local own, recent, friends = {}, {}, {}
	local realm, me = GetRealmName(), UnitName("player")
	local inv = S.root.inventory and S.root.inventory.chars or {}
	for _, char in pairs(inv) do
		if char.realm == realm and char.name and char.name ~= me then own[#own + 1] = { char.name, char.class } end
	end
	table.sort(own, function(a, b) return a[1] < b[1] end)
	local list = S.root.recentPlayers and S.root.recentPlayers[realm] or {}
	for name, entry in pairs(list) do recent[#recent + 1] = { name, entry.class, entry.time or 0 } end
	table.sort(recent, function(a, b) return a[3] > b[3] end)
	if C_FriendList and C_FriendList.GetNumFriends then
		for i = 1, C_FriendList.GetNumFriends() or 0 do
			local info = C_FriendList.GetFriendInfoByIndex(i)
			if info and info.name and S.Readable(info.name) then
				local class
				if info.className and LOCALIZED_CLASS_NAMES_MALE then
					for token, localized in pairs(LOCALIZED_CLASS_NAMES_MALE) do
						if localized == info.className then class = token end
					end
				end
				friends[#friends + 1] = { info.name, class }
			end
		end
		table.sort(friends, function(a, b) return a[1] < b[1] end)
	end
	return own, recent, friends
end

M.Recipients = Recipients

local function RecipientMenu(owner)
	local box = SendMailNameEditBox
	if not box then return end
	local function Entries(list)
		local entries = {}
		for _, entry in ipairs(list) do
			local name = entry[1]
			entries[#entries + 1] = { text = S.ClassName(name, entry[2]), func = function()
				box:SetText(name)
				if SendMailSubjectEditBox then SendMailSubjectEditBox:SetFocus() end
			end }
		end
		return entries
	end
	local own, recent, friends = Recipients()
	if #own + #recent + #friends == 0 then
		S.Print(L.MAIL_TO_NONE)
		return
	end
	S.Menu(owner, {
		{ title = L.MAIL_TO_OWN, entries = Entries(own) },
		{ title = L.MAIL_TO_RECENT, entries = Entries(recent) },
		{ title = L.MAIL_TO_FRIENDS, entries = Entries(friends) },
	})
end

local function CreateRecipientButton()
	if M.recipientButton or not SendMailNameEditBox then return end
	local b = CreateFrame("Button", nil, SendMailNameEditBox:GetParent() or SendMailNameEditBox)
	b:SetSize(24, 24)
	b:SetPoint("LEFT", SendMailNameEditBox, "RIGHT", 2, 0)
	b:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
	b:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Down")
	b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
	b:SetScript("OnClick", function(self) RecipientMenu(self) end)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip_SetTitle(GameTooltip, L.MAIL_TO)
		GameTooltip:AddLine(L.MAIL_TO_TT, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", GameTooltip_Hide)
	M.recipientButton = b
	S.Debug("mail: recipient button created")
end

-- What the mailbox gave: gold and items taken while it was open (Blizzard's "Open all" button too),
-- one line in chat when it closes.
local mailGot
local function MailMoney()
	if not mailGot then return end
	local money = GetMoney()
	if S.IsSecret(money) then return end
	if money > mailGot.money then mailGot.gold = mailGot.gold + (money - mailGot.money) end
	mailGot.money = money
end

local function MailItems(index, attachment)
	if not mailGot then return end
	if attachment then
		local _, _, _, count = GetInboxItem(index, attachment)
		mailGot.items = mailGot.items + (count or 1)
	else
		for a = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do
			local name, _, _, count = GetInboxItem(index, a)
			if name then mailGot.items = mailGot.items + (count or 1) end
		end
	end
end

local function MailSummary()
	local got = mailGot
	mailGot = nil
	if not (got and S:Get("auto", "mailSummary")) then return end
	if got.gold <= 0 and got.items <= 0 then return end
	local money = GetMoneyString and GetMoneyString(got.gold, true) or tostring(got.gold)
	if got.gold > 0 and got.items > 0 then
		S.Print(L.MAIL_GOT_BOTH:format(money, got.items))
	elseif got.gold > 0 then
		S.Print(L.MAIL_GOT_GOLD:format(money))
	else
		S.Print(L.MAIL_GOT_ITEMS:format(got.items))
	end
end

-- The take functions are hooked after they run; the letter still lists its attachments until the
-- server answers.
local function WatchMail()
	if M.mailWatched then return end
	M.mailWatched = true
	S.Hook("TakeInboxItem", function(index, attachment) MailItems(index, attachment) end)
	S.Hook("AutoLootMailItem", function(index) MailItems(index) end)
end

------------------------------------------------------------------------
-- Trainer: "Learn all"
------------------------------------------------------------------------
local function LearnAll()
	local learned, cost = 0, 0
	local function Step()
		for i = 1, GetNumTrainerServices() do
			local _, kind = GetTrainerServiceInfo(i)
			if kind == "available" then
				local price = GetTrainerServiceCost(i) or 0
				if price > GetMoney() then break end
				BuyTrainerService(i)
				learned, cost = learned + 1, cost + price
				C_Timer.After(0.3, Step)
				return
			end
		end
		if learned > 0 then S.Print(L.TRAINER_DONE:format(learned, GetMoneyString and GetMoneyString(cost, true) or cost)) end
	end
	Step()
end

local function CreateTrainerButton()
	if M.trainerButton or not ClassTrainerFrame then return end
	local b = CreateFrame("Button", "SundryLearnAllButton", ClassTrainerFrame, "UIPanelButtonTemplate")
	b:SetSize(100, 22)
	local anchor = ClassTrainerTrainButton or ClassTrainerFrame.TrainButton
	if anchor then
		b:SetPoint("RIGHT", anchor, "LEFT", -4, 0)
	else
		b:SetPoint("BOTTOMRIGHT", ClassTrainerFrame, "BOTTOMRIGHT", -100, 6)
	end
	b:SetText(L.TRAINER_ALL)
	b:SetScript("OnClick", LearnAll)
	M.trainerButton = b
end

------------------------------------------------------------------------
function M:Init()
	S:On("QUEST_DETAIL", OnQuestDetail)
	S:On("QUEST_PROGRESS", OnQuestProgress)
	S:On("QUEST_COMPLETE", OnQuestComplete)
	S:On("QUEST_GREETING", OnQuestGreeting)
	S:On("QUEST_ACCEPT_CONFIRM", OnQuestAcceptConfirm)
	S:On("GOSSIP_SHOW", OnGossipShow)
	S:On("DUEL_REQUESTED", OnDuel)
	S:On("GUILD_INVITE_REQUEST", OnGuildInvite)
	S:On("PETITION_SHOW", OnPetition)
	S:On("PARTY_INVITE_REQUEST", OnPartyInvite)
	S:On("RESURRECT_REQUEST", OnResurrect)
	S:On("GROUP_ROSTER_UPDATE", RememberGroup)
	S:On("MAIL_SHOW", function()
		CreateMailButton()
		CreateRecipientButton()
		WatchMail()
		local money = GetMoney()
		mailGot = { money = S.IsSecret(money) and 0 or money, gold = 0, items = 0 }
		M:Apply()
	end)
	S:On("PLAYER_MONEY", MailMoney)
	S:On("MAIL_CLOSED", function()
		taking = nil
		MailMoney()
		MailSummary()
	end)
	S.OnAddonLoaded("Blizzard_TrainerUI", function() CreateTrainerButton(); M:Apply() end)
end

function M:Apply()
	if self.mailButton then self.mailButton:SetShown(S:Get("auto", "openMail") and true or false) end
	if self.recipientButton then self.recipientButton:SetShown(S:Get("auto", "mailRecipients") and true or false) end
	if self.trainerButton then self.trainerButton:SetShown(S:Get("auto", "trainAll") and true or false) end
end
