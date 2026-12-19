-- Business dashboard (web bzdOpen / bzdRow / bzdRows / bzdRender / bzdAct, index.html "Business dashboard"): one city or all
-- cities, KPIs (Units, Income, Sale value, City manager / Cities), the "Needs attention" card (no staff -> Hire staff for all;
-- out of stock and war-zone lines), and one row per business type with units, level range, income, stock, the next-store
-- payback and the actions Restock / Upgrade all / +1 / +5..+25 / Sell 1 / Sell N extra. Lazily required by Main.client bdPage;
-- every action goes to the server (handlers.bzd, buyshop, buyshopn, hireall in Shared/Sites.lua), which prices it itself.
-- Roblox: shop registration (web regFeeBiz / S.reg per business type) is not a thing for Roblox shops, so no Register column.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))

local M = { sort = "inc" }
local arm = {} -- two-tap sells (web confirm())

-- web bzdRow for every type in the chosen cities (pure: tests call it with stub Retail / HQ)
function M.Rows(s, Retail, HQ, city)
	local G, order = {}, {}
	for _, x in ipairs(s.shops or {}) do
		local b, c = Retail.ByKey[x.k], Data.Cities[x.city]
		if b and c and (city == nil or x.city == city) then
			local key = x.k .. "@" .. x.city
			local r = G[key]
			if not r then
				r = { b = b, c = c, ci = x.city, n = 0, lo = 99, hi = 0, inc = 0, val = 0, ups = 0, nost = 0, stk = 0, rate = 0, ord = false, p = {} }
				G[key] = r
				table.insert(order, r)
			end
			local lv = x.level or 1
			r.n += 1
			r.lo, r.hi = math.min(r.lo, lv), math.max(r.hi, lv)
			r.inc += HQ.ShopProfit(s, x)
			r.val += Retail.Value(b, c, lv, x.ls) * (x.cm or 1)
			if lv < Retail.MAXLV then
				r.ups += math.floor(Retail.UpCost(b, c, lv) * (x.cm or 1) + 0.5)
			end
			if x.nostaff and not (Retail.TENANT and Retail.TENANT[x.k]) then
				r.nost += 1
			end
			if Retail.SUP[x.k] then
				r.stk += x.stock or 0
				r.rate += Retail.UseRate(x, c)
				r.ord = r.ord or x.ord ~= nil
			end
		end
	end
	for _, r in ipairs(order) do
		if r.nost > 0 then
			table.insert(r.p, "staff")
		end
		if Retail.SUP[r.b.key] and r.stk <= 0.5 and not r.ord then
			table.insert(r.p, "stock")
		end
		local okW, wz = pcall(function()
			return require(Shared:WaitForChild("War")).Mult(s, r.c) -- web wzInfo mult
		end)
		if okW and type(wz) == "number" and wz < 0.995 then
			r.war = math.floor((1 - wz) * 100 + 0.5)
			table.insert(r.p, "war")
		end
		r.xc = Retail.XCost(r.b, r.c, s, r.ci)
		local okP, one = pcall(HQ.ShopProfit, s, { k = r.b.key, city = r.ci, level = 1, opf = 1, stock = 1e9 })
		r.one = okP and math.max(0, one) or 0
		r.pay = r.one > 0 and r.xc / r.one or math.huge
	end
	return order
end
function M.Sort(rows, how)
	table.sort(rows, function(a, b)
		if how == "units" then
			return a.n > b.n
		elseif how == "prob" then
			if #a.p ~= #b.p then
				return #a.p > #b.p
			end
			return a.inc > b.inc
		elseif how == "name" then
			if a.b.name ~= b.b.name then
				return a.b.name < b.b.name
			end
			return a.c.name < b.c.name
		end
		return a.inc > b.inc
	end)
	return rows
end
local function payTxt(h)
	if h == math.huge then
		return "never"
	end
	return h < 48 and ("%d h"):format(math.ceil(h)) or ("%d days"):format(math.floor(h / 24 + 0.5))
end

-- h: { state, act, render, Retail, HQ, money, D, BOLD, SANS, lbl, card, chip, row, kpi, dk, corner }
function M.Page(body, h)
	local s, Retail, HQ, money, D = h.state, h.Retail, h.HQ, h.money, h.D
	local cities, seen = {}, {}
	for _, x in ipairs(s.shops or {}) do
		if not seen[x.city] and Data.Cities[x.city] then
			seen[x.city] = true
			table.insert(cities, x.city)
		end
	end
	table.sort(cities, function(a, b)
		return Data.Cities[a].name < Data.Cities[b].name
	end)
	if M.city and not seen[M.city] then
		M.city = nil
	end
	local all = M.city == nil
	local top = h.row(body, 1)
	h.chip(top, "◀", false, 1, function()
		local i = M.city and table.find(cities, M.city) or 1
		M.city = all and cities[#cities] or (i > 1 and cities[i - 1] or nil)
		h.render()
	end)
	h.chip(top, all and ("🌍 All cities (%d)"):format(#cities) or ("📍 " .. Data.Cities[M.city].name), true, 2, function() end)
	h.chip(top, "▶", false, 3, function()
		local i = M.city and table.find(cities, M.city) or 0
		M.city = cities[i + 1]
		h.render()
	end)
	for i, o in ipairs({ { "inc", "Sort: income" }, { "units", "Sort: units" }, { "prob", "Sort: problems first" }, { "name", "Sort: name" } }) do
		h.chip(top, o[2], M.sort == o[1], 3 + i, function()
			M.sort = o[1]
			h.render()
		end)
	end
	h.chip(top, "⚠ Problems only", M.prob == true, 9, function()
		M.prob = not M.prob
		h.render()
	end)
	local R0 = M.Rows(s, Retail, HQ, M.city)
	local units, inc, val, nost = 0, 0, 0, 0
	for _, r in ipairs(R0) do
		units += r.n
		inc += r.inc
		val += r.val
		nost += r.nost
	end
	h.lbl(body, ("%s%d types · %d units · cash %s"):format(all and (#cities .. " cities · ") or "", #R0, units, money(s.cash or 0)), 12, D.muted, h.SANS, { LayoutOrder = 2 })
	local k = h.row(body, 3)
	h.kpi(k, 1, "🏪", D.blue, "Units", tostring(units), all and (#cities .. " cities") or Data.Cities[M.city].name)
	h.kpi(k, 2, "💰", D.green, "Income", money(inc) .. "/hr", "after wages", nil, inc >= 0 and D.green or D.red)
	h.kpi(k, 3, "🏷", D.amber, "Sale value", money(val), "if you sold everything")
	if all then
		h.kpi(k, 4, "🌍", D.purple, "Cities", tostring(#cities), "with your businesses")
	else
		h.kpi(k, 4, "👔", D.purple, "City manager", (s.mgr or {})[tostring(M.city)] and "Hired" or "None", "+20% sales, incidents −40%")
	end
	-- web "Needs attention"
	local pc = h.card(body, 4)
	local other = {}
	for _, r in ipairs(R0) do
		for _, p in ipairs(r.p) do
			if p == "stock" or p == "war" then
				table.insert(other, { r = r, p = p })
			end
		end
	end
	if nost == 0 and #other == 0 then
		h.lbl(pc, "✓ Everything is staffed and stocked", 14, D.green, h.BOLD)
	else
		h.lbl(pc, "⚠ Needs attention", 14, D.amber, h.BOLD)
		if nost > 0 then
			local r = h.row(pc, 2)
			h.lbl(r, ("👷 %d with no staff: they only sell while you're in the city"):format(nost), 12, D.ink2, h.SANS, { LayoutOrder = 1 })
			h.chip(r, "Hire staff for all", true, 2, function()
				h.act("hireall", M.city or 0)
			end)
		end
		for i, o in ipairs(other) do
			if i > 12 then
				h.lbl(pc, ("…and %d more"):format(#other - 12), 12, D.muted, h.SANS, { LayoutOrder = 99 })
				break
			end
			local r = h.row(pc, 2 + i)
			local nm = o.r.b.name .. (all and (" · " .. o.r.c.name) or "")
			if o.p == "war" then
				h.lbl(r, ("⚔️ %s: War zone: earnings −%d%%"):format(nm, o.r.war), 12, D.ink2, h.SANS, { LayoutOrder = 1 })
			else
				h.lbl(r, ("📦 %s: Out of stock"):format(nm), 12, D.ink2, h.SANS, { LayoutOrder = 1 })
				h.chip(r, "Restock", true, 2, function()
					h.act("bzd", "stock", o.r.b.key, o.r.ci)
				end)
			end
		end
	end
	local rows = {}
	for _, r in ipairs(R0) do
		if not M.prob or #r.p > 0 then
			table.insert(rows, r)
		end
	end
	M.Sort(rows, M.sort)
	local c = h.card(body, 5)
	if #rows == 0 then
		h.lbl(c, M.prob and "No problems here 🎉" or "You don't own any businesses here yet.", 13, D.muted, h.SANS, { LayoutOrder = 1 })
	end
	local cash = s.cash or 0
	for i, r in ipairs(rows) do
		if i > 80 then
			h.lbl(c, ("…and %d more types"):format(#rows - 80), 12, D.muted, h.SANS, { LayoutOrder = 999 })
			break
		end
		local st = {}
		for _, p in ipairs(r.p) do
			table.insert(st, ('<font color="#%s">● %s</font>'):format(p == "war" and "f59e0b" or "dc2626", p == "staff" and "No staff" or p == "stock" and "No stock" or "War zone"))
		end
		if #st == 0 then
			st[1] = '<font color="#16a34a">● Running</font>'
		end
		local stock = ""
		if Retail.SUP[r.b.key] then
			local hrs = r.rate > 0 and r.stk / r.rate or 0
			stock = (" · stock %s %s (%s)%s"):format(tostring(math.floor(r.stk + 0.5)), Retail.SUP[r.b.key].u, hrs < 1 and (math.floor(hrs * 60 + 0.5) .. " min") or ("%.1f h"):format(hrs), r.ord and " · order on the way" or "")
		end
		local nxt = r.one > 0 and ("next store %s → +%s/hr, pays back in %s"):format(money(r.xc), money(r.one), payTxt(r.pay)) or ("next store %s · %s"):format(money(r.xc), table.find(r.p, "stock") and "earns once it has stock" or "no profit at this level yet")
		h.lbl(c, ('<b>%s</b>%s · ×%d · Lv %s · <font color="#%s"><b>%s/hr</b></font>%s<br/>%s · %s'):format(r.b.name, all and (" · 📍 " .. r.c.name) or "", r.n, r.lo == r.hi and tostring(r.lo) or (r.lo .. "–" .. r.hi), (r.inc < 0 and D.red or D.green):ToHex(), money(r.inc), stock, table.concat(st, " "), nxt), 12, D.ink2, h.SANS, { LayoutOrder = i * 2, TextWrapped = true })
		local a = h.row(c, i * 2 + 1)
		local bk, ci = r.b.key, r.ci
		if Retail.SUP[bk] then
			h.chip(a, "📦 Restock", false, 1, function()
				h.act("bzd", "stock", bk, ci)
			end)
		end
		h.chip(a, r.ups > 0 and ("Upgrade all " .. money(r.ups)) or "Maxed", r.ups > 0 and cash >= r.ups, 2, function()
			if r.ups > 0 then
				h.act("bzd", "up", bk, ci)
			end
		end)
		h.chip(a, "+1", cash >= r.xc, 3, function()
			h.act("buyshop", bk, ci)
		end)
		for j, m in ipairs({ 5, 10, 15, 20, 25 }) do
			h.chip(a, "+" .. m, cash >= r.xc, 3 + j, function()
				h.act("buyshopn", bk, ci, m)
			end)
		end
		local k1, kx = bk .. "@" .. ci .. ":1", bk .. "@" .. ci .. ":x"
		h.chip(a, arm[k1] and "Tap again: sell 1" or "Sell 1", false, 10, function()
			if arm[k1] then
				arm[k1] = nil
				h.act("bzd", "s1", bk, ci)
			else
				table.clear(arm)
				arm[k1] = true
				h.render()
			end
		end)
		if r.n > 1 then
			h.chip(a, arm[kx] and ("Tap again: sell %d"):format(r.n - 1) or ("Sell %d extra"):format(r.n - 1), false, 11, function()
				if arm[kx] then
					arm[kx] = nil
					h.act("bzd", "sall", bk, ci)
				else
					table.clear(arm)
					arm[kx] = true
					h.render()
				end
			end)
		end
	end
	h.lbl(body, "Next store shows what one more costs, what it earns once staffed, and how long it takes to pay for itself. The 21st store of a type in a city and every one after cost 3% more each. Sell 1 sells the lowest level; Sell extra keeps your best one. Every sell asks first.", 11, D.muted, h.SANS, { LayoutOrder = 6, TextWrapped = true })
end

return M
