-- Stock market (index.html ASSETS, mktStep, trade, fee, MKT_LIM). Prices are shared by every
-- player on the server, like the web's shared world/mkt. Company and coin names are invented
-- versions of the web list (same sector, start price and volatility): no real brands on Roblox.
-- Daily candles (web mkdHist, mkdTick 6769, mkdClose 6770, mkdCandles; MKD chart): 65 closed days per asset plus today's live
-- candle, a day is 24 game days (24 real hours, web 24*DAYMS). Prices and candles are one market for every server through
-- Shared/SharedMarket.lua (DataStore lease, like the web's world/mkt + world/mkh); the history is real days only. Only when the
-- DataStore can't be reached does a server run its own market with a back-filled 60-day history, as before.
-- RPL rally (web XRPB 6591, xrpBoomF, xrpBoomGo, xrpBoomStep): a 5-minute rally on Ripplet (the invented XRP), up to 1000x (~100 s
-- up, ~55 s hold, ~140 s down), started when any government uses a WMD (Army.Wmd); a running rally is not restarted. It only moves
-- the RPL price through the same multiplier as the web and ends back at the normal walk; holdings are worth what the price says.
-- Deliberate Roblox difference (Mark 2026-12-18): Market.Step pulls each price back toward its start price p0 (Market.REV) instead
-- of the web mktStep's +0.0002 log drift per step (~x5.6 a day). The web game's drift is unchanged: the web market only ticks while
-- the master save is open, while the shared Roblox market runs 24/7 and is never reset, so the drift would run away there.
local Market = {}
Market.FEE = 0.01
Market.LIM = { one = 5e9, all = 20e9, day = 1e9 }
Market.CAP = 800e9
-- { ticker, name, type (s stock / c coin), start price, volatility, sector }
local A = {
	{ "LUMN", "Lumen Devices", "s", 230, 0.012, "tech" },
	{ "MCRS", "Microsys", "s", 480, 0.011, "tech" },
	{ "VRTX", "Vertexa Chips", "s", 170, 0.025, "tech" },
	{ "SRCH", "Searchwell", "s", 190, 0.014, "tech" },
	{ "PRCL", "Parcelia", "s", 220, 0.015, "tech" },
	{ "SOCL", "Socialink", "s", 700, 0.018, "tech" },
	{ "VOLT", "Voltra Motors", "s", 330, 0.032, "auto" },
	{ "STRM", "Streamhaus", "s", 1200, 0.018, "media" },
	{ "SHPY", "Shopwise", "s", 150, 0.026, "tech" },
	{ "OAKH", "Oakhill Holdings", "s", 480, 0.007, "fin" },
	{ "GRNH", "Granite Hall Bank", "s", 280, 0.01, "fin" },
	{ "PAYV", "Payvault", "s", 340, 0.008, "fin" },
	{ "MAPL", "Maple Crown Bank", "s", 170, 0.008, "fin" },
	{ "BRMB", "Bramble Mart", "s", 100, 0.007, "retail" },
	{ "FIZZ", "Fizzco Drinks", "s", 70, 0.005, "retail" },
	{ "DRMW", "Dreamworld Studios", "s", 115, 0.013, "media" },
	{ "HRBR", "Harbor Petroleum", "s", 110, 0.012, "energy" },
	{ "AEGS", "Aegis Defense", "s", 470, 0.01, "defense" },
	{ "SKYW", "Skyward Airlines", "s", 55, 0.02, "travel" },
	{ "MRC", "Meridian Coin", "c", 100000, 0.03, "coin" },
	{ "ETR", "Etherium Gold", "c", 3500, 0.038, "coin" },
	{ "SUNC", "Suncoin", "c", 180, 0.05, "coin" },
	{ "BXC", "Bourse Coin", "c", 650, 0.03, "coin" },
	{ "RPL", "Ripplet", "c", 2.5, 0.045, "coin" },
	{ "CRD", "Cardinal", "c", 0.7, 0.05, "coin" },
	{ "PUP", "Pupcoin", "c", 0.2, 0.06, "coin" },
	{ "LTE", "Litecent", "c", 90, 0.04, "coin" },
	{ "OILP", "Meridian Oil Production", "s", 60, 0.016, "energy" },
	{ "COALP", "Meridian Coal Mining", "s", 25, 0.014, "energy" },
	{ "FUELP", "Meridian Fuel Refining", "s", 45, 0.016, "energy" },
	{ "URANP", "Meridian Uranium Mining", "s", 120, 0.022, "energy" },
	{ "STLP", "Meridian Steel Mills", "s", 80, 0.013, "energy" },
	{ "PWRP", "Meridian Power Plants", "s", 35, 0.01, "energy" },
}
Market.ASSETS = {}
Market.ByS = {}
for _, a in ipairs(A) do
	local x = { s = a[1], n = a[2], t = a[3], p0 = a[4], vol = a[5], sec = a[6] }
	table.insert(Market.ASSETS, x)
	Market.ByS[x.s] = x
end

-- One market step (every 10 s, web mktStep): noise and rare ±4×vol shocks with news, like the web, but with a pull back to the start
-- price instead of the web's +0.0002 drift (Roblox only, Mark 2026-12-18). The web drift (about x5.6 a day) is harmless there, since
-- the web market only ticks while the master save is open; the shared Roblox market (Shared/SharedMarket.lua) runs 24/7 and never
-- resets, so the drift would run away. Each step adds k * ln(p0 / price) to the log price (Market.REV: k = max(k0, kv × vol), a
-- half-life of about an hour for stocks, ~20-30 min for the wildest coins): at 1.3x p0 the pull is -0.0005 or more a step, well past
-- the old +0.0002. News shocks keep their size (4 x vol) but lean against the gap (up with chance 0.5 + sk·ln(p0 / price), kept
-- within 10-90%), so runs of same-way shocks can't carry a coin past ~3x. The long-run average sits a few % above p0.
-- MK (optional): the world-event factor (evx.lf, WevStep) and the RPL rally factor (xb2.lf, RplStep) already in the price are left
-- out of the pull, so a rally isn't pulled down while it runs.
-- hist (optional): the 60-step sparkline lists.
Market.REV = { k0 = 0.002, kv = 0.07, sk = 1 }
-- web mktStep war drift by sector (war = tension() / 100 of the master world): above 20% defence and energy climb (+0.002 x war a
-- step), travel falls (-0.003 x war), everything else slips (-0.0008 x war). Market.TENS is the master's world tension (0..100) set
-- by Shared/WWar.lua from the shared "wars" doc; nil = unknown (no drift). With the Roblox pull to p0 a lasting drift settles at
-- about drift / k in log price instead of running away.
Market.TENS = nil
function Market.WarDrift(a, tens)
	local war = (tonumber(tens) or 0) / 100
	if war <= 0.2 then
		return 0
	end
	if a.sec == "defense" or a.sec == "energy" then
		return 0.002 * war
	elseif a.sec == "travel" then
		return -0.003 * war
	end
	return -0.0008 * war
end
function Market.Step(px, hist, MK)
	local news = {}
	local ev, rb = MK and MK.evx, MK and MK.xb2
	for _, a in ipairs(Market.ASSETS) do
		local p = px[a.s] or a.p0
		local base = a.p0
		if type(ev) == "table" and a.t == "s" and ev.sec == a.sec and type(ev.lf) == "number" and ev.lf > 0 then
			base *= ev.lf
		end
		if a.s == Market.XRPB.sym and type(rb) == "table" and not rb["end"] and type(rb.lf) == "number" and rb.lf > 0 then
			base *= rb.lf
		end
		local dv = MK and MK.dv
		if type(dv) == "table" and (dv.s == "*" or dv.s == a.s) and type(dv.lf) == "number" and dv.lf > 0 then
			base *= dv.lf -- the dev event factor is left out of the pull, like the rally
		end
		local d = math.log(base / p) -- > 0 below the start price
		local shock = 0
		if math.random() < 0.004 then
			shock = (math.random() < math.clamp(0.5 + d * Market.REV.sk, 0.1, 0.9) and 1 or -1) * a.vol * 4
		end
		local k = math.max(Market.REV.k0, Market.REV.kv * a.vol)
		p = math.max(a.p0 * 0.05, p * math.exp(k * d + Market.WarDrift(a, Market.TENS) + (math.random() - 0.5) * 2 * a.vol * 0.25 + shock))
		px[a.s] = p
		if hist then
			local h = hist[a.s] or {}
			table.insert(h, p)
			while #h > 60 do
				table.remove(h, 1)
			end
			hist[a.s] = h
		end
		if shock ~= 0 then
			local good = { "strong earnings", "takeover rumours", "a big contract" }
			local bad = { "a profit warning", "a lawsuit", "a data breach" }
			table.insert(news, ("Markets: %s %s %d%% on %s"):format(a.n, shock > 0 and "surges" or "plunges", math.floor(math.abs(shock) * 100 + 0.5), (shock > 0 and good or bad)[math.random(3)]))
		end
	end
	return news
end
-- ===== Daily candles =====
Market.DKEEP, Market.DFILL = 65, 60
function Market.DayOf(t)
	return math.floor((t or os.time()) / 86400)
end
-- web mkdHist: today's running candle (dd) and the closed days (dk), back-filled to 60 days from the asset's volatility.
-- MK.noFill (the shared market, Shared/SharedMarket.lua): no back-fill, the closed days are only real ones (an empty list at first).
-- The back-fill is only the fallback when the shared market can't be reached; SharedMarket never stores it.
function Market.Hist(MK, rnd)
	rnd = rnd or math.random
	MK.dk, MK.dd, MK.open = MK.dk or {}, MK.dd or {}, MK.open or {}
	for _, a in ipairs(Market.ASSETS) do
		local px = MK.px[a.s] or a.p0
		local op = MK.open[a.s] or px
		if not MK.dd[a.s] then
			MK.dd[a.s] = { o = op, h = math.max(px, op), l = math.min(px, op) }
		end
		local d = MK.dk[a.s]
		if not d or (#d < Market.DFILL and not MK.noFill) then
			d = d or {}
			local c = #d > 0 and d[1].o or MK.dd[a.s].o
			while #d < Market.DFILL and not MK.noFill do
				local o = math.max(a.p0 * 0.05, c / math.exp((rnd() - 0.5) * 2 * a.vol * 1.2))
				local s1, s2 = math.exp(rnd() * a.vol * 0.6), math.exp(rnd() * a.vol * 0.6)
				table.insert(d, 1, { o = o, h = math.max(o, c) * s1, l = math.min(o, c) / s2, c = c })
				c = o
			end
			MK.dk[a.s] = d
		end
	end
	return MK.dk
end
-- web mkdTick: today's high / low follow the price
function Market.DTick(MK)
	Market.Hist(MK)
	for _, a in ipairs(Market.ASSETS) do
		local t, p = MK.dd[a.s], MK.px[a.s]
		if p then
			t.h = math.max(t.h, p)
			t.l = math.min(t.l, p)
		end
	end
end
-- web mkdClose: today's candle joins the history (65 kept, oldest dropped by age), a new day opens at the price
function Market.DClose(MK)
	local dk = Market.Hist(MK)
	for _, a in ipairs(Market.ASSETS) do
		local t, d, p = MK.dd[a.s], dk[a.s], MK.px[a.s] or a.p0
		table.insert(d, { o = t.o, h = math.max(t.h, p), l = math.min(t.l, p), c = p })
		while #d > Market.DKEEP do
			table.remove(d, 1)
		end
		MK.dd[a.s] = { o = p, h = p, l = p }
	end
end
-- web mktStep day roll: returns true when a day closed (the open prices moved)
function Market.DayStep(MK, now)
	local d = Market.DayOf(now)
	if MK.day ~= nil and d <= MK.day then
		return false -- same day, or the clock went back: nothing closes, the day is kept
	end
	local closed = MK.day ~= nil and d > MK.day
	if closed then
		Market.DClose(MK)
	end
	MK.day = d
	MK.open = MK.open or {}
	for _, a in ipairs(Market.ASSETS) do
		MK.open[a.s] = MK.px[a.s] or a.p0
	end
	return closed
end
-- web mkdCandles: the last n closed days plus today's live candle
function Market.Candles(MK, sym, n)
	local dk = Market.Hist(MK)
	local d, t, p = dk[sym] or {}, MK.dd[sym], MK.px[sym]
	local out = {}
	for i = math.max(1, #d - n + 1), #d do
		table.insert(out, d[i])
	end
	if t and p then
		table.insert(out, { o = t.o, h = math.max(t.h, p), l = math.min(t.l, p), c = p, now = true })
	end
	return out
end
-- candles as text for a replicated attribute ("o,h,l,c;...") and back
function Market.Enc(list)
	local parts = {}
	for _, x in ipairs(list) do
		table.insert(parts, ("%.6g,%.6g,%.6g,%.6g"):format(x.o, x.h, x.l, x.c))
	end
	return table.concat(parts, ";")
end
function Market.Dec(str)
	local out = {}
	for chunk in string.gmatch(type(str) == "string" and str or "", "[^;]+") do
		local o, h, l, c = string.match(chunk, "^([^,]+),([^,]+),([^,]+),([^,]+)$")
		o, h, l, c = tonumber(o), tonumber(h), tonumber(l), tonumber(c)
		if o and h and l and c then
			table.insert(out, { o = o, h = h, l = l, c = c })
		end
	end
	return out
end

-- ===== World-event stock rally (web wevMk 13758) =====
-- want = Bazaar.WevStk(now): {sec, f} (f 1..1.25, from the shared week, so every server moves the same sector by the same factor) or nil.
-- MK.evx = {sec, lf} remembers the factor already applied, so prices carry only f / lf each step and fall back by 1 / lf when the event
-- ends or switches sector: the rally never compounds. Stocks of that sector only, floored at 5% of their start price like the walk.
function Market.WevStep(MK, now, want)
	local function ap(sec, k)
		for _, a in ipairs(Market.ASSETS) do
			if a.t == "s" and a.sec == sec then
				MK.px[a.s] = math.max(a.p0 * 0.05, (MK.px[a.s] or a.p0) * k)
			end
		end
	end
	if type(want) ~= "table" or type(want.sec) ~= "string" or type(want.f) ~= "number" or want.f ~= want.f then
		want = nil
	else
		want = { sec = want.sec, f = math.clamp(want.f, 1, 1.25) }
	end
	local x = MK.evx
	if x ~= nil and (type(x) ~= "table" or not (type(x.lf) == "number" and x.lf > 0)) then
		x, MK.evx = nil, nil
	end
	if x and (not want or x.sec ~= want.sec) then
		ap(x.sec, 1 / x.lf)
		x, MK.evx = nil, nil
	end
	if want then
		if not x then
			x = { sec = want.sec, lf = 1 }
			MK.evx = x
		end
		ap(x.sec, want.f / x.lf)
		x.lf = want.f
	end
end

-- web wwarStocks (WWCFG crash .15, safe .1, bounce .08): when the shared World War (Shared/WWar.lua sets Market.WW = {d0}) starts,
-- stocks fall 15% and defence / energy rise 10%, once per war (MK.wwx = its d0, kept in the shared record); at the armistice the other
-- stocks bounce 8%. The Roblox pull to p0 (Market.REV) then fades both, like any other shock.
Market.WWCFG = { crash = 0.15, safe = 0.1, bounce = 0.08 }
function Market.WwStep(MK, ww)
	if ww == nil then
		return false -- unknown (no good read of the shared doc yet): never treat as an armistice
	end
	local id = type(ww) == "table" and tonumber(ww.d0) or nil
	local C = Market.WWCFG
	local function ap(f, safe)
		for _, a in ipairs(Market.ASSETS) do
			if a.t == "s" then
				local k = (a.sec == "defense" or a.sec == "energy") and safe or f
				MK.px[a.s] = math.max(a.p0 * 0.05, (MK.px[a.s] or a.p0) * k)
			end
		end
	end
	if id and MK.wwx ~= id then
		if MK.wwx == nil then
			ap(1 - C.crash, 1 + C.safe)
		end
		MK.wwx = id
		return true
	elseif not id and MK.wwx ~= nil then
		ap(1 + C.bounce, 1)
		MK.wwx = nil
		return true
	end
	return false
end

-- ===== RPL rally (web XRPB) =====
Market.XRPB = { dur = 300, peak = 999, sym = "RPL" }
-- web xrpBoomF: the price multiplier at now (1 outside the 5 minutes)
function Market.RplF(b, now)
	if type(b) ~= "table" or not tonumber(b.t0) then
		return 1
	end
	local t = (now - b.t0) / Market.XRPB.dur
	if t <= 0 or t >= 1 then
		return 1
	end
	local function ease(x)
		return x * x * (3 - 2 * x)
	end
	return 1 + Market.XRPB.peak * (t < 1 / 3 and ease(t * 3) or t < 0.53 and 1 or ease((1 - t) / 0.47))
end
function Market.RplOn(MK, now)
	local b = MK.xb2
	return b ~= nil and not b["end"] and now - b.t0 < Market.XRPB.dur
end
-- web xrpBoomGo (t0 = now) and mkwAdopt (t0 from another server, only while it still runs). A running rally is not restarted.
function Market.RplGo(MK, now, t0)
	t0 = tonumber(t0) or now
	if t0 ~= t0 or t0 > now + 30 or now - t0 >= Market.XRPB.dur or Market.RplOn(MK, now) then
		return false
	end
	t0 = math.min(t0, now)
	-- web mkwAdopt: lf = the factor at adoption, so an adopted rally carries on from here instead of jumping the price to f at once
	MK.xb2 = { t0 = t0, lf = Market.RplF({ t0 = t0 }, now) }
	return true
end
-- web xrpBoomStep: the RPL price carries f / (last f); returns a news line when the rally ends
function Market.RplStep(MK, now)
	local b = MK.xb2
	if not b or b["end"] then
		return nil
	end
	local a = Market.ByS[Market.XRPB.sym]
	local f = Market.RplF(b, now)
	MK.px[a.s] = math.max(a.p0 * 0.05, (MK.px[a.s] or a.p0) * f / (b.lf or 1))
	b.lf = f
	if f == 1 and now - b.t0 >= Market.XRPB.dur then
		b["end"] = true
		return "Markets: the RPL spike cools off as traders take profits"
	end
	return nil
end

-- Stocks app chart (web MKD: candle or line chart, 7/14/21/28-day filters), drawn on the client from the replicated attributes.
-- k = {make, pill, buttons, text, T, MONO, SANS, repaint, mf}. The chosen asset, range and type live in Market.ui (client only).
Market.ui = { sel = nil, rng = 7, ct = "candle" }
function Market.ChartUI(body, order, k)
	local U, T = Market.ui, k.T
	local sel = Market.ByS[U.sel or ""] or Market.ASSETS[1]
	local v = k.mf and k.mf:FindFirstChild(sel.s)
	local days = Market.Dec(v and v:GetAttribute("Days"))
	local n = math.clamp(tonumber(U.rng) or 7, 7, 28)
	local list = {}
	for i = math.max(1, #days - n + 1), #days do
		table.insert(list, days[i])
	end
	local today = Market.Dec(v and v:GetAttribute("Day"))[1]
	local p = v and v.Value
	if today and p then
		table.insert(list, { o = today.o, h = math.max(today.h, p), l = math.min(today.l, p), c = p })
	end
	local box = k.make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = order }, body)
	k.make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4) }, box)
	local t0 = k.mf and tonumber(k.mf:GetAttribute("Rally")) or 0
	local f = Market.RplF({ t0 = t0 }, os.time())
	if f > 1 then
		k.text(box, ("🚀 RPL rally: x%.0f after a WMD strike (5 minutes, then back down)"):format(f), 13, T.good, k.BOLD or k.SANS, 0)
	end
	k.text(box, ("%s %s · last %d days%s"):format(sel.s, sel.n, n, #list > 0 and (" · close %s"):format(("%.4g"):format(list[#list].c)) or ""), 13, T.ink, k.MONO, 1)
	local br = k.buttons(box, 2)
	for _, r in ipairs({ 7, 14, 21, 28 }) do
		k.pill(br, r .. "D", r == n and "chipOn" or "chip", function()
			U.rng = r
			k.repaint()
		end)
	end
	k.pill(br, U.ct == "line" and "Line" or "Candles", "chip", function()
		U.ct = U.ct == "line" and "candle" or "line"
		k.repaint()
	end)
	if #list < 1 then
		k.text(box, "No price history yet.", 12, T.muted, k.SANS, 3)
		return
	end
	if #list <= n then -- the shared market keeps real days only, so a young market has fewer than n closed days
		k.text(box, ("%d day%s of history so far: a new candle is added each day at 00:00 UTC."):format(#list, #list == 1 and "" or "s"), 11, T.muted, k.SANS, 4)
	end
	local lo, hi = math.huge, -math.huge
	for _, x in ipairs(list) do
		lo, hi = math.min(lo, x.l, x.c), math.max(hi, x.h, x.c)
	end
	local span = hi > lo and hi - lo or 1
	local function y(val)
		return 1 - (val - lo) / span
	end
	local chart = k.make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 120), LayoutOrder = 3 }, box)
	local w = 1 / #list
	for i, x in ipairs(list) do
		local up = x.c >= x.o
		local col = up and T.good or T.bad
		if U.ct == "line" then
			k.make("Frame", { BackgroundColor3 = col, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new((i - 0.5) * w, 0, y(x.c), 0), Size = UDim2.new(0, 4, 0, 4) }, chart)
		else
			k.make("Frame", { BackgroundColor3 = col, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new((i - 0.5) * w, 0, y(x.h), 0), Size = UDim2.new(0, 1, math.max(0.005, (x.h - x.l) / span), 0) }, chart)
			k.make("Frame", { BackgroundColor3 = col, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new((i - 0.5) * w, 0, y(math.max(x.o, x.c)), 0), Size = UDim2.new(w * 0.7, 0, math.max(0.01, math.abs(x.c - x.o) / span), 0) }, chart)
		end
	end
end

function Market.HoldVal(s, px)
	local v = 0
	for k, h in pairs((s.mkt and s.mkt.hold) or {}) do
		v += h.q * (px[k] or 0)
	end
	return v
end
-- How much more of s can be bought today (one / all / per-day caps).
function Market.Room(st, sym, px, isDev)
	if isDev then
		return math.huge, nil
	end
	local m = st.mkt or {}
	local all = Market.HoldVal(st, px)
	local one = (px[sym] or 0) * (((m.hold or {})[sym] or {}).q or 0)
	local day = (m.bd and m.bd.d == os.date("!%j") and m.bd.s[sym]) or 0
	local r = {
		{ Market.LIM.one - one, ("You can hold at most $%s of %s"):format("5B", sym) },
		{ Market.LIM.all - all, "Your stocks and coins are capped at $20B in total" },
		{ Market.LIM.day - day, ("You can buy at most $1B of %s per day"):format(sym) },
	}
	table.sort(r, function(a, b)
		return a[1] < b[1]
	end)
	return math.max(0, r[1][1]), r[1][2]
end

-- ===== Dev market event (web dvmF / dvmStep / dvmStop / data-dev dvgo) =====
-- v = { t0, dur (s), d (1 boom / -1 crash), z (share: crash max 0.95, boom max 100 = +10000%), s ("*" or a symbol), lf }
Market.DVM = { zc = 0.95, zb = 100, durMin = 60, durMax = 3600 }
function Market.DvmF(v, now)
	if type(v) ~= "table" or not tonumber(v.t0) or not tonumber(v.dur) or v.dur <= 0 then
		return 1
	end
	local t = (now - v.t0) / v.dur
	if t <= 0 or t >= 1 then
		return 1
	end
	local function ease(x)
		return x * x * (3 - 2 * x)
	end
	local sh = t < 0.2 and ease(t * 5) or t < 0.55 and 1 or ease((1 - t) / 0.45)
	return v.d > 0 and 1 + v.z * sh or 1 - v.z * sh
end
local function dvSyms(v)
	local o = {}
	for _, a in ipairs(Market.ASSETS) do
		if v.s == "*" or v.s == a.s then
			table.insert(o, a.s)
		end
	end
	return o
end
-- cleaned request from the client / record: d "b"|"c" or 1|-1, z in percent, minutes; nil when invalid
function Market.DvmReq(d, sym, zPct, mins, now)
	d = (d == "b" or d == 1) and 1 or (d == "c" or d == -1) and -1 or nil
	zPct, mins = tonumber(zPct), tonumber(mins)
	if not d or not zPct or not mins or zPct ~= zPct or mins ~= mins then
		return nil
	end
	local ok = sym == "*"
	for _, a in ipairs(Market.ASSETS) do
		ok = ok or a.s == sym
	end
	if not ok then
		return nil
	end
	local z = math.clamp(zPct / 100, 0.01, d > 0 and Market.DVM.zb or Market.DVM.zc)
	return { t0 = now, dur = math.clamp(math.floor(mins * 60), Market.DVM.durMin, Market.DVM.durMax), d = d, z = z, s = sym, lf = 1 }
end
-- web dvmStep (runner only): applies the factor change since last step; returns a news line when it ends
function Market.DvmStep(MK, now)
	local v = MK.dv
	if type(v) ~= "table" then
		return nil
	end
	local f = Market.DvmF(v, now)
	for _, x in ipairs(dvSyms(v)) do
		if MK.px[x] then
			MK.px[x] = math.max(0.01, MK.px[x] * f / (v.lf or 1))
		end
	end
	v.lf = f
	if now - v.t0 >= v.dur then
		MK.dv = nil
		return "Markets: the dev market event is over, prices back to normal"
	end
	return nil
end
-- web dvmStop: undo the factor still in the price
function Market.DvmStop(MK)
	local v = MK.dv
	if type(v) ~= "table" then
		return
	end
	if v.lf and v.lf ~= 1 then
		for _, x in ipairs(dvSyms(v)) do
			if MK.px[x] then
				MK.px[x] = math.max(0.01, MK.px[x] / v.lf)
			end
		end
	end
	MK.dv = nil
end

return Market
