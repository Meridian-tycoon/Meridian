-- Logistics center (web S.lc, LCO, lcCap, lcCost, lcUp, lcTake, lcDay, lcSell, LCUPG): a second, bigger store per city.
-- s.lc[ci] = {lv, inv, rx (deliveries come here first), ax (auto-expand when a delivery doesn't fit), upg{rack,cold,sec},
--   rep (today's report, web lcRep: {d, sp spoiled $, th stolen $, sold $, job, jn, ship}), prev (yesterday's), hist (last 14)}.
-- Warehouse Manager head (web lcDay wk = 1 / (1 + ofP("wh"))): spoilage and the night-theft odds are halved, more with level.
-- Sales (web lcSell): goods leave the center and the cash lands in one step, at the server's own sell price (never a client number).
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local Fleet = require(Shared:WaitForChild("Fleet"))
local Economy = require(Shared:WaitForChild("Economy"))

local LC = {}
LC.ROW = 2000 -- tonnes per level
LC.UPG = {
	{ k = "rack", n = "High-bay racking", d = "Every bay holds 25% more per tier.", max = 3, p = 150000 },
	{ k = "cold", n = "Cold storage", d = "Food and other perishables stop spoiling.", max = 1, p = 120000 },
	{ k = "sec", n = "Security", d = "Tier 1: CCTV halves night thefts and what they take. Tier 2: night guards stop thefts.", max = 2, p = 80000 },
	-- web LCUPG brk / conv / robo: they feed the crew (Shared/LcOps.lua: fatigue, morale, order speed, wages)
	{ k = "brk", n = "Break room", d = "Each tier: the crew tires 7% slower and morale rises (3 + tier) points a day. Tier 10: morale is always 100% and the crew never tires.", max = 10, p = 150000, pp = { 15e4, 75e4, 25e5, 75e5, 2e7, 5e7, 1e8, 2e8, 35e7, 5e8 } },
	{ k = "conv", n = "Overhead conveyors", d = "Orders turn around 10% faster and the crew tires half as fast.", max = 1, p = 400000 },
	{ k = "robo", n = "Robot pickers", d = "Each tier: +8% order speed (and +5% to the speed cap) and worker wages 10% lower.", max = 3, p = 600000 },
	-- web LCUPG led / sort: brighter floor lights in the walk-in center; the auto-sorter files goods by type (raw, parts, finished)
	{ k = "led", n = "LED high-bay lighting", d = "Brighter, whiter light across the whole floor.", max = 1, p = 30000 },
	{ k = "sort", n = "Auto-sorter", d = "New deliveries are filed by type (raw, parts, finished) automatically.", max = 1, p = 90000 },
}
-- web LCVEH: ride-on vehicles for the walk-in center (L.veh owned ids, L.ride the one you drive); price x city PRICE (lcShopP)
LC.VEH = {
	{ k = "jack", n = "Electric pallet jack", e = "🛒", sp = 1.6, p = 15000, d = "Ride-on jack. 1.6× walking speed." },
	{ k = "fork", n = "Forklift", e = "🚜", sp = 2.1, p = 60000, d = "Sit-down counterbalance forklift. 2.1× walking speed." },
	{ k = "cart", n = "Warehouse cart", e = "🛺", sp = 2.8, p = 110000, d = "Electric tug cart for long aisles. 2.8× walking speed." },
}
LC.VEHK = {}
for _, v in ipairs(LC.VEH) do
	LC.VEHK[v.k] = v
end
LC.UPGK = {}
for _, u in ipairs(LC.UPG) do
	LC.UPGK[u.k] = u
end
LC.SPOIL = { beef = 0.04, burgers = 0.04, cattle = 0.03, bread = 0.03, flour = 0.01, wheat = 0.01, corn = 0.01, medicine = 0.01 }

local function price(ci)
	return Economy.PRICE[Data.Cities[tonumber(ci)].size or 3]
end
function LC.Get(s, ci)
	return (s.lc or {})[tostring(ci)]
end
function LC.Cost(ci)
	return math.floor(250000 * price(ci) + 0.5)
end
function LC.UpCost(ci, lv)
	return math.floor(60000 * price(ci) * lv ^ 1.2 + 0.5)
end
function LC.UpgCost(ci, k, tier)
	local u = LC.UPGK[k]
	if u.pp then -- web lcUpgP: a price list, no tier multiplier
		return math.floor(u.pp[math.min(tier, #u.pp - 1) + 1] * price(ci) + 0.5)
	end
	return math.floor(LC.UPGK[k].p * price(ci) * (tier + 1) + 0.5)
end
function LC.VehCost(ci, k)
	return math.floor(LC.VEHK[k].p * price(ci) + 0.5)
end
-- web lcBuy "veh": buy once, start driving it; "ride": switch to an owned one ("" = walk)
function LC.Veh(s, ci, a, k)
	local L = LC.Get(s, ci)
	if not L then
		return false, "No logistics center"
	end
	L.veh = type(L.veh) == "table" and L.veh or {}
	if a == "ride" then
		if k ~= "" and not table.find(L.veh, k) then
			return false, "You don't own that"
		end
		L.ride = k
		return true, k == "" and "On foot" or ("Driving the " .. string.lower(LC.VEHK[k].n))
	end
	local v = LC.VEHK[k]
	if not v then
		return false, "Unknown item"
	end
	if table.find(L.veh, k) then
		return false, "Already owned"
	end
	local p = LC.VehCost(ci, k)
	if s.cash < p then
		return false, ("Needs $%s"):format(tostring(p):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
	end
	s.cash -= p
	table.insert(L.veh, k)
	L.ride = k
	L.spent = (L.spent or 0) + p
	LC.Log(L, "Bought from the shop: " .. string.lower(v.n))
	return true, "Bought: " .. v.n
end
-- walk speed multiplier inside the center (1 on foot)
function LC.RideSp(s, ci)
	local L = LC.Get(s, ci)
	local v = L and type(L.veh) == "table" and L.ride and table.find(L.veh, L.ride) and LC.VEHK[L.ride]
	return v and v.sp or 1
end
-- web lcAdd with the auto-sorter: goods listed raw, parts, finished, then by name; without it, by name
function LC.Order(s, ci)
	local L = LC.Get(s, ci)
	local out = {}
	for g in pairs(L and L.inv or {}) do
		table.insert(out, g)
	end
	local T = { raw = 0, mid = 1, part = 1, fin = 2, finished = 2 }
	local srt = L and (L.upg or {}).sort
	local function nm(g)
		return string.lower(Data.Goods[g] and Data.Goods[g].name or g)
	end
	table.sort(out, function(a, b)
		if srt then
			local ta = T[Data.Goods[a] and Data.Goods[a].tier or ""] or 3
			local tb = T[Data.Goods[b] and Data.Goods[b].tier or ""] or 3
			if ta ~= tb then
				return ta < tb
			end
		end
		return nm(a) < nm(b)
	end)
	return out
end
function LC.Cap(s, ci)
	local L = LC.Get(s, ci)
	return L and L.lv * LC.ROW * (1 + 0.25 * (L.upg.rack or 0)) or 0
end
function LC.Used(s, ci)
	local L, t = LC.Get(s, ci), 0
	for g, q in pairs(L and L.inv or {}) do
		t += q * Fleet.Tpu(g)
	end
	return t
end
function LC.Room(s, ci)
	return math.max(0, LC.Cap(s, ci) - LC.Used(s, ci))
end
local function lg(L, t) -- web lcLog
	require(Shared:WaitForChild("LcOps")).Log(L, t)
end
LC.Log = lg
local function sub(L, g, q)
	L.inv[g] = (L.inv[g] or 0) - q
	if not (L.inv[g] >= 0.01) then
		L.inv[g] = nil
	end
end
LC.Sub = sub

-- deliveries: take up to q units into the center (receiving on); returns the units that didn't fit
function LC.Take(s, ci, g, q)
	local L = LC.Get(s, ci)
	if not L or L.rx == false or not (q > 0) then
		return q
	end
	local w = Fleet.Tpu(g)
	if L.ax then
		local n = 0
		while LC.Room(s, ci) + 1e-9 < q * w and n < 100 and s.cash >= LC.UpCost(ci, L.lv) do
			s.cash -= LC.UpCost(ci, L.lv)
			L.lv += 1
			n += 1
		end
	end
	local fit = math.min(q, math.floor(LC.Room(s, ci) / w * 100) / 100)
	if fit > 0 then
		L.inv[g] = (L.inv[g] or 0) + fit
		lg(L, ("%d %s delivered"):format(math.floor(fit + 0.5), string.lower(Data.Goods[g] and Data.Goods[g].name or g)))
	end
	return q - math.max(0, fit)
end

-- web lcRep 15453: today's report, started fresh when the day changes (old saves: no rep yet)
function LC.Rep(s, L, day)
	local d = day or s.days or 0
	if type(L.rep) ~= "table" or L.rep.d ~= d then
		L.rep = { d = d, sp = 0, th = 0, sold = 0, job = 0, jn = 0, ship = 0 }
	end
	return L.rep
end

-- web lcSell 15465: sell q units (clamped to what is stored) straight to the local market at the live price.
-- Returns the cash paid (0 = nothing sold) and a message. Government goods have no buyer here (as the depot's sellGood).
function LC.Sell(s, ci, g, q)
	local L = LC.Get(s, ci)
	local c = Data.Cities[tonumber(ci) or 0]
	if not (L and c and type(L.inv) == "table") then
		return 0, "No logistics center here"
	end
	local G = Data.Goods[g]
	if not G or not ((L.inv[g] or 0) > 0) then
		return 0, "Nothing to sell"
	end
	if type(q) ~= "number" or q ~= q or q <= 0 then
		return 0, "Bad amount"
	end
	local why = G.gov and require(Shared:WaitForChild("Sites")).GovWhy(s, g, tonumber(ci), true)
	if why then -- web lcSell: government goods only where govOK (size 4+, Defense contractor licence)
		return 0, why
	end
	q = math.min(q, L.inv[g])
	local v = G.gov and G.price * q or Economy.SellPrice(g, c, s) * q * require(Shared:WaitForChild("Gov")).SiteLaw(s, c)
	if not (v > 0) then
		return 0, "Nothing to sell"
	end
	sub(L, g, q)
	s.cash = (s.cash or 0) + v
	LC.Rep(s, L).sold += v
	lg(L, ("Sold %d %s for $%d"):format(math.floor(q + 0.5), G.name, math.floor(v)))
	return v, ("Sold for $%d"):format(math.floor(v))
end

-- web LCW.job / lcJobN / lcJobPay: a forklift job pays 1500 × PRICE (×1.5 with a warehouse manager hired in the center, L.mgr),
-- 3 full-pay jobs per game day, then −30% per job down to 10%
LC.JOB, LC.BAY = 1500, LC.ROW / 10
function LC.JobN(L, day)
	return (type(L.jd) == "table" and L.jd.d == day) and L.jd.n or 0
end
function LC.JobPay(s, ci, day)
	local L = LC.Get(s, ci)
	local n = L and LC.JobN(L, day) or 0
	return math.floor(LC.JOB * price(ci) * (L and L.mgr and 1.5 or 1) * (n < 3 and 1 or math.max(0.1, 0.7 ^ (n - 2))) + 0.5)
end
-- web lcJobDone: pays the job, and the pallet is real: one pallet (a quarter bay) of good g ships out at the local price
function LC.JobDone(s, ci, g, day)
	local L = LC.Get(s, ci)
	if not L then
		return 0, "No logistics center here"
	end
	day = day or s.days or 0
	local p = LC.JobPay(s, ci, day)
	s.cash += p
	L.jobs = (L.jobs or 0) + 1
	L.jd = { d = day, n = LC.JobN(L, day) + 1 }
	local R = LC.Rep(s, L, day)
	R.job += p
	R.jn += 1
	local v = 0
	if g and (L.inv[g] or 0) > 0 and Data.Goods[g] and not Data.Goods[g].gov then
		local q = math.min(L.inv[g], LC.BAY * (1 + 0.25 * (L.upg.rack or 0)) / 4 / Fleet.Tpu(g))
		v = LC.Sell(s, ci, g, q)
		R.ship += v
		lg(L, ("Forklift job: shipped %d %s for $%d + $%d pay"):format(math.floor(q), Data.Goods[g].name, math.floor(v), p))
		return p + v, ("Forklift job: shipped %d %s for $%d + $%d pay"):format(math.floor(q), Data.Goods[g].name, math.floor(v), p)
	end
	lg(L, ("Forklift job done: +$%d"):format(p))
	return p, ("Forklift job done: +$%d"):format(p)
end
-- web lcSellV: half of the build price, the expansions and what was spent on upgrades (L.spent)
function LC.SellV(s, ci)
	local L = LC.Get(s, ci)
	if not L then
		return 0
	end
	local v = LC.Cost(ci)
	for l = 1, L.lv - 1 do
		v += LC.UpCost(ci, l)
	end
	return math.floor((v + (L.spent or 0)) * 0.5 + 0.5)
end
-- web lcKeepTick (Warehouse Manager head "wh"): refill each keep-at target (L.keep[g]) in the center from the city depot
function LC.KeepTick(s, log)
	if not require(Shared:WaitForChild("Staff")).Has(s, "wh") then
		return
	end
	for k, L in pairs(s.lc or {}) do
		local ci = tonumber(k)
		local D = (s.inv or {})[k]
		if ci and Data.Cities[ci] and type(L.keep) == "table" and D then
			for g, t in pairs(L.keep) do
				local need = (tonumber(t) or 0) - (L.inv[g] or 0)
				if Data.Goods[g] and need >= 0.01 and (D[g] or 0) >= 0.01 then
					local fit = math.min(need, D[g], math.floor(LC.Room(s, ci) / Fleet.Tpu(g) * 100) / 100)
					if fit >= 0.01 then
						D[g] -= fit
						if D[g] < 1e-6 then
							D[g] = nil
						end
						L.inv[g] = (L.inv[g] or 0) + fit
						lg(L, ("Warehouse Manager: refilled %d %s from the %s depot"):format(math.floor(fit), string.lower(Data.Goods[g].name), Data.Cities[ci].name))
						table.insert(log, ("Warehouse Manager: refilled %d %s from the %s depot"):format(math.floor(fit), string.lower(Data.Goods[g].name), Data.Cities[ci].name))
					end
				end
			end
		end
	end
end
-- web lcSmUnload (Warehouse Manager): goods a supermarket here sells move from the center to the depot, only what its shelves can use
function LC.SmUnload(s, log)
	if not require(Shared:WaitForChild("Staff")).Has(s, "wh") then
		return
	end
	local SM = require(Shared:WaitForChild("Supermarket"))
	for k, L in pairs(s.lc or {}) do
		local ci = tonumber(k)
		if ci and s.smkt and s.smkt[k] and SM.Lv(s, ci) > 0 and Fleet.HasWh(s, ci) then
			local t = SM.S(s, ci)
			local inv = Fleet.Inv(s, ci)
			for _, g in ipairs(t.ls) do
				if (L.inv[g] or 0) >= 0.01 and Data.Goods[g] then
					local want = math.floor(SM.Cap(s, ci, t) - (t.sh[g] or 0) - (inv[g] or 0))
					local room = math.floor(Fleet.Room(s, ci) / Fleet.Tpu(g) * 100) / 100
					local q = math.min(L.inv[g], want, room)
					if want >= 1 and q >= 0.01 then
						sub(L, g, q)
						inv[g] = (inv[g] or 0) + q
						lg(L, ("Warehouse Manager: moved %d %s from the logistics center to the %s depot for the supermarket"):format(math.floor(q), string.lower(Data.Goods[g].name), Data.Cities[ci].name))
						table.insert(log, ("Warehouse Manager: moved %d %s to the %s depot for the supermarket"):format(math.floor(q), string.lower(Data.Goods[g].name), Data.Cities[ci].name))
					end
				end
			end
		end
	end
end

-- web lcMkt 15470: what this center has up on the player market (my escrowed lots listed from it). Roblox has no NPC listings.
function LC.Mkt(s, ci)
	local a = {}
	for _, x in pairs(((s.pmk or {}).esc) or {}) do
		if type(x) == "table" and not x.pend and x.c == tonumber(ci) and x.src == "lc" and type(x.q) == "number" and x.q > 0 then
			table.insert(a, { g = x.g, q = x.q, p = x.px, w = "Other players", sold = 0 })
		end
	end
	table.sort(a, function(x, y)
		return tostring(x.g) < tostring(y.g)
	end)
	return a
end

-- once per production day: spoilage without cold storage, rare night theft (halved by CCTV, stopped by guards)
-- The day that starts is (s.days + 1): Main.server runs this just before it counts the new day.
function LC.Day(s, log, day)
	day = day or (s.days or 0) + 1
	local wk = require(Shared:WaitForChild("Staff")).WhK(s)
	local Ops = require(Shared:WaitForChild("LcOps"))
	for ci, L in pairs(s.lc or {}) do
		local c = Data.Cities[tonumber(ci)]
		if not c or require(Shared:WaitForChild("Civil")).Unh(s, tonumber(ci)) then
			continue -- web lcDay: uninhabitable cities are skipped (no wages, spoilage or theft)
		end
		-- web lcDay: yesterday's report moves to prev / hist (14 kept), a new one starts
		if type(L.rep) == "table" then
			L.prev = L.rep
			L.hist = type(L.hist) == "table" and L.hist or {}
			table.insert(L.hist, L.rep)
			while #L.hist > 14 do
				table.remove(L.hist, 1)
			end
		end
		L.rep = nil
		local R = LC.Rep(s, L, day)
		local sm, wage = Ops.Day(s, tonumber(ci), L, day, log, wk) -- staff wages, fatigue, morale, quits
		R.wg = wage
		if (L.upg.cold or 0) == 0 then
			local lost = 0
			for g, r in pairs(LC.SPOIL) do
				if (L.inv[g] or 0) > 0 then
					local q = L.inv[g] * r * sm * wk
					lost += q * Economy.SellPrice(g, c)
					sub(L, g, q)
				end
			end
			R.sp += lost
			if lost >= 1 then
				table.insert(log, ("Food spoiled in your %s logistics center: $%d lost. Cold storage stops this"):format(c.name, math.floor(lost)))
				lg(L, ("Food spoiled: $%d lost%s. Cold storage stops this"):format(math.floor(lost), (L.staff or 0) > 0 and (" (staff saved %d%%)"):format(math.floor((1 - sm) * 100 + 0.5)) or ""))
			end
		end
		local sec = L.upg.sec or 0
		if math.random() < (sec >= 2 and 0 or sec == 1 and 0.01 or 0.02) * wk then
			local gs = {}
			if L.mgr and math.random() < 0.4 then
				lg(L, "Night break-in stopped: your manager caught the thieves")
			else
				for g in pairs(L.inv) do
					if Data.Goods[g] and not Data.Goods[g].gov then -- web: government goods are never taken
						table.insert(gs, g)
					end
				end
			end
			if #gs > 0 then
				local g = gs[math.random(#gs)]
				local q = L.inv[g] * (0.02 + math.random() * 0.04) * (sec > 0 and 0.5 or 1)
				sub(L, g, q)
				R.th += q * Economy.SellPrice(g, c)
				lg(L, ("Night theft: %d %s stolen ($%d)%s"):format(math.floor(q), Data.Goods[g].name, math.floor(q * Economy.SellPrice(g, c)), sec > 0 and "" or ". Buy security to stop it"))
				table.insert(log, ("🚨 Thieves broke into your %s logistics center and took %d %s"):format(c.name, math.floor(q), Data.Goods[g] and Data.Goods[g].name or g))
			end
		end
	end
end

function LC.Value(s)
	local a = 0
	for _, L in pairs(s.lc or {}) do
		for g, q in pairs(L.inv) do
			a += q * (Data.Goods[g] and Data.Goods[g].price or 0) * 0.9
		end
	end
	return a
end

return LC
