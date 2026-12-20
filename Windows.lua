local ADDON, S = ...
local L = S.L
local M = {}
S:RegisterModule("windows", M)

-- Move Blizzard's windows (like BlizzMove) and remember where they were put.
--
-- How it stays clear of taint: Sundry never calls ShowUIPanel/HideUIPanel and never touches
-- UIPanelWindows. It only makes the window draggable and puts it back where it was saved, as a
-- post-hook after Blizzard has placed it (UpdateUIPanelPositions and OnShow). Protected windows are
-- not moved in combat; a pending restore runs when combat ends.

-- Windows that are always there, and windows of Blizzard's load-on-demand addons. Names that do not
-- exist in this client are skipped.
local ALWAYS = {
	"CharacterFrame", "SpellBookFrame", "QuestLogFrame", "FriendsFrame", "MerchantFrame", "BankFrame",
	"MailFrame", "OpenMailFrame", "GossipFrame", "QuestFrame", "TradeFrame", "PVEFrame", "DressUpFrame",
	"TabardFrame", "PetStableFrame", "TaxiFrame", "ItemTextFrame", "HelpFrame", "AddonList", "LootFrame",
	"GuildRegistrarFrame", "PetitionFrame", "LFGParentFrame", "WorldStateScoreFrame",
	-- system windows: game menu (Esc), settings, chat settings, colour picker and the old option windows
	"GameMenuFrame", "SettingsPanel", "ChatConfigFrame", "ColorPickerFrame", "VideoOptionsFrame",
	"InterfaceOptionsFrame", "AudioOptionsFrame", "SoundOptionsFrame", "ReportFrame",
}
-- Bag windows: the combined bag and every single bag (Blizzard stacks them again each time a bag opens,
-- so they are put back after UpdateContainerFrameAnchors). A bag Sundry docks to the combined bag
-- (frame.sundryDocked) follows that window instead.
local BAGS = { "ContainerFrameCombinedBags" }
for i = 1, 13 do BAGS[#BAGS + 1] = "ContainerFrame" .. i end

local ON_DEMAND = {
	Blizzard_TalentUI = { "PlayerTalentFrame" },
	Blizzard_ClassTalentUI = { "ClassTalentFrame" },
	Blizzard_PlayerSpells = { "PlayerSpellsFrame" },
	Blizzard_AuctionUI = { "AuctionFrame" },
	Blizzard_AuctionHouseUI = { "AuctionHouseFrame" },
	Blizzard_TradeSkillUI = { "TradeSkillFrame" },
	Blizzard_CraftUI = { "CraftFrame" },
	Blizzard_Professions = { "ProfessionsFrame" },
	Blizzard_ProfessionsBook = { "ProfessionsBookFrame" },
	Blizzard_TrainerUI = { "ClassTrainerFrame" },
	Blizzard_MacroUI = { "MacroFrame" },
	Blizzard_BindingUI = { "KeyBindingFrame" },
	Blizzard_InspectUI = { "InspectFrame" },
	Blizzard_Communities = { "CommunitiesFrame" },
	Blizzard_GuildUI = { "GuildFrame" },
	Blizzard_GuildBankUI = { "GuildBankFrame" },
	Blizzard_Collections = { "CollectionsJournal" },
	Blizzard_EncounterJournal = { "EncounterJournal" },
	Blizzard_AchievementUI = { "AchievementFrame" },
	Blizzard_Calendar = { "CalendarFrame" },
	Blizzard_TimeManager = { "TimeManagerFrame" },
	Blizzard_ItemSocketingUI = { "ItemSocketingFrame" },
	Blizzard_ItemUpgradeUI = { "ItemUpgradeFrame" },
	Blizzard_WorldMap = { "WorldMapFrame" },
	Blizzard_Settings = { "SettingsPanel" },
	Blizzard_Settings_Shared = { "SettingsPanel" },
}

-- Full screen windows that must stay Blizzard's: the barber shop covers the whole screen, rotates the
-- character on a drag and zooms with the mouse wheel. Moving or scaling it pushed its buttons (Accept)
-- off the screen. Positions saved for them by older versions are dropped.
local NEVER = { "BarberShopFrame" }

local managed = {}       -- name -> frame
local session = {}       -- positions while "remember" is set to this session only
local dragging

local function Store()
	local mode = S.db.windows.remember
	if mode == "CHAR" then return S.char.windows end
	if mode == "SESSION" then return session end
	return S.root.windows
end

local MODIFIERS = {
	SHIFT = IsShiftKeyDown, CTRL = IsControlKeyDown, ALT = IsAltKeyDown,
}

local function Blocked(frame)
	return InCombatLockdown() and frame:IsProtected()
end

-- The full screen world map belongs to Blizzard; only the windowed map is moved.
local function Maximized(frame)
	return frame.IsMaximized and frame:IsMaximized()
end

------------------------------------------------------------------------
-- Position: top left corner relative to UIParent's bottom left, in screen units (independent of
-- the window's own scale), plus the scale.
------------------------------------------------------------------------
local function Save(name, frame)
	local left, top = frame:GetLeft(), frame:GetTop()
	if not left or not top then return end
	local s = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
	local entry = Store()[name] or {}
	entry.x, entry.y = left * s, top * s
	Store()[name] = entry
end

local function Restore(name)
	local frame = managed[name]
	local entry = Store()[name]
	if not frame or not entry or not S:IsEnabled("windows") or frame.sundryDocked or Maximized(frame) then return end
	if Blocked(frame) then
		S.AfterCombat("window:" .. name, function() Restore(name) end)
		return
	end
	if S.db.windows.scale and entry.scale then frame:SetScale(entry.scale) end
	if entry.x and entry.y then
		local s = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
		frame:ClearAllPoints()
		frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", entry.x / s, entry.y / s)
	end
end

local function RestoreShown()
	if dragging then return end
	for name, frame in pairs(managed) do
		if frame:IsShown() then Restore(name) end
	end
end

------------------------------------------------------------------------
-- Dragging and scaling
------------------------------------------------------------------------
local function OnDragStart(frame)
	-- a bag docked to the combined bag moves the combined bag (it follows)
	if frame.sundryDocked and ContainerFrameCombinedBags and managed.ContainerFrameCombinedBags then
		frame = ContainerFrameCombinedBags
	end
	if not S:Get("windows", "move") or dragging or frame.sundryDocked or Maximized(frame) then return end
	local mod = MODIFIERS[S.db.windows.modifier]
	if mod and not mod() then return end
	if Blocked(frame) then S.Print(L.NOT_IN_COMBAT) return end
	dragging = frame
	frame:StartMoving()
end

local function OnDragStop(frame)
	if frame.sundryDocked and dragging == ContainerFrameCombinedBags then frame = dragging end
	if dragging ~= frame then return end
	dragging = nil
	frame:StopMovingOrSizing()
	-- StartMoving marks the window as user placed; Blizzard's layout cache must not keep it.
	if frame.SetUserPlaced and not Blocked(frame) then frame:SetUserPlaced(false) end
	Save(frame.sundryName, frame)
end

local function OnMouseWheel(frame, delta)
	if not S:Get("windows", "scale") or not IsControlKeyDown() or Blocked(frame) then return end
	local name = frame.sundryName
	local left, top = frame:GetLeft(), frame:GetTop()
	local old = frame:GetScale()
	local new = math.max(0.5, math.min(1.6, old + delta * 0.05))
	if math.abs(new - old) < 0.001 then return end
	frame:SetScale(new)
	-- keep the top left corner where it was
	if left and top then
		frame:ClearAllPoints()
		frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left * old / new, top * old / new)
	end
	local entry = Store()[name] or {}
	entry.scale = new
	Store()[name] = entry
	Save(name, frame)
end

-- Shift + Ctrl + right click: forget this window's position and size (Blizzard places it again the
-- next time it opens)
local function OnMouseUp(frame, button)
	if button ~= "RightButton" or not (IsShiftKeyDown() and IsControlKeyDown()) then return end
	if not S:IsEnabled("windows") or Blocked(frame) or Maximized(frame) then return end
	Store()[frame.sundryName] = nil
	frame:SetScale(frame.sundryScale or 1)
	S.Print(L.WINDOW_RESET:format(frame.sundryName))
end

------------------------------------------------------------------------
-- Bag windows: Blizzard opens the bag menu (sorting, bag settings) with a left click on the portrait and
-- title. Sundry lays its own handle over them: dragging moves the window, a right click opens the menu.
------------------------------------------------------------------------
local function OpenBagMenu(frame)
	local button = frame.PortraitButton
	if not button then return end
	if button.OpenMenu then
		button:OpenMenu()
	elseif button:GetScript("OnMouseDown") then
		button:GetScript("OnMouseDown")(button, "LeftButton")
	elseif button:GetScript("OnClick") then
		button:GetScript("OnClick")(button, "LeftButton")
	end
end

local function Handle(frame, anchorTo)
	local h = CreateFrame("Frame", nil, frame)
	h:SetFrameLevel(frame:GetFrameLevel() + 20)
	if anchorTo then
		h:SetAllPoints(anchorTo)
	else
		h:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
		h:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", -28, -22)
	end
	h:EnableMouse(true)
	h:RegisterForDrag("LeftButton")
	h:SetScript("OnDragStart", function() OnDragStart(frame) end)
	h:SetScript("OnDragStop", function() OnDragStop(frame) end)
	h:SetScript("OnMouseUp", function(_, button)
		if button == "RightButton" then OpenBagMenu(frame) end
	end)
	h:SetScript("OnHide", function() if dragging then OnDragStop(frame) end end)
	return h
end

local function AddBagHandles(frame)
	if frame.sundryHandles then return end
	frame.sundryHandles = {
		Handle(frame, frame.TitleContainer),
		Handle(frame, frame.PortraitButton or frame.PortraitContainer),
	}
end

------------------------------------------------------------------------
-- World map: its border frame lies over the whole window in a higher strata and takes every click, and
-- a drag on the map itself pans the map. So the window is moved by a handle along its title bar, above
-- the border frame but clear of the minimize, maximize and close buttons at the right.
------------------------------------------------------------------------
local function AddMapHandle(frame)
	if frame.sundryHandles then return end
	local border = frame.BorderFrame or frame
	local h = CreateFrame("Frame", nil, border)
	h:SetFrameStrata(border:GetFrameStrata())
	h:SetFrameLevel(border:GetFrameLevel() + 5)
	h:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
	h:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", -70, -24)
	h:EnableMouse(true)
	h:RegisterForDrag("LeftButton")
	h:SetScript("OnDragStart", function() OnDragStart(frame) end)
	h:SetScript("OnDragStop", function() OnDragStop(frame) end)
	h:SetScript("OnMouseUp", function(_, button) OnMouseUp(frame, button) end)
	h:SetScript("OnHide", function() if dragging == frame then OnDragStop(frame) end end)
	frame.sundryHandles = { h }
	-- the full screen map has no title bar to drag; back in the window the saved spot applies again
	local function Update()
		h:SetShown(S:Get("windows", "move") and not Maximized(frame) and true or false)
	end
	if frame.Maximize then hooksecurefunc(frame, "Maximize", Update) end
	if frame.Minimize then
		hooksecurefunc(frame, "Minimize", function()
			Update()
			Restore(frame.sundryName)
		end)
	end
	frame.sundryUpdateHandles = Update
	Update()
end

local function UpdateBagHandles()
	local on = S:Get("windows", "move") and true or false
	for name, frame in pairs(managed) do
		if frame.sundryUpdateHandles then
			frame.sundryUpdateHandles()
		elseif frame.sundryHandles then
			for _, h in ipairs(frame.sundryHandles) do h:SetShown(on) end
		elseif on and name:find("^ContainerFrame") then
			AddBagHandles(frame)
		elseif on and name == "WorldMapFrame" then
			AddMapHandle(frame)
		end
	end
end

local function Manage(name)
	local frame = _G[name]
	if managed[name] or type(frame) ~= "table" or not frame.GetObjectType then return end
	if frame:IsForbidden() or (frame:IsProtected() and InCombatLockdown()) then
		S.AfterCombat("manage:" .. name, function() Manage(name) end)
		return
	end
	managed[name] = frame
	frame.sundryName = name
	frame.sundryScale = frame:GetScale()
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:HookScript("OnDragStart", OnDragStart)
	frame:HookScript("OnDragStop", OnDragStop)
	frame:HookScript("OnMouseUp", OnMouseUp)
	frame:HookScript("OnHide", function(self) if dragging == self then OnDragStop(self) end end)
	if S.db.windows.scale then
		frame:EnableMouseWheel(true)
		frame:HookScript("OnMouseWheel", OnMouseWheel)
	end
	frame:HookScript("OnShow", function() Restore(name) end)
	if S.db.windows.clamp then frame:SetClampedToScreen(true) end
	if name == "WorldMapFrame" and S:Get("windows", "move") then AddMapHandle(frame) end
	if frame:IsShown() then Restore(name) end
end

function M:ResetAll()
	if InCombatLockdown() then S.Print(L.NOT_IN_COMBAT) return end
	wipe(S.root.windows)
	wipe(S.char.windows)
	wipe(session)
	for _, frame in pairs(managed) do frame:SetScale(frame.sundryScale or 1) end
	S.Print(L.WINDOWS_RESET)
end

function M:Init()
	self.initialized = false
end

-- Hooks are only set once the module is on; switching it off later stops dragging and restoring
-- (the hooks check the switch).
function M:Apply()
	if self.initialized then UpdateBagHandles() end
	if not S:IsEnabled("windows") or self.initialized then return end
	self.initialized = true
	for _, name in ipairs(NEVER) do
		S.root.windows[name] = nil
		S.char.windows[name] = nil
	end
	for _, name in ipairs(ALWAYS) do Manage(name) end
	for _, name in ipairs(BAGS) do Manage(name) end
	for addon, names in pairs(ON_DEMAND) do
		S.OnAddonLoaded(addon, function()
			for _, name in ipairs(names) do Manage(name) end
		end)
	end
	S.Hook("UpdateUIPanelPositions", RestoreShown)
	S.Hook("UpdateContainerFrameAnchors", RestoreShown)
	UpdateBagHandles()
end
