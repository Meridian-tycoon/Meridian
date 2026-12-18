-- Commodity futures (web FUTC, futPx, futOpen, futClose, futTick). Cash-settled contracts on game prices.
-- Oil, steel and grain climb with world tension and trade embargoes. 20% margin, 0.1% fee, margin call at -90% of margin.
-- s.fut = {w = {k = wobble}, pos = {{id, k, e, n, px, m, at}}, log, seq, real, t}
local Shared = script and script.Parent
local Data = Shared and require(Shared:WaitForChild("GameData")) or require("./GameData")
-- stub tests (tools/test_exdash.luau) run without Roblox: no war tension there
local War = Shared and require(Shared:WaitForChild("War")) or { Tension = function()
	return 0
end }
local F = { KEY = "fut", APP = { "fut", "Futures", "0f766e", "📜" } }
F.C = { m = 0.2, fee = 0.001, call = 0.9, exp = { 3, 7, 14 }, max = 500, broker = 0.85 }
F.K = {
	oil = { n = "Crude oil", ico = "🛢", u = "bbl", sz = 1000, c = 0.0015, v = 0.012 },
	grain = { n = "Grain (food)", ico = "🌾", u = "bu", sz = 5000, c = 0.001, v = 0.01 },
	steel = { n = "Steel", ico = "🏗", u = "t", sz = 500, c = 0.0012, v = 0.012 },
	kreep = { n = "KREEP rare earths", ico = "🪨", u = "units", sz = 10, c = 0.003, v = 0.02 },
	he3 = { n = "Helium-3", ico = "⚛️", u = "units", sz = 10, c = 0.003, v = 0.025 },
	lice = { n = "Lunar ice", ico = "🧊", u = "units", sz = 10, c = 0.0025, v = 0.018 },
}
F.ORDER = { "oil", "grain", "steel", "kreep", "he3", "lice" }
F.WAR = { oil = { 0.0035, 0.015 }, steel = { 0.0025, 0.01 }, grain = { 0.0015, 0.02 } }
local DAY = 3600

function F.S(s)
	local f = s.fut
	if type(f) ~= "table" then
		f = {}
		s.fut = f
	end
	f.w = f.w or {}
	for _, k in ipairs(F.ORDER) do
		if not (f.w[k] and f.w[k] > 0) then
			f.w[k] = 1
		end
	end
	f.pos = f.pos or {}
	f.log = f.log or {}
	f.seq = f.seq or 0
	f.real = f.real or 0
	return f
end
-- web futVol: today's futures volume f.d = {day, vol, n} (one futures day = one real hour, like the exchange day)
function F.Vol(f, now, v)
	local d = math.floor(now / DAY)
	if type(f.d) ~= "table" or f.d.day ~= d then
		f.d = { day = d, vol = 0, n = 0 }
	end
	f.d.vol = (tonumber(f.d.vol) or 0) + math.max(0, tonumber(v) or 0)
	f.d.n = (tonumber(f.d.n) or 0) + 1
end
-- today's volume (0 for old saves and past days)
function F.VolToday(s, now)
	local d = type(s.fut) == "table" and type(s.fut.d) == "table" and s.fut.d or nil
	local v = d and d.day == math.floor(now / DAY) and tonumber(d.vol) or 0
	return (v == v and v >= 0 and v < math.huge) and v or 0
end
local function gp(g)
	local d = Data.Goods[g]
	return d and d.price or 0
end
function F.Raw(k)
	if k == "oil" then
		return gp("oil")
	elseif k == "grain" then
		return (gp("wheat") + gp("corn")) / 2
	elseif k == "steel" then
		return gp("steel")
	end
	return gp(k) * F.C.broker
end
function F.EmbN(s)
	local n = 0
	for _, g in pairs(s.gov or {}) do
		if type(g) == "table" then
			for _ in pairs(g.emb or {}) do
				n += 1
			end
		end
	end
	return n
end
function F.WarM(s, k)
	local c = F.WAR[k]
	if not c then
		return 1, 0, 0
	end
	local t = War.Tension(s)
	local pt, pe = t * c[1], math.min(0.2, F.EmbN(s) * c[2])
	return (1 + pt) * (1 + pe), pt, pe
end
function F.Base(s, k)
	return F.Raw(k) * (F.WarM(s, k))
end
function F.Spot(s, k)
	return F.Base(s, k) * F.S(s).w[k]
end
local function noise(k, e)
	local h = 7
	local str = k .. tostring(e)
	for i = 1, #str do
		h = (h * 31 + string.byte(str, i)) % 2147483647
	end
	return ((h % 201) - 100) / 10000
end
function F.Px(s, k, e, now)
	local d = math.max(0, (e - now) / DAY)
	local w = F.S(s).w[k]
	local we = 1 + (w - 1) * 0.95 ^ (24 * d)
	return F.Base(s, k) * we * (1 + F.K[k].c * d) * (1 + noise(k, e) * math.min(1, d / 3))
end
function F.Exps(now)
	local d = math.floor(now / DAY)
	local out = {}
	for _, x in ipairs(F.C.exp) do
		table.insert(out, (d + x) * DAY)
	end
	return out
end
function F.Pnl(s, p, now)
	return (F.Px(s, p.k, p.e, now) - p.px) * F.K[p.k].sz * p.n
end
function F.Worth(s)
	local t = 0
	local now = os.time()
	for _, p in ipairs((s.fut and s.fut.pos) or {}) do
		t += math.max(0, p.m + F.Pnl(s, p, now))
	end
	return t
end
local function close(s, f, i, why, ctx, log)
	local p = f.pos[i]
	local C = F.K[p.k]
	local px = why == "exp" and F.Spot(s, p.k) or F.Px(s, p.k, p.e, ctx.now)
	local pl = (px - p.px) * C.sz * p.n
	if ctx.dev and pl < 0 then
		pl = 0
	end
	local back = math.max(0, p.m + pl)
	local fe = why == "close" and math.abs(px * C.sz * p.n) * F.C.fee or 0
	s.cash += back - fe
	if why == "close" then
		-- web futClose: only a player's close counts as a trade (expiry and margin calls don't)
		local nv = math.abs(px * C.sz * p.n)
		F.Vol(f, ctx.now, nv)
		if ctx.exTrade then
			ctx.exTrade(nv)
		end
	end
	local real = back - p.m
	f.real += real
	table.remove(f.pos, i)
	table.insert(f.log, 1, { t = ctx.now, k = p.k, n = p.n, px = p.px, F = px, pl = math.floor(real + 0.5), why = why })
	while #f.log > 10 do
		table.remove(f.log)
	end
	local msg = ("%s %d %s %s · %s$%d"):format(why == "exp" and "📅 Futures expired" or why == "call" and "⚠️ Margin call: closed" or "Closed", math.abs(p.n), C.n, p.n > 0 and "long" or "short", real >= 0 and "+" or "-", math.abs(math.floor(real + 0.5)))
	if log then
		table.insert(log, msg)
	end
	return msg
end
function F.Tick(s, log, ctx)
	local f = F.S(s)
	f.t = f.t or ctx.now
	local dt = math.clamp(ctx.now - f.t, 0, 2 * DAY) / DAY
	f.t = ctx.now
	if dt > 0 then
		for _, k in ipairs(F.ORDER) do
			local v = F.K[k].v * math.sqrt(dt * 24)
			local w = f.w[k] * math.exp((math.random() - 0.5) * 2 * v)
			f.w[k] = math.clamp(w + (1 - w) * math.min(1, 0.05 * dt * 24), 0.6, 1.6)
		end
	end
	for i = #f.pos, 1, -1 do
		local p = f.pos[i]
		if ctx.now >= p.e then
			close(s, f, i, "exp", ctx, log)
		elseif F.Pnl(s, p, ctx.now) <= -p.m * F.C.call then
			close(s, f, i, "call", ctx, log)
		end
	end
end
function F.Act(s, ctx, a, x, e, n)
	local f = F.S(s)
	if a == "open" then
		local C = F.K[x]
		e, n = tonumber(e), math.floor((tonumber(n) or 0) + 0.5)
		if not C or not e or n == 0 or e <= ctx.now then
			return false, "That contract has expired"
		end
		local okE = false
		for _, v in ipairs(F.Exps(ctx.now)) do
			okE = okE or v == e
		end
		if not okE then
			return false, "That contract has expired"
		end
		local tot = 0
		for _, p in ipairs(f.pos) do
			tot += math.abs(p.n)
			if p.k == x and p.e == e and (p.n > 0) ~= (n > 0) then
				return false, "Close your opposite position in this contract first"
			end
		end
		if tot + math.abs(n) > F.C.max then
			return false, ("Position limit is %d contracts"):format(F.C.max)
		end
		local px = F.Px(s, x, e, ctx.now)
		local nv = px * C.sz * math.abs(n)
		local m, fe = nv * F.C.m, nv * F.C.fee
		if s.cash < m + fe then
			return false, ("Need $%d (margin + fee)"):format(math.floor(m + fe + 0.5))
		end
		s.cash -= m + fe
		-- web futOpen: exOnTrade (the commission through the exchange your trades go to) and futVol (today's volume)
		F.Vol(f, ctx.now, nv)
		if ctx.exTrade then
			ctx.exTrade(nv)
		end
		local ex
		for _, p in ipairs(f.pos) do
			if p.k == x and p.e == e then
				ex = p
			end
		end
		if ex then
			ex.px = (ex.px * math.abs(ex.n) + px * math.abs(n)) / (math.abs(ex.n) + math.abs(n))
			ex.n += n
			ex.m += m
		else
			f.seq += 1
			table.insert(f.pos, { id = f.seq, k = x, e = e, n = n, px = px, m = m, at = ctx.now })
		end
		return true, ("%s %d %s contract%s"):format(n > 0 and "Bought (long)" or "Sold (short)", math.abs(n), C.n, math.abs(n) > 1 and "s" or "")
	elseif a == "close" then
		for i, p in ipairs(f.pos) do
			if p.id == tonumber(x) then
				return true, close(s, f, i, "close", ctx, nil)
			end
		end
		return false, "Position not found"
	end
	return false, "Unknown action"
end
local qty = 1
function F.UI(body, kit)
	local s, T = kit.state, kit.T
	local now = os.time()
	local f = s.fut or { w = {}, pos = {}, log = {} }
	local function px(k, e)
		local d = math.max(0, (e - now) / DAY)
		local w = (f.w or {})[k] or 1
		return F.Raw(k) * (F.WarM(s, k)) * (1 + (w - 1) * 0.95 ^ (24 * d)) * (1 + F.K[k].c * d) * (1 + noise(k, e) * math.min(1, d / 3))
	end
	local function pxs(v)
		return v >= 100 and kit.money(v) or ("$%.2f"):format(v)
	end
	kit.text(body, "Cash-settled futures on game prices. Oil, steel and grain climb when wars heat up and embargoes pile up, and fall back when peace returns. Pay 20% margin; a position closes itself if it loses 90% of its margin. 0.1% fee.", 12, T.muted, kit.SANS, 1)
	local qr = kit.buttons(body, 2)
	for _, q in ipairs({ 1, 5, 25 }) do
		kit.pill(qr, ("%d contract%s"):format(q, q > 1 and "s" or ""), q == qty and "solid" or "ghost", function()
			qty = q
			kit.repaint()
		end)
	end
	local o = 2
	local ex = F.Exps(now)
	for _, k in ipairs(F.ORDER) do
		local C = F.K[k]
		o += 1
		local r = kit.row(body, o)
		kit.text(r, ("%s %s  ·  spot %s / %s  ·  %d %s per contract"):format(C.ico, C.n, pxs(F.Raw(k) * (F.WarM(s, k)) * ((f.w or {})[k] or 1)), C.u, C.sz, C.u), 13, T.ink, kit.BOLD, 1)
		for j, e in ipairs(ex) do
			local p = px(k, e)
			local m = p * C.sz * F.C.m * qty
			kit.text(r, ("%d-day  %s  ·  margin %s"):format(F.C.exp[j], pxs(p), kit.money(m)), 12, T.muted, kit.MONO, j * 2)
			local br = kit.buttons(r, j * 2 + 1)
			kit.pill(br, "Long", "chip", function()
				kit.act("more", "fut", "open", k, e, qty)
			end)
			kit.pill(br, "Short", "ghost", function()
				kit.act("more", "fut", "open", k, e, -qty)
			end)
		end
	end
	o += 1
	kit.section(body, ("Open positions (%d) · realized %s%s"):format(#(f.pos or {}), (f.real or 0) >= 0 and "+" or "-", kit.money(math.abs(f.real or 0))), o)
	for _, p in ipairs(f.pos or {}) do
		local C = F.K[p.k]
		if C then
			local v = (px(p.k, p.e) - p.px) * C.sz * p.n
			o += 1
			local r = kit.row(body, o)
			kit.text(r, ("%s %d %s %s @ %s · expires in %.1f d"):format(C.ico, math.abs(p.n), C.n, p.n > 0 and "long" or "short", pxs(p.px), math.max(0, (p.e - now) / DAY)), 12, T.ink, kit.SANS, 1)
			kit.text(r, ("%s%s  (margin %s)"):format(v >= 0 and "+" or "-", kit.money(math.abs(v)), kit.money(p.m)), 13, v >= 0 and T.good or T.bad, kit.MONO, 2)
			kit.pill(kit.buttons(r, 3), "Close", "solid", function()
				kit.act("more", "fut", "close", p.id)
			end)
		end
	end
	for _, l in ipairs(f.log or {}) do
		local C = F.K[l.k]
		if C then
			o += 1
			kit.text(body, ("%s %s %s %d · %s%s"):format(l.why == "exp" and "📅" or l.why == "call" and "⚠️" or "✔", C.n, l.n > 0 and "long" or "short", math.abs(l.n), l.pl >= 0 and "+" or "-", kit.money(math.abs(l.pl))), 11, T.muted, kit.SANS, o)
		end
	end
end
return F
