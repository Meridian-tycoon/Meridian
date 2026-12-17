-- Personal life (web plHtml, plAct, plCut, plUpkeep, happy, happyMult, carTier, PETS, FAM): your car's comfort, a partner,
-- marriage, kids and pets. Each costs upkeep per hour, slows how fast needs drain and adds to Happiness. Happiness 70+ = wages +5%.
-- s.pl = { fam = { p, wed, kids, pets = {k...}, date, time } }. Times are os.time(); one web day is one real hour.
-- Partner names come from a fixed word list (no typed names on Roblox).
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local Life = require(Shared:WaitForChild("Life"))
local Travel = require(Shared:WaitForChild("Travel"))
local P = { KEY = "pl" }
local DAY = 3600
P.PETS = { { k = "cat", n = "Cat", e = "🐈", cost = 150, up = 0.3, m = 0.04 }, { k = "dog", n = "Dog", e = "🐕", cost = 600, up = 0.6, m = 0.05, h = 0.03 } }
P.PETK = {}
for _, x in ipairs(P.PETS) do
	P.PETK[x.k] = x
end
P.FAM = { date = 120, wed = 15000, kid = 6000, kidUp = 3, maxKids = 3, timeCd = 12 * DAY, dateCd = DAY, names = { "Alex", "Sam", "Jordan", "Taylor", "Riley", "Morgan", "Casey", "Jamie", "Robin", "Avery" } }
local FAM = P.FAM
local function r2(v)
	return math.floor(v * 100 + 0.5) / 100
end
-- {mood drain cut, happiness} by car price
function P.CarTier(p)
	if p < 10000 then
		return 0.02, 3
	elseif p < 30000 then
		return 0.04, 5
	elseif p < 50000 then
		return 0.05, 7
	elseif p < 100000 then
		return 0.08, 10
	elseif p < 500000 then
		return 0.1, 12
	elseif p < 1500000 then
		return 0.12, 13
	end
	return 0.14, 15
end
function P.Car(s)
	return s.car and Travel.CK[s.car.k] or nil
end
function P.Get(s)
	if type(s.pl) ~= "table" then
		s.pl = {}
	end
	if type(s.pl.fam) ~= "table" then
		s.pl.fam = {}
	end
	local f = s.pl.fam
	f.kids = math.clamp(math.floor(tonumber(f.kids) or 0), 0, FAM.maxKids)
	if type(f.pets) ~= "table" then
		f.pets = {}
	end
	for i = #f.pets, 1, -1 do
		if not P.PETK[f.pets[i]] then
			table.remove(f.pets, i)
		end
	end
	return f
end
-- read-only view (client and hooks must not write the state)
local function fam(s)
	local f = type(s.pl) == "table" and type(s.pl.fam) == "table" and s.pl.fam or {}
	return f, math.clamp(math.floor(tonumber(f.kids) or 0), 0, FAM.maxKids), type(f.pets) == "table" and f.pets or {}
end
function P.Col(s)
	return Life.COL(Data.Cities[(s.home and s.home.city) or 1] or Data.Cities[1])
end
function P.BigHome(s)
	return s.home ~= nil and s.home.k == "house"
end
local function keepsLux(s)
	return type(s.luxv) == "table" and #s.luxv > 0
end
function P.Happy(s)
	local N = s.need or { h = 100, f = 100, m = 100 }
	local f, kids, pets = fam(s)
	local v = (N.h + N.f + N.m) / 3 * 0.5
	if s.home then
		v += s.home.k == "house" and 10 or s.home.k == "studio" and 6 or 3
	end
	if keepsLux(s) then
		v += 5
	end
	local c = P.Car(s)
	if c then
		v += select(2, P.CarTier(c.p))
	end
	v += f.wed and 10 or f.p and 6 or 0
	v += math.min(10, kids * 4)
	v += #pets > 0 and 3 or 0
	return math.clamp(math.floor(v + 0.5), 0, 100)
end
function P.HappyMult(s)
	return P.Happy(s) >= 70 and 1.05 or 1
end
-- how much slower need k drains (0 to 0.35)
function P.Cut(s, k)
	local f, kids, pets = fam(s)
	local cut = 0
	if k == "m" then
		local c = P.Car(s)
		if c then
			cut += (P.CarTier(c.p))
		end
		cut += f.wed and 0.1 or f.p and 0.05 or 0
		cut += kids * 0.03
	end
	for _, q in ipairs(pets) do
		local x = P.PETK[q]
		if x and x[k] then
			cut += x[k]
		end
	end
	if k == "m" and P.Happy(s) >= 70 then
		cut += 0.05
	end
	return math.min(0.35, cut)
end
-- hourly cost of the car, kids and pets, scaled to your home city's cost of living
function P.Upkeep(s)
	local _, kids, pets = fam(s)
	local c = P.Car(s)
	local v = (c and c.p * 0.00004 or 0) + kids * FAM.kidUp
	for _, q in ipairs(pets) do
		v += P.PETK[q] and P.PETK[q].up or 0
	end
	return r2(v * P.Col(s))
end
function P.Income(s)
	return -P.Upkeep(s)
end
local function mood(s, m, h)
	s.need = s.need or { h = 100, f = 100, m = 100 }
	s.need.m = math.clamp(s.need.m + m, 0, 100)
	if h then
		s.need.h = math.min(100, s.need.h + h)
	end
end
function P.Act(s, ctx, a, x)
	local f, col, now = P.Get(s), P.Col(s), os.time()
	if a == "date" then
		local c = math.floor(FAM.date * col + 0.5)
		if f.p then
			return false, "You already have a partner"
		end
		if now < (f.date or 0) + FAM.dateCd then
			return false, "One date a day"
		end
		if s.cash < c then
			return false, "Not enough cash"
		end
		s.cash -= c
		f.date = now
		mood(s, 10)
		if math.random() < 0.35 then
			f.p = FAM.names[math.random(#FAM.names)]
			return true, ("You hit it off with %s!"):format(f.p)
		end
		return true, "Nice evening, but no spark"
	elseif a == "time" then
		if not f.p then
			return false, "No partner yet"
		end
		if now < (f.time or 0) + FAM.timeCd then
			return false, "Family time is once every 12 h"
		end
		f.time = now
		mood(s, 20, 5)
		return true, ("Family time: mood %d%%"):format(math.floor(s.need.m + 0.5))
	elseif a == "wed" then
		local c = math.floor(FAM.wed * col + 0.5)
		if not f.p or f.wed then
			return false, f.wed and "Already married" or "No partner yet"
		end
		if not s.home or s.home.k == "room" then
			return false, "Needs a studio or bigger home"
		end
		if s.cash < c then
			return false, "Not enough cash"
		end
		s.cash -= c
		f.wed = now
		mood(s, 30)
		return true, ("You married %s!"):format(f.p)
	elseif a == "kid" then
		local c = math.floor(FAM.kid * col + 0.5)
		if not f.wed then
			return false, "Get married first"
		end
		if f.kids >= FAM.maxKids then
			return false, "Three children is the most"
		end
		if not P.BigHome(s) then
			return false, "Needs a house"
		end
		if s.cash < c then
			return false, "Not enough cash"
		end
		s.cash -= c
		f.kids += 1
		mood(s, 15)
		return true, "Welcome to the family, little one!"
	elseif a == "pet" then
		local p = P.PETK[x]
		if not p then
			return false, "Unknown pet"
		end
		if table.find(f.pets, p.k) then
			return false, "You already have one"
		end
		if not s.home then
			return false, "Needs a home"
		end
		local c = math.floor(p.cost * col + 0.5)
		if s.cash < c then
			return false, "Not enough cash"
		end
		s.cash -= c
		table.insert(f.pets, p.k)
		return true, ("You adopted a %s"):format(p.n:lower())
	elseif a == "split" then
		if not f.p then
			return false, "No partner"
		end
		local c = f.wed and math.floor(math.max(0, s.cash) * 0.1 + 0.5) or 0
		local name, wed = f.p, f.wed
		s.cash -= c
		mood(s, -25)
		f.p, f.wed, f.time = nil, nil, nil
		return true, wed and ("Divorced %s. Settlement paid."):format(name) or ("You and %s broke up"):format(name)
	end
	return false, "Unknown action"
end

local ui = { arm = false }
local function dur(sec)
	local m = math.max(0, math.floor(sec / 60 + 0.5))
	return m >= 60 and ("%dh %dm"):format(m // 60, m % 60) or ("%dm"):format(m)
end
function P.UI(body, kit)
	local s, T = kit.state, kit.T
	local f, kids, pets = fam(s)
	local col, now, hp = P.Col(s), os.time(), P.Happy(s)
	local n = 0
	local function cents(v)
		return v < 100 and ("$%.2f"):format(v) or kit.money(v)
	end
	local function txt(t, c, size, font)
		n += 1
		return kit.text(body, t, size or 12, c or T.muted, font or kit.SANS, n)
	end
	local function line(title, sub, label, style, fn, label2, fn2)
		n += 1
		local r = kit.row(body, n)
		kit.text(r, title, 13, T.ink, kit.BOLD, 1)
		if label then
			local b = kit.buttons(r, 2)
			kit.pill(b, label, style, fn)
			if label2 then
				kit.pill(b, label2, "ghost", fn2)
			end
		end
		if sub then
			txt(sub)
		end
	end
	local function act(a, x)
		return function()
			ui.arm = false
			kit.act("more", "pl", a, x)
		end
	end
	txt("😊 Happiness " .. hp .. "/100", hp >= 70 and T.good or T.ink, 15, kit.BOLD)
	txt("From your needs, home, car, family and pets. " .. (hp >= 70 and "70+: wages +5% and your mood drains slower." or "Reach 70 for +5% wages and a slower mood drain."))
	local up = P.Upkeep(s)
	if up > 0 then
		txt("Car, kids and pets cost " .. cents(up) .. " an hour.")
	end
	n += 1
	kit.section(body, "Garage", n)
	local c = P.Car(s)
	if c then
		local cut, h = P.CarTier(c.p)
		line("🚗 " .. c.n, ("Mood drains %d%% slower · +%d happiness · insurance and parking %s/hr"):format(math.floor(cut * 100 + 0.5), h, cents(r2(c.p * 0.00004 * col))))
	else
		line("🚗 No car", "Buy one in the Travel app. Better cars mean more comfort: up to +15 happiness and mood draining 14% slower.")
	end
	n += 1
	kit.section(body, "Family", n)
	if not f.p then
		local cd = (f.date or 0) + FAM.dateCd - now
		line("💐 Go on a date · " .. kit.money(math.floor(FAM.date * col + 0.5)), "Dinner out: +10 mood, and a 35% chance you meet someone special. Once a day." .. (cd > 0 and " Next in " .. dur(cd) or ""), cd <= 0 and "Date" or nil, "solid", act("date"))
	else
		local cd = (f.time or 0) + FAM.timeCd - now
		line(
			"❤️ " .. tostring(f.p) .. (f.wed and " · Married" or " · Dating"),
			(f.wed and "Your spouse: mood drains 10% slower." or "Your partner: mood drains 5% slower.") .. " Family time once every 12 h: +20 mood, +5 health." .. (cd > 0 and " Next in " .. dur(cd) or ""),
			cd <= 0 and "Family time" or (ui.arm and "Confirm" or (f.wed and "Divorce" or "Break up")),
			cd <= 0 and "solid" or "ghost",
			cd <= 0 and act("time") or function()
				if ui.arm then
					act("split")()
				else
					ui.arm = true
					kit.repaint()
				end
			end,
			cd <= 0 and (ui.arm and "Confirm" or (f.wed and "Divorce" or "Break up")) or nil,
			function()
				if ui.arm then
					act("split")()
				else
					ui.arm = true
					kit.repaint()
				end
			end
		)
		if ui.arm and f.wed then
			txt("A divorce settlement costs 10% of your cash.", T.bad or T.muted)
		end
		if not f.wed then
			local why = (not s.home or s.home.k == "room") and "Needs a studio or bigger home." or ""
			local wc = math.floor(FAM.wed * col + 0.5)
			line("💍 Get married · " .. kit.money(wc), "A wedding for family and friends. " .. why, why == "" and (s.cash or 0) >= wc and "Marry" or nil, "solid", act("wed"))
		elseif kids < FAM.maxKids then
			local why = not P.BigHome(s) and "Needs a house." or ""
			local kc = math.floor(FAM.kid * col + 0.5)
			line("👶 Have a child · " .. kit.money(kc), ("Each child: mood drains 3%% slower, +4 happiness, costs %s/hr. Up to %d. %s"):format(cents(r2(FAM.kidUp * col)), FAM.maxKids, why), why == "" and (s.cash or 0) >= kc and "Welcome" or nil, "solid", act("kid"))
		end
	end
	if kids > 0 then
		line("🧒 Children · " .. kids, ("Costs %s/hr for school, food and clothes."):format(cents(r2(kids * FAM.kidUp * col))))
	end
	n += 1
	kit.section(body, "Pets", n)
	for _, x in ipairs(P.PETS) do
		local own = table.find(pets, x.k) ~= nil
		local pc = math.floor(x.cost * col + 0.5)
		line(
			x.e .. " " .. x.n .. (own and " · Yours" or " · " .. kit.money(pc)),
			("Upkeep %s/hr · mood drains %d%% slower%s"):format(cents(r2(x.up * col)), math.floor(x.m * 100 + 0.5), x.h and (" · health %d%% slower"):format(math.floor(x.h * 100 + 0.5)) or ""),
			(not own and s.home and (s.cash or 0) >= pc) and "Adopt" or nil,
			"solid",
			act("pet", x.k)
		)
	end
	if not s.home then
		txt("Pets need a home.")
	end
end
P.APP = { "family", "Personal Life", "be185d", "💞" }
return P
