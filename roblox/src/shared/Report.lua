-- Weekly empire report (web wrS, wrSeg, wrDay, wrHtml 12368-12392). Rules only; the card is the "📊 Report" tab of the Head
-- Office app (Staff.lua). One web game day = More.DAY (3600 s): every game day the day's business profit by type, plus the
-- managers' gains Roblox can work out (Marketing: the extra profit its +6%/campaign buys; HR: the salary it saves), adds into
-- s.wr.c; after 7 days the report is written to s.wr.last, a line goes to the log and the history keeps the last 12 weeks.
-- Days missed while offline count as one day (web wrDay runs from the day loop, which does not replay missed days either).
-- s.wr = {c = {d0, nw0, days, seg = {name = $}, mgr = {name = $}, px = {sym = price}, bank}, last = report, h = {{wk, nw, tot}}, dd}
local Shared = script.Parent
local R = { KEY = "report", DAY = 3600 }

local function money(v)
	local a = math.abs(v)
	for _, u in ipairs({ { 1e15, "Q" }, { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }) do
		if a >= u[1] then
			return ("$%.2f%s"):format(a / u[1], u[2])
		end
	end
	return ("$%d"):format(math.floor(a))
end
R.Money = money

-- web wrS
function R.S(s)
	local w = type(s.wr) == "table" and s.wr or {}
	if type(w.c) ~= "table" then
		w.c = nil
	end
	if type(w.h) ~= "table" then
		w.h = {}
	end
	s.wr = w
	return w
end

-- web wrSeg: today's profit by business type (sites by operation name, shops by shop name)
function R.Seg(s)
	local g = {}
	local okE, Economy = pcall(require, Shared:WaitForChild("Economy"))
	if okE then
		for _, b in ipairs(s.biz or {}) do
			local op = Economy.OpByKey[b.op]
			local n = op and op.name or tostring(b.op)
			g[n] = (g[n] or 0) + Economy.Profit(b, s)
		end
	end
	local okH, HQ = pcall(require, Shared:WaitForChild("HQ"))
	local okR, Retail = pcall(require, Shared:WaitForChild("Retail"))
	if okH and okR then
		for _, x in ipairs(s.shops or {}) do
			local b = Retail.ByKey[x.k]
			local n = b and b.name or tostring(x.k)
			g[n] = (g[n] or 0) + HQ.ShopProfit(s, x)
		end
	end
	return g
end

-- managers' daily gains (web ofGain for mkt and hr; the other heads have no gain figure on Roblox yet)
function R.Mgr(s, seg)
	local m = {}
	local okS, St = pcall(require, Shared:WaitForChild("Staff"))
	if not okS then
		return m
	end
	if St.Has(s, "mkt") then
		local b = 0
		for _, v in pairs(seg) do
			b += math.max(0, v)
		end
		local f = (1 + 0.06 * St.P(s, "mkt")) * (St.CampOn(s) and 1.1 or 1)
		if b > 0 then
			m.mkt = b - b / f
		end
	end
	if St.Has(s, "hr") then
		local sv = 0
		for _, d in ipairs(St.OFD) do
			if d[1] ~= "hr" then
				sv += St.Pay(s, d[1]) / 0.85 * 0.15
			end
		end
		if sv > 0 then
			m.hr = sv
		end
	end
	return m
end

local function mgrName(s, k)
	local okS, St = pcall(require, Shared:WaitForChild("Staff"))
	local d = okS and St.BY[k]
	local h = type(s.off) == "table" and type(s.off.d) == "table" and s.off.d[k]
	return (h and h.nm and (h.nm .. ", ") or "") .. (d and d[3] or k)
end

-- web wrDay(nw, quiet). px = market prices (MKT.px), seg/mgr injectable for tests.
function R.Day(s, nw, px, log, now, seg, mgr)
	px = px or {}
	local w = R.S(s)
	local hold = (type(s.mkt) == "table" and type(s.mkt.hold) == "table") and s.mkt.hold or {}
	if not w.c then
		local p0 = {}
		for k, h in pairs(hold) do
			if type(h) == "table" and (h.q or 0) > 0 then
				p0[k] = px[k]
			end
		end
		w.c = { d0 = s.day or 1, nw0 = nw, days = 0, seg = {}, mgr = {}, px = p0, bank = type(s.ob) == "table" and (s.ob.ptot or 0) or 0 }
	end
	local c = w.c
	c.days += 1
	seg = seg or R.Seg(s)
	for k, v in pairs(seg) do
		c.seg[k] = (c.seg[k] or 0) + v
	end
	for k, v in pairs(mgr or R.Mgr(s, seg)) do
		if v ~= 0 then
			c.mgr[k] = (c.mgr[k] or 0) + v
		end
	end
	if c.days < 7 then
		return nil
	end
	local prev = w.last
	local sg, mg = {}, {}
	for k, v in pairs(c.seg) do
		table.insert(sg, { k = k, v = math.floor(v + 0.5) })
	end
	table.sort(sg, function(a, b)
		return a.v > b.v
	end)
	for k, v in pairs(c.mgr) do
		table.insert(mg, { k = mgrName(s, k), v = math.floor(v + 0.5) })
	end
	table.sort(mg, function(a, b)
		return a.v > b.v
	end)
	-- moves: change vs last week per business type, plus the stocks held all week
	local mv = {}
	if prev and type(prev.seg) == "table" then
		local pv = {}
		for _, x in ipairs(prev.seg) do
			pv[x.k] = x.v
		end
		for _, x in ipairs(sg) do
			if pv[x.k] ~= nil then
				table.insert(mv, { t = x.k, v = x.v - pv[x.k] })
			end
		end
		for _, x in ipairs(prev.seg) do
			if c.seg[x.k] == nil then
				table.insert(mv, { t = x.k .. " (gone)", v = -x.v })
			end
		end
	end
	for k, p0 in pairs(c.px) do
		local h = hold[k]
		if type(h) == "table" and (h.q or 0) > 0 and p0 > 0 and px[k] then
			table.insert(mv, { t = k .. " shares", v = math.floor(h.q * (px[k] - p0) + 0.5) })
		end
	end
	table.sort(mv, function(a, b)
		return a.v > b.v
	end)
	local tot = 0
	for _, x in ipairs(sg) do
		tot += x.v
	end
	local top = {}
	for i = 1, math.min(8, #sg) do
		top[i] = sg[i]
	end
	local r = {
		wk = (w.h[1] and w.h[1].wk or 0) + 1,
		d0 = c.d0,
		d1 = s.day or 1,
		nw0 = math.floor(c.nw0 + 0.5),
		nw1 = math.floor(nw + 0.5),
		seg = top,
		tot = tot,
		mgr = mg,
		bank = math.floor((type(s.ob) == "table" and (s.ob.ptot or 0) - c.bank or 0) + 0.5),
		best = (mv[1] and mv[1].v > 0) and mv[1] or nil,
		worst = (#mv > 0 and mv[#mv].v < 0) and mv[#mv] or nil,
		at = now or os.time(),
	}
	w.last = r
	table.insert(w.h, 1, { wk = r.wk, nw = r.nw1, tot = r.tot })
	while #w.h > 12 do
		table.remove(w.h)
	end
	w.c, w.seen = nil, 0
	if log then
		table.insert(log, ("📊 Week %d report: net worth %s %s. See the Head Office app."):format(r.wk, r.nw1 >= r.nw0 and "up" or "down", money(math.abs(r.nw1 - r.nw0))))
	end
	return r
end

-- More.Tick (every 5 s): one wrDay per new game day. ctx.nw = net worth, ctx.px = market prices.
function R.Tick(s, log, ctx)
	local d = math.floor((ctx.now or os.time()) / R.DAY)
	local w = R.S(s)
	if w.dd == nil then
		w.dd = d -- first sight (new or old save): start counting from the next day
		return
	end
	if d > w.dd and ctx.nw then
		w.dd = d
		R.Day(s, ctx.nw, ctx.px, log, ctx.now)
	end
end

-- report card lines for the Head Office tab (web wrHtml): {text, tone} where tone is "ink" | "good" | "bad" | "muted"
function R.Lines(s, now)
	local w = type(s.wr) == "table" and s.wr or {}
	local r = w.last
	if type(r) ~= "table" then
		local c = type(w.c) == "table" and w.c
		return { { "Your first report arrives after 7 game days" .. (c and (" (" .. (7 - (c.days or 0)) .. " to go)") or "") .. ".", "muted" } }
	end
	local L = {}
	local d = r.nw1 - r.nw0
	table.insert(L, { ("📊 Week %d report · Days %d–%d"):format(r.wk, r.d0, r.d1), "ink" })
	table.insert(L, { ("Net worth %s (%s%s)"):format(money(r.nw1), d >= 0 and "+" or "−", money(math.abs(d))), d >= 0 and "good" or "bad" })
	table.insert(L, { "Business profit this week " .. money(r.tot), "ink" })
	if (r.bank or 0) ~= 0 then
		table.insert(L, { "Bank profit account " .. money(r.bank), "ink" })
	end
	if r.best then
		table.insert(L, { ("🏆 Best move: %s +%s"):format(r.best.t, money(r.best.v)), "good" })
	end
	if r.worst then
		table.insert(L, { ("⚠️ Worst move: %s −%s"):format(r.worst.t, money(math.abs(r.worst.v))), "bad" })
	end
	local function join(list)
		local t = {}
		for _, x in ipairs(list or {}) do
			table.insert(t, x.k .. " " .. money(x.v))
		end
		return table.concat(t, " · ")
	end
	if r.seg and #r.seg > 0 then
		table.insert(L, { "Profit by business: " .. join(r.seg), "muted" })
	end
	if r.mgr and #r.mgr > 0 then
		table.insert(L, { "What your managers earned: " .. join(r.mgr), "muted" })
	end
	if #(w.h or {}) > 1 then
		local t = {}
		for i = 2, math.min(6, #w.h) do
			table.insert(t, ("week %d %s"):format(w.h[i].wk, money(w.h[i].nw)))
		end
		table.insert(L, { "Past weeks: " .. table.concat(t, " · "), "muted" })
	end
	return L
end

return R
