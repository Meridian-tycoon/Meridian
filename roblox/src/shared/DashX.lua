-- More dashboards, lazily required by Shared/Dash.lua (client only):
--   deliv: the Deliveries dashboard (web dvOpen / parts/dispatch.js): every trip on the road with live ETAs, recall and cancel,
--          repeating lines and Auto-line standing lines (pause, remove), and a new-delivery form (dvCreate, dvEst). Server: "dv".
--   prod:  the Production dashboard (web pdOpen 2618): per city, the sites' output and input per production day, shortfalls, the
--          stock table (depot + logistics center, price, worth) and shipping to a logistics center (pdShipHtml / pdDoShip:
--          same city = lcmove, another city = a one-off delivery that unloads into the center there).
--   Biz:   the Business dashboard's "By type" table (web bzdRow grouping XGRP: one row per type with ×units, level range, income,
--          next store payback, +1/+5..+25) and "Hire staff for all" (web bzd hireall). Called from Main.client bdPage.
-- kit = Dash.ui plus {nx, mk, money, C, box}; ctx = Dash ctx {state, act, repaint, isDev}.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local Fleet = require(Shared:WaitForChild("Fleet"))
local Economy = require(Shared:WaitForChild("Economy"))

local X = {}
X.F = { v = nil, from = nil, g = nil, to = nil, q = 0, rep = false } -- new-delivery form (client view state)
X.P = { c = nil, g = nil, d = nil } -- production dashboard picks
local function cn(ci)
	return Data.Cities[ci] and Data.Cities[ci].name or "?"
end
local function gn(g)
	return Data.Goods[g] and Data.Goods[g].name or tostring(g)
end
local function vn(v)
	return ("%s #%s"):format(Fleet.ByKey[v.type] and Fleet.ByKey[v.type].name or "Vehicle", tostring(v.id))
end
local function dur(sec)
	sec = math.max(0, math.floor(sec))
	return sec >= 3600 and ("%dh %02dm"):format(sec // 3600, sec % 3600 // 60) or ("%dm %02ds"):format(sec // 60, sec % 60)
end
local function cycle(list, cur)
	local i = table.find(list, cur) or 0
	return list[i % #list + 1]
end

function X.deliv(body, ctx, U)
	local s, act = ctx.state, ctx.act
	local now = os.time()
	local road, idle = {}, {}
	for _, v in ipairs(s.fleet or {}) do
		if v.arr then
			table.insert(road, v)
		elseif Fleet.Idle(v) then
			table.insert(idle, v)
		end
	end
	table.sort(road, function(a, b)
		return a.arr < b.arr
	end)
	local lines = s.dvl or {}
	local on = 0
	for _, x in ipairs(lines) do
		on += x.on and 1 or 0
	end
	U.title(body, "Deliveries 🚚", ("%d on the road · %d idle"):format(#road, #idle))
	U.kpis(body, {
		{ "🚚", "1e2a4a", "On the road", tostring(#road), "live ETAs" },
		{ "🔁", "1e3a34", "Lines", ("%d / %d"):format(on, #lines), "running / all" },
		{ "🤖", "3a2e1e", "Auto-line", s.aline and "ON" or "OFF", "standing lines follow it" },
		{ "🅿️", "2a1e3a", "Idle vehicles", tostring(#idle), "free for a delivery" },
	})
	local c = U.card(body, "On the road")
	if #road == 0 then
		U.empty(c, "Nothing on the road.")
	end
	for i, v in ipairs(road) do
		if i > 60 then
			break
		end
		local a = v.al
		local kind = a and (a.cu and (a.ln and a.ln ~= 0 and "line" or "delivery") or a.fx and "Auto-line fetch" or "Auto-line") or v.route and "route" or v.lco and "center order" or v.cargo and v.cargo.rc and "recalled" or "trip"
		local sub = ("%s → %s · %s · arrives in %s"):format(cn(v.from), cn(v.dest), v.cargo and ("%d %s"):format(math.floor(v.cargo.q), gn(v.cargo.g)) or "empty", dur(v.arr - now))
		U.item(c, ("%s · %s"):format(vn(v), kind), sub, "Recall", function()
			act("dv", "recall", v.id)
		end)
		if a or v.route then
			U.item(c, "", "Cancel stops what would send it again (line removed, Auto-line line paused, route stopped)", "Cancel", function()
				act("dv", "cancel", v.id)
			end, "red")
		end
	end
	local lc = U.card(body, "Lines", "repeating deliveries and Auto-line standing lines")
	if #lines == 0 then
		U.empty(lc, "No lines yet. Make a repeating delivery below, or turn Auto-line on.")
	end
	for _, x in ipairs(lines) do
		U.item(lc, ("%s%s %s → %s · %d per trip"):format(x.au and "🤖 " or "🔁 ", gn(x.g), cn(x.src), cn(x.to), math.floor(x.q or 0)), ("%d trips · %d delivered%s"):format(x.n or 0, math.floor(x.qd or 0), (x.why or "") ~= "" and (" · " .. x.why) or (x.on and " · running" or " · paused")), x.on and "Pause" or "Resume", function()
			act("dv", "line", x.id, x.on and "off" or "on")
		end)
		if not x.au then
			U.item(lc, "", "", "Remove", function()
				act("dv", "line", x.id, "del")
			end, "red")
		end
	end
	-- new delivery (web dvCreate form)
	local f = X.F
	local fc = U.card(body, "New delivery", "one-off or repeating · your own stock only · normal fuel")
	if #idle == 0 then
		U.empty(fc, "No idle vehicle. Buy one or wait for one to come back.")
		return
	end
	local vids = {}
	for _, v in ipairs(idle) do
		table.insert(vids, v.id)
	end
	if not table.find(vids, f.v) then
		f.v = vids[1]
	end
	local v
	for _, x in ipairs(idle) do
		if x.id == f.v then
			v = x
		end
	end
	local deps, dests = {}, {}
	for k in pairs(s.wh or {}) do
		local ci = tonumber(k)
		if ci and Data.Cities[ci] then
			table.insert(deps, ci)
		end
	end
	table.sort(deps)
	local seen = {}
	for _, ci in ipairs(deps) do
		seen[ci] = true
		table.insert(dests, ci)
	end
	for _, x in ipairs(s.shops or {}) do
		if not seen[x.city] and Data.Cities[x.city] then
			seen[x.city] = true
			table.insert(dests, x.city)
		end
	end
	if #deps == 0 then
		U.empty(fc, "Open a depot to load from.")
		return
	end
	if not table.find(deps, f.from) then
		f.from = table.find(deps, v.city) and v.city or deps[1]
	end
	local inv = (s.inv or {})[tostring(f.from)] or {}
	local gs = {}
	for g, q in pairs(inv) do
		if q >= 1 and Data.Goods[g] then
			table.insert(gs, g)
		end
	end
	table.sort(gs)
	if not table.find(gs, f.g) then
		f.g = gs[1]
	end
	local tos = {}
	for _, ci in ipairs(dests) do
		if ci ~= f.from then
			table.insert(tos, ci)
		end
	end
	if not table.find(tos, f.to) then
		f.to = tos[1]
	end
	U.item(fc, "Vehicle", ("%s in %s"):format(vn(v), cn(v.city)), "Next ›", function()
		f.v = cycle(vids, f.v)
		ctx.repaint()
	end)
	U.item(fc, "Load from depot", cn(f.from), "Next ›", function()
		f.from = cycle(deps, f.from)
		ctx.repaint()
	end)
	if not f.g then
		U.empty(fc, ("The depot in %s is empty."):format(cn(f.from)))
		return
	end
	U.item(fc, "Goods", ("%s · %d in depot"):format(gn(f.g), math.floor(inv[f.g] or 0)), "Next ›", function()
		f.g = cycle(gs, f.g)
		ctx.repaint()
	end)
	if not f.to then
		U.empty(fc, "No other city with a depot or business of yours.")
		return
	end
	U.item(fc, "Deliver to", cn(f.to), "Next ›", function()
		f.to = cycle(tos, f.to)
		ctx.repaint()
	end)
	local cap = math.floor(math.min(Fleet.CapU(v, f.g, s), inv[f.g] or 0))
	if not (f.q and f.q >= 1 and f.q <= cap) then
		f.q = cap
	end
	U.pills(fc, { { math.max(1, math.floor(cap / 4)), "¼" }, { math.max(1, math.floor(cap / 2)), "½" }, { cap, ("Full load %d"):format(cap) } }, f.q, function(q)
		f.q = q
		ctx.repaint()
	end)
	U.pills(fc, { { false, "One-off (drives home after)" }, { true, "🔁 Repeating line" } }, f.rep, function(r)
		f.rep = r
		ctx.repaint()
	end)
	local Dv = require(Shared:WaitForChild("Deliv"))
	local okE, z = pcall(Dv.Est, s, v, f.from, f.to, f.g, f.q, f.rep)
	local canGo = Fleet.ByKey[v.type].cls ~= "truck" or (Fleet.Landmass(v.city) == Fleet.Landmass(f.from) and Fleet.Landmass(f.from) == Fleet.Landmass(f.to))
	U.item(fc, ("%s %d %s · %s → %s"):format(f.rep and "Start line:" or "Send", f.q, gn(f.g), cn(f.from), cn(f.to)), canGo and okE and ("arrives in %s · back in %s · fuel about %s"):format(dur(z.arr), dur(z.done), U.money(z.fuel)) or "Trucks can't cross oceans", f.rep and "Start line" or "Send", function()
		act("dv", "create", { v = f.v, from = f.from, to = f.to, g = f.g, q = f.q, rep = f.rep })
	end, "go", not canGo)
end

-- production dashboard
function X.prod(body, ctx, U)
	local s, act = ctx.state, ctx.act
	local cities, seen = {}, {}
	for _, b in ipairs(s.biz or {}) do
		if Data.Cities[b.city] and not seen[b.city] then
			seen[b.city] = true
			table.insert(cities, b.city)
		end
	end
	for k in pairs(s.wh or {}) do
		local ci = tonumber(k)
		if ci and Data.Cities[ci] and not seen[ci] then
			seen[ci] = true
			table.insert(cities, ci)
		end
	end
	table.sort(cities, function(a, b)
		return cn(a) < cn(b)
	end)
	local P = X.P
	if not table.find(cities, P.c) then
		P.c = cities[1]
	end
	U.title(body, "Production 🏭", P.c and cn(P.c) or "no sites yet")
	if not P.c then
		U.empty(U.card(body), "Build sites on land or open a depot to see production here.")
		return
	end
	local pk = {}
	for _, ci in ipairs(cities) do
		table.insert(pk, { ci, cn(ci) })
	end
	U.pills(body, pk, P.c, function(ci)
		P.c = ci
		ctx.repaint()
	end)
	local ci = P.c
	local out, inp, n, run = {}, {}, 0, 0
	for _, b in ipairs(s.biz or {}) do
		local op = b.city == ci and Economy.OpByKey[b.op]
		if op then
			n += 1
			local k = Economy.OutMul(b) * Economy.CrewF(b, s)
			if k > 0 then
				run += 1
			end
			for g, q in pairs(op.outputs or {}) do
				out[g] = (out[g] or 0) + q * k
			end
			for g, q in pairs(op.inputs or {}) do
				inp[g] = (inp[g] or 0) + q * k
			end
		end
	end
	local inv = (s.inv or {})[tostring(ci)] or {}
	local L = require(Shared:WaitForChild("LogiCenter")).Get(s, ci)
	local short = {}
	for g, q in pairs(inp) do
		if (inv[g] or 0) < q then
			table.insert(short, g)
		end
	end
	table.sort(short)
	local tv = 0
	local gs, gseen = {}, {}
	for _, t in ipairs({ inv, L and L.inv or {} }) do
		for g, q in pairs(t) do
			if q >= 0.01 and Data.Goods[g] and not gseen[g] then
				gseen[g] = true
				table.insert(gs, g)
			end
		end
	end
	table.sort(gs)
	for _, g in ipairs(gs) do
		tv += ((inv[g] or 0) + (L and L.inv[g] or 0)) * Economy.SellPrice(g, Data.Cities[ci])
	end
	U.kpis(body, {
		{ "🏭", "1e2a4a", "Sites", ("%d / %d"):format(run, n), "running / all" },
		{ "📦", "1e3a34", "Stock worth", U.money(tv), "depot + center, at local prices" },
		{ "⚠", "3a1e2a", "Shortfalls", tostring(#short), #short > 0 and table.concat((function()
			local a = {}
			for i = 1, math.min(3, #short) do
				a[i] = gn(short[i])
			end
			return a
		end)(), ", ") or "inputs covered" },
	})
	local oc = U.card(body, "Per production day", "output and inputs at today's crews and levels")
	local og = {}
	for g in pairs(out) do
		table.insert(og, g)
	end
	table.sort(og)
	for _, g in ipairs(og) do
		U.kv(oc, "▲ " .. gn(g), ("+%.1f"):format(out[g]), U.C.good)
	end
	local ig = {}
	for g in pairs(inp) do
		table.insert(ig, g)
	end
	table.sort(ig)
	for _, g in ipairs(ig) do
		local sh = (inv[g] or 0) < inp[g]
		U.kv(oc, "▼ " .. gn(g) .. (sh and " · short" or ""), ("−%.1f · %d in depot"):format(inp[g], math.floor(inv[g] or 0)), sh and U.C.redl or nil)
	end
	if #og + #ig == 0 then
		U.empty(oc, "No sites in this city.")
	end
	local sc = U.card(body, "Stock", L and "depot · logistics center · price here" or "depot · price here")
	for _, g in ipairs(gs) do
		local q, lq = inv[g] or 0, L and L.inv[g] or 0
		U.kv(sc, gn(g), ("%s%s · %s each · %s"):format(q >= 0.01 and tostring(math.floor(q)) or "–", L and (" · " .. (lq >= 0.01 and tostring(math.floor(lq)) or "–")) or "", U.money(Economy.SellPrice(g, Data.Cities[ci])), U.money((q + lq) * Economy.SellPrice(g, Data.Cities[ci]))))
	end
	if #gs == 0 then
		U.empty(sc, "Nothing stored here.")
	end
	-- ship to a logistics center (web pdShipHtml)
	local shc = U.card(body, "Ship to a logistics center")
	local ds = {}
	for k in pairs(s.lc or {}) do
		local d = tonumber(k)
		if d and Data.Cities[d] then
			table.insert(ds, d)
		end
	end
	table.sort(ds)
	local dg = {}
	for g, q in pairs(inv) do
		if q >= 1 and Data.Goods[g] then
			table.insert(dg, g)
		end
	end
	table.sort(dg)
	if #ds == 0 then
		U.empty(shc, "You don't own a logistics center yet. Open one from a city's Depot tab, then ship goods to it from here.")
		return
	end
	if #dg == 0 then
		U.empty(shc, ("The depot in %s has nothing to ship."):format(cn(ci)))
		return
	end
	if not table.find(dg, P.g) then
		P.g = dg[1]
	end
	if not table.find(ds, P.d) then
		P.d = table.find(ds, ci) and ci or ds[1]
	end
	U.item(shc, "Product", ("%s · %d in depot"):format(gn(P.g), math.floor(inv[P.g])), "Next ›", function()
		P.g = cycle(dg, P.g)
		ctx.repaint()
	end)
	U.item(shc, "Send to logistics center", cn(P.d) .. (P.d == ci and " (this city)" or ""), "Next ›", function()
		P.d = cycle(ds, P.d)
		ctx.repaint()
	end)
	if P.d == ci then
		U.item(shc, ("Move %s into the logistics center"):format(gn(P.g)), "No truck needed; as much as fits.", "Move", function()
			act("lcmove", ci, P.g, "in")
		end, "go")
	else
		local vs = {}
		for _, v in ipairs(s.fleet or {}) do
			if v.city == ci and Fleet.Idle(v) and (Fleet.ByKey[v.type].cls ~= "truck" or Fleet.Landmass(ci) == Fleet.Landmass(P.d)) then
				table.insert(vs, v)
			end
		end
		if #vs == 0 then
			U.empty(shc, ("No free vehicle in %s that can reach %s. Buy one or wait for one to come back."):format(cn(ci), cn(P.d)))
		else
			local v = vs[1]
			local q = math.floor(math.min(inv[P.g], Fleet.CapU(v, P.g, s)))
			U.item(shc, ("Ship %d %s to %s"):format(q, gn(P.g), cn(P.d)), ("%s · arrives in %s · unloads into the center there (receiving on)"):format(vn(v), dur(Fleet.LegSec(v, ci, P.d, s))), "Ship", function()
				act("dv", "create", { v = v.id, from = ci, to = P.d, g = P.g, q = q })
			end, "go")
		end
	end
end

-- Business dashboard "By type" (web bzdRow / XGRP) for the Main.client bdPage, which passes its own helpers
function X.Biz(body, h, city)
	local s, act, Retail, HQ = h.state, h.act, h.Retail, h.HQ
	local groups, order = {}, {}
	local nost = 0
	for _, x in ipairs(s.shops or {}) do
		local b, c = Retail.ByKey[x.k], Data.Cities[x.city]
		if b and c and (city == nil or x.city == city) then
			local key = x.k .. "@" .. x.city
			local G = groups[key]
			if not G then
				G = { b = b, c = c, ci = x.city, n = 0, lo = 99, hi = 0, inc = 0 }
				groups[key] = G
				table.insert(order, key)
			end
			G.n += 1
			G.lo, G.hi = math.min(G.lo, x.level or 1), math.max(G.hi, x.level or 1)
			G.inc += HQ.ShopProfit(s, x)
			nost += x.nostaff and 1 or 0
		end
	end
	table.sort(order, function(a, b)
		return groups[a].inc > groups[b].inc
	end)
	local c = h.card(body, 5)
	h.lbl(c, ("By type · %d types"):format(#order), 14, h.D.ink, h.BOLD)
	if nost > 0 then
		h.chip(c, ("👷 Hire staff for all (%d)"):format(nost), true, 1, function()
			act("hireall", city or 0)
		end)
	end
	for i, k in ipairs(order) do
		if i > 80 then
			break
		end
		local G = groups[k]
		local cost = Retail.Cost(G.b, G.c)
		local one = G.n > 0 and G.inc / G.n or 0
		local pay = one > 0 and (cost / one < 48 and ("%d h"):format(math.ceil(cost / one)) or ("%d days"):format(math.floor(cost / one / 24 + 0.5))) or "never"
		h.lbl(c, ("<b>%s</b>%s · ×%d · Lv %s · %s/hr · next store %s, pays back in %s"):format(G.b.name, city and "" or (" · " .. G.c.name), G.n, G.lo == G.hi and tostring(G.lo) or (G.lo .. "–" .. G.hi), h.money(G.inc), h.money(cost), pay), 12, G.inc >= 0 and h.D.ink2 or h.D.red, h.SANS, { LayoutOrder = 10 + i * 2 })
		local r = h.row(c, 11 + i * 2)
		h.chip(r, "+1", s.cash >= cost, 1, function()
			act("buyshop", G.b.key, G.ci)
		end)
		for j, m in ipairs({ 5, 10, 15, 20, 25 }) do
			h.chip(r, "+" .. m, s.cash >= cost, 1 + j, function()
				act("buyshopn", G.b.key, G.ci, m)
			end)
		end
	end
end

return X
