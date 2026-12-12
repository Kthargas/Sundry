local ADDON, S = ...
local M = {}
S:RegisterModule("bags", M)

-- Bag window: fill the slots from the top left (Blizzard leaves the gap of a partly filled row at the top
-- left, Sundry moves it to the bottom right) and dock the reagent bag under the combined bag as an own
-- area. Moving the bag windows is done by the Windows module.
--
-- Sundry only re-anchors Blizzard's item buttons after Blizzard has laid them out (post-hooks on
-- UpdateItemLayout, UpdateFrameSize and UpdateContainerFrameAnchors); the order of the items stays the
-- same, only the empty cells move to the end.

local GAP = 6            -- space between the combined bag and the docked reagent bag
local touched = {}       -- frames whose layout Sundry changed (to give back to Blizzard)
local arranging

local function ReagentBagID()
	return Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag or 5
end

local function Items(frame)
	local list = {}
	if frame.EnumerateValidItems then
		for _, button in frame:EnumerateValidItems() do
			if button:IsShown() then list[#list + 1] = button end
		end
	elseif type(frame.Items) == "table" then
		for _, button in ipairs(frame.Items) do
			if button:IsShown() then list[#list + 1] = button end
		end
	end
	return list
end

local function Round(v) return math.floor(v + 0.5) end

-- The grid Blizzard used: columns, first cell and step, read from the buttons' positions.
local function ReadGrid(buttons)
	local lefts, tops = {}, {}
	local cells = {}
	for _, button in ipairs(buttons) do
		local left, top = button:GetLeft(), button:GetTop()
		if not left or not top then return nil end
		left, top = Round(left), Round(top)
		lefts[left] = true
		tops[top] = true
		cells[#cells + 1] = { button = button, left = left, top = top }
	end
	if #cells == 0 then return nil end
	local xs, ys = {}, {}
	for x in pairs(lefts) do xs[#xs + 1] = x end
	for y in pairs(tops) do ys[#ys + 1] = y end
	table.sort(xs)
	table.sort(ys, function(a, b) return a > b end)
	local stepX, stepY = nil, nil
	for i = 2, #xs do
		local d = xs[i] - xs[i - 1]
		if d > 0 and (not stepX or d < stepX) then stepX = d end
	end
	for i = 2, #ys do
		local d = ys[i - 1] - ys[i]
		if d > 0 and (not stepY or d < stepY) then stepY = d end
	end
	local size = buttons[1]:GetWidth() or 37
	stepX = stepX or (size + 5)
	stepY = stepY or stepX
	-- reading order: top row first, left to right
	table.sort(cells, function(a, b)
		if a.top ~= b.top then return a.top > b.top end
		return a.left < b.left
	end)
	return {
		cells = cells, columns = Round((xs[#xs] - xs[1]) / stepX) + 1,
		left = xs[1], top = ys[1], bottom = ys[#ys], stepX = stepX, stepY = stepY,
	}
end

-- Put the buttons cell by cell, starting at the top left.
local function Place(frame, cells, columns, left, top, stepX, stepY)
	local fLeft, fTop = frame:GetLeft(), frame:GetTop()
	if not fLeft or not fTop then return end
	for i, cell in ipairs(cells) do
		local col, row = (i - 1) % columns, math.floor((i - 1) / columns)
		cell.button:ClearAllPoints()
		cell.button:SetPoint("TOPLEFT", frame, "TOPLEFT", left + col * stepX - fLeft, top - row * stepY - fTop)
	end
	touched[frame] = true
end

local function FindReagentFrame()
	for i = 1, 13 do
		local frame = _G["ContainerFrame" .. i]
		if frame and frame.GetBagID and frame:IsShown() and frame:GetBagID() == ReagentBagID() then return frame end
	end
end

local function Undock(frame)
	if not frame or not frame.sundryDocked then return end
	frame.sundryDocked = nil
	if frame.UpdateItemLayout then pcall(frame.UpdateItemLayout, frame) end
	if UpdateContainerFrameAnchors then pcall(UpdateContainerFrameAnchors) end
end

-- The reagent bag below the combined bag: same width, same columns, its slots lined up with the bag's.
local function Dock(combined, grid)
	local reagent = FindReagentFrame()
	if not reagent then return end
	local buttons = Items(reagent)
	local own = ReadGrid(buttons)
	if not own then return end
	reagent.sundryDocked = true
	if math.abs(reagent:GetScale() - combined:GetScale()) > 0.001 then
		reagent:SetScale(combined:GetScale())
		own = ReadGrid(buttons)
		if not own then return end
	end

	-- padding of Blizzard's own layout, read once (later reads would see Sundry's size)
	if not reagent.sundryPads then
		local top = reagent:GetTop() - own.top
		local bottom = (own.bottom - (buttons[1]:GetHeight() or 37)) - reagent:GetBottom()
		if top > 0 and top < 120 then reagent.sundryPads = { top = top, bottom = math.max(bottom, 4) } end
	end
	local pads = reagent.sundryPads or { top = 30, bottom = 8 }
	local topPad, bottomPad = pads.top, pads.bottom
	local rows = math.ceil(#buttons / grid.columns)
	local height = topPad + (rows - 1) * grid.stepY + (buttons[1]:GetHeight() or 37) + math.max(bottomPad, 4)

	reagent:ClearAllPoints()
	reagent:SetPoint("TOPLEFT", combined, "BOTTOMLEFT", 0, -GAP)
	reagent:SetSize(combined:GetWidth(), height)

	-- keep the docked area on the screen: lift the combined bag when it sits too low
	local bottom = combined:GetBottom()
	if bottom and bottom - GAP - height < 0 and not InCombatLockdown() then
		local lift = height + GAP - bottom
		local cLeft, cTop = combined:GetLeft(), combined:GetTop()
		combined:ClearAllPoints()
		combined:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", cLeft, cTop + lift)
	end

	-- same columns and x position as the combined bag
	local offsetX = grid.left - combined:GetLeft()
	Place(reagent, own.cells, grid.columns, reagent:GetLeft() + offsetX, reagent:GetTop() - topPad, grid.stepX, grid.stepY)
end

-- In combat only protected frames are off limits. Blizzard's bag windows and their item buttons are not
-- protected, so the layout is done right away; only when one of them is (a later client change) the whole
-- layout waits for the end of combat, so the window is never half arranged.
local function Protected(frame)
	if not frame or not frame:IsShown() then return false end
	if frame:IsForbidden() or frame:IsProtected() then return true end
	for _, button in ipairs(Items(frame)) do
		if button:IsForbidden() or button:IsProtected() then return true end
	end
	return false
end

local function Blocked()
	if not InCombatLockdown() then return false end
	if Protected(ContainerFrameCombinedBags) then return true end
	for i = 1, 13 do
		if Protected(_G["ContainerFrame" .. i]) then return true end
	end
	return false
end

local function Arrange()
	if arranging then return end
	if Blocked() then S.AfterCombat("bags", Arrange) return end
	arranging = true
	local ok, err = pcall(function()
		local combined = ContainerFrameCombinedBags
		local fill = S:Get("bags", "fillTop")
		if combined and combined:IsShown() then
			local grid = ReadGrid(Items(combined))
			if grid then
				if fill then
					Place(combined, grid.cells, grid.columns, grid.left, grid.top, grid.stepX, grid.stepY)
				end
				if S:Get("bags", "reagentDock") then
					Dock(combined, grid)
				else
					Undock(FindReagentFrame())
				end
			end
		else
			Undock(FindReagentFrame())
		end
		-- single bags (when the combined bag is off in Blizzard's options)
		if fill then
			for i = 1, 13 do
				local frame = _G["ContainerFrame" .. i]
				if frame and frame:IsShown() and not frame.sundryDocked then
					local grid = ReadGrid(Items(frame))
					if grid then Place(frame, grid.cells, grid.columns, grid.left, grid.top, grid.stepX, grid.stepY) end
				end
			end
		end
	end)
	arranging = nil
	if not ok then geterrorhandler()(err) end
end

-- Open and close the reagent bag together with the combined bag.
-- Settled a moment after the last click, so fast clicking on the bag buttons does not race Blizzard's own
-- opening and closing.
local pending
local function SyncReagent()
	pending = nil
	local combined = ContainerFrameCombinedBags
	if not combined or not S:Get("bags", "reagentDock") then return end
	local reagent = FindReagentFrame()
	if combined:IsShown() then
		local slots = C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerNumSlots(ReagentBagID()) or 0
		if not reagent and slots > 0 and OpenBag then pcall(OpenBag, ReagentBagID()) end
	elseif reagent and reagent.sundryDocked and CloseBag then
		pcall(CloseBag, ReagentBagID())
	end
	Arrange()
	-- items that were not laid out yet when the bag opened
	C_Timer.After(0.2, Arrange)
end

local function QueueSync()
	if pending then return end
	pending = true
	C_Timer.After(0.15, SyncReagent)
end
local OnCombinedShow, OnCombinedHide = QueueSync, QueueSync

------------------------------------------------------------------------
-- Sorting: Blizzard's sort puts grey items into the last slots of the bags. Items on Sundry's junk list
-- (any quality) follow them once Blizzard is done: each one goes straight into the last free place in
-- front of the grey items (one move per item; an item already standing there is swapped to its old place),
-- and the gaps they leave are closed with the last other items.
------------------------------------------------------------------------
local C = C_Container
local sorting

local function SlotData(bag, slot)
	local info = C and C.GetContainerItemInfo and C.GetContainerItemInfo(bag, slot)
	if not info or not info.itemID or S.IsSecret(info.itemID) then return nil end
	return info
end

local function SortExcluded(bag)
	if not C then return false end
	if bag == 0 and C.GetBackpackAutosortDisabled then
		local ok, off = pcall(C.GetBackpackAutosortDisabled)
		return ok and off
	end
	if bag > 0 and C.GetBagSlotFlag and Enum and Enum.BagSlotFlags and Enum.BagSlotFlags.DisableAutoSort then
		local ok, off = pcall(C.GetBagSlotFlag, bag, Enum.BagSlotFlags.DisableAutoSort)
		return ok and off
	end
	return false
end

-- Profession bags (herbs, enchanting, ...) only take their own kind of items: a normal item can not be moved
-- into them, so they stay out of the junk sorting.
local function SpecialBag(bag)
	if bag == 0 or not (C and C.GetContainerNumFreeSlots) then return false end
	local ok, _, family = pcall(C.GetContainerNumFreeSlots, bag)
	return ok and type(family) == "number" and family ~= 0
end
M.SpecialBag = SpecialBag

-- The slots Blizzard's sort fills, in its order (the reagent bag is sorted on its own and left out)
local function SortSlots()
	local list = {}
	for bag = 0, NUM_BAG_SLOTS or 4 do
		if not SortExcluded(bag) and not SpecialBag(bag) then
			local n = C and C.GetContainerNumSlots and C.GetContainerNumSlots(bag) or 0
			for slot = 1, n do list[#list + 1] = { bag = bag, slot = slot } end
		end
	end
	return list
end

local function Locked(place)
	local info = SlotData(place.bag, place.slot)
	return info and info.isLocked
end

local function AnyLocked(places)
	for _, place in ipairs(places) do
		if Locked(place) then return true end
	end
	return false
end

-- 1 other item, 2 junk list, 3 grey (nil: empty)
local function Category(info)
	if not info then return nil end
	if S.db.loot.junkMark[info.itemID] and not info.hasNoValue then return 2 end
	if info.quality == 0 then return 3 end
	return 1
end

-- The moves that bring the junk list to the end (also used by the self test, which only looks at them)
local function PlanJunkSort()
	local info = {}
	local places = SortSlots()
	info.slots = #places
	local cats = {}
	for i, place in ipairs(places) do cats[i] = Category(SlotData(place.bag, place.slot)) end
	-- the end Blizzard uses for junk: where the grey items are (the start on a reversed sort)
	local firstGrey, lastGrey, firstOther, lastOther
	for i = 1, #places do
		if cats[i] == 3 then firstGrey = firstGrey or i lastGrey = i end
		if cats[i] == 1 then firstOther = firstOther or i lastOther = i end
	end
	-- the direction of Blizzard's sort: grey items sit at its end; without them the items are packed at its
	-- start and the free slots at its end; only when neither tells, the "right to left" setting decides (on:
	-- the sort starts with the backpack like Sundry's list, so the end is the last bag)
	local reversed, how
	local firstItem, lastItem, firstEmpty, lastEmpty
	for i = 1, #places do
		if cats[i] then firstItem = firstItem or i lastItem = i else firstEmpty = firstEmpty or i lastEmpty = i end
	end
	if firstGrey and firstOther then
		reversed, how = lastGrey < firstOther and firstGrey < lastOther, "grey items"
	elseif firstItem and firstEmpty and lastItem < firstEmpty then
		reversed, how = false, "free slots at the end"
	elseif firstItem and firstEmpty and firstItem > lastEmpty then
		reversed, how = true, "free slots at the start"
	elseif C.GetSortBagsRightToLeft then
		local ok, value = pcall(C.GetSortBagsRightToLeft)
		reversed, how = not (ok and value), "setting"
	else
		reversed, how = false, "default"
	end
	info.reversed, info.firstGrey, info.how = reversed and true or false, firstGrey, how
	if reversed then
		local list, rcats = {}, {}
		for i = #places, 1, -1 do list[#list + 1] = places[i] rcats[#rcats + 1] = cats[i] end
		places, cats = list, rcats
		firstGrey = nil
		for i = 1, #places do if cats[i] == 3 then firstGrey = firstGrey or i end end
	end
	-- the places in front of the grey items (or the last places), one per junk list item
	local count = 0
	for i = 1, #places do if cats[i] == 2 then count = count + 1 end end
	info.junk = count
	if count == 0 then return {}, info end
	local stop = (firstGrey or (#places + 1)) - 1
	local targets = {}
	for i = stop, math.max(stop - count + 1, 1), -1 do targets[#targets + 1] = i end
	local isTarget = {}
	for _, i in ipairs(targets) do isTarget[i] = true end
	local moves, free = {}, {}
	for k = #targets, 1, -1 do
		if cats[targets[k]] ~= 2 then free[#free + 1] = targets[k] end
	end
	for i = 1, #places do
		if cats[i] == 2 and not isTarget[i] and #free > 0 then
			local to = table.remove(free, 1)
			moves[#moves + 1] = { places[i], places[to] }
		end
	end
	-- the junk leaves gaps between the other items: the last other items close them (one move per gap), so the
	-- front stays without holes like after Blizzard's sort
	for _, move in ipairs(moves) do
		local from, to
		for i, place in ipairs(places) do
			if place == move[1] then from = i end
			if place == move[2] then to = i end
		end
		cats[from], cats[to] = cats[to], cats[from]
	end
	local first = targets[#targets] or (stop + 1)
	for hole = 1, first - 1 do
		if not cats[hole] then
			local last
			for j = first - 1, hole + 1, -1 do
				if cats[j] then last = j break end
			end
			if not last then break end
			moves[#moves + 1] = { places[last], places[hole] }
			cats[hole], cats[last] = cats[last], nil
		end
	end
	return moves, info
end
M.PlanJunkSort = PlanJunkSort

local function SortJunk()
	sorting = nil
	if not S:Get("bags", "sortJunk") or InCombatLockdown() or not next(S.db.loot.junkMark) then return end
	local moves, info = PlanJunkSort()
	S.Debug("sort: %d slots, %d junk list items, reversed=%s (%s), first grey=%s, %d moves", info.slots, info.junk or 0,
		tostring(info.reversed), tostring(info.how), tostring(info.firstGrey), #moves)
	if #moves == 0 then return end
	local started = GetTime()
	local n = 0
	local failed, waited = 0, 0
	local function Step()
		if InCombatLockdown() or GetCursorInfo() then
			S.Debug("sort: stopped (combat or something on the cursor)")
			return
		end
		local move = moves[n + 1]
		if not move then
			S.Debug("sort: done in %.2f s, %d moves failed", GetTime() - started, failed)
			return
		end
		-- both places of the next move must be free of the server's locks (the last move may still run)
		if Locked(move[1]) or Locked(move[2]) then
			waited = waited + 1
			if waited < 100 then C_Timer.After(0.05, Step) return end
			S.Debug("sort: %d:%d or %d:%d stays locked, stopped", move[1].bag, move[1].slot, move[2].bag, move[2].slot)
			return
		end
		waited = 0
		n = n + 1
		S.Debug("sort: move %d:%d -> %d:%d", move[1].bag, move[1].slot, move[2].bag, move[2].slot)
		C.PickupContainerItem(move[1].bag, move[1].slot)
		C.PickupContainerItem(move[2].bag, move[2].slot)
		if GetCursorInfo() then
			-- the place did not take the item: put it back where it came from and stop, the rest of the plan
			-- is built on this move
			failed = failed + 1
			C.PickupContainerItem(move[1].bag, move[1].slot)
			if GetCursorInfo() then ClearCursor() end
			S.Debug("sort: %d:%d did not take the item, put back and stopped", move[2].bag, move[2].slot)
			return
		end
		C_Timer.After(0.05, Step)
	end
	Step()
end

-- Blizzard's sort runs on the server; Sundry starts as soon as the bags were quiet for a moment.
local lastChange = 0
local function WaitForSort(started)
	if GetTime() - started > 15 then
		S.Debug("sort: bags never got quiet, gave up")
		sorting = nil
		return
	end
	if GetTime() - lastChange < 0.25 or AnyLocked(SortSlots()) then
		C_Timer.After(0.1, function() WaitForSort(started) end)
		return
	end
	SortJunk()
end

local function OnSort()
	if sorting or not S:Get("bags", "sortJunk") then return end
	sorting = true
	S.Debug("sort: Blizzard's sort started")
	lastChange = GetTime()
	C_Timer.After(0.2, function() WaitForSort(GetTime()) end)
end

local hooked = {}
local function HookFrame(frame)
	if not frame or hooked[frame] then return end
	hooked[frame] = true
	for _, method in ipairs({ "UpdateItemLayout", "UpdateFrameSize", "UpdateItems" }) do
		if type(frame[method]) == "function" then hooksecurefunc(frame, method, Arrange) end
	end
	frame:HookScript("OnShow", function() C_Timer.After(0, Arrange) end)
end

function M:Init()
	HookFrame(ContainerFrameCombinedBags)
	for i = 1, 13 do HookFrame(_G["ContainerFrame" .. i]) end
	if ContainerFrameCombinedBags then
		ContainerFrameCombinedBags:HookScript("OnShow", OnCombinedShow)
		ContainerFrameCombinedBags:HookScript("OnHide", OnCombinedHide)
	end
	S.Hook("UpdateContainerFrameAnchors", Arrange)
	if C and C.SortBags then S.Hook(C, "SortBags", OnSort) end
	S.Hook("SortBags", OnSort)
	S:On("BAG_UPDATE", function() lastChange = GetTime() end)
end

------------------------------------------------------------------------
-- Window layer: Blizzard keeps every single bag window in one shared holder (ContainerFrameContainer, a
-- toplevel frame), but the combined bag hangs on UIParent as an own toplevel window. That is why the
-- single bags went behind other windows (auction house, Auctionator) while the combined bag sometimes
-- stayed in front of them. Sundry puts the combined bag into the same holder: all bag windows share one
-- layer in the normal window strata, a click on any of them brings all bags to the front, a click on
-- another window puts them behind it. Off again with the Bags module.
------------------------------------------------------------------------
local layer = {}         -- what the combined bag had before: parent, toplevel

local function SetLayer(join)
	local combined, holder = ContainerFrameCombinedBags, _G.ContainerFrameContainer
	if not combined or not holder or holder == combined then return end
	if InCombatLockdown() and combined:IsProtected() then
		S.AfterCombat("bagLayer", function() SetLayer(join) end)
		return
	end
	if join then
		if combined:GetParent() == holder then return end
		layer.parent = layer.parent or combined:GetParent()
		layer.toplevel = combined:IsToplevel()
		-- keep the window where it is on the screen (the holder covers the screen like UIParent)
		local scale = combined:GetScale()
		combined:SetParent(holder)
		combined:SetScale(scale)
		combined:SetToplevel(false)
		combined:SetFrameStrata(holder:GetFrameStrata())
		S.Debug("bags: combined bag joins the layer of the single bags")
	elseif layer.parent and combined:GetParent() == holder then
		local scale = combined:GetScale()
		combined:SetParent(layer.parent)
		combined:SetScale(scale)
		combined:SetToplevel(layer.toplevel and true or false)
		combined:SetFrameStrata("MEDIUM")
		layer.parent = nil
	end
end

function M:Apply()
	SetLayer(S:IsEnabled("bags"))
	if not S:Get("bags", "reagentDock") then Undock(FindReagentFrame()) end
	-- give the layout back to Blizzard when filling from the top is switched off
	if not S:Get("bags", "fillTop") then
		for frame in pairs(touched) do
			touched[frame] = nil
			if frame:IsShown() and frame.UpdateItemLayout then pcall(frame.UpdateItemLayout, frame) end
		end
	end
	Arrange()
end
