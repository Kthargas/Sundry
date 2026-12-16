local ADDON, S = ...
local L = S.L
local M = {}
S:RegisterModule("reminder", M)

-- Buff reminder: out of combat, small icons at the top of the screen for what is missing:
-- * your own class buffs on yourself (Arcane Intellect, Power Word: Fortitude, Mark of the Wild, a
--   Paladin's blessing, a Warrior's Battle Shout when in a group, Demon Skin / Demon Armor, Inner Fire,
--   Lightning Shield, Aspect, Seal ...), only the ones you know;
-- * a weapon enchant for Rogues (poison) and Shamans (weapon imbue);
-- * Hunter ammunition running low.
-- A click on an icon casts the buff (secure button, set up out of combat only). Settings: S.db.misc.reminder (off by default since 1.4.2).

local SIZE, GAP = 32, 6
local AMMO_LOW = 200

-- class -> list of buffs; each buff is a list of spell IDs (any rank; the first known one's name is used)
local BUFFS = {
	MAGE = { { 1459, 1460, 1461, 10156, 10157 } },                                   -- Arcane Intellect
	PRIEST = { { 1243, 1244, 1245, 2791, 10937, 10938 }, { 588, 7128, 602, 1006, 10951, 10952 } },   -- Fortitude, Inner Fire
	DRUID = { { 1126, 5232, 6756, 5234, 8907, 9884, 9885 } },                        -- Mark of the Wild
	PALADIN = { { 19740, 19834, 19835, 19836, 19837, 19838, 25291 } },              -- Blessing of Might
	WARLOCK = { { 687, 696, 706, 1086, 11733, 11734, 11735 } },                       -- Demon Skin, then Demon Armor
	SHAMAN = { { 324, 325, 905, 945, 8134, 10431, 10432 } },                          -- Lightning Shield
	WARRIOR = { { 6673, 5242, 6192, 11549, 11550, 11551, 25289 }, groupOnly = true }, -- Battle Shout
}
-- Paladin: any blessing counts, not only Might
local PALADIN_ANY = { 19740, 19742, 1022, 20217, 1038, 19977, 20911 }

local function Known(id)
	if IsPlayerSpell and IsPlayerSpell(id) then return true end
	return IsSpellKnown and IsSpellKnown(id) or false
end

local function SpellName(id)
	if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
	return GetSpellInfo and (GetSpellInfo(id))
end

local function SpellIcon(id)
	if C_Spell and C_Spell.GetSpellTexture then return C_Spell.GetSpellTexture(id) end
	return GetSpellTexture and GetSpellTexture(id)
end

-- the highest rank you know of a buff (the list is lowest first), or nil
local function KnownRank(list)
	local best
	for _, id in ipairs(list) do
		if Known(id) then best = id end
	end
	return best
end

local function HasAuraNamed(names)
	if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return true end
	for i = 1, 40 do
		local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
		if not ok or not aura then return false end
		local name = aura.name
		if S.IsSecret(name) then return true end   -- can't tell: no reminder
		if names[name] then return true end
	end
	return false
end

local function Names(list)
	local names = {}
	for _, id in ipairs(list) do
		local n = SpellName(id)
		if n then names[n] = true end
	end
	return names
end

-- what is missing now: { { icon, spell = name or nil, text = tooltip } ... }
local function Missing()
	local list = {}
	local _, class = UnitClass("player")
	local inGroup = IsInGroup and IsInGroup()
	for _, buff in ipairs(BUFFS[class] or {}) do
		local id = KnownRank(buff)
		if id and (not BUFFS[class].groupOnly or inGroup) then
			local names = Names(class == "PALADIN" and PALADIN_ANY or buff)
			if not HasAuraNamed(names) then
				local name = SpellName(id)
				list[#list + 1] = { icon = SpellIcon(id), spell = name, text = L.REMIND_BUFF:format(name or "?") }
			end
		end
	end
	if (class == "ROGUE" or class == "SHAMAN") and GetWeaponEnchantInfo and UnitLevel("player") >= 20 then
		local hasMain = GetWeaponEnchantInfo()
		local weapon = GetInventoryItemID("player", 16)
		if weapon and hasMain == false then
			list[#list + 1] = { icon = GetInventoryItemTexture("player", 16), text = class == "ROGUE" and L.REMIND_POISON
				or L.REMIND_IMBUE }
		end
	end
	if class == "HUNTER" and GetInventoryItemID("player", 0) then
		local count = GetInventoryItemCount("player", 0)
		if type(count) == "number" and not S.IsSecret(count) and count < AMMO_LOW then
			list[#list + 1] = { icon = GetInventoryItemTexture("player", 0), text = L.REMIND_AMMO:format(count),
				count = count }
		end
	end
	return list
end

------------------------------------------------------------------------
-- Frames
------------------------------------------------------------------------
local holder, buttons = nil, {}

local function Button(i)
	local b = buttons[i]
	if b then return b end
	b = CreateFrame("Button", "SundryReminder" .. i, holder, "SecureActionButtonTemplate")
	b:SetSize(SIZE, SIZE)
	b:RegisterForClicks("AnyUp", "AnyDown")
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetAllPoints()
	b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	b.border = b:CreateTexture(nil, "OVERLAY")
	b.border:SetPoint("TOPLEFT", -2, 2)
	b.border:SetPoint("BOTTOMRIGHT", 2, -2)
	b.border:SetColorTexture(1, 0.82, 0, 0.35)
	b.border:SetDrawLayer("BACKGROUND")
	b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
	b.count:SetPoint("BOTTOMRIGHT", -1, 1)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText(self.text or "", 1, 0.82, 0, 1, true)
		if self.spell then GameTooltip:AddLine(L.REMIND_CLICK, 0.7, 0.7, 0.7) end
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", GameTooltip_Hide)
	buttons[i] = b
	return b
end

function M:Update()
	if not holder or InCombatLockdown() then return end
	local list = {}
	if S:Get("misc", "reminder") and not (UnitIsDeadOrGhost("player") or (UnitOnTaxi and UnitOnTaxi("player"))) then
		list = Missing()
	end
	for i, item in ipairs(list) do
		local b = Button(i)
		b.icon:SetTexture(item.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
		b.text, b.spell = item.text, item.spell
		b.count:SetText(item.count or "")
		b:SetAttribute("type", item.spell and "spell" or nil)
		b:SetAttribute("spell", item.spell)
		b:SetAttribute("unit", "player")
		b:ClearAllPoints()
		b:SetPoint("LEFT", holder, "LEFT", (i - 1) * (SIZE + GAP), 0)
		b:Show()
	end
	for i = #list + 1, #buttons do buttons[i]:Hide() end
	holder:SetWidth(math.max(1, #list * (SIZE + GAP) - GAP))
	holder:SetShown(#list > 0)
end

function M:Init()
	holder = CreateFrame("Frame", "SundryReminder", UIParent)
	holder:SetSize(SIZE, SIZE)
	holder:SetPoint("TOP", UIParent, "TOP", 0, -110)
	holder:Hide()
	-- buttons can only change out of combat; in combat the reminder hides (a state driver needs no code then)
	RegisterStateDriver(holder, "visibility", "[combat] hide; show")
	local pending
	local function Queue()
		if pending then return end
		pending = true
		C_Timer.After(0.5, function()
			pending = nil
			M:Update()
		end)
	end
	for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "UNIT_AURA", "PLAYER_REGEN_ENABLED", "UNIT_INVENTORY_CHANGED",
		"GROUP_ROSTER_UPDATE", "SPELLS_CHANGED", "PLAYER_UNGHOST", "PLAYER_ALIVE", "BAG_UPDATE_DELAYED",
		"PLAYER_CONTROL_GAINED" }) do
		S:On(event, function(_, unit)
			if (event == "UNIT_AURA" or event == "UNIT_INVENTORY_CHANGED") and unit ~= "player" then return end
			Queue()
		end)
	end
	-- weapon enchants run out without an event
	C_Timer.NewTicker(10, Queue)
end

function M:Apply() self:Update() end
S:AlsoApply("misc", function() M:Update() end)
