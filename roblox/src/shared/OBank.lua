-- Your own bank (web BANKCFG, econMonth, obFound, obMonth, obGenApps, obApprove, obLoanMonth, obDefault, obTierUp, obEmerg, obMoney,
-- profit account, obMgr). One bank month = 15 real minutes. s.ob = owned bank, s.econ = economy cycle.
-- Credit cards (phase 3) and collections (phase 4) included. Margin lending (web OBMG, obMargin) included: o.mg = {on, book, r, ix, int, tot, loss, n}; the stock index comes from OB.IX (set by the server).
-- Manager auto-pricing (web OBMAP, OBMAPMIN, obMgrPrice: o.map 0 off / 1 match market / 2 keep customers), deposit auto-tracker
-- (o.at = 0 or one of BANKCFG.atR) applied at the start of each bank month (web obMonth), and payment-history dots per customer
-- (web obPH: c.ph = {ok, late, def, h}, h = last BANKCFG.phKeep payments, 1 ok / 0 late / -1 default). Loans and cards carry cid.
local OB = {}
OB.C = {
	unlockNW = 15e6, license = 8e6, minCapital = 2e6, monthS = 15 * 60, maxCatchup = 24, histKeep = 36, sampleCap = 200, baseRate = 0.04,
	yieldShare = 0.5, appBase = 12, appRate = 0.012, appLife = 2, premRisk = 0.10, missK = 0.09, missExp = 2.2, rateDef = 10, missDef = 3,
	lmMin = -0.02, lmMax = 0.08, rateSens = 30, rateRef = 0.5, growBase = 60, growRate = 0.12, churn = 0.02, depAdj = 0.25, custCost = 3,
	econ = {
		{ n = "Boom", dur = { 8, 16 }, def = 0.75, dem = 1.25, dep = 1.08, corp = 1.3, shock = 0.5, cb = 0.01, nx = { 2 } },
		{ n = "Normal", dur = { 12, 28 }, def = 1, dem = 1, dep = 1, corp = 1, shock = 1, cb = nil, nx = { 3 } },
		{ n = "Slowdown", dur = { 6, 12 }, def = 1.5, dem = 0.8, dep = 0.96, corp = 0.8, shock = 2, cb = -0.005, nx = { 4 } },
		{ n = "Recession", dur = { 6, 14 }, def = 2.6, dem = 0.55, dep = 0.88, corp = 0.6, shock = 3.5, cb = -0.015, nx = { 5 } },
		{ n = "Recovery", dur = { 6, 12 }, def = 1.2, dem = 1.05, dep = 0.97, corp = 0.9, shock = 1, cb = 0.0025, nx = { 1, 2 } },
	},
	baseMin = 0.005, baseMax = 0.09, lmFair = 0.03, rateDem = 8, advSel = 20, demMin = 0.25,
	reqRes = 0.10, confLow = 1.5, confUp = 0.3, bigLoss = 0.05, runRR = 0.10, runRep = 40, runP = 0.35, runDur = { 3, 6 }, runOut = { 0.08, 0.16 },
	emergPen = 0.04, emergMax = 0.5, shockP = 0.04, shockDep = { 0.04, 0.12 }, shockRisk = 1.2, capRatio = 0.08,
	tiers = {
		{ n = "Small", ccap = 300, lcap = 450, acap = 40, amul = 1, opex = 12000, cap = 3000, avgDep = 30000, maxLoan = 250000, corp = false, minCap = 2e6 },
		{ n = "Regional", ccap = 500, lcap = 700, acap = 50, amul = 1.5, opex = 80000, cap = 15000, avgDep = 25000, maxLoan = 5e6, corp = true, minCap = 5e6, req = { cap = 4e6, cust = 2500, loans = 0 } },
		{ n = "Major", ccap = 900, lcap = 900, acap = 60, amul = 2.5, opex = 400000, cap = 250000, avgDep = 40000, maxLoan = 1e8, corp = true, minCap = 5e7, req = { cap = 5e7, cust = 12000, loans = 2e7 } },
	},
	mgrPay = 60000, mgrBuf = 1.25, mgrCollX = 2, mgrSetP = 0.15,
	cappBase = 4, cappRate = 0.006, cappCap = 20, cardBase = 0.10, cardPrem = 0.12, cmMin = -0.05, cmMax = 0.10, cmFair = 0.03,
	cardLim = { 0.04, 0.20 }, cardMaxLim = { 25000, 100000, 500000 }, cardSpend = { 0.05, 0.35 }, cardMin = 0.03, cardMinAbs = 25, cardFull = 0.35,
	cardMissMul = 1.3, cardMissDef = 3, cardIx = 0.012, phKeep = 24, atR = { 0.4, 0.5, 0.6, 0.75 },
	collCap = 100, collBase = 0.45, collRisk = 0.6, collShare = 0.6, collDecay = 0.65, collFee = 0.04, collFeeMin = 250, setPct = 0.3, setBonus = 0.3,
}
local C = OB.C
local N1 = { "Alex", "Sam", "Maria", "Chen", "Priya", "Omar", "Lena", "Jules", "Kofi", "Yuki", "Ivan", "Sofia", "Noah", "Aisha", "Mateo", "Hana" }
local N2 = { "Smith", "Tremblay", "Garcia", "Wong", "Patel", "Haddad", "Muller", "Rossi", "Mensah", "Sato", "Novak", "Silva", "Kim", "Diallo", "Lopez", "Berg" }
local CO = { "Logistics", "Foods", "Tech", "Holdings", "Motors", "Textiles", "Media", "Pharma", "Energy", "Retail" }
local function money(n)
	n = math.floor(n + 0.5)
	local s = tostring(math.abs(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return (n < 0 and "-$" or "$") .. s
end
local function rnd(r)
	return math.random(r[1], r[2])
end
local function pick(t)
	return t[math.random(#t)]
end

function OB.Econ(s)
	s.econ = s.econ or { base = C.baseRate, ph = 2, left = 18, mult = 1, m = 0 }
	return s.econ
end
local function ph(s)
	return C.econ[OB.Econ(s).ph] or C.econ[2]
end
OB.Ph = ph
local function econMonth(s, log)
	local E = OB.Econ(s)
	E.m += 1
	E.left -= 1
	if E.left <= 0 then
		local np = pick(ph(s).nx)
		local p, b0 = C.econ[np], E.base
		E.ph, E.left = np, rnd(p.dur)
		E.base = math.clamp(p.cb == nil and E.base + (C.baseRate - E.base) * 0.5 or E.base + p.cb, C.baseMin, C.baseMax)
		table.insert(log, ("Bank: economy enters %s. Central bank rate %.2f%% → %.2f%%"):format(p.n, b0 * 100, E.base * 100))
	end
	E.mult = ph(s).def
end
local function T(o)
	return C.tiers[o.tier]
end
OB.T = T
function OB.LoanBal(o)
	local t = 0
	for _, l in ipairs(o.loans) do
		t += l.bal or 0
	end
	for _, c in ipairs(o.cards or {}) do
		t += c.bal or 0
	end
	return t
end
local function fix(o)
	o.cards, o.capps, o.coll = o.cards or {}, o.capps or {}, o.coll or {}
	o.cm, o.rcv, o.cfee = o.cm or 0, o.rcv or 0, o.cfee or 0
	o.map, o.at = tonumber(o.map) or 0, tonumber(o.at) or 0
end
OB.Fix = fix
-- web OBMAP / OBMAPMIN / obMgrPrice: manager auto-pricing, needs a hired manager
OB.MAP = { "Off", "Match market", "Keep customers" }
OB.MAPMIN = 0.015 -- Keep customers never prices loans or cards below +1.5% margin, so the bank stays profitable
local function r4(x)
	return math.floor(x * 1e4 + 0.5) / 1e4
end
function OB.MgrPrice(s, o)
	if not (o and o.mgr and (o.map or 0) > 0) then
		return
	end
	local mk = r4(OB.Econ(s).base * C.rateRef)
	if o.map == 1 then
		o.lm, o.cm = C.lmFair, C.cmFair
		if not ((o.at or 0) > 0) then
			o.depRate = mk
		end
	else
		o.lm = math.max(OB.MAPMIN, math.min(o.lm, C.lmFair))
		o.cm = math.max(OB.MAPMIN, math.min(o.cm or 0, C.cmFair))
		if not ((o.at or 0) > 0) then
			o.depRate = math.max(o.depRate, mk)
		end
	end
	o.depRate = math.clamp(o.depRate, 0, 0.15)
end
-- web obPH: record a payment (k = "ok" | "late" | "def") on customer c's history
function OB.PH(c, k)
	if type(c) ~= "table" then
		return
	end
	local p = type(c.ph) == "table" and c.ph or { ok = 0, late = 0 }
	c.ph = p
	p[k] = (p[k] or 0) + 1
	p.h = type(p.h) == "table" and p.h or {}
	table.insert(p.h, k == "ok" and 1 or k == "late" and 0 or -1)
	while #p.h > C.phKeep do
		table.remove(p.h, 1)
	end
end
local function custMap(o)
	local m = {}
	for _, c in ipairs(o.customers or {}) do
		m[c.id] = c
	end
	return m
end
OB.CustMap = custMap
function OB.Equity(o)
	return o.reserves + OB.LoanBal(o) + (o.mg and o.mg.book or 0) - o.deposits - o.emerg
end
function OB.RR(o)
	return o.deposits > 0 and o.reserves / o.deposits or 9
end
function OB.MinEq(o)
	return math.max(T(o).minCap, o.deposits * C.capRatio)
end
function OB.Free(o)
	return math.max(0, math.min(o.reserves, OB.Equity(o) - OB.MinEq(o)))
end
function OB.Appeal(s, o)
	return math.clamp(1 + (o.depRate - OB.Econ(s).base * C.rateRef) * C.rateSens + (o.rep - 50) / 100, 0.05, 2.5)
end
local function LX(o)
	return math.max(0, o.lm - C.lmFair)
end
local function dem(s, x)
	return math.max(C.demMin, (1 - x * C.rateDem) * ph(s).dem)
end
function OB.Miss(s, rk, rate)
	return math.min(0.9, C.missK * rk ^ C.missExp * (1 + math.max(0, rate - OB.Econ(s).base) * C.rateDef) * (OB.Econ(s).mult or 1))
end
local function payment(P, r, n)
	local i = r / 12
	return i > 0 and P * i / (1 - (1 + i) ^ -n) or P / n
end
function OB.Risk(rk)
	return rk < 0.3 and "Low" or rk < 0.55 and "Medium" or "High"
end
function OB.ExpRet(s, a)
	return a.rate - math.min(1, OB.Miss(s, a.risk, a.rate) * 12 / C.missDef)
end
local function cust(o)
	local t = T(o)
	local corp = t.corp and math.random() < 0.12
	local r = math.random()
	local cr = math.floor(300 + 550 * math.random() ^ 0.7 + 0.5)
	o.cid += 1
	local risk = math.floor((1 - (cr - 300) / 550) * 100 + 0.5) / 100
	if corp then
		return { n = pick(N2) .. " " .. pick(CO), ty = "c", cr = cr, inc = math.floor(5e5 + r * 2e7), risk = risk, id = o.cid }
	end
	return { n = pick(N1) .. " " .. pick(N2), ty = "i", cr = cr, inc = math.floor(2e4 + r * r * 3e5), risk = risk, id = o.cid }
end
local function pickCust(o, x)
	for _ = 1, 4 do
		local c = (#o.customers > 0 and math.random() < 0.5) and o.customers[math.random(#o.customers)] or cust(o)
		if math.random() >= math.min(0.9, x * C.advSel * (1 - c.risk)) then
			return c
		end
	end
	return nil
end
local function genApps(s, o)
	local t, x = T(o), LX(o)
	local keep = {}
	for _, a in ipairs(o.apps) do
		if a.exp >= o.m then
			table.insert(keep, a)
		end
	end
	o.apps = keep
	local n = math.floor((C.appBase + o.nc * C.appRate) * (0.6 + math.random() * 0.8) * dem(s, x) + 0.5)
	while n > 0 and #o.apps < t.acap do
		n -= 1
		local c = pickCust(o, x)
		if c and not (c.ty == "c" and not t.corp) then
			local corp = c.ty == "c"
			local amt = math.floor(math.min(t.maxLoan, c.inc * t.amul * (corp and (0.2 + math.random() * 1.3) * ph(s).corp or 0.5 + math.random() * 2.5)) / 100) * 100
			if amt >= 1000 then
				local term = corp and 24 + math.random(0, 7) * 12 or 12 + math.random(0, 4) * 12
				local rate = math.max(0.005, math.floor((OB.Econ(s).base + o.lm + c.risk * C.premRisk) * 1e4 + 0.5) / 1e4)
				o.cid += 1
				table.insert(o.apps, { id = o.cid, cid = c.id, n = c.n, ty = c.ty, cr = c.cr, risk = c.risk, amt = amt, term = term, rate = rate, exp = o.m + C.appLife })
			end
		end
	end
end
function OB.Elig(o, a)
	return a.cr >= o.crit.cr and a.risk <= o.crit.rk
end
function OB.Approve(o, id)
	for i, a in ipairs(o.apps) do
		if a.id == id then
			if #o.loans >= T(o).lcap then
				return false, "Loan book full"
			end
			if o.reserves < a.amt then
				return false, "Reserves can't cover this loan"
			end
			o.reserves -= a.amt
			table.remove(o.apps, i)
			table.insert(o.loans, { id = a.id, cid = a.cid, n = a.n, ty = a.ty, cr = a.cr, risk = a.risk, amt = a.amt, term = a.term, rate = a.rate, pay = math.floor(payment(a.amt, a.rate, a.term) * 100 + 0.5) / 100, bal = a.amt, st = "active", miss = 0 })
			o.nl = (o.nl or 0) + a.amt
			return true, ("Loan approved: %s to %s"):format(money(a.amt), a.n)
		end
	end
	return false, "Application gone"
end
local function default(s, o, x, src, cm)
	x.st = "defaulted"
	if x.cid then
		OB.PH((cm or custMap(o))[x.cid], "def")
	end
	o.wo = (o.wo or 0) + x.bal
	o.nd = (o.nd or 0) + 1
	o.dtot = (o.dtot or 0) + x.bal
	if x.bal < 1 then
		return
	end
	fix(o)
	if #o.coll >= C.collCap then
		local j = 1
		for i, k in ipairs(o.coll) do
			if k.st ~= "open" then
				j = i
				break
			end
		end
		table.remove(o.coll, j)
	end
	o.cid += 1
	table.insert(o.coll, { id = o.cid, src = src or "loan", n = x.n, cr = x.cr, risk = x.risk, owed = math.floor(x.bal * 100 + 0.5) / 100, p = math.clamp(C.collBase * (1 - x.risk * C.collRisk) / (OB.Econ(s).mult or 1), 0.02, 0.9), att = 0, st = "open", rec = 0 })
end
function OB.CFee(k)
	return math.max(C.collFeeMin, k.owed * C.collFee)
end
function OB.CER(k)
	return k.owed * k.p * C.collShare
end
function OB.Collect(o, id, set)
	for _, k in ipairs(o.coll) do
		if k.id == id and k.st == "open" then
			local fee = OB.CFee(k)
			if o.reserves < fee then
				return false, "Reserves can't cover the collection fee"
			end
			o.reserves -= fee
			o.cfee += fee
			k.att += 1
			if math.random() < (set and math.min(0.95, k.p + C.setBonus) or k.p) then
				local v = k.owed * (set and C.setPct or C.collShare)
				k.rec += v
				o.reserves += v
				o.rcv += v
				k.st = set and "settled" or "recovered"
				return true, ("Recovered %s from %s"):format(money(v), k.n)
			end
			k.p = math.max(0.01, k.p * C.collDecay)
			return false, "Collection attempt failed"
		end
	end
	return false, "Case closed"
end
-- credit cards
local function genCApps(s, o)
	local t, x = T(o), math.max(0, o.cm - C.cmFair)
	local keep = {}
	for _, a in ipairs(o.capps) do
		if a.exp >= o.m then
			table.insert(keep, a)
		end
	end
	o.capps = keep
	local n = math.floor((C.cappBase + o.nc * C.cappRate) * (0.6 + math.random() * 0.8) * dem(s, x) + 0.5)
	while n > 0 and #o.capps < C.cappCap * t.acap / 30 do
		n -= 1
		local c = pickCust(o, x)
		if c and c.ty ~= "c" then
			local lim = math.floor(math.min(C.cardMaxLim[o.tier], c.inc * (C.cardLim[1] + math.random() * (C.cardLim[2] - C.cardLim[1]))) / 100) * 100
			if lim >= 500 then
				o.cid += 1
				table.insert(o.capps, { id = o.cid, cid = c.id, n = c.n, cr = c.cr, risk = c.risk, lim = lim, rate = math.floor((OB.Econ(s).base + C.cardBase + o.cm + c.risk * C.cardPrem) * 1e4 + 0.5) / 1e4, exp = o.m + C.appLife })
			end
		end
	end
end
function OB.CExp(s, a)
	return a.rate - math.min(1, OB.Miss(s, a.risk, a.rate) * C.cardMissMul * 12 / C.cardMissDef)
end
function OB.CApprove(o, id)
	for i, a in ipairs(o.capps) do
		if a.id == id then
			if #o.cards >= T(o).ccap then
				return false, "Card book full"
			end
			if o.reserves < a.lim * 0.3 then
				return false, "Reserves too low to back this card"
			end
			table.remove(o.capps, i)
			table.insert(o.cards, { id = a.id, cid = a.cid, n = a.n, cr = a.cr, risk = a.risk, lim = a.lim, rate = a.rate, bal = 0, sp = 0, min = 0, st = "active", miss = 0, full = math.random() < C.cardFull * (1 - a.risk) * 1.5 })
			return true, ("Card approved: %s limit for %s"):format(money(a.lim), a.n)
		end
	end
	return false, "Application gone"
end
local function cardMonth(s, o)
	local ci, ix = 0, 0
	local cm = custMap(o)
	local keep = {}
	for _, c in ipairs(o.cards) do
		local i = c.bal * c.rate / 12
		c.bal += i
		ci += i
		local sp = c.st == "late" and 0 or math.min(math.max(0, c.lim - c.bal), math.max(0, o.reserves), c.lim * (C.cardSpend[1] + math.random() * (C.cardSpend[2] - C.cardSpend[1])))
		c.bal += sp
		c.sp = sp
		o.reserves -= sp
		ix += sp * C.cardIx
		local due = c.bal
		c.min = due < 1 and 0 or math.min(due, math.max(C.cardMinAbs, due * C.cardMin + i))
		local gone = false
		if due < 1 then
			c.bal = 0
		elseif math.random() < OB.Miss(s, c.risk, c.rate) * C.cardMissMul then
			c.miss += 1
			c.st = "late"
			OB.PH(cm[c.cid], "late")
			if c.miss >= C.cardMissDef then
				default(s, o, c, "card", cm)
				gone = true
			end
		else
			local pay = c.full and due or math.min(due, c.min + (due - c.min) * math.random() * (1 - c.risk) * 0.6)
			c.bal -= pay
			o.reserves += pay
			c.st = "active"
			OB.PH(cm[c.cid], "ok")
		end
		if not gone then
			table.insert(keep, c)
		end
	end
	o.cards = keep
	return ci, ix
end
local function loanMonth(s, o)
	local li = 0
	local cm = custMap(o)
	local keep = {}
	for _, x in ipairs(o.loans) do
		local i = x.bal * x.rate / 12
		if math.random() < OB.Miss(s, x.risk, x.rate) then
			x.miss += 1
			x.st = "late"
			OB.PH(cm[x.cid], "late")
			if x.miss >= C.missDef then
				default(s, o, x, "loan", cm)
			end
		else
			OB.PH(cm[x.cid], "ok")
			local pr = math.min(x.bal, x.pay - i)
			x.bal -= pr
			li += i
			o.reserves += pr
			if x.st == "late" then
				x.st = "active"
			end
			if x.bal < 1 then
				x.st = "paid"
				o.reserves += x.bal
				x.bal = 0
			end
		end
		if x.st ~= "paid" and x.st ~= "defaulted" then
			table.insert(keep, x)
		end
	end
	o.loans = keep
	return li
end
local function tierUp(o, log)
	local nx = C.tiers[o.tier + 1]
	if nx and o.capital >= nx.req.cap and o.nc >= nx.req.cust and OB.LoanBal(o) >= nx.req.loans then
		o.tier += 1
		o.rep = math.min(100, o.rep + 5)
		table.insert(log, ("Bank: %s is now a %s bank!"):format(o.name, nx.n))
	end
end
local function mgr(s, o, log)
	local t = T(o)
	o.reserves -= C.mgrPay
	local floor = function()
		return o.deposits * C.reqRes * C.mgrBuf
	end
	local list = {}
	for _, a in ipairs(o.apps) do
		if OB.Elig(o, a) then
			table.insert(list, a)
		end
	end
	table.sort(list, function(x, y)
		return OB.ExpRet(s, x) > OB.ExpRet(s, y)
	end)
	local nl = 0
	for _, a in ipairs(list) do
		if #o.loans >= t.lcap then
			break
		end
		if o.reserves - a.amt >= floor() and OB.Approve(o, a.id) then
			nl += 1
		end
	end
	local cl = {}
	for _, a in ipairs(o.capps) do
		if OB.Elig(o, a) then
			table.insert(cl, a)
		end
	end
	table.sort(cl, function(x, y)
		return OB.CExp(s, x) > OB.CExp(s, y)
	end)
	for _, a in ipairs(cl) do
		if #o.cards >= t.ccap then
			break
		end
		if o.reserves - a.lim * 0.3 >= floor() then
			OB.CApprove(o, a.id)
		end
	end
	for _, k in ipairs(o.coll) do
		if k.st == "open" and OB.CER(k) >= OB.CFee(k) * C.mgrCollX and o.reserves - OB.CFee(k) >= floor() then
			OB.Collect(o, k.id, k.p < C.mgrSetP)
		end
	end
	if o.emerg > 0 then
		local v = math.max(0, math.min(o.emerg, o.reserves - floor()))
		o.emerg -= v
		o.reserves -= v
	end
	if nl > 0 then
		table.insert(log, ("Bank: manager at %s approved %d loan%s"):format(o.name, nl, nl == 1 and "" or "s"))
	end
end
OB.MG = { rates = { 0.08, 0.12, 0.18 }, cap = 0.25, per = 25000, grow = 0.3, crash = 0.08 }
OB.IX = 1000 -- stock index (average price over starting price x 1000), refreshed by the server
function OB.MgS(o)
	local g = type(o.mg) == "table" and o.mg or { on = false, book = 0, r = 2, ix = 0, int = 0, tot = 0, loss = 0, n = 0 }
	o.mg = g
	return g
end
-- margin loans to stock traders: interest each month, losses when the index falls more than 8% in a month
function OB.Margin(s, log, dev)
	local o = s.ob
	local g = OB.MgS(o)
	local ix = OB.IX
	local drop = g.ix > 0 and 1 - ix / g.ix or 0
	g.ix, g.int = ix, 0
	if not g.on then
		if g.book > 0 then
			o.reserves += g.book
			g.book = 0
		end
		g.n = 0
		return
	end
	if drop > OB.MG.crash and g.book > 0 and not dev then
		local l = g.book * math.min(0.5, (drop - OB.MG.crash) * 2)
		g.book -= l
		g.loss += l
		table.insert(log, ("📉 Margin calls: stocks fell %d%% and %s lost $%d on margin loans"):format(math.floor(drop * 100 + 0.5), o.name or "your bank", math.floor(l)))
	end
	local rate = OB.MG.rates[g.r] or 0.12
	local int = g.book * rate / 12
	if int > 0 then
		o.pacct = (o.pacct or 0) + int
		o.ptot = (o.ptot or 0) + int
		g.int = int
		g.tot += int
	end
	local dem = ({ 1.4, 1, 0.6 })[g.r] or 1
	local want = math.max(0, (o.nc or 0) * OB.MG.per * dem)
	local step = (want - g.book) * OB.MG.grow
	if step > 0 then
		step = math.min(step, OB.Free(o) * OB.MG.cap, math.max(0, o.reserves - o.deposits * C.reqRes * 1.1))
	end
	if step ~= 0 then
		o.reserves -= step
		g.book += step
	end
	g.n = math.floor(g.book / OB.MG.per + 0.5)
	o.capital = OB.Equity(o)
end
function OB.Month(s, log)
	local o = s.ob
	econMonth(s, log)
	fix(o)
	-- web obMonth: manager auto-pricing, then the deposit auto-tracker wins for the deposit rate
	OB.MgrPrice(s, o)
	if o.at > 0 then
		o.depRate = math.clamp(r4(OB.Econ(s).base * o.at), 0, 0.15)
	end
	o.nd, o.wo = 0, 0
	local t, b, a, E = T(o), OB.Econ(s).base, OB.Appeal(s, o), ph(s)
	local add = math.max(0, math.floor((C.growBase + o.nc * C.growRate) * a * (1 - o.nc / t.cap) + 0.5))
	local lose = math.floor(o.nc * C.churn / a + 0.5)
	o.nc = math.clamp(o.nc + add - lose, 0, t.cap)
	for _ = 1, math.min(add, 20) do
		if #o.customers < C.sampleCap then
			table.insert(o.customers, cust(o))
		else
			o.customers[math.random(#o.customers)] = cust(o)
		end
	end
	if o.run > 0 then
		o.run -= 1
		local ro = o.deposits * (C.runOut[1] + math.random() * (C.runOut[2] - C.runOut[1]))
		o.deposits -= ro
		o.reserves -= ro
		if o.run == 0 then
			table.insert(log, "Bank: the run on " .. o.name .. " is over")
		end
	else
		local tgt = o.nc * t.avgDep * math.min(1.3, 0.7 + 0.3 * a) * E.dep
		local dd = (tgt - o.deposits) * C.depAdj
		o.deposits = math.max(0, o.deposits + dd)
		o.reserves += dd
	end
	if t.corp and math.random() < C.shockP * E.shock then
		local cl = {}
		for _, x in ipairs(o.loans) do
			if x.ty == "c" then
				table.insert(cl, x)
			end
		end
		local x = (#cl > 0 and math.random() < 0.5) and cl[math.random(#cl)] or nil
		if x and math.random() < math.min(1, x.risk * C.shockRisk) then
			table.insert(log, ("Bank: %s defaulted on a %s corporate loan"):format(x.n, money(x.bal)))
			default(s, o, x, "loan")
			local keep = {}
			for _, y in ipairs(o.loans) do
				if y ~= x then
					table.insert(keep, y)
				end
			end
			o.loans = keep
		else
			local v = o.deposits * (C.shockDep[1] + math.random() * (C.shockDep[2] - C.shockDep[1]))
			o.deposits -= v
			o.reserves -= v
			table.insert(log, ("Bank: a corporate client pulled %s in deposits"):format(money(v)))
		end
	end
	local ry = math.max(0, o.reserves) * b * C.yieldShare / 12
	fix(o)
	local li = loanMonth(s, o)
	local ci, ix = cardMonth(s, o)
	local rc, cf = o.rcv, o.cfee
	o.rcv, o.cfee = 0, 0
	local inc = ry + li + ci + ix
	local exp = o.deposits * o.depRate / 12 + t.opex + o.nc * C.custCost + o.emerg * (b + C.emergPen) / 12
	local p = inc - exp - (o.wo or 0) + rc - cf
	o.reserves += inc - ci - exp
	o.capital = OB.Equity(o)
	o.m += 1
	OB.Margin(s, log, s.devp ~= nil)
	genApps(s, o)
	genCApps(s, o)
	local sw = 0
	if p > 0 and o.run == 0 and o.emerg == 0 and o.reserves > 0 then
		sw = math.max(0, math.min(p * (o.psweep or 0.5), OB.Free(o), o.reserves - o.deposits * C.reqRes * 1.1))
		if sw >= 1 then
			o.reserves -= sw
			o.pacct = (o.pacct or 0) + sw
			o.ptot = (o.ptot or 0) + sw
			o.capital = OB.Equity(o)
		else
			sw = 0
		end
	end
	local rr = OB.RR(o)
	o.rep = math.clamp(o.rep + (p > 0 and 0.4 or -0.8) + (a - 1) * 0.5 - (o.emerg > 0 and 1 or 0) - (o.reserves < 0 and 5 or 0) - (rr < C.reqRes and C.confLow or 0)
		- (p < -math.max(1e5, o.capital * C.bigLoss) and 3 or 0) - (o.run > 0 and 2 or 0) + ((rr >= C.reqRes and p > 0 and o.emerg == 0) and C.confUp or 0), 0, 100)
	if o.run == 0 and o.deposits > 0 and (rr < C.runRR or o.reserves < 0) and o.rep < C.runRep and math.random() < C.runP then
		o.run = rnd(C.runDur)
		table.insert(log, "Bank: ⚠ bank run! Depositors are pulling money out of " .. o.name)
	end
	if (o.nd or 0) > 0 then
		table.insert(log, ("Bank: %d loan%s defaulted at %s (%s written off)"):format(o.nd, o.nd > 1 and "s" or "", o.name, money(o.wo)))
	end
	o.last = { p = p, inc = inc, exp = exp, add = add, lose = lose, li = li, wo = o.wo, ry = ry, sw = sw }
	table.insert(o.hist, { m = o.m, p = math.floor(p), r = math.floor(o.reserves), dep = math.floor(o.deposits), c = o.nc })
	while #o.hist > C.histKeep do
		table.remove(o.hist, 1)
	end
	tierUp(o, log)
	if o.mgr then
		mgr(s, o, log)
	end
end
function OB.Tick(s, log)
	local o = s.ob
	if not o then
		return
	end
	local now = os.time()
	local n = (now - o.t) // C.monthS
	if n <= 0 then
		return
	end
	if n > C.maxCatchup then
		n = C.maxCatchup
		o.t = now - (now - o.t) % C.monthS
	else
		o.t += n * C.monthS
	end
	for _ = 1, n do
		OB.Month(s, log)
	end
end

function OB.Act(s, a, x, y, nw, cityName)
	local o = s.ob
	if a == "found" then
		if o then
			return false, "You already own a bank"
		end
		if nw < C.unlockNW then
			return false, "Needs " .. money(C.unlockNW) .. " net worth"
		end
		local cost = C.license + C.minCapital
		if s.cash < cost then
			return false, ("Needs %s cash (license + capital)"):format(money(cost))
		end
		s.cash -= cost
		local nm = tostring(x or ""):sub(1, 28)
		if nm == "" then
			nm = (cityName or "Meridia") .. " Trust"
		end
		s.ob = { name = nm, tier = 1, run = 0, capital = C.minCapital, reserves = C.minCapital, deposits = 0, depRate = 0.02, loans = {}, rep = 50, emerg = 0, customers = {}, nc = 0, hist = {}, t = os.time(), m = 0, div = 0, inj = 0, cid = 0, apps = {}, crit = { cr = 620, rk = 0.5 }, lm = 0.03, pacct = 0, ptot = 0 }
		for _ = 1, 5 do
			table.insert(s.ob.customers, cust(s.ob))
		end
		return true, s.ob.name .. " is open for business!"
	end
	if not o then
		return false, "Found a bank first"
	end
	fix(o)
	if a == "capprove" then
		return OB.CApprove(o, tonumber(x))
	elseif a == "capproveall" then
		local ids, k = {}, 0
		for _, ap in ipairs(o.capps) do
			if OB.Elig(o, ap) then
				table.insert(ids, ap.id)
			end
		end
		for _, id in ipairs(ids) do
			if OB.CApprove(o, id) then
				k += 1
			end
		end
		return k > 0, k > 0 and ("Approved %d card%s"):format(k, k > 1 and "s" or "") or "No eligible card applications"
	elseif a == "cm" then
		o.cm = math.clamp(o.cm + (tonumber(x) or 0), C.cmMin, C.cmMax)
		return true, ("Card margin %+.2f%%"):format(o.cm * 100)
	elseif a == "collect" then
		return OB.Collect(o, tonumber(x), y == "set")
	elseif a == "cclose" then
		for _, k in ipairs(o.coll) do
			if k.id == tonumber(x) and k.st == "open" then
				k.st = "closed"
				return true, "Case closed"
			end
		end
		return false, "Case closed"
	elseif a == "approve" then
		return OB.Approve(o, tonumber(x))
	elseif a == "approveall" then
		local k = 0
		local ids = {}
		for _, ap in ipairs(o.apps) do
			if OB.Elig(o, ap) then
				table.insert(ids, ap.id)
			end
		end
		for _, id in ipairs(ids) do
			if OB.Approve(o, id) then
				k += 1
			end
		end
		return k > 0, k > 0 and ("Approved %d loan%s"):format(k, k > 1 and "s" or "") or "No eligible applications"
	elseif a == "reject" then
		for i, ap in ipairs(o.apps) do
			if ap.id == tonumber(x) then
				table.remove(o.apps, i)
				return true, "Application rejected"
			end
		end
		return false, "Application gone"
	elseif a == "deprate" then
		o.depRate = math.clamp(o.depRate + (tonumber(x) or 0), 0, 0.15)
		return true, ("Deposit rate %.2f%%"):format(o.depRate * 100)
	elseif a == "lm" then
		o.lm = math.clamp(o.lm + (tonumber(x) or 0), C.lmMin, C.lmMax)
		return true, ("Loan margin %+.2f%%"):format(o.lm * 100)
	elseif a == "crit" then
		o.crit.cr = math.clamp(o.crit.cr + (tonumber(x) or 0), 300, 850)
		return true, "Minimum credit score " .. o.crit.cr
	elseif a == "emerg" then
		local v = tonumber(x) or 0
		if v > 0 then
			v = math.min(v, T(o).minCap + o.deposits * C.emergMax - o.emerg)
			if v < 1 then
				return false, "Emergency credit limit reached"
			end
			o.emerg += v
			o.reserves += v
			o.capital = OB.Equity(o)
			return true, "Borrowed " .. money(v) .. " from the central bank"
		end
		v = math.min(o.emerg, math.max(0, o.reserves))
		if v < 1 then
			return false, o.emerg > 0 and "No reserves to repay with" or "Nothing to repay"
		end
		o.emerg -= v
		o.reserves -= v
		o.capital = OB.Equity(o)
		return true, "Repaid " .. money(v) .. " to the central bank"
	elseif a == "inject" then
		local v = tonumber(x) or 0
		if v ~= v then
			v = 0
		end
		v = math.min(v, math.max(0, s.cash))
		if v <= 0 then
			return false, "No cash"
		end
		s.cash -= v
		o.reserves += v
		o.inj += v
		o.capital = OB.Equity(o)
		return true, ("Injected %s into %s"):format(money(v), o.name)
	elseif a == "div" then
		local v = OB.Free(o)
		if v <= 0 then
			return false, "No excess capital to pay out"
		end
		o.reserves -= v
		s.cash += v
		o.div += v
		o.capital = OB.Equity(o)
		return true, "Dividend paid: " .. money(v)
	elseif a == "mgon" then
		local g = OB.MgS(o)
		g.on = not g.on
		return true, g.on and "Margin desk open: the book fills over the next months" or "Margin desk closed: loans are called in next month"
	elseif a == "mgrate" then
		local g = OB.MgS(o)
		g.r = g.r % 3 + 1
		return true, ("Margin rate %d%% a year"):format(OB.MG.rates[g.r] * 100)
	elseif a == "pwd" then
		local v = o.pacct or 0
		if v < 1 then
			return false, "The profit account is empty"
		end
		o.pacct = 0
		s.cash += v
		return true, ("Withdrew %s profit from %s"):format(money(v), o.name)
	elseif a == "mgr" then
		o.mgr = not o.mgr
		return true, o.mgr and ("Manager hired (%s a month)"):format(money(C.mgrPay)) or "Manager let go"
	elseif a == "obmap" then
		-- web obmap: 0 off, 1 match market, 2 keep customers; applied now and at the start of each month (needs a manager)
		local v = tonumber(x)
		if not v or v ~= math.floor(v) or v < 0 or v > 2 then
			return false, "Unknown setting"
		end
		o.map = v
		OB.MgrPrice(s, o)
		return true, "Auto-pricing: " .. OB.MAP[v + 1] .. ((v > 0 and not o.mgr) and " (hire a manager to use it)" or "")
	elseif a == "obat" then
		-- web obat: deposit rate = base x ratio every month (0 = manual)
		local v = tonumber(x)
		local ok = v == 0
		for _, r in ipairs(C.atR) do
			ok = ok or v == r
		end
		if not ok then
			return false, "Unknown ratio"
		end
		o.at = v
		if v > 0 then
			o.depRate = math.clamp(r4(OB.Econ(s).base * v), 0, 0.15)
			return true, ("Deposit rate tracks the base rate × %s: %.2f%%"):format(tostring(v), o.depRate * 100)
		end
		return true, "Deposit rate is manual again"
	end
	return false, "Unknown action"
end
return OB
