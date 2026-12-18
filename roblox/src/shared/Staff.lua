-- Head office departments (web OFD, ofHire, ofFire, ofLv, ofP, ofCamp), the CFO desk (web cfoTaxK, cfoSweep, cfoBrief)
-- and HR schedules and pay (web HRCFG, hrOut, hrPay, hrDay, hrAct).
-- s.off = {d = {key = {nm, at}}, camp = until, sw = keep-in-cash level, swT, le, rp}; shops carry x.sch (0 Day, 1 Extended, 2 24h) and x.wadj (-3..3).
-- Heads on Roblox: Marketing, HR, Finance, R&D, Security, Real Estate, Legal, Trucking, Space. Each one's perk is wired into the game
-- (Space: S.SpFee, read by the Space manager in Shared/Colony.lua).
-- Not ported: Logistics, Airline, Energy, Depot, Campaign, Warehouse and Exchange heads (their systems have no matching hook here),
-- loan interest and credit perks of the CFO, the stock tip, desks and people in the 3D office, raises and poaching.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local S = { KEY = "staff" }
local DAY = 3600
S.OFD = {
	{ "mkt", "📣", "Marketing", 3000, "All businesses earn 6% more, and can run 3-day ad campaigns for +10%." },
	{ "hr", "🧑‍💼", "HR", 2500, "Other heads cost 15% less in salary and their signing bonuses are 25% lower." },
	{ "cfo", "💼", "Finance (CFO)", 6000, "Business taxes 10% lower, plus a daily brief and a profit sweep into your bunker vault." },
	{ "rnd", "🔬", "R&D", 4000, "You earn 15% more research points." },
	{ "sec", "🛡️", "Security", 5000, "Strike damage cuts your business income 30% less." },
	{ "re", "🏘️", "Real Estate", 3000, "Property rent pays 8% more." },
	{ "law", "⚖️", "Legal", 4000, "Lawsuits from rivals are 25% less likely." },
	{ "truck", "🚚", "Trucking", 3000, "Delivered trucking contracts pay 8% more." },
	{ "space", "🚀", "Space", 8000, "Space manager buys cargo at +5% (space freight +15%) instead of +10% / +25%." },
}
S.BY = {}
for _, d in ipairs(S.OFD) do
	S.BY[d[1]] = d
end
S.OFN = { { "Ava", "Liam", "Noah", "Mia", "Zoe", "Omar", "Lina", "Kai", "Sofia", "Ravi", "Elena", "Jonah", "Priya", "Mateo", "Hana", "Leo", "Nadia", "Theo", "Aisha", "Felix" }, { "Moreau", "Chen", "Okafor", "Silva", "Novak", "Haddad", "Tanaka", "Brennan", "Rossi", "Kowalski", "Dubois", "Mensah", "Lindqvist", "Park", "Ortiz", "Reyes", "Weber", "Ito", "Nair", "Laurent" } }
S.MAX = 5
S.SW = { 0, 1e6, 1e7, 1e8, 1e9 }
S.HR = { sched = { { "Day", 1, 1 }, { "Extended", 1.35, 1.5 }, { "24h", 1.7, 2.2 } }, step = 0.1, maxUp = 3, maxDn = 3, upOut = 0.04, dnOut = 0.06, quit = 0.03 }
local function money(v)
	local a = math.abs(v)
	for _, u in ipairs({ { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }) do
		if a >= u[1] then
			return ("%s$%.2f%s"):format(v < 0 and "-" or "", a / u[1], u[2])
		end
	end
	return ("%s$%d"):format(v < 0 and "-" or "", math.floor(a + 0.5))
end
function S.Has(s, k)
	return s ~= nil and type(s.off) == "table" and type(s.off.d) == "table" and type(s.off.d[k]) == "table"
end
function S.Lv(h, now)
	return h and math.clamp(1 + math.floor(((now or os.time()) - (h.at or os.time())) / (24 * DAY)), 1, S.MAX) or 0
end
-- perk strength: 1 at level 1, +25% a level
function S.P(s, k)
	return S.Has(s, k) and 1 + 0.25 * (S.Lv(s.off.d[k]) - 1) or 0
end
function S.Pay(s, k)
	local d = S.BY[k]
	if not (d and S.Has(s, k)) then
		return 0
	end
	return d[4] * (1 + 0.1 * (S.Lv(s.off.d[k]) - 1)) * ((k ~= "hr" and S.Has(s, "hr")) and 0.85 or 1)
end
function S.Upkeep(s)
	local u = 0
	for _, d in ipairs(S.OFD) do
		u += S.Pay(s, d[1])
	end
	return u
end
function S.Sign(s, k, dev)
	local d = S.BY[k]
	if not d or dev then
		return 0
	end
	return math.floor(d[4] * 5 * ((k ~= "hr" and S.Has(s, "hr")) and math.max(0.5, 1 - 0.25 * S.P(s, "hr")) or 1) + 0.5)
end
function S.CampOn(s)
	return S.Has(s, "mkt") and (s.off.camp or 0) > os.time()
end
-- hooks
function S.ShopMult(s, x)
	local m = 1
	if x.sch or x.wadj then
		local a = math.clamp(x.wadj or 0, -S.HR.maxDn, S.HR.maxUp)
		m *= (S.HR.sched[(x.sch or 0) + 1] or S.HR.sched[1])[2] * (1 + (a > 0 and S.HR.upOut or S.HR.dnOut) * a)
	end
	if s and S.Has(s, "mkt") then
		m *= (1 + 0.06 * S.P(s, "mkt")) * (S.CampOn(s) and 1.1 or 1)
	end
	return m
end
function S.WageMult(x)
	if not (x.sch or x.wadj) then
		return 1
	end
	return (S.HR.sched[(x.sch or 0) + 1] or S.HR.sched[1])[3] * (1 + S.HR.step * math.clamp(x.wadj or 0, -S.HR.maxDn, S.HR.maxUp))
end
-- web ofSpFee: the Space head cuts a Space manager surcharge f (0.1 -> 0.05, 0.25 -> 0.15 at level 1; grows with level, never below 0)
function S.SpFee(s, f)
	local p = S.P(s, "space")
	return p > 0 and math.max(0, f - (f / 2 - (f > 0.2 and 0.025 or 0)) * p) or f
end
function S.TaxK(s)
	return S.Has(s, "cfo") and math.max(0.5, 1 - 0.1 * S.P(s, "cfo")) or 1
end
function S.LawK(s)
	return S.Has(s, "law") and math.max(0.25, 1 - 0.25 * S.P(s, "law")) or 1
end
-- damage multiplier m (below 1) hurts 30% less with a Security head
function S.SecK(s, m)
	if m < 1 and S.Has(s, "sec") then
		return 1 - (1 - m) * math.max(0.2, 1 - 0.3 * S.P(s, "sec"))
	end
	return m
end
function S.Income(s)
	local t = -S.Upkeep(s)
	if S.Has(s, "re") then
		local k = 0.08 * S.P(s, "re")
		t += (require(Shared:WaitForChild("RealEstate")).Income(s) + require(Shared:WaitForChild("Props")).Income(s)) * k
	end
	return t
end
function S.Tick(s, log, ctx)
	local now = ctx.now
	-- pay cuts: staff may walk out (3% a day per cut step)
	if ctx.hours then
		for _, x in ipairs(s.shops or {}) do
			if (x.wadj or 0) < 0 and not x.nostaff and math.random() < S.HR.quit * -x.wadj * ctx.hours then
				x.nostaff, x.wadj, x.sch = true, nil, nil
				local b, c = require(Shared:WaitForChild("Retail")).ByKey[x.k], Data.Cities[x.city]
				table.insert(log, ("Staff at your %s in %s quit over pay cuts"):format(x.cn or (b and b.name) or x.k, c and c.name or "?"))
			end
		end
	end
	if type(s.off) ~= "table" or type(s.off.d) ~= "table" then
		return
	end
	local o = s.off
	if next(s.hq or {}) == nil then
		if next(o.d) ~= nil then
			o.d = {}
			table.insert(log, "Your head office closed with your last HQ: the department heads left")
		end
		return
	end
	-- R&D: 15% on top of the research points earned since the last tick
	local rp = s.rp or 0
	if S.Has(s, "rnd") and o.rp and rp > o.rp then
		s.rp = rp + (rp - o.rp) * 0.15 * S.P(s, "rnd")
	end
	o.rp = s.rp or 0
	-- Trucking: 8% on top of delivered contracts
	local le = s.lg and s.lg.earned or 0
	if S.Has(s, "truck") and o.le and le > o.le then
		s.cash += (le - o.le) * 0.08 * S.P(s, "truck")
	end
	o.le = le
	-- CFO profit sweep into the bunker vault, once an hour
	if S.Has(s, "cfo") and (o.sw or 0) > 0 and type(s.bunk) == "table" and (s.bunk.lv or 0) > 0 then
		local h = math.floor(now / DAY)
		if o.swH ~= h then
			o.swH = h
			local room = ctx.dev and math.huge or math.max(0, 150e12 - (s.bunk.vault or 0))
			local x = math.floor(math.min(s.cash - o.sw, room))
			if x >= 1 then
				s.cash -= x
				s.bunk.vault = (s.bunk.vault or 0) + x
				o.swT = (o.swT or 0) + x
			end
		end
	end
end
local function shop(s, id)
	for _, x in ipairs(s.shops or {}) do
		if x.id == tonumber(id) then
			return x
		end
	end
	return nil
end
function S.Act(s, ctx, a, x, y)
	local now = ctx.now
	if a == "sch" or a == "up" or a == "dn" then
		local sh = shop(s, x)
		if not sh then
			return false, "Business not found"
		end
		if sh.nostaff then
			return false, "Hire staff there first"
		end
		if a == "sch" then
			sh.sch = ((sh.sch or 0) + 1) % #S.HR.sched
			local nm = S.HR.sched[sh.sch + 1][1]
			if sh.sch == 0 then
				sh.sch = nil
			end
			return true, nm .. " hours"
		end
		local v = math.clamp((sh.wadj or 0) + (a == "up" and 1 or -1), -S.HR.maxDn, S.HR.maxUp)
		sh.wadj = v ~= 0 and v or nil
		return true, ("Wages %+d%%"):format(v * 10)
	end
	s.off = type(s.off) == "table" and s.off or {}
	local o = s.off
	o.d = type(o.d) == "table" and o.d or {}
	if a == "hire" then
		local d = S.BY[x]
		if not d or o.d[x] then
			return false, "That desk is taken"
		end
		if next(s.hq or {}) == nil then
			return false, "Open an HQ first: the office lives in your HQ"
		end
		local sign = S.Sign(s, x, ctx.dev)
		if s.cash < sign then
			return false, "Signing bonus is " .. money(sign)
		end
		s.cash -= sign
		local nm = S.OFN[1][math.random(#S.OFN[1])] .. " " .. S.OFN[2][math.random(#S.OFN[2])]
		o.d[x] = { nm = nm, at = now }
		return true, ("%s joined as head of %s"):format(nm, d[3])
	elseif a == "fire" then
		local h = o.d[x]
		if not h then
			return false, "Nobody at that desk"
		end
		o.d[x] = nil
		return true, h.nm .. " left the company"
	elseif a == "camp" then
		if not S.Has(s, "mkt") then
			return false, "Hire a Marketing head first"
		end
		if S.CampOn(s) then
			return false, "A campaign is already running"
		end
		local c = S.Pay(s, "mkt") * 5
		if s.cash < c then
			return false, "A campaign costs " .. money(c)
		end
		s.cash -= c
		o.camp = now + 3 * DAY
		return true, "Ad campaign launched: businesses earn 10% more for 3 game days"
	elseif a == "sweep" then
		if not S.Has(s, "cfo") then
			return false, "Hire a CFO first"
		end
		local i = table.find(S.SW, o.sw or 0) or 1
		o.sw = S.SW[i % #S.SW + 1]
		return true, o.sw > 0 and ("The CFO sweeps cash above %s into the vault every hour"):format(money(o.sw)) or "Profit sweep off"
	end
	return false, "Unknown action"
end

local ui = { tab = "heads" }
S.ui = ui
local function officeUI(body, kit)
	local s, T = kit.state, kit.T
	local now = os.time()
	local n = 0
	local function txt(t, col, size, font)
		n += 1
		return kit.text(body, t, size or 12, col or T.muted, font or kit.SANS, n)
	end
	local function act(...)
		kit.act("more", "staff", ...)
	end
	n += 1
	local tb = kit.buttons(kit.row(body, n), 1)
	for _, t in ipairs({ { "heads", "🏢 Departments" }, { "hr", "👷 Staff" }, { "cfo", "💼 CFO" } }) do
		kit.pill(tb, t[2], ui.tab == t[1] and "solid" or "ghost", function()
			ui.tab = t[1]
			kit.repaint()
		end)
	end
	local o = type(s.off) == "table" and s.off or {}
	local d = type(o.d) == "table" and o.d or {}
	if ui.tab == "heads" then
		txt(("Department heads work from your HQ. Salaries %s/day. A head levels up every 24 days (max 5): perks +25%% and salary +10%% a level."):format(kit.money(S.Upkeep(s))))
		if next(s.hq or {}) == nil then
			txt("Open an HQ first: the office lives in your HQ.", T.bad)
		end
		for _, D in ipairs(S.OFD) do
			local h = d[D[1]]
			n += 1
			local r = kit.row(body, n)
			kit.text(r, ("%s %s%s"):format(D[2], D[3], h and (" · " .. h.nm .. " · Lv " .. S.Lv(h, now)) or ""), 13, T.ink, kit.BOLD, 1)
			kit.text(r, D[5], 12, T.muted, kit.SANS, 2)
			local b = kit.buttons(r, 3)
			if h then
				kit.text(b, kit.money(S.Pay(s, D[1])) .. "/day", 11, T.good, kit.MONO, 1)
				if D[1] == "mkt" then
					kit.pill(b, S.CampOn(s) and "Campaign running" or ("Ad campaign " .. kit.money(S.Pay(s, "mkt") * 5)), S.CampOn(s) and "ghost" or "chip", function()
						act("camp")
					end)
				end
				kit.pill(b, "Let go", "ghost", function()
					act("fire", D[1])
				end)
			else
				kit.pill(b, ("Hire · bonus %s · %s/day"):format(kit.money(S.Sign(s, D[1], kit.dev)), kit.money(D[4])), "solid", function()
					act("hire", D[1])
				end)
			end
		end
		return
	end
	if ui.tab == "hr" then
		txt("Opening hours: Day ×1 income at ×1 wages, Extended ×1.35 at ×1.5, 24h ×1.7 at ×2.2. Each 10% raise adds 4% output; each 10% cut loses 6% and staff may quit.")
		local Retail = require(Shared:WaitForChild("Retail"))
		local any = false
		for _, x in ipairs(s.shops or {}) do
			local b, c = Retail.ByKey[x.k], Data.Cities[x.city]
			if b and c and not Retail.TENANT[x.k] then
				any = true
				n += 1
				local r = kit.row(body, n)
				kit.text(r, ("%s · %s"):format(x.cn or b.name, c.name), 13, T.ink, kit.BOLD, 1)
				if x.nostaff then
					kit.text(r, "No staff: hire them from the business card", 12, T.bad, kit.SANS, 2)
				else
					kit.text(r, ("%s hours · wages %+d%% · %s/hr"):format(S.HR.sched[(x.sch or 0) + 1][1], (x.wadj or 0) * 10, kit.money(Retail.Profit(x, s))), 12, T.muted, kit.MONO, 2)
					local bb = kit.buttons(r, 3)
					kit.pill(bb, "Hours", "chip", function()
						act("sch", x.id)
					end)
					kit.pill(bb, "Pay −", "ghost", function()
						act("dn", x.id)
					end)
					kit.pill(bb, "Pay +", "ghost", function()
						act("up", x.id)
					end)
				end
			end
		end
		if not any then
			txt("Open a business first.")
		end
		return
	end
	if not d.cfo then
		txt("Hire a Finance head (CFO) in Departments to get the daily brief, lower taxes and the profit sweep.")
		return
	end
	local inc = kit.state and require(Shared:WaitForChild("Bank")).IncomeHr(s) or 0
	local debt = 0
	for _, l in ipairs(s.bank and s.bank.loans or {}) do
		debt += l.bal or 0
	end
	debt += s.bank and s.bank.card and s.bank.card.bal or 0
	txt(("💼 %s · CFO · Lv %d"):format(d.cfo.nm, S.Lv(d.cfo, now)), T.ink, 15, kit.BOLD)
	txt(("Daily brief: cash flow %s/day · debt %s · head office salaries %s/day"):format(kit.money(inc), kit.money(debt), kit.money(S.Upkeep(s))), T.good, 12, kit.MONO)
	txt(("Business taxes ×%.2f"):format(S.TaxK(s)))
	n += 1
	local r = kit.row(body, n)
	kit.text(r, (o.sw or 0) > 0 and ("Profit sweep: keep %s in cash, the rest goes to the bunker vault each hour (swept so far %s)"):format(kit.money(o.sw), kit.money(o.swT or 0)) or "Profit sweep is off", 12, T.ink, kit.SANS, 1)
	kit.pill(kit.buttons(r, 2), "Change level", "chip", function()
		act("sweep")
	end)
	if not (type(s.bunk) == "table" and (s.bunk.lv or 0) > 0) then
		txt("The sweep needs a bunker with a vault.", T.bad)
	end
end
S.APP = { "hoffice", "Head Office", "0e7490", "🏢" }
S.UI = officeUI
return S
