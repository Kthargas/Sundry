local ADDON, S = ...
local L = S.L
local M = {}
S:RegisterModule("minimap", M)

-- Minimap button in the classic Blizzard look (Kit, the same as Fray's and Mundi's addon button):
-- click = options, drag = move along the edge of the map. Mundi can take it into its button window.
M.ICON = S.ICON

function M:Init()
	self.button = S.Kit.MinimapButton({
		name = "SundryMinimapButton",
		icon = M.ICON,
		title = L.TITLE,
		defaultAngle = 195,
		db = function() return S.db.minimap end,
		lines = { L.TT_LEFT, L.TT_DRAG },
		onClick = function() S.OpenOptions() end,
	})
end

function M:Refresh()
	if self.button then self.button:Refresh() end
end

function M:Apply()
	self:Refresh()
end
