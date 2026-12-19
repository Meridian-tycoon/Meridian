-- Bank: credit score, loans and the credit card. A Luau copy of index.html's bank
-- (creditFactors, creditScore, scoreBand, loanRate, cardRate, LOANT, loanMax, applyLoan,
-- applyCard, bankHour, repayLoan, payCard, cardCover). One "hour" is one real hour, like the web.
local Data = require(script.Parent:WaitForChild("GameData"))
local Config = require(script.Parent:WaitForChild("Config"))
local Economy = require(script.Parent:WaitForChild("Economy"))
local Life = require(script.Parent:WaitForChild("Life"))

local Bank = {}
local HR = 3600
local function now()
	return Bank.NOW or os.time() -- Bank.NOW: the simulated hour during the offline catch-up (Shared/Offline.lua)
end
local function hrsAgo(t)
	return (now() - t) / HR
end

function Bank.State(s)
	s.bank = s.bank or { lates = {}, ontime = 0, inq = {}, loans = {}, card = nil, first = 0, hist = {}, lid = 1 }
	return s.bank
end

-- Money per real hour from the job and profitable businesses (incomeHr).
function Bank.IncomeHr(s)
	local v = 0
	if s.job then
		v += Life.Wage(Life.JobByKey[s.job.k], Data.Cities[s.job.city])
	end
	for _, b in ipairs(s.biz or {}) do
		v += math.max(0, Economy.Profit(b, s)) * 3600 / Config.DaySeconds
	end
	local HQ = require(script.Parent:WaitForChild("HQ"))
	for _, x in ipairs(s.shops or {}) do
		v += math.max(0, HQ.ShopProfit(s, x))
	end
	return v
end
function Bank.BizAssets(s)
	local a = 0
	local Retail = require(script.Parent:WaitForChild("Retail"))
	for _, x in ipairs(s.shops or {}) do
		a += Retail.Value(Retail.ByKey[x.k], Data.Cities[x.city], x.level or 1, x.ls) / 0.75
	end
	for _, b in ipairs(s.biz or {}) do
		local op, c = Economy.OpByKey[b.op], Data.Cities[b.city]
		if op and c then
			a += Economy.Value(b)
		end
	end
	return a
end
function Bank.Debt(s)
	local b = Bank.State(s)
	local d = b.card and b.card.bal or 0
	for _, l in ipairs(b.loans) do
		d += l.bal
	end
	return d
end

function Bank.Factors(s)
	local b = Bank.State(s)
	local lateW = 0
	for _, t in ipairs(b.lates) do
		lateW += math.exp(-hrsAgo(t) / 240)
	end
	local ph = math.max(0, 1 - lateW * 0.15) * (0.6 + 0.4 * math.min(1, b.ontime / 40))
	local util = b.card and b.card.lim > 0 and b.card.bal / b.card.lim or nil
	local ut = util == nil and 0.7 or math.max(0, 1 - util / 0.9)
	local age = b.first > 0 and math.min(1, hrsAgo(b.first) / 300) or 0
	local inq = 0
	for _, t in ipairs(b.inq) do
		if hrsAgo(t) < 48 then
			inq += 1
		end
	end
	local iq = math.max(0, 1 - inq * 0.15)
	local mix = ((b.card and 1 or 0) + ((#b.loans > 0 or b.ontime > 10) and 1 or 0)) / 2
	local inc = math.max(1, Bank.IncomeHr(s))
	local dti = math.max(0, 1 - Bank.Debt(s) / (inc * 400))
	return { ph = ph, ut = ut, util = util, age = age, iq = iq, inq = inq, mix = mix, dti = dti }
end
function Bank.Score(s)
	local f = Bank.Factors(s)
	return math.floor(300 + 550 * (0.33 * f.ph + 0.25 * f.ut + 0.14 * f.age + 0.08 * f.iq + 0.08 * f.mix + 0.12 * f.dti) + 0.5)
end
function Bank.Band(sc)
	if sc >= 800 then
		return "Exceptional", Color3.fromHex("15803d")
	elseif sc >= 740 then
		return "Very good", Color3.fromHex("4d9f2a")
	elseif sc >= 670 then
		return "Good", Color3.fromHex("a3a01c")
	elseif sc >= 580 then
		return "Fair", Color3.fromHex("d97706")
	end
	return "Poor", Color3.fromHex("c2410c")
end
-- Debt history: each loan paid off cuts rates 5% (max 5), each sent to collections adds 20% (max 3).
function Bank.DebtRateMul(s, isDev)
	local b = Bank.State(s)
	local m = 1 - 0.05 * math.min(5, b.paidOff or 0) + 0.2 * math.min(3, b.collEver or 0)
	if isDev then
		m = math.min(1, m)
	end
	return math.clamp(m, 0.75, 1.6)
end
-- the lowest rate any loan is ever offered at (score 800+, mortgage, best debt history): a CFO's cut never goes below it
Bank.MINRATE = 0.0008 * 0.6 * 0.75
-- web ofCfoCut: interest this hour on a loan, CFO cut included, never under Bank.MINRATE (or the loan's own rate if lower)
function Bank.RateNow(s, l)
	local r = tonumber(l.rate) or 0
	local cut = require(script.Parent:WaitForChild("Staff")).CfoCut(s)
	return math.min(r, math.max(r * cut, Bank.MINRATE))
end
function Bank.LoanRate(s, sc, typ, isDev)
	local r = sc >= 800 and 0.0008 or sc >= 740 and 0.0012 or sc >= 670 and 0.002 or sc >= 580 and 0.0035 or 0.006
	return r * (typ == "business" and 0.8 or 1) * Bank.DebtRateMul(s, isDev) * (typ == "mortgage" and 0.6 or 1)
end
function Bank.CardRate(sc)
	return sc >= 740 and 0.003 or sc >= 670 and 0.004 or sc >= 580 and 0.005 or 0.007
end
function Bank.Amort(P, r, n)
	return r > 0 and P * r / (1 - (1 + r) ^ -n) or P / n
end

Bank.TYPES = { "personal", "business", "mortgage" }
Bank.LOANT = {
	personal = { n = "Personal loan", terms = { 48, 120, 240 }, min = 550, d = "Unsecured. Based on your income and credit." },
	business = { n = "Business loan", terms = { 168, 336, 504 }, min = 620, d = "For business owners. Based on your business assets." },
	mortgage = { n = "Mortgage", terms = { 336, 720, 1008 }, min = 600, d = "Secured by your home. Lowest rates, longest term." },
}
Bank.TERMN = { "Short", "Standard", "Long" }

function Bank.LoanMax(s, typ)
	local sc = Bank.Score(s)
	local m = sc >= 740 and 1.3 or sc >= 670 and 1 or sc >= 580 and 0.6 or 0.3
	if typ == "personal" then
		return math.floor(Bank.IncomeHr(s) * 120 * m / 100 + 0.5) * 100
	elseif typ == "business" then
		return next(s.hq or {}) ~= nil and math.floor(Bank.BizAssets(s) * 0.6 * m / 1000 + 0.5) * 1000 or 0
	elseif typ == "mortgage" then
		local h = s.home
		return h and h.own and math.floor(Life.Buy(Life.HomeByKey[h.k], Data.Cities[h.city]) * 0.8 / 100 + 0.5) * 100 or 0
	end
	return 0
end
function Bank.OwedOn(s, typ)
	local v = 0
	for _, l in ipairs(Bank.State(s).loans) do
		if l.type == typ then
			v += l.bal
		end
	end
	return v
end
function Bank.Term(s, typ)
	local t = (Bank.State(s).terms or {})[typ]
	return (t == 1 or t == 2 or t == 3) and t or 2
end
-- Loan offers shown in the bank: 25%, 50% and 100% of what you can still borrow (min $500).
function Bank.Offers(s, typ)
	local room = math.max(0, Bank.LoanMax(s, typ) - Bank.OwedOn(s, typ))
	local out, seen = {}, {}
	for _, x in ipairs({ 0.25, 0.5, 1 }) do
		local v = math.floor(room * x / 100 + 0.5) * 100
		if v >= 500 and not seen[v] then
			seen[v] = true
			table.insert(out, v)
		end
	end
	return out, room
end

function Bank.ApplyLoan(s, typ, amt, isDev)
	local b, sc, T = Bank.State(s), Bank.Score(s), Bank.LOANT[typ]
	if not T or type(amt) ~= "number" or amt < 1 then
		return false, "Unknown loan"
	end
	table.insert(b.inq, now())
	if sc < T.min then
		return false, ("Denied: needs a %d+ credit score"):format(T.min)
	end
	local room = Bank.LoanMax(s, typ) - Bank.OwedOn(s, typ)
	if amt > room then
		return false, ("Denied: you can borrow up to $%d"):format(math.max(0, math.floor(room)))
	end
	local n = T.terms[Bank.Term(s, typ)]
	local r = Bank.LoanRate(s, sc, typ, isDev)
	table.insert(b.loans, { id = b.lid, type = typ, bal = amt, rate = r, pay = Bank.Amort(amt, r, n), left = n, miss = 0, start = now() })
	b.lid += 1
	if b.first == 0 then
		b.first = now()
	end
	s.cash += amt
	return true, ("Approved: $%d over %d h at %.2f%%/hr"):format(amt, n, r * 100)
end
function Bank.ApplyCard(s)
	local b, sc = Bank.State(s), Bank.Score(s)
	table.insert(b.inq, now())
	if b.card then
		return false, "You already have a card"
	end
	if sc < 520 then
		return false, "Card denied: credit score too low"
	end
	local k = sc >= 740 and 2 or sc >= 670 and 1.4 or sc >= 580 and 1 or 0.5
	local lim = math.max(500, math.floor(Bank.IncomeHr(s) * 40 * k / 100 + 0.5) * 100)
	b.card = { lim = lim, bal = 0, stmt = 0, due = now() + 24 * HR, paidStmt = true, rate = Bank.CardRate(sc) }
	if b.first == 0 then
		b.first = now()
	end
	return true, ("Card approved: $%d limit"):format(lim)
end
-- The card covers any shortfall automatically, like overdraft protection.
function Bank.CardCover(s)
	local c = Bank.State(s).card
	if not c or s.cash >= 0 then
		return
	end
	local d = math.min(-s.cash, c.lim - c.bal)
	if d > 0 then
		c.bal += d
		s.cash += d
	end
end
function Bank.PayCard(s, all)
	local c = Bank.State(s).card
	if not c then
		return false, "No card"
	end
	local v = math.min(all and c.bal or math.max(25, c.bal * 0.03), c.bal, math.max(0, s.cash))
	if v <= 0 then
		return false, "Nothing to pay"
	end
	s.cash -= v
	c.bal -= v
	c.stmt = math.max(0, c.stmt - v)
	if c.stmt <= 0 then
		c.paidStmt = true
	end
	return true, ("Paid $%d on your card"):format(math.floor(v))
end
function Bank.Advance(s)
	local c = Bank.State(s).card
	if not c then
		return false, "No card"
	end
	local v = math.min(c.lim - c.bal, math.floor(c.lim / 4 + 0.5))
	if v < 100 then
		return false, "Not enough credit left"
	end
	c.bal += v
	s.cash += v
	return true, ("Cash advance: $%d"):format(v)
end
function Bank.Repay(s, id)
	local b = Bank.State(s)
	for i, l in ipairs(b.loans) do
		if l.id == id then
			local v = math.min(l.bal, math.max(0, s.cash))
			if v <= 0 then
				return false, "No cash"
			end
			s.cash -= v
			l.bal -= v
			if l.bal <= 0.5 then
				table.remove(b.loans, i)
				b.ontime += 3
				if not l.coll then
					b.paidOff = (b.paidOff or 0) + 1
				end
				return true, Bank.LOANT[l.type].n .. " paid off!"
			end
			l.left = math.max(1, math.ceil(math.log(1 / (1 - l.bal * l.rate / l.pay)) / math.log(1 + l.rate)))
			return true, ("Paid $%d"):format(math.floor(v))
		end
	end
	return false, "No such loan"
end
function Bank.PayHr(s)
	local v = 0
	for _, l in ipairs(Bank.State(s).loans) do
		v += math.min(l.pay, l.bal)
	end
	return v
end

-- One real hour of bank: interest, automatic payments, late fees, collections, card statement.
-- Returns a list of log lines.
function Bank.Hour(s)
	local b, log = Bank.State(s), {}
	local cred = require(script.Parent:WaitForChild("Staff")).CredK(s) -- web cfoCredK
	local St = require(script.Parent:WaitForChild("Staff"))
	for _, l in ipairs(b.loans) do
		local rn = Bank.RateNow(s, l)
		if St.Sav then St.Sav(s, "cfo", l.bal * ((tonumber(l.rate) or 0) - rn)) end -- web ofSav("cfo", bal x rate x (1 - cut))
		l.bal *= 1 + rn
		local due = math.min(l.pay, l.bal)
		if s.cash >= due then
			s.cash -= due
			l.bal -= due
			l.miss = 0
			b.ontime += cred
			l.left -= 1
		else
			l.miss += 1
			l.bal += math.max(5, due * 0.05)
			table.insert(b.lates, now())
			table.insert(log, ("Missed a %s payment (late fee charged)"):format(Bank.LOANT[l.type].n:lower()))
			if l.miss >= 3 and not l.coll then
				l.coll = true
				b.collEver = (b.collEver or 0) + 1
				l.rate *= 1.5
				l.bal *= 1.1
				l.pay = math.max(l.pay, Bank.Amort(l.bal, l.rate, math.max(24, l.left)))
				table.insert(b.lates, now())
				table.insert(b.lates, now())
				table.insert(log, Bank.LOANT[l.type].n .. " sent to collections")
			end
		end
	end
	local keep = {}
	for _, l in ipairs(b.loans) do
		if l.bal > 0.5 then
			table.insert(keep, l)
		elseif not l.coll then
			b.paidOff = (b.paidOff or 0) + 1
			table.insert(log, Bank.LOANT[l.type].n .. " paid off: better rates on new loans")
		end
	end
	b.loans = keep
	local c = b.card
	if c then
		if not c.paidStmt then
			c.bal += math.min(c.bal, c.stmt) * c.rate
		end
		if now() >= c.due then
			local min = math.min(c.bal, math.max(25, c.bal * 0.03))
			if c.bal > 0 then
				if s.cash >= min then
					s.cash -= min
					c.bal -= min
					b.ontime += cred
				else
					c.bal += 35
					table.insert(b.lates, now())
					table.insert(log, "Missed your credit card minimum payment ($35 fee)")
				end
			end
			c.stmt = c.bal
			c.paidStmt = c.bal <= 0
			c.due += 24 * HR
			if c.due < now() then
				c.due = now() + 24 * HR
			end
		end
	end
	local function prune(t, hrs)
		local out = {}
		for _, x in ipairs(t) do
			if hrsAgo(x) < hrs then
				table.insert(out, x)
			end
		end
		return out
	end
	b.lates = prune(b.lates, 720)
	b.inq = prune(b.inq, 168)
	table.insert(b.hist, Bank.Score(s))
	while #b.hist > 96 do
		table.remove(b.hist, 1)
	end
	return log
end

return Bank
