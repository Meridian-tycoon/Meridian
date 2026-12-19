-- Logistics center operations (web index.html 15495-15700): the activity log (lcLog), staff (LCW, lcHire/lcFire/lcPromote/lcTrain/
-- lcRaise/lcDayOff, lcWkLv/lcWkPay/lcWageC/lcCrewSp/lcSpeed), pallet contracts (LCCT, lcctOf, lcctAct, lcctTick, standing orders),
-- loading docks (LCSHIP, lcShipNew/lcShipUndo/lcShipTick), the manager running contracts (LCAU, lcAutoTick, lcmlAdd log),
-- center-to-center orders (S.lco: lcoNew/lcoStep/lcoDrop/lcoCancel) and the supermarket "keep stocked from centers" (smAutoLco).
-- Times: web DAYMS = 3600 s (one real hour); web S.hour / S.day (game days for worker levels and days off) = s.days here, the
-- production day that LC.Day counts. Staff wages are charged in LC.Day like the web's indUpkeep (lcWages is part of it).
-- Everything runs on the server; the client only shows it (Shared/LcUI.lua) and sends actions (handler "lcx").
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local Fleet = require(Shared:WaitForChild("Fleet"))
local Economy = require(Shared:WaitForChild("Economy"))
local LC = require(Shared:WaitForChild("LogiCenter"))

local O = {}
O.DAY = 3600
-- web LCW 15524
O.W = { wkMin = 19, wkMax = 29, xpDays = 3, mgr = 3000, max0 = 3, max1 = 50, per = 0.01, mgrB = 0.1, lvDays = 6, lead = 6, leadB = 0.05, tire = 12, train = 5000, bonMax = 6 }
O.LV = { "Rookie", "Trained", "Skilled", "Expert", "Veteran" }
-- web LCCT 15560 (by good tier; gov goods count as finished)
O.CT = {
	raw = { n = "Bulk supply", qa = 0.6, qb = 1.5, pr = 1.15, d = 3, pen = 0.05 },
	mid = { n = "Parts order", qa = 0.4, qb = 1.2, pr = 1.35, d = 2, pen = 0.1 },
	fin = { n = "Rush order", qa = 0.2, qb = 0.9, pr = 1.6, d = 1, pen = 0.15 },
}
O.CTMAX, O.CTOF = 6, 8
O.SHIP = { pal = 15, maxPal = 8, trip = 3600 / 20 } -- web LCSHIP (ms -> s)
O.AU = { every = 30, free = 1 } -- web LCAU

local function city(ci)
	return Data.Cities[tonumber(ci) or 0]
end
local function gname(g)
	return Data.Goods[g] and Data.Goods[g].name or tostring(g)
end
local function lower(g)
	return string.lower(gname(g))
end
local function gq(q)
	q = tonumber(q) or 0
	return q >= 100 and tostring(math.floor(q + 0.5)) or (("%.2f"):format(q):gsub("%.?0+$", ""))
end
O.Gq = gq
local function fmt(v)
	return ("$%d"):format(math.floor((tonumber(v) or 0) + 0.5))
end
local function px(ci, g)
	return Economy.SellPrice(g, city(ci))
end
local function rnd(x)
	return math.floor(x + 0.5)
end

-- web lcLog: newest first, 60 kept, {time, text}
function O.Log(L, t)
	if type(L) ~= "table" then
		return
	end
	if type(L.log) ~= "table" then
		L.log = {}
	end
	table.insert(L.log, 1, { os.time(), tostring(t) })
	while #L.log > 60 do
		table.remove(L.log)
	end
end
function O.LogC(s, ci, t)
	O.Log(LC.Get(s, ci), t)
end

-- staff defaults for old saves (web LCO normalising): staff, mgr, xp (start day per worker), wn (names), lead, fat, mor, bon
local FN = { "Alex", "Sam", "Maria", "Jamal", "Priya", "Luca", "Chen", "Ana", "Omar", "Kate", "Diego", "Yuki", "Noah", "Fatima", "Ivan", "Zoe", "Malik", "Sofia", "Leo", "Aisha", "Tom", "Nina", "Raj", "Elena" }
local LN = { "Smith", "Garcia", "Nguyen", "Patel", "Rossi", "Kim", "Silva", "Okafor", "Müller", "Tremblay", "Cohen", "Haddad", "Ivanov", "Lopez", "Brown", "Sato" }
function O.Name()
	return FN[math.random(#FN)] .. " " .. LN[math.random(#LN)]
end
function O.Norm(s, L)
	local W = O.W
	L.upg = type(L.upg) == "table" and L.upg or {}
	L.mgr = (L.mgr == 1 or L.mgr == true) and 1 or nil
	L.staff = math.clamp(math.floor(tonumber(L.staff) or 0), 0, L.mgr and W.max1 or W.max0)
	L.xp = type(L.xp) == "table" and L.xp or {}
	L.wn = type(L.wn) == "table" and L.wn or {}
	while #L.xp > L.staff do
		table.remove(L.xp)
	end
	while #L.wn > L.staff do
		table.remove(L.wn)
	end
	while #L.xp < L.staff do
		table.insert(L.xp, s.days or 0)
	end
	while #L.wn < L.staff do
		table.insert(L.wn, O.Name())
	end
	if not (type(L.lead) == "number" and L.lead >= 1 and L.lead <= L.staff) then
		L.lead = nil -- Luau index (web -1 = none)
	end
	L.fat = math.clamp(tonumber(L.fat) or 0, 0, 100)
	L.mor = math.clamp(tonumber(L.mor) or 70, 0, 100)
	L.bon = math.clamp(math.floor(tonumber(L.bon) or 0), 0, W.bonMax)
	return L
end
function O.WkLv(s, h)
	return math.min(4, math.floor(math.max(0, (s.days or 0) - (h or 0)) / O.W.lvDays))
end
function O.WkPay(s, h)
	return math.min(O.W.wkMax, O.W.wkMin + math.floor(math.max(0, (s.days or 0) - (h or 0)) / O.W.xpDays))
end
-- web lcWorkerWages / lcWageC: $/game day (web $/hr, one game day per real hour)
function O.WageC(s, ci)
	local L = LC.Get(s, ci)
	if not L then
		return 0
	end
	O.Norm(s, L)
	local w = 0
	for _, h in ipairs(L.xp) do
		w += O.WkPay(s, h)
	end
	w = (w + (L.lead and O.W.lead or 0) + L.bon * L.staff) * (1 - 0.1 * (L.upg.robo or 0))
	return w + (L.mgr and O.W.mgr * Economy.PRICE[city(ci).size or 3] or 0)
end
function O.MaxStaff(L)
	return L.mgr and O.W.max1 or O.W.max0
end
-- web lcCrewSp / lcSpeed: share of trip time saved (capped 50%, +5% per robot tier)
function O.CrewSp(s, L)
	if L.off == (s.days or 0) then
		return 0
	end
	local a = 0
	for _, h in ipairs(L.xp or {}) do
		a += O.W.per * (0.6 + 0.2 * O.WkLv(s, h))
	end
	return (a + (L.lead and O.W.leadB or 0)) * (1 - (L.fat or 0) / 400) * (0.85 + 0.3 * (L.mor or 70) / 100)
end
function O.Speed(s, ci)
	local L = LC.Get(s, ci)
	if not L then
		return 0
	end
	O.Norm(s, L)
	local U = L.upg
	local r = U.robo or 0
	return math.min(0.5 + 0.05 * r, O.CrewSp(s, L) + (L.mgr and O.W.mgrB or 0) + ((U.conv or 0) > 0 and 0.1 or 0) + 0.08 * r)
end

-- staff actions (web lcHire / lcFire / lcPromote / lcTrain / lcRaise / lcDayOff); i is a 1-based worker index
function O.Staff(s, ci, a, x)
	local L = LC.Get(s, ci)
	if not L then
		return false, "No logistics center here"
	end
	O.Norm(s, L)
	local W = O.W
	if a == "mgr" then
		L.mgr = (x == 1) and 1 or nil
		if not L.mgr then
			O.Norm(s, L)
		end
		O.Log(L, L.mgr and "Hired a warehouse manager" or "Let the warehouse manager go")
		return true, L.mgr and "Warehouse manager hired" or "Warehouse manager let go"
	elseif a == "hire" or a == "less" then
		local d = a == "hire" and 1 or -1
		local n = math.clamp(L.staff + d, 0, O.MaxStaff(L))
		if n == L.staff then
			return false, d > 0 and ("Hire a manager to grow past %d workers"):format(W.max0) or "No workers"
		end
		local nm
		if n > L.staff then
			table.insert(L.xp, s.days or 0)
			nm = O.Name()
			table.insert(L.wn, nm)
		else
			table.remove(L.xp)
			nm = table.remove(L.wn) or "a worker"
			if L.lead and L.lead > n then
				L.lead = nil
			end
		end
		L.staff = n
		O.Log(L, d > 0 and ("Hired %s (%d on staff)"):format(nm, n) or ("Let %s go (%d on staff)"):format(nm, n))
		return true, d > 0 and ("Hired %s"):format(nm) or ("Let %s go"):format(nm)
	end
	local i = tonumber(x)
	if a == "fire" or a == "lead" or a == "train" then
		if not (i and i == math.floor(i) and i >= 1 and i <= L.staff) then
			if a == "lead" and i == 0 then
				L.lead = nil
				O.Log(L, "Shift lead stepped down")
				return true, "Shift lead stepped down"
			end
			return false, "Pick a worker"
		end
	end
	if a == "fire" then
		O.Fire(s, ci, L, i)
		return true, "Worker let go"
	elseif a == "lead" then
		L.lead = i
		O.Log(L, ("%s is now shift lead"):format(L.wn[i]))
		return true, L.wn[i] .. " is now shift lead"
	elseif a == "train" then
		local lv = O.WkLv(s, L.xp[i])
		if lv >= 4 then
			return false, "Already a Veteran"
		end
		local p = W.train * (lv + 1)
		if s.cash < p then
			return false, ("Training costs %s"):format(fmt(p))
		end
		s.cash -= p
		L.spent = (L.spent or 0) + p
		L.xp[i] -= W.lvDays
		L.mor = math.min(100, L.mor + 2)
		local m = ("%s finished training: now %s (%s)"):format(L.wn[i], O.LV[O.WkLv(s, L.xp[i]) + 1], fmt(p))
		O.Log(L, m)
		return true, m
	elseif a == "raise" or a == "cut" then
		local b = math.clamp(L.bon + (a == "raise" and 1 or -1), 0, W.bonMax)
		if b == L.bon then
			return false, a == "raise" and "Raises are at the maximum" or "No raise to cut"
		end
		if b > L.bon then
			L.mor = math.min(100, L.mor + 10)
		else
			L.mor = math.max(0, L.mor - 15)
		end
		L.bon = b
		local m = a == "raise" and ("Raise for the crew: +$%d/hr each"):format(b) or ("Pay cut: crew raise now +$%d/hr"):format(b)
		O.Log(L, m)
		return true, m
	elseif a == "off" then
		if L.off == (s.days or 0) then
			return false, "The crew is already off today"
		end
		L.off = s.days or 0
		O.Log(L, "Crew day off: no order speed bonus today, fully rested tomorrow")
		return true, "Crew day off"
	end
	return false, "Unknown action"
end
function O.Fire(s, ci, L, i)
	local nm = L.wn[i] or "a worker"
	table.remove(L.xp, i)
	table.remove(L.wn, i)
	L.staff -= 1
	if L.lead == i then
		L.lead = nil
	elseif L.lead and L.lead > i then
		L.lead -= 1
	end
	O.Log(L, ("Let %s go (%d on staff)"):format(nm, L.staff))
end

-- web lcDay staff part (called from LC.Day for every center): wages, fatigue, morale, quits; returns the spoilage factor sm
function O.Day(s, ci, L, day, log, wk)
	O.Norm(s, L)
	local U, W = L.upg, O.W
	local wp = 1 / wk - 1 -- web ofP("wh")
	local brk = U.brk or 0
	local wage = O.WageC(s, ci)
	if wage > 0 then
		s.cash -= wage
	end
	if L.off == day - 1 then
		L.fat = 0
	elseif L.staff > 0 then
		L.fat = math.min(100, L.fat + W.tire * ((U.conv or 0) > 0 and 0.5 or 1) * (L.lead and 0.5 or 1) * (brk > 0 and 1 - 0.07 * math.min(9, brk) or 1))
	end
	if brk >= 10 then
		L.fat = 0
	end
	if L.staff > 0 then
		L.mor = math.clamp(L.mor - 3 + (brk > 0 and 3 + brk or 0) + L.bon + (L.lead and 1 or 0) + 2 * wp - (L.fat > 70 and 5 or 0), 0, 100)
		if brk >= 10 then
			L.mor = 100
		end
		if L.mor < 40 then
			for i = L.staff, 1, -1 do
				if O.WkLv(s, L.xp[i]) >= 3 and math.random() < 0.1 then
					local nm = L.wn[i]
					O.Fire(s, ci, L, i)
					O.Log(L, ("%s quit: morale too low. Raises, a break room or a day off help"):format(nm))
					table.insert(log, ("😠 %s quit your %s logistics center (low morale)"):format(nm, city(ci).name))
				end
			end
		end
	end
	return 1 - math.min(0.4, L.staff * 0.02), wage
end

-- contracts --------------------------------------------------------------------------------------------------------------------
local function T(g)
	local t = Data.Goods[g] and Data.Goods[g].tier
	return O.CT[t] or O.CT.fin
end
O.Typ = T
function O.CtName(o)
	return o.ev and "🔁 Standing order" or T(o.g).n
end
local function nid(s)
	s.lcctN = (s.lcctN or 0) + 1
	return s.lcctN
end
-- web lcctOf: the board (refreshed every game day): up to 8 offers by the tiers held; the last 2 are standing orders (×0.5 size, +10%)
function O.CtOf(s, ci, now)
	local L = LC.Get(s, ci)
	if not L then
		return nil
	end
	now = now or os.time()
	local K = type(L.ct) == "table" and L.ct or { at = 0 }
	L.ct = K
	for _, f in ipairs({ "of", "ac", "rc" }) do
		local a = {}
		for _, o in ipairs(type(K[f]) == "table" and K[f] or {}) do
			if type(o) == "table" and Data.Goods[o.g] and (f ~= "rc" or (o.left or 0) > 0) then
				table.insert(a, o)
			end
		end
		K[f] = a
	end
	if now - (K.at or 0) >= O.DAY then
		K.at = now
		K.of = {}
		local by, ts = {}, {}
		local gs = {}
		for g, q in pairs(L.inv) do
			if q > 0 and Data.Goods[g] then
				table.insert(gs, g)
			end
		end
		table.sort(gs)
		for _, g in ipairs(gs) do
			local t = Data.Goods[g].tier or "fin"
			if not by[t] then
				by[t] = {}
				table.insert(ts, t)
			end
			table.insert(by[t], g)
		end
		local i = 0
		while i < O.CTOF * 2 and #ts > 0 and #K.of < O.CTOF do
			local a = by[ts[i % #ts + 1]]
			i += 1
			local g = a[math.random(#a)]
			local Tt = T(g)
			local held = L.inv[g] or 0
			local so = #K.of >= O.CTOF - 2
			local q = math.max(1, math.floor(held * (Tt.qa + math.random() * (Tt.qb - Tt.qa)) * (so and 0.5 or 1) * 100 + 0.5) / 100)
			local dup = false
			for _, o in ipairs(K.of) do
				if o.g == g and (not not o.ev) == so then
					dup = true
				end
			end
			if not dup then
				local o = { id = nid(s), g = g, q = q, pay = rnd(q * px(ci, g) * Tt.pr * (so and 1.1 or 1)) }
				if so then
					o.ev = 2 + math.random(0, 1)
					o.rec = 4 + math.random(0, 2)
				end
				table.insert(K.of, o)
			end
		end
	end
	return K
end
function O.ShipOf(L, id)
	for _, x in ipairs(type(L.ship) == "table" and L.ship or {}) do
		if x.id == id then
			return x
		end
	end
	return nil
end
local function docksFree(L)
	local n = 0
	for _, x in ipairs(type(L.ship) == "table" and L.ship or {}) do
		if x.st ~= "road" then
			n += 1
		end
	end
	return n < 3
end
-- web lcShipNew: a truck at a free dock, loaded one pallet (a quarter bay) at a time; staff load faster and the trip is shorter
function O.ShipNew(s, ci, o, now)
	local L = LC.Get(s, ci)
	L.ship = type(L.ship) == "table" and L.ship or {}
	local used = {}
	for _, x in ipairs(L.ship) do
		if x.st ~= "road" then
			used[x.dock] = true
		end
	end
	local dock = 0
	while used[dock] do
		dock += 1
	end
	local bay = LC.BAY * (1 + 0.25 * (L.upg.rack or 0))
	local n = math.max(1, math.min(O.SHIP.maxPal, math.ceil(o.q * Fleet.Tpu(o.g) / (bay / 4) - 1e-9)))
	local sp = 1 - O.Speed(s, ci)
	local sh = { id = o.id, g = o.g, q = o.q, pay = o.pay, n = n, lp = 0, dock = dock, st = "load", pt = now or os.time(), pal = rnd(O.SHIP.pal * sp), tr = rnd(O.SHIP.trip * sp) }
	table.insert(L.ship, sh)
	return sh
end
-- web lcShipUndo: a contract gone before the truck left: pallets already loaded go back on the racks
function O.ShipUndo(s, ci, id)
	local L = LC.Get(s, ci)
	if not (L and type(L.ship) == "table") then
		return
	end
	for i, x in ipairs(L.ship) do
		if x.id == id and x.st ~= "road" then
			if x.lp > 0 then
				L.inv[x.g] = (L.inv[x.g] or 0) + x.q / x.n * x.lp
			end
			table.remove(L.ship, i)
			return
		end
	end
end
local function dev(s, isDev)
	return isDev == true or s.devp == true
end
-- web lcctAct: take (accept an offer), end (stop a standing order), drop (cancel, penalty), give (send the loaded truck)
function O.CtAct(s, ci, a, id, isDev)
	local K = O.CtOf(s, ci)
	local L = LC.Get(s, ci)
	if not K then
		return false, "No logistics center here"
	end
	id = tonumber(id)
	local now = os.time()
	if a == "take" then
		local i
		for j, o in ipairs(K.of) do
			if o.id == id then
				i = j
			end
		end
		if not i then
			return false, "That offer is gone"
		end
		if #K.ac >= O.CTMAX then
			return false, ("You can hold %d contracts at a time per center"):format(O.CTMAX)
		end
		local o = table.remove(K.of, i)
		local Tt = T(o.g)
		o.due = now + Tt.d * O.DAY
		o.pen = Tt.pen
		if o.ev then
			table.insert(K.rc, { id = o.id, g = o.g, q = o.q, pay = o.pay, ev = o.ev, left = o.rec - 1, next = now + o.ev * O.DAY })
			o.so = o.id
		end
		table.insert(K.ac, o)
		local sh = docksFree(L) and O.ShipNew(s, ci, o, now) or nil
		local m = ("%s #%d accepted: %s %s for %s%s. %s"):format(o.ev and "Standing order" or "Contract", o.id, gq(o.q), lower(o.g), fmt(o.pay), o.ev and (", %d deliveries every %d game days"):format(o.rec, o.ev) or "", sh and ("Loading %d pallet%s at Dock %d"):format(sh.n, sh.n > 1 and "s" or "", sh.dock + 1) or "Waiting for a free dock")
		O.Log(L, m)
		return true, m
	elseif a == "end" then
		for r, x in ipairs(K.rc) do
			if x.id == id then
				table.remove(K.rc, r)
				O.Log(L, ("Standing order #%d ended. No more deliveries"):format(id))
				return true, "Standing order ended"
			end
		end
		return false, "Not found"
	end
	local i
	for j, o in ipairs(K.ac) do
		if o.id == id then
			i = j
		end
	end
	if not i then
		return false, "Not found"
	end
	local o = K.ac[i]
	if a == "drop" then
		table.remove(K.ac, i)
		O.ShipUndo(s, ci, o.id)
		local f = dev(s, isDev) and 0 or rnd(o.pay * o.pen)
		s.cash -= f
		O.Log(L, ("Contract #%d cancelled%s"):format(o.id, f > 0 and (" · penalty " .. fmt(f)) or ""))
		return true, f > 0 and ("Cancelled: %s penalty"):format(fmt(f)) or "Contract cancelled"
	elseif a == "give" then
		local x = O.ShipOf(L, o.id)
		if not x then
			return false, "Waiting for a dock"
		end
		if x.st ~= "ready" then
			return false, ("Still loading: %d/%d pallets on the truck"):format(x.lp, x.n)
		end
		x.st = "road"
		x.dep = now
		table.remove(K.ac, i)
		O.Log(L, ("Contract #%d: truck left Dock %d"):format(o.id, x.dock + 1))
		return true, ("🚛 Contract #%d truck is on the road. Paid when it arrives (%d min)"):format(o.id, math.ceil(x.tr / 60))
	end
	return false, "Unknown action"
end

-- web lcmlAdd: the manager contracts log across all centers (s.lcml = {{t, ci, kind, text, pay}}, 1000 kept) + all-time totals
function O.MlAdd(s, ci, k, t, v)
	s.lcml = type(s.lcml) == "table" and s.lcml or {}
	table.insert(s.lcml, 1, { os.time(), ci, k, tostring(t), v or 0 })
	while #s.lcml > 1000 do
		table.remove(s.lcml)
	end
	local Tt = type(s.lcmlT) == "table" and s.lcmlT or { net = 0, paid = 0, miss = 0, acc = 0, by = {} }
	s.lcmlT = Tt
	Tt.by = type(Tt.by) == "table" and Tt.by or {}
	Tt.net += v or 0
	if k == "paid" then
		Tt.paid += 1
	elseif k == "miss" then
		Tt.miss += 1
	elseif k == "acc" then
		Tt.acc += 1
	end
	local key = tostring(ci)
	Tt.by[key] = (Tt.by[key] or 0) + (v or 0)
end
local function mine(s, id)
	return type(s.lcmlIds) == "table" and s.lcmlIds[tostring(id)] == true
end
-- web lcAutoTick: with a manager hired and "Manager runs contracts" on (L.au), sends ready trucks and every 30 s accepts the
-- best-paying one-off offers it holds the stock for, keeping 1 slot free; never standing orders
function O.AutoTick(s, ci, L, now, log)
	if not (L.mgr and L.au) then
		return
	end
	for _, x in ipairs(type(L.ship) == "table" and table.clone(L.ship) or {}) do
		if x.st == "ready" and L.ct and type(L.ct.ac) == "table" then
			for _, o in ipairs(L.ct.ac) do
				if o.id == x.id then
					O.CtAct(s, ci, "give", x.id)
					O.Log(L, ("Manager sent contract #%d on the road"):format(x.id))
					O.MlAdd(s, ci, "road", ("#%d %s sent on the road"):format(x.id, gname(x.g)))
					break
				end
			end
		end
	end
	if now - (L.aut or 0) < O.AU.every then
		return
	end
	L.aut = now
	local K = O.CtOf(s, ci, now)
	local held = {}
	for _, o in ipairs(K.ac) do
		local X = O.ShipOf(L, o.id)
		local left = X and (X.st == "load" and o.q * (1 - X.lp / X.n) or 0) or o.q
		held[o.g] = (held[o.g] or 0) + left
	end
	local ok = {}
	local nso, nst = 0, 0
	for _, o in ipairs(K.of) do
		if o.ev then
			nso += 1
		elseif (L.inv[o.g] or 0) - (held[o.g] or 0) + 1e-9 >= o.q then
			table.insert(ok, o)
		else
			nst += 1
		end
	end
	table.sort(ok, function(a, b)
		return a.pay > b.pay
	end)
	local nsl = #K.ac >= O.CTMAX - O.AU.free and #ok or 0
	local key = ("%d/%d/%d/%d"):format(nso, nst, nsl, K.at or 0)
	if (nso > 0 or nst > 0 or nsl > 0) and L.mlsk ~= key then
		L.mlsk = key
		local parts = {}
		if nst > 0 then
			table.insert(parts, ("%d (not enough stock)"):format(nst))
		end
		if nso > 0 then
			table.insert(parts, ("%d standing order%s"):format(nso, nso > 1 and "s" or ""))
		end
		if nsl > 0 then
			table.insert(parts, ("%d (no free slot)"):format(nsl))
		end
		O.MlAdd(s, ci, "skip", "Skipped " .. table.concat(parts, ", "))
	end
	for _, o in ipairs(ok) do
		if #K.ac >= O.CTMAX - O.AU.free then
			break
		end
		if (L.inv[o.g] or 0) - (held[o.g] or 0) + 1e-9 >= o.q then
			held[o.g] = (held[o.g] or 0) + o.q
			if O.CtAct(s, ci, "take", o.id) then
				O.Log(L, ("Manager accepted contract #%d: %s %s for %s"):format(o.id, gq(o.q), lower(o.g), fmt(o.pay)))
				table.insert(log, ("🤝 %s manager took contract #%d (%s)"):format(city(ci).name, o.id, fmt(o.pay)))
				s.lcmlIds = type(s.lcmlIds) == "table" and s.lcmlIds or {}
				s.lcmlIds[tostring(o.id)] = true
				O.MlAdd(s, ci, "acc", ("#%d accepted: %s %s for %s"):format(o.id, gq(o.q), lower(o.g), fmt(o.pay)))
			end
		end
	end
end
-- web lcShipTick: loading pallets (catches up after a gap) and paying trucks that arrived
function O.ShipTick(s, ci, L, now, log)
	if L.ct and type(L.ct.ac) == "table" then
		for _, o in ipairs(L.ct.ac) do
			if not O.ShipOf(L, o.id) and docksFree(L) then
				O.ShipNew(s, ci, o, now)
			end
		end
	end
	if type(L.ship) ~= "table" or #L.ship == 0 then
		return
	end
	local c = city(ci)
	for _, x in ipairs(L.ship) do
		if x.st == "load" then
			local guard = 0
			while x.st == "load" and now - x.pt >= x.pal and guard < 100 do
				guard += 1
				local qp = x.q / x.n
				if (L.inv[x.g] or 0) + 1e-9 < qp then
					x.wt = 1
					x.pt = now
					break
				end
				x.wt = nil
				LC.Sub(L, x.g, qp)
				x.lp += 1
				x.pt += math.max(1, x.pal)
				if x.lp >= x.n then
					x.st = "ready"
					O.Log(L, ("Contract #%d: truck loaded at Dock %d, ready to deliver"):format(x.id, x.dock + 1))
					table.insert(log, ("✅ Contract #%d in %s is loaded and ready for delivery. Press Deliver"):format(x.id, c.name))
				end
			end
		end
	end
	local keep = {}
	for _, x in ipairs(L.ship) do
		if x.st == "road" and now >= (x.dep or now) + x.tr then
			s.cash += x.pay
			s.earned = (s.earned or 0) + x.pay
			LC.Rep(s, L).sold += x.pay
			O.Log(L, ("Contract #%d delivered: +%s"):format(x.id, fmt(x.pay)))
			if mine(s, x.id) then
				s.lcmlIds[tostring(x.id)] = nil
				O.MlAdd(s, ci, "paid", ("#%d %s delivered: +%s"):format(x.id, gname(x.g), fmt(x.pay)), x.pay)
			end
			table.insert(log, ("📄 Contract #%d truck arrived: +%s"):format(x.id, fmt(x.pay)))
		else
			table.insert(keep, x)
		end
	end
	L.ship = keep
end
-- web lcctTick (every second; here every server tick): standing-order rounds, missed deadlines, the manager and the docks
function O.Tick(s, log, isDev, now)
	now = now or os.time()
	for k, L in pairs(s.lc or {}) do
		local ci = tonumber(k)
		if ci and city(ci) and type(L) == "table" and type(L.inv) == "table" then
			O.Norm(s, L)
			pcall(O.AutoTick, s, ci, L, now, log)
			O.ShipTick(s, ci, L, now, log)
			local K = L.ct
			if type(K) == "table" and type(K.ac) == "table" then
				local rc = {}
				for _, r in ipairs(type(K.rc) == "table" and K.rc or {}) do
					if now >= r.next and #K.ac < O.CTMAX and (r.left or 0) > 0 then
						local Tt = T(r.g)
						local o = { id = nid(s), g = r.g, q = r.q, pay = r.pay, ev = r.ev, so = r.id, due = now + Tt.d * O.DAY, pen = Tt.pen }
						table.insert(K.ac, o)
						if docksFree(L) then
							O.ShipNew(s, ci, o, now)
						end
						r.left -= 1
						r.next += r.ev * O.DAY
						O.Log(L, ("Standing order #%d: next delivery #%d of %s %s (%d left)"):format(r.id, o.id, gq(r.q), lower(r.g), r.left))
						table.insert(log, ("🔁 Standing order in %s: a new delivery of %s is loading"):format(city(ci).name, gname(r.g)))
					end
					if (r.left or 0) > 0 then
						table.insert(rc, r)
					end
				end
				K.rc = rc
				local ac = {}
				for _, o in ipairs(K.ac) do
					if (o.due or 0) > now then
						table.insert(ac, o)
					else
						O.ShipUndo(s, ci, o.id)
						local f = dev(s, isDev) and 0 or rnd(o.pay * (o.pen or 0))
						s.cash -= f
						O.Log(L, ("Contract #%d missed: %s %s%s"):format(o.id, gq(o.q), lower(o.g), f > 0 and (" · penalty " .. fmt(f)) or ""))
						if mine(s, o.id) then
							s.lcmlIds[tostring(o.id)] = nil
							O.MlAdd(s, ci, "miss", ("#%d missed%s"):format(o.id, f > 0 and (" · penalty " .. fmt(f)) or ""), -f)
						end
						table.insert(log, ("📄 Contract #%d in %s missed%s"):format(o.id, city(ci).name, f > 0 and (": " .. fmt(f) .. " penalty") or ""))
					end
				end
				K.ac = ac
			end
		end
	end
	O.LcoTick(s, log, now)
end

-- center-to-center orders (web lco*, S.lco) ---------------------------------------------------------------------------------------
function O.List(s)
	s.lco = type(s.lco) == "table" and s.lco or {}
	return s.lco
end
local function findO(s, id)
	for _, o in ipairs(O.List(s)) do
		if o.id == id then
			return o
		end
	end
	return nil
end
local function hasWh(s, ci)
	return Fleet.HasWh(s, ci)
end
local function smLv(s, ci)
	return require(Shared:WaitForChild("Supermarket")).Lv(s, ci) > 0
end
local function cls(v)
	local V = Fleet.ByKey[v.type]
	return V and V.cls
end
-- web lcoVehicles: idle planes, or idle trucks on the same landmass, parked at the source
function O.Vehicles(s, src, dst)
	local a = {}
	for _, v in ipairs(s.fleet or {}) do
		if v.city == src and Fleet.Idle(v) and (cls(v) == "plane" or (cls(v) == "truck" and Fleet.Landmass(src) == Fleet.Landmass(dst))) then
			table.insert(a, v)
		end
	end
	return a
end
-- web lcoNew
function O.LcoNew(s, dst, src, g, q, vid, sm, log)
	dst, src, q, vid = tonumber(dst), tonumber(src), tonumber(q), tonumber(vid)
	if not (dst and city(dst)) then
		return false, "Pick a destination"
	end
	if not ((sm and smLv(s, dst)) or LC.Get(s, dst) or hasWh(s, dst)) then
		return false, "Pick a city with a warehouse or logistics center"
	end
	local Ls = src and LC.Get(s, src)
	if not Ls or src == dst then
		return false, "Pick another city with a logistics center"
	end
	if not (Data.Goods[g] and (Ls.inv[g] or 0) > 0) then
		return false, ("That center has no %s"):format(Data.Goods[g] and lower(g) or "stock")
	end
	if not (q and q == q and q >= 0.01 and q < 1e12) then
		return false, "Enter an amount"
	end
	local v
	for _, x in ipairs(O.Vehicles(s, src, dst)) do
		if x.id == vid then
			v = x
		end
	end
	if not v then
		return false, ("Pick an idle vehicle parked in %s"):format(city(src).name)
	end
	s.lcoN = (s.lcoN or 0) + 1
	local o = { id = s.lcoN, from = src, to = dst, g = g, q = math.floor(q * 100 + 0.5) / 100, done = 0, v = v.id, st = "run", at = require(Shared:WaitForChild("Fleet")).NOW or os.time(), trips = 0, why = "", sm = sm and 1 or nil }
	local L = O.List(s)
	table.insert(L, 1, o)
	local keep = {}
	for i, x in ipairs(L) do
		if x.st == "run" or i <= 40 then
			table.insert(keep, x)
		end
	end
	s.lco = keep
	v.lco = o.id
	if LC.Get(s, dst) then
		O.LogC(s, dst, ("Order #%d: %s %s requested from %s%s"):format(o.id, gq(o.q), lower(g), city(src).name, sm and " for the supermarket" or ""))
	end
	O.LogC(s, src, ("Order #%d: %s %s to ship to %s%s"):format(o.id, gq(o.q), lower(g), sm and "the supermarket in " or "", city(dst).name))
	O.Step(s, v, require(Shared:WaitForChild("Fleet")).NOW or os.time(), log or {})
	return true, ("Order #%d placed"):format(o.id)
end
local function lcoEnd(s, o, st, log)
	o.st = st
	o["end"] = os.time()
	local msg = st == "done" and "filled" or st == "short" and ("closed: %s ran out (%s of %s delivered)"):format(city(o.from).name, gq(o.done), gq(o.q)) or "cancelled"
	if LC.Get(s, o.to) then
		O.LogC(s, o.to, ("Order #%d %s"):format(o.id, msg))
	end
	table.insert(log, ("📦 Order #%d %s"):format(o.id, msg))
end
function O.LcoCancel(s, id, log)
	local o = findO(s, tonumber(id))
	if not o or o.st ~= "run" then
		return false, "That order is not running"
	end
	lcoEnd(s, o, "cancel", log)
	for _, v in ipairs(s.fleet or {}) do
		if v.lco == o.id and not v.arr then
			O.Step(s, v, os.time(), log)
		end
	end
	return true, ("Order #%d cancelled"):format(o.id)
end
-- web lcoStep: called whenever the order's vehicle is parked
function O.Step(s, v, now, log)
	local o = findO(s, v.lco)
	if not o then
		v.lco = nil
		return
	end
	local A, B = city(o.from), city(o.to)
	if v.arr or not A or not B then
		return
	end
	if o.st == "run" and not (LC.Get(s, o.from) and (LC.Get(s, o.to) or hasWh(s, o.to) or (o.sm and smLv(s, o.to)))) then
		lcoEnd(s, o, "cancel", log)
	end
	local left = o.q - o.done
	local src = LC.Get(s, o.from)
	local have = src and (src.inv[o.g] or 0) or 0
	if v.city == o.from then
		if o.st ~= "run" then
			v.lco = nil
			return
		end
		if left < 0.01 then
			lcoEnd(s, o, "done", log)
			v.lco = nil
			return
		end
		-- web: never close early; wait at the source until a full load (or the last bit of the order) is in stock
		local need = math.min(left, Fleet.CapU(v, o.g, s))
		if have + 1e-9 < need then
			o.why = ("Waiting for stock: %s / %s for a full load"):format(gq(have), gq(need))
			return
		end
		-- the load leaves the center: put it on the depot floor for Fleet.Depart (which pays fuel for the real load), then tag it
		local inv = Fleet.Inv(s, o.from)
		local before = inv[o.g] or 0
		LC.Sub(src, o.g, need)
		inv[o.g] = before + need
		local ok = Fleet.Depart(s, v, o.to, o.g, need)
		-- the depot keeps exactly what it had; the whole load (fractions included) rides on the vehicle, or goes back if it can't leave
		inv[o.g] = before > 0 and before or nil
		if not ok then
			src.inv[o.g] = (src.inv[o.g] or 0) + need
			o.why = "Waiting for fuel money"
			return
		end
		v.cargo = { g = o.g, q = need }
		v.cargo.lco = o.id
		v.arr = v.dep + (v.arr - v.dep) * (1 - O.Speed(s, o.from))
		o.why = ""
		o.trips += 1
		return
	end
	if o.st == "run" and left < 0.01 then
		lcoEnd(s, o, "done", log)
	end
	-- at the destination (or anywhere else): drive back empty to the source, the vehicle's home
	if not Fleet.Depart(s, v, o.from) then
		o.why = "Waiting for fuel money"
	else
		o.why = ""
	end
end
-- web lcoDrop: an order load arrives (Fleet.Run hook): into the center (not for supermarket orders), the rest to the depot
function O.Drop(s, v, d, log)
	local o = findO(s, v.cargo.lco)
	local g, q = v.cargo.g, v.cargo.q
	local fit = 0
	local Ld = LC.Get(s, d)
	if Ld and not (o and o.sm) then
		fit = math.min(q, math.floor(LC.Room(s, d) / Fleet.Tpu(g) * 100) / 100)
		if fit > 0 then
			Ld.inv[g] = (Ld.inv[g] or 0) + fit
		end
	end
	if q - fit > 0 then
		Fleet.EnsureWh(s, d)
		local inv = Fleet.Inv(s, d)
		inv[g] = (inv[g] or 0) + q - fit
	end
	if o and o.sm and smLv(s, d) then
		pcall(function()
			local SM = require(Shared:WaitForChild("Supermarket"))
			SM.Fill(s, d, SM.S(s, d), g, false)
		end)
	end
	if o then
		o.done += q
		if Ld then
			O.Log(Ld, ("Order #%d: %s %s arrived%s · %s/%s"):format(o.id, gq(q), lower(g), q - fit > 0 and (" (%s to the warehouse: center full)"):format(gq(q - fit)) or "", gq(math.min(o.done, o.q)), gq(o.q)))
		end
	end
	table.insert(log, ("%s #%d delivered %d %s to %s (center order)"):format(Fleet.ByKey[v.type].name, v.id, math.floor(q), lower(g), city(d).name))
end
-- parked order vehicles step every tick (web: lcoStep after each arrival and on each runFleet pass)
function O.LcoTick(s, log, now)
	for _, v in ipairs(s.fleet or {}) do
		if v.lco and not v.arr and v.city then
			O.Step(s, v, now, log)
		end
	end
end

-- web smLcSrcs / smAutoLco: "keep stocked from centers" (t.alc): each hour, every on-sale good below its keep target (or shelf max),
-- counting shelf + depot + running orders, gets one order from another owned center that has it and an idle vehicle. Max 3 an hour.
function O.SmSrcs(s, ci)
	local a = {}
	for k, L in pairs(s.lc or {}) do
		local id = tonumber(k)
		if id and id ~= ci and city(id) and type(L) == "table" then
			table.insert(a, id)
		end
	end
	table.sort(a)
	return a
end
function O.SmAuto(s, ci, t, log)
	local SM = require(Shared:WaitForChild("Supermarket"))
	local cap = SM.Cap(s, ci, t)
	local inv = (s.inv or {})[tostring(ci)] or {}
	local n = 0
	for _, g in ipairs(t.ls or {}) do
		if n >= 3 then
			break
		end
		local running = false
		for _, o in ipairs(O.List(s)) do
			if o.to == ci and o.st == "run" and o.sm and o.g == g then
				running = true
			end
		end
		if not running then
			local tg = math.min(cap, tonumber((t.keep or {})[g]) or 0)
			if tg <= 0 then
				tg = cap
			end
			local sh = math.floor(tg - (t.sh[g] or 0) - (inv[g] or 0))
			if sh >= 1 then
				for _, src in ipairs(O.SmSrcs(s, ci)) do
					local hv = (LC.Get(s, src).inv[g] or 0)
					local v = hv >= 1 and O.Vehicles(s, src, ci)[1]
					if v and O.LcoNew(s, ci, src, g, math.min(sh, math.floor(hv)), v.id, true, log) then
						n += 1
						break
					end
				end
			end
		end
	end
	return n
end

-- one handler for every action: lcx(ci, kind, a, x, y, z, w)
--   kind "st": staff (a = mgr|hire|less|fire|lead|train|raise|cut|off, x = 1 hire mgr / worker index)
--   kind "ct": contracts (a = take|end|drop|give|auto|mlall, x = id)
--   kind "lco": new order to ci from center x (a = good, y = amount, z = vehicle id); "lcox": cancel order a
function O.Install(handlers, isDevF)
	-- web data-tx res / cap: hub truck reservations (Shared/Logistics.lua SetRes)
	function handlers.hubres(player, s, ci, k, d)
		return require(Shared:WaitForChild("Logistics")).SetRes(s, ci, k, d)
	end
	function handlers.lcx(player, s, ci, kind, a, x, y, z)
		ci = tonumber(ci)
		if not (ci and city(ci)) then
			return false, "Pick a city"
		end
		local isDev = isDevF and isDevF(player) or false
		local log = {}
		if kind == "lco" then
			return O.LcoNew(s, ci, x, a, y, z, false, log)
		elseif kind == "lcox" then
			return O.LcoCancel(s, a, log)
		end
		local L = LC.Get(s, ci)
		if not L then
			return false, "No logistics center here"
		end
		if kind == "st" then
			return O.Staff(s, ci, a, x)
		elseif kind == "ct" then
			if a == "auto" then
				if not L.mgr then
					return false, "Hire a warehouse manager first"
				end
				L.au = not L.au or nil
				return true, L.au and "Manager runs contracts: on" or "Manager runs contracts: off"
			elseif a == "mlall" then
				L.mlAll = not L.mlAll or nil
				return true, "Updated"
			end
			return O.CtAct(s, ci, a, x, isDev)
		end
		return false, "Unknown action"
	end
end

return O
