local ADDON, S = ...
local L = S.L

-- Coloured names over players (settings on the Tooltip & unit frames page): group members, friends, guild
-- members and other friendly players each get a colour of their own.
--
-- What the client allows: the name the game draws over a player without a nameplate cannot be touched by
-- addons (the game settings only switch it on and off). The name on the nameplate can. So the colours need
-- the friendly nameplates (Blizzard's setting "nameplateShowFriends", switchable here), and the health bar of
-- those plates can be hidden so only the name stays. In dungeons, raids, battlegrounds and arenas the client
-- closes friendly nameplates to addons (forbidden frames): there the names keep Blizzard's colour.
-- Sundry only colours the name's font string after Blizzard did (post-hooks), nothing of Blizzard's code is
-- replaced.

local COLORS = {
	GREEN = { 0.25, 1, 0.25 },
	BLUE = { 0.25, 0.55, 1 },
	LIGHTBLUE = { 0.4, 0.85, 1 },
	PURPLE = { 0.75, 0.5, 1 },
	PINK = { 1, 0.45, 0.8 },
	ORANGE = { 1, 0.6, 0.15 },
	YELLOW = { 1, 0.9, 0.2 },
	WHITE = { 1, 1, 1 },
}
S.NAME_COLORS = COLORS

-- Choices of the drop downs: KEEP leaves Blizzard's colour, CLASS takes the player's class colour.
S.NAME_COLOR_LIST = {
	{ "KEEP", L.NC_KEEP }, { "CLASS", L.NC_CLASS }, { "GREEN", L.NC_GREEN }, { "BLUE", L.NC_BLUE },
	{ "LIGHTBLUE", L.NC_LIGHTBLUE }, { "PURPLE", L.NC_PURPLE }, { "PINK", L.NC_PINK }, { "ORANGE", L.NC_ORANGE },
	{ "YELLOW", L.NC_YELLOW }, { "WHITE", L.NC_WHITE },
}

-- A value the client hides counts as "don't know".
local function Known(v)
	if S.IsSecret(v) then return nil end
	return v
end

local function Call(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, v = pcall(fn, ...)
	if not ok then return nil end
	return Known(v)
end

------------------------------------------------------------------------
-- Who is it?
------------------------------------------------------------------------
local function IsFriend(unit)
	local guid = Call(UnitGUID, unit)
	if not guid then return false end
	if C_FriendList and Call(C_FriendList.IsFriend, guid) then return true end
	if C_BattleNet and Call(C_BattleNet.GetAccountInfoByGUID, guid) then return true end
	return false
end

-- The setting field for this unit, or nil when its name stays as Blizzard drew it.
local function Category(unit)
	if not unit or S.IsSecret(unit) or not UnitExists(unit) then return nil end
	if not Call(UnitIsPlayer, unit) or Call(UnitIsUnit, unit, "player") then return nil end
	local friend = Call(UnitIsFriend, "player", unit)
	if friend == nil then
		local reaction = Call(UnitReaction, unit, "player")
		friend = reaction and reaction >= 5
	end
	if not friend then return nil end
	if Call(UnitInParty, unit) or Call(UnitInRaid, unit) then return "nameGroup" end
	if IsFriend(unit) then return "nameFriend" end
	if Call(UnitIsInMyGuild, unit) then return "nameGuild" end
	return "nameOther"
end

local function ColorFor(unit, field)
	local key = S.db.tooltip[field]
	if key == "CLASS" then
		local _, class = UnitClass(unit)
		class = Known(class)
		local c = class and (C_ClassColor and C_ClassColor.GetClassColor(class) or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]))
		if c then return c.r, c.g, c.b end
		return nil
	end
	local c = COLORS[key]
	if c then return c[1], c[2], c[3] end
	return nil
end

------------------------------------------------------------------------
-- Nameplates
------------------------------------------------------------------------
local function PlateFrame(unit)
	if not C_NamePlate or not C_NamePlate.GetNamePlateForUnit then return nil end
	local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit, issecure and issecure() or false)
	if not ok or not plate or (plate.IsForbidden and plate:IsForbidden()) then return nil end
	local uf = plate.UnitFrame
	if not uf or (uf.IsForbidden and uf:IsForbidden()) then return nil end
	return uf
end

local function NameText(uf)
	local fs = uf.name or uf.Name or uf.NameText
	if fs and fs.SetVertexColor and not (fs.IsForbidden and fs:IsForbidden()) then return fs end
	return nil
end

local function HealthBar(uf)
	return uf.HealthBarsContainer or uf.healthBar
end

local HasOnlyNameCVar   -- set below, with the other nameplate settings
local painting = false   -- our own SetVertexColor call, not Blizzard's
local Paint

-- Blizzard sets the colour again when the plate changes: remember its colour, then put ours on top.
local function OnBlizzardColor(fs, r, g, b)
	if painting then return end
	fs.sundryR, fs.sundryG, fs.sundryB = r, g, b
	local uf = fs.sundryFrame
	if uf then Paint(uf) end
end

local function HookName(uf, fs)
	if fs.sundryHooked then return end
	fs.sundryHooked = true
	fs.sundryFrame = uf
	hooksecurefunc(fs, "SetVertexColor", OnBlizzardColor)
	if fs.SetTextColor then hooksecurefunc(fs, "SetTextColor", OnBlizzardColor) end
	if not fs.sundryR then fs.sundryR, fs.sundryG, fs.sundryB = fs:GetTextColor() end
end

local function SetColor(fs, r, g, b)
	painting = true
	pcall(fs.SetVertexColor, fs, r, g, b)
	painting = false
end

function Paint(uf)
	local fs = NameText(uf)
	if not fs then return end
	HookName(uf, fs)
	local on = S:Get("tooltip", "nameColors")
	local unit = uf.unit
	local field = on and Category(unit)
	local r, g, b
	if field then r, g, b = ColorFor(unit, field) end
	if r then
		fs.sundryPainted = true
		SetColor(fs, r, g, b)
	elseif fs.sundryPainted then
		fs.sundryPainted = nil
		if fs.sundryR then SetColor(fs, fs.sundryR, fs.sundryG, fs.sundryB) end
	end
	-- only the name over friendly players: their health bar fades out
	local bar = HealthBar(uf)
	if bar and bar.SetAlpha then
		local hide = field and not HasOnlyNameCVar() and S:Get("tooltip", "nameOnly") and true or false
		if hide then
			bar.sundryHidden = true
			bar:SetAlpha(0)
		elseif bar.sundryHidden then
			bar.sundryHidden = nil
			bar:SetAlpha(1)
		end
	end
end

local function PaintUnit(unit)
	if not unit or S.IsSecret(unit) then return end
	local uf = PlateFrame(unit)
	if uf then pcall(Paint, uf) end
end

local function PaintAll()
	for i = 1, 40 do PaintUnit("nameplate" .. i) end
end
S.PaintNames = PaintAll

------------------------------------------------------------------------
-- Blizzard's friendly nameplates (the names over friendly players need them). Forever and newer clients
-- call the setting "nameplateShowFriendlyPlayers", older ones "nameplateShowFriends".
------------------------------------------------------------------------
local function CVarExists(name)
	local get = C_CVar and C_CVar.GetCVar or GetCVar
	local ok, value = pcall(get, name)
	return ok and value ~= nil
end

local function PlatesCVar()
	if CVarExists("nameplateShowFriendlyPlayers") then return "nameplateShowFriendlyPlayers" end
	return "nameplateShowFriends"
end

-- "Only the name": the client's own setting where it has one, otherwise Sundry fades the health bar.
local ONLY_NAME = "nameplateShowOnlyNameForFriendlyPlayerUnits"
function HasOnlyNameCVar() return CVarExists(ONLY_NAME) end

function S.FriendlyPlatesShown()
	return GetCVar(PlatesCVar()) == "1"
end

function S.ShowFriendlyPlates(show)
	S.AfterCombat("friendlyPlates", function()
		pcall(SetCVar, PlatesCVar(), show and 1 or 0)
	end)
end

local function ApplyOnlyName()
	if not HasOnlyNameCVar() then return end
	local want = S:Get("tooltip", "nameColors") and S:Get("tooltip", "nameOnly")
	S.AfterCombat("onlyName", function()
		if want then
			if S.char.onlyNameDefault == nil then S.char.onlyNameDefault = GetCVar(ONLY_NAME) end
			pcall(SetCVar, ONLY_NAME, 1)
		elseif S.char.onlyNameDefault ~= nil then
			pcall(SetCVar, ONLY_NAME, S.char.onlyNameDefault)
			S.char.onlyNameDefault = nil
		end
	end)
end

-- /sundry names: what Sundry sees on the nameplates around you (for bug reports).
function S.NamesReport()
	S.Print(("%s = %s, %s = %s"):format(PlatesCVar(), tostring(GetCVar(PlatesCVar())),
		ONLY_NAME, HasOnlyNameCVar() and tostring(GetCVar(ONLY_NAME)) or "-"))
	S.Print(("module %s, colours %s, in instance %s"):format(tostring(S:IsEnabled("tooltip")),
		tostring(S.db.tooltip.nameColors), tostring((IsInInstance()))))
	local count = 0
	for i = 1, 40 do
		local unit = "nameplate" .. i
		if UnitExists(unit) then
			count = count + 1
			local name = Call(UnitName, unit) or "?"
			local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit, issecure and issecure() or false)
			local state
			if not ok or not plate then state = "no plate (closed to addons)"
			elseif plate:IsForbidden() then state = "forbidden"
			else
				local uf = plate.UnitFrame
				local fs = uf and NameText(uf)
				state = ("frame %s, name text %s, unit %s"):format(tostring(uf ~= nil), tostring(fs ~= nil),
					tostring(uf and uf.unit))
			end
			S.Print(("%s %s: %s; %s"):format(unit, name, tostring(Category(unit)), state))
		end
	end
	if count == 0 then S.Print("no nameplates around") end
end

------------------------------------------------------------------------
S:On("PLAYER_LOGIN", function()
	S:AlsoApply("tooltip", function() ApplyOnlyName(); PaintAll() end)
	ApplyOnlyName()
	-- the colours need the friendly nameplates: say so once per session when they are off
	if S:Get("tooltip", "nameColors") and not S.FriendlyPlatesShown() then
		C_Timer.After(5, function() S.Print(L.NAMES_PLATES_OFF) end)
	end
	S.Hook("CompactUnitFrame_UpdateName", function(frame)
		if frame and frame.unit and not S.IsSecret(frame.unit) and type(frame.unit) == "string"
			and frame.unit:find("^nameplate") then
			PaintUnit(frame.unit)
		end
	end)
	S:On("NAME_PLATE_UNIT_ADDED", function(_, unit)
		PaintUnit(unit)
		-- Blizzard may finish setting up the plate after this event
		C_Timer.After(0, function() PaintUnit(unit) end)
	end)
	for _, event in ipairs({ "GROUP_ROSTER_UPDATE", "FRIENDLIST_UPDATE", "BN_FRIEND_INFO_CHANGED",
		"PLAYER_GUILD_UPDATE", "PLAYER_ENTERING_WORLD" }) do
		S:On(event, PaintAll)
	end
end)
