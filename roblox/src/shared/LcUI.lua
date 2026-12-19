-- Client-only extra sections of the logistics center (Depot → Center tab): Activity log (web lcLog), Staff (lcHire/lcFire/
-- lcPromote/lcTrain/lcRaise/lcDayOff), Contracts (lcctHtml, docks lcShipTxt, manager contracts log lcmlHtml) and center-to-center
-- orders (lco). Lazily required by Main.client; all actions go to the server handler "lcx".
-- ctx = {state, act, text, pill, row, section, buttons, money, T, SANS, BOLD, MONO}
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local LC = require(Shared:WaitForChild("LogiCenter"))
local O = require(Shared:WaitForChild("LcOps"))
local Fleet = require(Shared:WaitForChild("Fleet"))

local U = {}
local function dur(sec)
	sec = math.max(0, math.floor(sec))
	return sec >= 3600 and ("%dh %dm"):format(sec // 3600, sec % 3600 // 60) or ("%dm %ds"):format(sec // 60, sec % 60)
end
local function gn(g)
	return Data.Goods[g] and Data.Goods[g].name or tostring(g)
end
U.src = nil -- order form: picked source center and vehicle per destination (client view state only)

function U.Render(parent, ci, n, c)
	local s, act, text, pill, section, buttons, money, T = c.state, c.act, c.text, c.pill, c.section, c.buttons, c.money, c.T
	local L = LC.Get(s, ci)
	if not L then
		return n
	end
	local now = os.time()
	local function nx()
		n += 1
		return n
	end
	local function lcx(...)
		local a = { ... }
		return function()
			act("lcx", ci, table.unpack(a))
		end
	end
	-- staff (web: reception office)
	local staff = tonumber(L.staff) or 0
	section(parent, ("Staff: %d worker%s%s · wages %s/day · orders %d%% faster"):format(staff, staff == 1 and "" or "s", L.mgr and " + manager" or "", money(O.WageC(s, ci)), math.floor(O.Speed(s, ci) * 100 + 0.5)), nx())
	text(parent, ("Morale %d%% · fatigue %d%% · raise +$%d/hr%s. Without a manager you can hire %d workers; with one up to %d. Each worker cuts spoilage 2%% and speeds up center orders and contract loading."):format(math.floor(L.mor or 70), math.floor(L.fat or 0), L.bon or 0, L.off == (s.days or 0) and " · day off today" or "", O.W.max0, O.W.max1), 12, T.muted, c.SANS, nx())
	local b = buttons(parent, nx())
	pill(b, "+ Hire worker", "chip", lcx("st", "hire"))
	pill(b, "− Worker", "ghost", lcx("st", "less"))
	pill(b, L.mgr and "✓ Manager (let go)" or ("Hire manager · " .. money(O.W.mgr * (require(Shared:WaitForChild("Economy")).PRICE[Data.Cities[ci].size or 3])) .. "/day"), L.mgr and "chipOn" or "chip", lcx("st", "mgr", L.mgr and 0 or 1))
	pill(b, "Raise +$1", "chip", lcx("st", "raise"))
	pill(b, "Pay cut", "ghost", lcx("st", "cut"))
	pill(b, "Day off", "ghost", lcx("st", "off"))
	for i = 1, math.min(staff, 12) do
		local h = (L.xp or {})[i] or 0
		local lv = O.WkLv(s, h)
		local r = buttons(parent, nx())
		pill(r, ("%s · %s · $%d/hr%s"):format((L.wn or {})[i] or "Worker", O.LV[lv + 1], O.WkPay(s, h), L.lead == i and " · shift lead" or ""), "ghost", nil)
		if lv < 4 then
			pill(r, "Train · " .. money(O.W.train * (lv + 1)), "chip", lcx("st", "train", i))
		end
		pill(r, L.lead == i and "Step down" or "Make lead", "chip", lcx("st", "lead", L.lead == i and 0 or i))
		pill(r, "Let go", "ghost", lcx("st", "fire", i))
	end
	-- contracts (web lcctHtml)
	local K = L.ct or {}
	local ac, of, rc = K.ac or {}, K.of or {}, K.rc or {}
	section(parent, ("Contracts · %d/%d active"):format(#ac, O.CTMAX), nx())
	if L.mgr then
		pill(buttons(parent, nx()), L.au and "🤝 Manager runs contracts: on" or "🤝 Manager runs contracts: off", L.au and "chipOn" or "chip", lcx("ct", "auto"))
		local ml = s.lcml or {}
		if #ml > 0 then
			local all = L.mlAll
			local tot = s.lcmlT or {}
			text(parent, ("📒 Manager contracts log · net %s all time"):format(money(all and (tot.net or 0) or ((tot.by or {})[tostring(ci)] or 0))), 13, T.ink, c.BOLD, nx())
			pill(buttons(parent, nx()), all and "Show this city only" or "Show all centers", "ghost", lcx("ct", "mlall"))
			local ic = { acc = "🤝", road = "🚛", paid = "💰", miss = "❌", skip = "⏭️" }
			local k = 0
			for _, e in ipairs(ml) do
				if all or e[2] == ci then
					k += 1
					if k > 15 then
						break
					end
					text(parent, ("%s %s%s"):format(ic[e[3]] or "", all and Data.Cities[e[2]] and (Data.Cities[e[2]].name .. " · ") or "", e[4]), 12, T.muted, c.SANS, nx())
				end
			end
		end
	else
		text(parent, "Hire a warehouse manager and they can run contracts for you.", 12, T.muted, c.SANS, nx())
	end
	for _, x in ipairs(L.ship or {}) do
		if x.st == "road" then
			text(parent, ("#%d %s %s · 🚛 on the road, arrives in %s · %s"):format(x.id, gn(x.g), O.Gq(x.q), dur((x.dep or now) + x.tr - now), money(x.pay)), 12, T.ink, c.SANS, nx())
		end
	end
	for _, r in ipairs(rc) do
		local rr = buttons(parent, nx())
		pill(rr, ("🔁 Standing order #%d: %s %s · %s each · every %d game days · %d left · next in %s"):format(r.id, gn(r.g), O.Gq(r.q), money(r.pay), r.ev, r.left, dur(r.next - now)), "ghost", nil)
		pill(rr, "End", "chip", lcx("ct", "end", r.id))
	end
	for _, o in ipairs(ac) do
		local X = O.ShipOf(L, o.id)
		local st = not X and "waiting for a dock" or X.st == "ready" and "✅ loaded, ready to deliver" or X.wt and ("⏳ waiting for stock (%d/%d pallets)"):format(X.lp, X.n) or ("🚛 loading pallet %d/%d at Dock %d"):format(X.lp + 1, X.n, X.dock + 1)
		text(parent, ("%s #%d: %s %s · %s"):format(O.CtName(o), o.id, gn(o.g), O.Gq(o.q), money(o.pay)), 13, T.ink, c.BOLD, nx())
		text(parent, ("Due in %s · %s · you have %s · miss it: %s"):format(dur((o.due or now) - now), st, O.Gq(L.inv[o.g] or 0), s.devp and "no penalty (dev)" or (money(math.floor(o.pay * (o.pen or 0) + 0.5)) .. " penalty")), 12, T.muted, c.SANS, nx())
		local rr = buttons(parent, nx())
		pill(rr, "Deliver", X and X.st == "ready" and "solid" or "ghost", lcx("ct", "give", o.id))
		pill(rr, "Cancel", "ghost", lcx("ct", "drop", o.id))
	end
	if #of == 0 then
		text(parent, next(L.inv) and "No new offers today. New ones come in every game day." or "Store goods here to get contract offers for them.", 12, T.muted, c.SANS, nx())
	end
	for _, o in ipairs(of) do
		local Tt = O.Typ(o.g)
		local rr = buttons(parent, nx())
		pill(rr, ("%s: %s %s · %s%s"):format(O.CtName(o), gn(o.g), O.Gq(o.q), money(o.pay), o.ev and " each" or ""), "ghost", nil)
		text(parent, ("%s%d%% over the local price · %d game day%s to deliver · %d%% penalty if missed"):format(o.ev and ("%d deliveries, one every %d game days · "):format(o.rec or 0, o.ev) or "", math.floor((Tt.pr * (o.ev and 1.1 or 1) - 1) * 100 + 0.5), Tt.d, Tt.d > 1 and "s" or "", math.floor(Tt.pen * 100 + 0.5)), 12, T.muted, c.SANS, nx())
		pill(rr, "Accept", #ac >= O.CTMAX and "ghost" or "chip", lcx("ct", "take", o.id))
	end
	-- center-to-center orders into this city (web lco form in the center window)
	section(parent, "Order from another of my centers", nx())
	local srcs = O.SmSrcs(s, ci)
	if #srcs == 0 then
		text(parent, "Own a logistics center in another city to ship its stock here.", 12, T.muted, c.SANS, nx())
	else
		if not table.find(srcs, U.src) then
			U.src = srcs[1]
		end
		local sr = buttons(parent, nx())
		for _, id in ipairs(srcs) do
			pill(sr, Data.Cities[id].name, id == U.src and "chipOn" or "chip", function()
				U.src = id
				c.repaint()
			end)
		end
		local vs = O.Vehicles(s, U.src, ci)
		local SL = LC.Get(s, U.src)
		text(parent, #vs > 0 and ("%d idle vehicle%s parked in %s. Uses the first one; you pay its fuel. Tap a good to order everything up to one load."):format(#vs, #vs > 1 and "s" or "", Data.Cities[U.src].name) or ("No idle plane, or truck on the same continent, parked in %s. Park one there to order."):format(Data.Cities[U.src].name), 12, T.muted, c.SANS, nx())
		local gr = buttons(parent, nx())
		for g, q in pairs(SL and SL.inv or {}) do
			if q >= 0.01 and #vs > 0 then
				local load = math.min(q, Fleet.CapU(vs[1], g, s))
				pill(gr, ("%s · %s"):format(gn(g), O.Gq(load)), "chip", function()
					act("lcx", ci, "lco", g, U.src, math.floor(load * 100) / 100, vs[1].id)
				end)
			end
		end
	end
	for _, o in ipairs(O.List(s)) do
		if o.st == "run" and (o.to == ci or o.from == ci) then
			local rr = buttons(parent, nx())
			pill(rr, ("#%d %s %s %s → %s · %s delivered · %d trips%s"):format(o.id, O.Gq(o.q), string.lower(gn(o.g)), Data.Cities[o.from].name, Data.Cities[o.to].name, O.Gq(o.done), o.trips or 0, (o.why or "") ~= "" and (" · " .. o.why) or ""), "ghost", nil)
			pill(rr, "Cancel", "ghost", function()
				act("lcx", ci, "lcox", o.id)
			end)
		end
	end
	-- activity (web lcLog, newest 15)
	section(parent, "Activity", nx())
	local lg = L.log or {}
	if #lg == 0 then
		text(parent, "No activity yet.", 12, T.muted, c.SANS, nx())
	end
	for i = 1, math.min(15, #lg) do
		text(parent, ("%s · %s"):format(os.date("%b %d %H:%M", lg[i][1]), lg[i][2]), 12, T.ink, c.MONO, nx())
	end
	return n
end

-- Supermarket Overview extras: the 7-hour sales chart (web smChart) and "Order from my logistics centers" (web smLcoTile)
function U.Sm(parent, ci, t, c)
	local s, act, text, pill, buttons, money, T = c.state, c.act, c.text, c.pill, c.buttons, c.money, c.T
	local rep = t.rep or {}
	if #rep > 0 then
		local mx = 0
		for _, r in ipairs(rep) do
			mx = math.max(mx, r.u or 0)
		end
		for i = #rep, 1, -1 do
			local r = rep[i]
			local w = mx > 0 and math.floor((r.u or 0) / mx * 24 + 0.5) or 0
			text(parent, ("%s %s %s units · %d goods%s"):format(i == 1 and "now " or ("-%dh "):format(i - 1), string.rep("█", w) .. string.rep("░", 24 - w), tostring(r.u or 0), r.n or 0, (r.ab or 0) > 0 and (" · auto-buy " .. money(r.ab)) or ""), 11, T.muted, Enum.Font.Code, 151)
		end
	end
	pill(buttons(parent, 151), t.alc and "✓ Keep stocked from centers: ON" or "Keep stocked from centers: OFF", t.alc and "chipOn" or "chip", function()
		act("sm", ci, "alc")
	end)
	local srcs = O.SmSrcs(s, ci)
	if #srcs == 0 then
		text(parent, "Own a logistics center in another city to ship its stock here.", 12, T.muted, c.SANS, 151)
	else
		if not table.find(srcs, U.smSrc) then
			U.smSrc = srcs[1]
		end
		local sr = buttons(parent, 151)
		for _, id in ipairs(srcs) do
			pill(sr, "From " .. Data.Cities[id].name, id == U.smSrc and "chipOn" or "chip", function()
				U.smSrc = id
				c.repaint()
			end)
		end
		local vs = O.Vehicles(s, U.smSrc, ci)
		local SL = LC.Get(s, U.smSrc)
		text(parent, #vs > 0 and ("%d idle vehicle%s parked in %s. Uses the first one; you pay its fuel. ★ = on sale here. Goods land in your depot here and fill the shelves."):format(#vs, #vs > 1 and "s" or "", Data.Cities[U.smSrc].name) or ("No idle plane, or truck on the same continent, parked in %s. Park one there to order."):format(Data.Cities[U.smSrc].name), 12, T.muted, c.SANS, 151)
		local gr = buttons(parent, 151)
		for g, q in pairs(SL and SL.inv or {}) do
			if q >= 1 and #vs > 0 then
				local amt = math.max(1, math.min(math.floor(q), require(Shared:WaitForChild("Supermarket")).Cap(s, ci, t)))
				pill(gr, ("🚚 %s%s · %d"):format(gn(g), table.find(t.ls or {}, g) and " ★" or "", amt), "chip", function()
					act("sm", ci, "lco", g, { U.smSrc, amt })
				end)
			end
		end
	end
	for _, o in ipairs(O.List(s)) do
		if o.to == ci and o.st == "run" and o.sm then
			local rr = buttons(parent, 151)
			pill(rr, ("#%d %s %s from %s · %s delivered%s"):format(o.id, O.Gq(o.q), string.lower(gn(o.g)), Data.Cities[o.from].name, O.Gq(o.done), (o.why or "") ~= "" and (" · " .. o.why) or ""), "ghost", nil)
			pill(rr, "Cancel", "ghost", function()
				act("sm", ci, "lcox", o.id)
			end)
		end
	end
end

return U
