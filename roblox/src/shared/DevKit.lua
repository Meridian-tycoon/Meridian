-- Dev test kit for Studio playtests (Mark 2026-12-20): dev accounts only (Economy.IsDev).
-- handlers.devkit(player, s, a, n):
--   "rp", n    add n research points (1 .. 1e7)
--   "cash", n  add n cash (1 .. 1e14)
--   "depot", ci  stock city ci's depot with 10 orbital launches, 5000 fuel and 40000 helium-3 ore (Mars crew ship, Command Station)
--   "land"     land a Mars crew ship that is on its way now
--   "wpn", k   add 5 of weapon k to the army stock (weapon tests, strikes)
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
		elseif a == "depot" then
			local ci = tonumber(n)
			if not (ci and Data.Cities[ci]) then
				return false, "Pick a city"
			end
			s.inv = s.inv or {}
			local inv = s.inv[tostring(ci)] or {}
			s.inv[tostring(ci)] = inv
			inv.launches = (inv.launches or 0) + 10
			inv.fuel = (inv.fuel or 0) + 5000
			inv.he3 = (inv.he3 or 0) + 40000 -- depot ores count as colony ore (Deep.lua D.Ore / D.ICSDEP)
			return true, "Dev: depot stocked"
		elseif a == "land" then
			local m = type(s.mb) == "table" and s.mb
			if not (m and type(m.ship) == "table") then
				return false, "No crew ship on its way"
			end
			m.ship.eta = os.time()
			return true, "Dev: crew ship lands at the next tick"
		elseif a == "wpn" then
			local Army = require(script.Parent:WaitForChild("Army"))
			if type(n) ~= "string" or not Army.W[n] then
				return false, "Pick a weapon"
			end
			local m = Army.M(s)
			m.wpn[n] = (m.wpn[n] or 0) + 5
			return true, "Dev: +5 " .. Army.W[n].n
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
