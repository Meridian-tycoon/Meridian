-- Dev test kit for Studio playtests (Mark 2026-12-20): dev accounts only (Economy.IsDev).
-- handlers.devkit(player, s, a, n):
--   "rp", n    add n research points (1 .. 1e7)
--   "cash", n  add n cash (1 .. 1e14)
--   "tech"     mark every research step done (Data.Tech), government-only ones too
-- Client side: LocalPlayer attribute OpenApp = "desk:<tab>" | "galaxy" | "mars" (Main.client.lua test hook).
local Data = require(script.Parent:WaitForChild("GameData"))

local M = {}

function M.Install(handlers, ctx)
	function handlers.devkit(player, s, a, n)
		if not ctx.isDev(player) then
			return false, "Dev only"
		end
		if a == "rp" then
			n = tonumber(n)
			if not n or n ~= n or n < 1 or n > 1e7 then
				return false, "Bad amount"
			end
			s.rp = (s.rp or 0) + math.floor(n)
			return true, ("Dev: +%d research points"):format(math.floor(n))
		elseif a == "cash" then
			n = tonumber(n)
			if not n or n ~= n or n < 1 or n > 1e14 then
				return false, "Bad amount"
			end
			s.cash += math.floor(n)
			return true, "Dev: cash added"
		elseif a == "tech" then
			s.tech = s.tech or {}
			local c = 0
			for _, t in ipairs(Data.Tech) do
				if not s.tech[t.key] then
					s.tech[t.key] = true
					c += 1
				end
			end
			return true, ("Dev: %d research steps unlocked"):format(c)
		end
		return false, "Unknown action"
	end
end

return M
