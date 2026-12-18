-- Franchising (web FRC, frStart, frSign, frBuyout, frSell, frEnd, frTick, franIncome) and custom brands (web CB_SIZE, CB_STY, cbEcon, cbFee).
-- s.fran = {p = {k = true}, l = {{id, k, c, op, r, fee, s, e}}, o = {k = {d, l}}, log, tot, nid}
-- Custom brands are ordinary shops with x.cn (brand name), x.gm / x.um / x.cm (gross, upkeep and cost multipliers of the template).
-- Roblox: brand names are picked from word lists (no free text), and a brand opens in one step (fee + build cost).
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local Retail = require(Shared:WaitForChild("Retail"))
local B = { KEY = "brand" }
local DAY = 3600
B.C = { need = 3, setup = 4, max = 6 }
B.OPS = { "Northgate Hospitality", "Sunrise Ventures", "Copperline Group", "Bluefin Partners", "Atlas Operators", "Kestrel & Sons", "Harbor Light Co.", "Meadow Holdings", "Ironwood Retail", "Silverleaf Brands" }
B.SIZE = { { "xs", "Pop-up", 0.35 }, { "s", "Small", 0.6 }, { "m", "Standard", 1 }, { "l", "Large", 1.8 }, { "xl", "XL", 3 }, { "fl", "Flagship", 5 } }
B.STY = {
	{ "bud", "Budget", 0.9, 0.85, 1, "lower prices, more customers" },
	{ "std", "Standard", 1, 1, 1, "balanced" },
	{ "prem", "Premium", 1.25, 1.3, 1.2, "higher prices, fewer customers" },
	{ "disc", "Discount", 0.8, 0.7, 0.85, "cheapest in town, high volume" },
	{ "exp", "Express", 1.05, 0.9, 0.9, "fast service, lean staff" },
	{ "fam", "Family", 1.05, 1, 1.05, "kid-friendly, busy weekends" },
	{ "eco", "Eco", 1.1, 1.2, 1.05, "green image, less waste" },
	{ "art", "Artisan", 1.35, 1.5, 1.3, "handmade, loyal regulars" },
	{ "lux", "Luxury", 1.6, 1.9, 1.5, "elite clients, tiny volume" },
}
B.WORDS = { "Golden", "Northside", "Harbor", "Maple", "Summit", "Bluebird", "Copper", "Lucky", "Evergreen", "Sunset", "Royal", "Riverside" }
B.FEE, B.MIN, B.MAXC = 0.25, 2000, 3
B.NOTPL = { airport = true, rail = true, port = true, airline = true, trucking = true, taxico = true, busline = true, gasstation = true, smkt = true, prison = true, casino = true }
local function find(list, k)
	for _, x in ipairs(list) do
		if x[1] == k then
			return x
		end
	end
	return nil
end
function B.F(s)
	local f = s.fran
	if type(f) ~= "table" then
		f = {}
		s.fran = f
	end
	f.p, f.l, f.o, f.log = f.p or {}, f.l or {}, f.o or {}, f.log or {}
	f.tot, f.nid = f.tot or 0, f.nid or 1
	return f
end
local function note(f, m)
	table.insert(f.log, 1, { t = os.time(), m = m })
	while #f.log > 20 do
		table.remove(f.log)
	end
end
-- cities where the player runs this business, and the average level
function B.Cities(s, k)
	local seen, n, lv = {}, 0, 0
	for _, x in ipairs(s.shops or {}) do
		if x.k == k and not x.cn and not seen[x.city] then
			seen[x.city] = true
			n += 1
			lv += x.level or 1
		end
	end
	return n, n > 0 and lv / n or 0, seen
end
function B.Q(s, k)
	local n, lv = B.Cities(s, k)
	return n > 0 and math.floor((0.7 + 0.15 * (lv - 1)) * 100 + 0.5) / 100 or 0
end
function B.Max(s, k)
	return math.min(B.C.max, math.floor((B.Cities(s, k)) / B.C.need) * 2)
end
function B.Setup(b, dev)
	return dev and 0 or math.floor(b.cost * B.C.setup * B.C.need + 0.5)
end
function B.Roy(s, x)
	local b, c = Retail.ByKey[x.k], Data.Cities[x.c]
	if not (b and c) then
		return 0
	end
	return math.floor(b.gross * Retail.DEMAND[c.size or 3] * x.r * B.Q(s, x.k) + 0.5)
end
function B.Income(s)
	local t = 0
	for _, x in ipairs((type(s.fran) == "table" and s.fran.l) or {}) do
		t += B.Roy(s, x)
	end
	return t
end
local function free(s, f, k, ci, seen)
	if seen[ci] then
		return false
	end
	for _, x in ipairs(f.l) do
		if x.k == k and x.c == ci then
			return false
		end
	end
	return true
end
-- three offers a day per business, the same for the whole day
function B.Offers(s, k, now)
	local f, b = B.F(s), Retail.ByKey[k]
	if not b then
		return {}
	end
	local d = math.floor(now / DAY)
	local _, _, seen = B.Cities(s, k)
	local O = f.o[k]
	if not (O and O.d == d) then
		local sd = d * 131
		for i = 1, #k do
			sd += string.byte(k, i) * 7919
		end
		sd %= 4294967296
		local function rnd()
			sd = (sd * 1103515245 + 12345) % 4294967296
			return math.floor(sd / 256) / 16777216
		end
		local pool = {}
		for ci, c in ipairs(Data.Cities) do
			if free(s, f, k, ci, seen) and Retail.Block(b, c, ci, { shops = {}, nociv = true }) == "" then
				table.insert(pool, ci)
			end
		end
		local l = {}
		for _ = 1, 3 do
			if #pool == 0 then
				break
			end
			local ci = table.remove(pool, math.floor(rnd() * #pool) + 1)
			local r = math.floor((45 + rnd() * 15) * 10 + 0.5) / 1000
			table.insert(l, { c = ci, op = B.OPS[math.floor(rnd() * #B.OPS) + 1], r = r, fee = math.floor(Retail.Cost(b, Data.Cities[ci]) * (0.2 + rnd() * 0.15) + 0.5), days = 30 + math.floor(rnd() * 31) })
		end
		O = { d = d, l = l }
		f.o[k] = O
	end
	local out = {}
	for _, x in ipairs(O.l) do
		if free(s, f, k, x.c, seen) then
			table.insert(out, x)
		end
	end
	return out
end
function B.BuyCost(x)
	local b, c = Retail.ByKey[x.k], Data.Cities[x.c]
	return (b and c) and math.floor(Retail.Cost(b, c) * 1.1 + 0.5) or 0
end
function B.SellVal(s, x, now)
	local h = math.min(21 * 24, math.max(0, (x.e - now) / DAY))
	return math.floor(B.Roy(s, x) * h * 3.45 + 0.5)
end
-- custom brand economics: size x style; cost is raised if needed so payback is never better than the template's
function B.Econ(t, sz, st)
	local S, Y = find(B.SIZE, sz) or B.SIZE[3], find(B.STY, st) or B.STY[2]
	local m = S[3]
	local gross, up = math.floor(t.gross * m * Y[3] + 0.5), math.floor(t.up * m * Y[5] + 0.5)
	local net0, net = t.gross - t.up, gross - up
	local cost = math.floor(t.cost * m * Y[4] + 0.5)
	if net0 > 0 and net > 0 then
		cost = math.max(cost, math.ceil(t.cost * net / net0))
	end
	return { cost = cost, gross = gross, up = up, m = m }
end
function B.Tpl()
	local out = {}
	for _, b in ipairs(Data.Biz) do
		if not B.NOTPL[b.key] and not Retail.HIDDEN[b.key] and not Retail.CARTS[b.key] then
			table.insert(out, b.key)
		end
	end
	return out
end
function B.Price(t, sz, st, c)
	local E = B.Econ(t, sz, st)
	local fee = math.max(B.MIN, math.floor(E.cost * B.FEE * Retail.PRICE[c.size or 3] + 0.5))
	local build = math.floor(E.cost * 1.3 * Retail.PRICE[c.size or 3] + 0.5)
	return fee, build, E
end
function B.Tick(s, log, ctx)
	local f = type(s.fran) == "table" and s.fran
	if not f or not f.l then
		return
	end
	for i = #f.l, 1, -1 do
		local x = f.l[i]
		if x.e <= ctx.now then
			table.remove(f.l, i)
			local c = Data.Cities[x.c]
			note(B.F(s), ("%s's franchise in %s expired"):format(x.op, c and c.name or "?"))
		end
	end
end
local function byId(f, id)
	for i, x in ipairs(f.l) do
		if x.id == tonumber(id) then
			return i, x
		end
	end
	return nil
end
function B.Act(s, ctx, a, x, y, z, w)
	local now = ctx.now
	if a == "start" then
		local b, f = Retail.ByKey[x], B.F(s)
		if not b or f.p[x] then
			return false, "Already running"
		end
		if (B.Cities(s, x)) < B.C.need then
			return false, ("Run %s in %d cities first"):format(b.name:lower(), B.C.need)
		end
		local p = B.Setup(b, ctx.dev)
		if s.cash < p then
			return false, "Not enough cash"
		end
		s.cash -= p
		f.p[x] = true
		note(f, ("Launched a %s franchise program"):format(b.name))
		return true, ("%s franchise program launched"):format(b.name)
	elseif a == "sign" then
		local b, f = Retail.ByKey[x], B.F(s)
		if not b or not f.p[x] then
			return false, "Start a franchise program first"
		end
		local o
		for _, v in ipairs(B.Offers(s, x, now)) do
			if v.c == tonumber(y) then
				o = v
			end
		end
		if not o then
			return false, "That offer is gone"
		end
		-- the offer pool skips Civil.Block (it must be the same on client and server); the server refuses a blocked city here
		local why = require(Shared:WaitForChild("Civil")).Block(s, o.c, now)
		if why ~= "" then
			return false, why
		end
		local n = 0
		for _, v in ipairs(f.l) do
			n += v.k == x and 1 or 0
		end
		if n >= B.Max(s, x) then
			return false, ("Limit reached: %d %s franchises (own it in more cities to raise it)"):format(B.Max(s, x), b.name)
		end
		local O = f.o[x]
		for i = #O.l, 1, -1 do
			if O.l[i].c == o.c then
				table.remove(O.l, i)
			end
		end
		table.insert(f.l, { id = f.nid, k = x, c = o.c, op = o.op, r = o.r, fee = o.fee, s = now, e = now + o.days * DAY })
		f.nid += 1
		s.cash += o.fee
		f.tot += o.fee
		note(f, ("%s opened a %s in %s"):format(o.op, b.name, Data.Cities[o.c].name))
		return true, ("%s signed: +$%d fee"):format(o.op, o.fee)
	elseif a == "buyout" or a == "fsell" or a == "end" then
		local f = B.F(s)
		local i, d = byId(f, x)
		if not i then
			return false, "Not found"
		end
		local b, c = Retail.ByKey[d.k], Data.Cities[d.c]
		if a == "buyout" then
			local p = ctx.dev and 0 or B.BuyCost(d)
			if s.cash < p then
				return false, "Not enough cash"
			end
			s.shops = s.shops or {}
			local why = Retail.Block(b, c, d.c, s)
			if why ~= "" then
				return false, why
			end
			s.cash -= p
			table.remove(f.l, i)
			s.nextId = s.nextId or 1
			table.insert(s.shops, { id = s.nextId, k = d.k, city = d.c, level = 1 })
			s.nextId += 1
			note(f, ("Bought out %s's %s in %s"):format(d.op, b.name, c.name))
			return true, ("You now own the %s in %s"):format(b.name, c.name)
		elseif a == "fsell" then
			local v = B.SellVal(s, d, now)
			if v <= 0 then
				return false, "Nothing left to sell"
			end
			table.remove(f.l, i)
			s.cash += v
			f.tot += v
			note(f, ("Sold %s's franchise in %s"):format(d.op, c.name))
			return true, ("Sold for $%d"):format(v)
		end
		table.remove(f.l, i)
		note(f, ("Ended %s's franchise in %s"):format(d.op, c.name))
		return true, "Deal ended"
	elseif a == "open" then
		-- x = template key, y = size, z = style, w = name word index
		local t = Retail.ByKey[x]
		local ci = s.loc and s.loc.city
		local c = ci and Data.Cities[ci]
		if not c then
			return false, "Travel to a city first"
		end
		if not t or B.NOTPL[x] or Retail.CARTS[x] or not find(B.SIZE, y) or not find(B.STY, z) or not B.WORDS[tonumber(w) or 0] then
			return false, "Pick a business, size, style and name"
		end
		s.shops = s.shops or {}
		local n = 0
		for _, v in ipairs(s.shops) do
			n += (v.cn and v.city == ci) and 1 or 0
		end
		if n >= B.MAXC then
			return false, ("Max %d custom brands per city"):format(B.MAXC)
		end
		local why = Retail.Block(t, c, ci, s)
		if why ~= "" then
			return false, why
		end
		local fee, build, E = B.Price(t, y, z, c)
		if s.cash < fee + build then
			return false, "Not enough cash"
		end
		s.cash -= fee + build
		s.nextId = s.nextId or 1
		local name = B.WORDS[tonumber(w)] .. " " .. t.name
		table.insert(s.shops, { id = s.nextId, k = x, city = ci, level = 1, cn = name, gm = E.gross / t.gross, um = E.up / t.up, cm = E.cost / t.cost, csz = y, cst = z })
		s.nextId += 1
		return true, ("Opened %s in %s"):format(name, c.name)
	end
	return false, "Unknown action"
end
local ui = { t = "shop", sz = "m", st = "std", w = 1 }
local function franUI(body, kit)
	local s, T = kit.state, kit.T
	local now = os.time()
	local f = type(s.fran) == "table" and s.fran or {}
	local n = 0
	local function txt(t, col, size, font)
		n += 1
		return kit.text(body, t, size or 12, col or T.muted, font or kit.SANS, n)
	end
	txt("License a business you run in 3+ cities to operators elsewhere: they pay a signing fee and 45–60% of their gross every hour, scaled by your brand quality (average level).")
	txt(("Royalties now: %s/hr · earned from fees and sales: %s"):format(kit.money(B.Income(s)), kit.money(f.tot or 0)), T.good, 13, kit.MONO)
	local keys, seen = {}, {}
	for _, x in ipairs(s.shops or {}) do
		if not seen[x.k] and not x.cn and Retail.ByKey[x.k] then
			seen[x.k] = true
			table.insert(keys, x.k)
		end
	end
	if #keys == 0 then
		txt("Open a business first.")
	end
	for _, k in ipairs(keys) do
		local b = Retail.ByKey[k]
		local nc, lv = B.Cities(s, k)
		n += 1
		local r = kit.row(body, n)
		if not (f.p or {})[k] then
			kit.text(r, ("Franchise %s  ·  %d/%d cities"):format(b.name, nc, B.C.need), 13, T.ink, kit.BOLD, 1)
			if nc >= B.C.need then
				kit.pill(kit.buttons(r, 2), "Start program " .. kit.money(B.Setup(b, kit.dev)), "solid", function()
					kit.act("more", "brand", "start", k)
				end)
			end
		else
			local act = 0
			for _, x in ipairs(f.l or {}) do
				act += x.k == k and 1 or 0
			end
			kit.text(r, ("%s franchise  %d/%d  ·  brand quality ×%.2f (avg Lv %.1f in %d cities)"):format(b.name, act, B.Max(s, k), B.Q(s, k), lv, nc), 13, T.ink, kit.BOLD, 1)
			local j = 1
			for _, o in ipairs(B.Offers({ shops = s.shops, fran = { p = f.p, l = f.l or {}, o = f.o or {}, log = {} } }, k, now)) do
				local c = Data.Cities[o.c]
				j += 1
				kit.text(r, ("%s wants %s · %.1f%% royalty · %d days · fee %s"):format(o.op, c.name, o.r * 100, o.days, kit.money(o.fee)), 12, T.muted, kit.SANS, j)
				j += 1
				kit.pill(kit.buttons(r, j), "Sign", "chip", function()
					kit.act("more", "brand", "sign", k, o.c)
				end)
			end
		end
	end
	if #(f.l or {}) > 0 then
		n += 1
		kit.section(body, "Active deals", n)
	end
	for _, x in ipairs(f.l or {}) do
		local b, c = Retail.ByKey[x.k], Data.Cities[x.c]
		if b and c then
			n += 1
			local r = kit.row(body, n)
			kit.text(r, ("%s in %s · %s · %.1f%% · %s/hr · ends in %.1f d"):format(b.name, c.name, x.op, x.r * 100, kit.money(B.Roy(s, x)), math.max(0, (x.e - now) / DAY)), 12, T.ink, kit.SANS, 1)
			local br = kit.buttons(r, 2)
			kit.pill(br, "Buy out " .. kit.money(B.BuyCost(x)), "chip", function()
				kit.act("more", "brand", "buyout", x.id)
			end)
			kit.pill(br, "Sell " .. kit.money(B.SellVal(s, x, now)), "chip", function()
				kit.act("more", "brand", "fsell", x.id)
			end)
			kit.pill(br, "End", "ghost", function()
				kit.act("more", "brand", "end", x.id)
			end)
		end
	end
	for i, l in ipairs(f.log or {}) do
		if i <= 6 then
			txt("• " .. l.m)
		end
	end
end
local function brandUI(body, kit)
	local s, T = kit.state, kit.T
	local ci = s.loc and s.loc.city
	local c = ci and Data.Cities[ci]
	local n = 0
	local function txt(t, col, size, font)
		n += 1
		return kit.text(body, t, size or 12, col or T.muted, font or kit.SANS, n)
	end
	local function pick(title, list, cur, label, set)
		n += 1
		kit.section(body, title, n)
		n += 1
		local br = kit.buttons(body, n)
		for i, v in ipairs(list) do
			local key = type(v) == "table" and v[1] or v
			kit.pill(br, label(v, i), cur == key and "solid" or "ghost", function()
				set(key, i)
				kit.repaint()
			end)
		end
	end
	txt("Build your own brand: pick a business to base it on, a size and a style. It runs like the original with its own numbers. Up to 3 brands per city.")
	if not c then
		txt("Travel to a city to open a brand there.", T.bad)
		return
	end
	txt("Opening in " .. c.name, T.ink, 13, kit.BOLD)
	pick("Based on", B.Tpl(), ui.t, function(k)
		return Retail.ByKey[k].name
	end, function(k)
		ui.t = k
	end)
	pick("Size", B.SIZE, ui.sz, function(v)
		return v[2]
	end, function(k)
		ui.sz = k
	end)
	pick("Style", B.STY, ui.st, function(v)
		return v[2]
	end, function(k)
		ui.st = k
	end)
	n += 1
	kit.section(body, "Name", n)
	n += 1
	local br = kit.buttons(body, n)
	for i, wd in ipairs(B.WORDS) do
		kit.pill(br, wd, ui.w == i and "solid" or "ghost", function()
			ui.w = i
			kit.repaint()
		end)
	end
	local t = Retail.ByKey[ui.t]
	local fee, build, E = B.Price(t, ui.sz, ui.st, c)
	n += 1
	local r = kit.row(body, n)
	kit.text(r, B.WORDS[ui.w] .. " " .. t.name, 14, T.ink, kit.BOLD, 1)
	kit.text(r, ("%s · gross %s/hr · upkeep %s/hr"):format((find(B.STY, ui.st) or B.STY[2])[6], kit.money(E.gross), kit.money(E.up)), 12, T.muted, kit.SANS, 2)
	kit.text(r, ("Brand fee %s + build %s"):format(kit.money(fee), kit.money(build)), 12, T.muted, kit.MONO, 3)
	kit.pill(kit.buttons(r, 4), "Open for " .. kit.money(fee + build), "solid", function()
		kit.act("more", "brand", "open", ui.t, ui.sz, ui.st, ui.w)
	end)
	local any = false
	for _, x in ipairs(s.shops or {}) do
		if x.cn then
			if not any then
				any = true
				n += 1
				kit.section(body, "Your brands", n)
			end
			local cc = Data.Cities[x.city]
			txt(("%s · %s · level %d"):format(x.cn, cc and cc.name or "?", x.level or 1), T.ink)
		end
	end
end
B.APPS = { fran = { { "fran", "Franchising", "b45309", "🤝" }, franUI }, cbrand = { { "cbrand", "My Brands", "7c3aed", "⭐" }, brandUI } }
return B
