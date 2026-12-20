-- Governments and laws (web PARTIES, LAWS, gov, lawBan, lawMult, taxRateC, rentLaw, jobLaw, siteLaw, govHour, election, lobby,
-- donations, puppet control, state contracts, exposure, general strikes, advanced research licence).
-- s.gov[country] = {party, appr, next (os.time), laws, don, favor, ctrl, contract, strike, rPermit, rDen}.
-- One web DAYMS is one real hour, so elections run every 90 real hours. No cannabis law on Roblox.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))

local Gov = {}
Gov.PARTIES = {
	lab = { n = "Workers' Party", col = "d64545", d = "Higher taxes and wages, tenant protections, wary of gambling.", pl = { tax = 3, wage = 2, rent = 1, casino = 1, tariff = 1, grant = 1, police = 0 } },
	lib = { n = "Liberal Alliance", col = "e0a526", d = "Centrist. Moderate taxes, small-business grants.", pl = { tax = 2, wage = 1, rent = 0, casino = 0, tariff = 0, grant = 1, police = 1 } },
	con = { n = "Conservatives", col = "3a6fd8", d = "Low taxes, light regulation, free trade.", pl = { tax = 0, wage = 0, rent = 0, casino = 0, tariff = 0, grant = 0, police = 2 } },
	pop = { n = "National Front", col = "7b4bc4", d = "Populist. High tariffs, cheap labour, bans casinos.", pl = { tax = 1, wage = 0, rent = 1, casino = 1, tariff = 2, grant = 0, police = 2 } },
}
Gov.PORDER = { "lab", "lib", "con", "pop" }
Gov.LAWS = {
	tax = { n = "Corporate tax", v = { "10%", "15%", "20%", "25%", "30%" }, e = { "Registered assets taxed 10%", "Registered assets taxed 15%", "Registered assets taxed 20%", "Registered assets taxed 25%", "Registered assets taxed 30%" } },
	wage = { n = "Minimum wage", v = { "Low", "Standard", "High" }, e = { "Business profit +6%, job pay −10%", "No effect", "Business profit −10%, job pay +15%" } },
	rent = { n = "Rent control", v = { "Off", "On" }, e = { "Landlords set any rent", "Rental income −15%" } },
	casino = { n = "Gambling", v = { "Legal", "Banned" }, e = { "Casinos operate normally", "Casinos are shut: no income, can't open new ones" } },
	tariff = { n = "Import tariffs", v = { "None", "Low", "High" }, e = { "Free trade", "Retail profit −3%, land output value +4%", "Retail profit −7%, land output value +9%" } },
	police = { n = "Policing", v = { "Lenient", "Standard", "Strict" }, e = { "35% arrest chance, sentences ×0.6, private prisons earn −30%", "55% arrest chance, normal sentences", "80% arrest chance, sentences ×1.6, private prisons earn +40%" } },
	grant = { n = "Small-business grants", v = { "Off", "On" }, e = { "No support", "Carts, kiosks, corner shops and gas stations earn +10%" } },
}
Gov.LORDER = { "tax", "wage", "rent", "casino", "tariff", "police", "grant" }
local RETAIL, SMALL = {}, {}
for _, k in ipairs({ "cart", "coffeecart", "icecream", "taco", "pretzel", "noodle", "smoothie", "kiosk", "shop", "gasstation", "rest" }) do
	RETAIL[k] = true
	if k ~= "rest" then
		SMALL[k] = true
	end
end
Gov.ELECT = 90 * 3600
Gov.RSQ, Gov.CD = 5e6, 6 * 3600

Gov.COUNTRIES, Gov.SCALE = {}, {}
for _, c in ipairs(Data.Cities) do
	if not Gov.SCALE[c.country] then
		Gov.SCALE[c.country] = 0
		table.insert(Gov.COUNTRIES, c.country)
	end
	Gov.SCALE[c.country] += c.size or 1
end
local function hashS(str)
	local a = 7
	for i = 1, #str do
		a = (a * 31 + string.byte(str, i)) % 4294967296
	end
	return a
end
local function money(n)
	n = math.floor(n + 0.5)
	local s = tostring(math.abs(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return (n < 0 and "-$" or "$") .. s
end
Gov.Money = money

function Gov.G(s, n)
	s.gov = s.gov or {}
	local g = s.gov[n]
	if g then
		for k in pairs(Gov.LAWS) do
			if g.laws[k] == nil then
				g.laws[k] = Gov.PARTIES[g.party].pl[k]
			end
		end
		g.don = g.don or {}
		return g
	end
	local h = hashS(n)
	local pk = Gov.PORDER[h % 4 + 1]
	local laws = {}
	for k in pairs(Gov.LAWS) do
		laws[k] = Gov.PARTIES[pk].pl[k]
	end
	g = { party = pk, appr = 45 + h % 25, next = os.time() + math.floor(Gov.ELECT * (0.25 + ((h // 8) % 75) / 100)), laws = laws, don = {}, favor = 0 }
	s.gov[n] = g
	return g
end
function Gov.Law(s, c, k)
	return Gov.G(s, c.country).laws[k]
end
function Gov.LobbyCost(s, n)
	return math.floor(8000 * Gov.SCALE[n] * (1 + (s.lobbied or 0) * 0.15) + 0.5)
end
function Gov.DonUnit(n)
	return math.floor(2800 * Gov.SCALE[n] + 0.5)
end
function Gov.CtrlNeed(n)
	return Gov.DonUnit(n) * 30
end
function Gov.ContractPay(n)
	return math.floor(1200 * Gov.SCALE[n] + 0.5)
end

-- Hooks used by the rest of the game.
function Gov.Ban(s, c, key)
	return key == "casino" and s and c and Gov.Law(s, c, "casino") == 1
end
function Gov.Mult(s, c, key)
	if not (s and c) then
		return 1
	end
	local g = Gov.G(s, c.country)
	if key == "casino" and g.laws.casino == 1 then
		return 0
	end
	local m = ({ 1.06, 1, 0.9 })[g.laws.wage + 1]
	if key and RETAIL[key] then
		m *= ({ 1, 0.97, 0.93 })[g.laws.tariff + 1]
	end
	if key and SMALL[key] and g.laws.grant == 1 then
		m *= 1.1
	end
	if key == "prison" then
		m *= ({ 0.7, 1, 1.4 })[g.laws.police + 1]
	end
	if (g.strike or 0) > os.time() then
		m *= 0.7
	end
	return m * require(Shared:WaitForChild("War")).Mult(s, c)
end
function Gov.TaxRate(s, c)
	return ({ 0.1, 0.15, 0.2, 0.25, 0.3 })[Gov.Law(s, c, "tax") + 1]
end
function Gov.RentLaw(s, c)
	return Gov.Law(s, c, "rent") == 1 and 0.85 or 1
end
function Gov.JobLaw(s, c)
	return ({ 0.9, 1, 1.15 })[Gov.Law(s, c, "wage") + 1]
end
function Gov.SiteLaw(s, c)
	return ({ 1, 1.04, 1.09 })[Gov.Law(s, c, "tariff") + 1] * require(Shared:WaitForChild("War")).Site(s, c)
end
function Gov.OwnsIn(s, n)
	for _, b in ipairs(s.biz or {}) do
		local c = Data.Cities[b.city]
		if c and c.country == n then
			return true
		end
	end
	for _, x in ipairs(s.shops or {}) do
		local c = Data.Cities[x.city]
		if c and c.country == n then
			return true
		end
	end
	for ci in pairs(s.hq or {}) do
		local c = Data.Cities[tonumber(ci) or 0]
		if c and c.country == n then
			return true
		end
	end
	return false
end
local function hasHqIn(s, n)
	for ci in pairs(s.hq or {}) do
		local c = Data.Cities[tonumber(ci) or 0]
		if c and c.country == n then
			return true
		end
	end
	return false
end

function Gov.Election(s, n, log)
	local g = Gov.G(s, n)
	local u = Gov.DonUnit(n)
	local w, tot = {}, 0
	for i, k in ipairs(Gov.PORDER) do
		w[i] = (k == g.party and g.appr or (100 - g.appr) / 3) * (1 + math.log10(1 + (g.don[k] or 0) / u) * 0.6)
		tot += w[i]
	end
	local r, win, wi = math.random() * tot, Gov.PORDER[1], 1
	for i, k in ipairs(Gov.PORDER) do
		r -= w[i]
		if r <= 0 then
			win, wi = k, i
			break
		end
	end
	local pct = math.floor(w[wi] / tot * 100 + 0.5)
	local backed, bv = nil, 0
	for k, v in pairs(g.don) do
		if v > bv then
			backed, bv = k, v
		end
	end
	g.favor = backed == win and math.min(0.25, math.log10(1 + bv / u) * 0.15) or 0
	local was = g.ctrl
	local ld = s.pol and s.pol.r == 3 and s.pol.c == n and Gov.CanLead(s)
	g.ctrl = (backed == win and bv >= Gov.CtrlNeed(n)) or ld or false
	g.polCtrl = (not (backed == win and bv >= Gov.CtrlNeed(n)) and ld) or nil
	if not g.ctrl then
		g.contract = false
	end
	if g.ctrl and not was then
		table.insert(log, "Politics: you now control the government of " .. n)
	elseif was and not g.ctrl then
		table.insert(log, "Politics: you lost control of " .. n)
	end
	local changed = win ~= g.party
	g.party = win
	g.appr = changed and 55 + math.random() * 15 or math.min(90, g.appr + 5)
	g.don = {}
	g.next = g.next + Gov.ELECT > os.time() and g.next + Gov.ELECT or os.time() + Gov.ELECT
	if changed then
		local pl = Gov.PARTIES[win].pl
		for _, k in ipairs(Gov.LORDER) do
			if g.laws[k] ~= pl[k] then
				g.laws[k] = pl[k]
				break
			end
		end
	end
	if Gov.OwnsIn(s, n) or backed then
		table.insert(log, ("Politics: %s %s %s%s with %d%%"):format(Gov.PARTIES[win].n, changed and "wins" or "re-elected in", n, changed and " election" or "", pct))
	end
end
-- web cap(n) 4589: the biggest city of a country
function Gov.Cap(n)
	local best
	for _, c in ipairs(Data.Cities) do
		if c.country == n and (not best or c.size > best.size) then
			best = c
		end
	end
	return best
end
-- web exposed (4585): fine, lose control, 24 h before a Leader regains it (GOVCFG.exposeCd), arrest for corruption (48 h, pre-rolled)
Gov.EXPOSECD = 24 * 3600
function Gov.Exposed(s, n, log, dev)
	local g = Gov.G(s, n)
	local fine = Gov.DonUnit(n) * 30
	if s.pol and s.pol.c == n and (s.pol.r or -1) >= 1 then
		s.pol.exCd = os.time() + Gov.EXPOSECD
	end
	s.cash -= fine
	g.ctrl, g.contract, g.polCtrl = false, false, nil
	g.appr = math.max(5, g.appr - 25)
	table.insert(log, ("Politics: a journalist exposes your puppet government in %s. Fined %s"):format(n, money(fine)))
	local c = Gov.Cap(n)
	if c then
		local UG = require(Shared:WaitForChild("Underground"))
		if UG.Arrest(s, "corruption", 48, c, true, dev) then
			table.insert(log, "Justice: arrested for corruption in " .. c.name)
		end
	end
end
-- web ldC / polHour: a Leader regains control only once the exposure cooldown has passed
function Gov.CanLead(s)
	return os.time() >= ((s.pol and s.pol.exCd) or 0)
end
-- One real hour (web govHour).
function Gov.Hour(s, log)
	local now = os.time()
	for _, n in ipairs(Gov.COUNTRIES) do
		local g = Gov.G(s, n)
		local pl = Gov.PARTIES[g.party].pl
		g.appr = math.clamp(g.appr + (math.random() - 0.52) * 4, 5, 95)
		if math.random() < 0.06 then
			local diff = {}
			for _, k in ipairs(Gov.LORDER) do
				if g.laws[k] ~= pl[k] then
					table.insert(diff, k)
				end
			end
			if #diff > 0 then
				local k = diff[math.random(#diff)]
				g.laws[k] += pl[k] > g.laws[k] and 1 or -1
				if Gov.OwnsIn(s, n) then
					table.insert(log, ("Politics: %s changes %s to %s"):format(n, string.lower(Gov.LAWS[k].n), Gov.LAWS[k].v[g.laws[k] + 1]))
				end
			end
		end
		if g.laws.wage == 0 and g.appr < 40 and not ((g.strike or 0) > now) and math.random() < 0.04 then
			g.strike = now + math.floor((6 + math.random() * 6) * 3600)
			if Gov.OwnsIn(s, n) then
				table.insert(log, ("Politics: general strike in %s: businesses earn 30%% less for a while"):format(n))
			end
		end
		if g.ctrl then
			if g.contract then
				s.cash += Gov.ContractPay(n)
			end
			-- web govHour 4499: × lawRisk()
			local AT = require(Shared:WaitForChild("Antitrust"))
			if math.random() < (0.004 + (g.contract and 0.006 or 0)) * AT.LawRisk(s) then
				Gov.Exposed(s, n, log)
			end
		end
		if now >= g.next then
			Gov.Election(s, n, log)
		end
	end
end
function Gov.AiOdds(s, n)
	local g = Gov.G(s, n)
	local x = 0.5 + (g.ctrl and 0.4 or 0) + (g.favor or 0)
	local p = s.pol
	if p and p.c == n and (p.r or -1) >= 1 then -- web uranAiOdds 4441: holding office there
		x += 0.1 + ((p.appr or 50) - 50) / 200
	end
	if g.party == "lab" then
		x -= 0.1
	elseif g.party == "con" then
		x += 0.1
	end
	return math.clamp(x, 0.1, 0.95)
end

-- Player actions. Returns ok, message.
function Gov.Act(s, a, n, x, y, isDev)
	if not Gov.SCALE[n or ""] then
		return false, "Unknown country"
	end
	local g = Gov.G(s, n)
	if a == "lobby" or a == "set" then
		local L, dir = Gov.LAWS[x], tonumber(y)
		if not L or (dir ~= 1 and dir ~= -1) then
			return false, "Unknown law"
		end
		local nv = g.laws[x] + dir
		if nv < 0 or nv >= #L.v then
			return false, "Can't go further"
		end
		if a == "set" then
			local u = Gov.DonUnit(n)
			if not g.ctrl then
				return false, "You don't control this government"
			end
			if s.cash < u then
				return false, "Need " .. money(u)
			end
			s.cash -= u
			g.laws[x] = nv
			return true, ("%s now %s in %s"):format(L.n, L.v[nv + 1], n)
		end
		local cost = Gov.LobbyCost(s, n)
		if s.cash < cost then
			return false, ("Need %s to lobby"):format(money(cost))
		end
		s.cash -= cost
		s.lobbied = (s.lobbied or 0) + 1
		local pl = Gov.PARTIES[g.party].pl[x]
		local toward = (pl - g.laws[x] > 0 and 1 or pl - g.laws[x] < 0 and -1 or 0) == dir
		local ch = (toward and 0.65 or 0.3) + (g.favor or 0) + (hasHqIn(s, n) and 0.05 or 0)
		local AT = require(Shared:WaitForChild("Antitrust"))
		if not isDev and math.random() < AT.LobbyScan(s, n) then
			local fine = AT.Fine(s, cost * 2, n, false, isDev)
			g.appr = math.max(5, g.appr - 6)
			-- web lobby 4520: arrest("bribing officials", 12, c, 0, 1)
			local c = Gov.Cap(n)
			local jail = c and require(Shared:WaitForChild("Underground")).Arrest(s, "bribing officials", 12, c, true, isDev)
			return false, ("Lobbying scandal in %s: fined %s%s"):format(n, money(fine), jail and ". Arrested for bribing officials" or "")
		end
		if math.random() < ch then
			g.laws[x] = nv
			return true, ("Bill passed: %s now %s"):format(string.lower(L.n), L.v[nv + 1])
		end
		return false, "Bill failed to pass"
	elseif a == "don" then
		local m = tonumber(y) == 10 and 10 or 1
		if not Gov.PARTIES[x] then
			return false, "Unknown party"
		end
		local v = Gov.DonUnit(n) * m
		if s.cash < v then
			return false, "Need " .. money(v)
		end
		s.cash -= v
		g.don[x] = (g.don[x] or 0) + v
		return true, ("Gave %s to the %s"):format(money(v), Gov.PARTIES[x].n)
	elseif a == "contract" then
		if not g.ctrl then
			return false, "You don't control this government"
		end
		g.contract = not g.contract
		return true, g.contract and "State contract awarded to yourself" or "State contract cancelled"
	elseif a == "rpermit" then
		if g.rPermit then
			g.rPermit = nil
			return true, "Research licence given up"
		end
		if not isDev and (g.rDen or 0) > os.time() then
			return false, ("The %s government refused you recently. Try again in %d min."):format(n, math.ceil((g.rDen - os.time()) / 60))
		end
		-- wave 7 (Shared/Commons.lua, web rsApply / rsCancel): withdraw a waiting application, self-approve where you govern,
		-- or apply to the player who governs n (fee held until they decide); nil = no player government there
		if Gov.PermitHook and (g.rReq or s.cash >= Gov.RSQ) then
			local r1, r2 = Gov.PermitHook(s, n, isDev)
			if r1 ~= nil then
				return r1, r2
			end
		elseif g.rReq then
			return false, "Your application is already waiting"
		end
		if s.cash < Gov.RSQ then
			return false, "Need " .. money(Gov.RSQ) .. " for the licence"
		end
		if not g.rReq and s.pol and s.pol.c == n and (s.pol.r or -1) >= 1 then
			s.cash -= Gov.RSQ
			g.rPermit = true
			return true, "You govern here: licence granted"
		end
		if isDev or math.random() < Gov.AiOdds(s, n) then
			s.cash -= Gov.RSQ
			g.rPermit = true
			return true, n .. " government approved your research licence"
		end
		g.rDen = os.time() + Gov.CD
		return false, n .. " government refused your research licence. Try again in 6 h."
	end
	return false, "Unknown action"
end
-- web rsHere / rsPermit / rsOk (4474-4477): the licence of the country you are in (s.loc, else home); the dev is always approved
function Gov.Here(s)
	local ci = (s.loc and tonumber(s.loc.city)) or (s.home and tonumber(s.home.city)) or 1
	local c = Data.Cities[ci] or Data.Cities[1]
	return c and c.country
end
function Gov.RPermit(s, dev)
	if dev or s.devp then
		return true
	end
	local g = s.gov and s.gov[Gov.Here(s) or ""]
	return g ~= nil and g.rPermit == true
end
return Gov
