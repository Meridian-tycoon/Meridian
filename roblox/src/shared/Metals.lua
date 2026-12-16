-- Gold and silver reserves (web GLD / SLV, gldDay / slvDay, gldbuy / gldsell / slvbuy / slvsell).
-- Price moves once per game day (1 real hour): drifts back to its base, random swing, climbs with each war you are in, rare shock.
-- s.gold = {oz, p, t}, s.silver = {oz, p, t}
local X = { KEY = "metal", APP = { "metal", "Gold & Silver", "a16207", "🪙" } }
X.K = {
	gold = { f = "gold", n = "Gold", ico = "🪙", base = 2400, vol = 0.015, war = 0.004, warCap = 0.03, fee = 0.01, shock = 0.08, lo = 800, hi = 12000, d = "Gold rises when wars heat up and holds value in a crash." },
	silver = { f = "silver", n = "Silver", ico = "🥈", base = 240, vol = 0.022, war = 0.003, warCap = 0.025, fee = 0.01, shock = 0.10, lo = 80, hi = 1200, d = "Silver swings harder than gold and also rises in wars." },
}
X.ORDER = { "gold", "silver" }
local DAY = 3600

function X.S(s, k)
	local c = X.K[k]
	local g = s[c.f]
	if type(g) ~= "table" then
		g = {}
		s[c.f] = g
	end
	g.oz = math.max(0, math.floor(tonumber(g.oz) or 0))
	if not (g.p and g.p > 0) then
		g.p = c.base
	end
	return g
end
local function wars(s)
	local n = 0
	local m = s.pol and s.pol.mil
	for _ in pairs(m and m.wars or {}) do
		n += 1
	end
	return n
end
function X.Day(s, k)
	local c, g = X.K[k], X.S(s, k)
	local pull = (c.base - g.p) / c.base * 0.05
	local shock = math.random() < 0.04 and math.random() * c.shock or 0
	g.p = math.clamp(g.p * (1 + pull + (math.random() * 2 - 1) * c.vol + math.min(c.warCap, wars(s) * c.war) + shock), c.lo, c.hi)
end
function X.Tick(s, log, ctx)
	for _, k in ipairs(X.ORDER) do
		local g = X.S(s, k)
		g.t = g.t or ctx.now
		local n = math.min(48, math.floor((ctx.now - g.t) / DAY))
		if n > 0 then
			g.t += n * DAY
			if ctx.now - g.t > DAY then
				g.t = ctx.now
			end
			for _ = 1, n do
				X.Day(s, k)
			end
		end
	end
end
function X.Worth(s)
	local t = 0
	for _, k in ipairs(X.ORDER) do
		local g = X.S(s, k)
		t += g.oz * g.p
	end
	return t
end
function X.Act(s, ctx, a, k, n)
	local c = X.K[k]
	if not c then
		return false, "Unknown metal"
	end
	local g = X.S(s, k)
	if a == "buy" then
		n = math.max(1, math.floor(tonumber(n) or 0))
		if n > 1e6 then
			return false, "Too many"
		end
		local cost = g.p * (1 + c.fee) * n
		if s.cash < cost then
			return false, "Not enough cash"
		end
		s.cash -= cost
		g.oz += n
		return true, ("Bought %d oz of %s"):format(n, string.lower(c.n))
	elseif a == "sell" then
		if g.oz <= 0 then
			return false, "Nothing to sell"
		end
		local v = g.p * (1 - c.fee) * g.oz
		s.cash += v
		local oz = g.oz
		g.oz = 0
		return true, ("Sold %d oz of %s"):format(oz, string.lower(c.n))
	end
	return false, "Unknown action"
end
function X.UI(body, kit)
	local s = kit.state
	local o = 0
	for _, k in ipairs(X.ORDER) do
		local c = X.K[k]
		local g = s[c.f] or {}
		local p, oz = g.p or c.base, g.oz or 0
		local buy, sell = p * (1 + c.fee), p * (1 - c.fee)
		o += 1
		kit.section(body, c.n .. " reserves", o)
		o += 1
		local r = kit.row(body, o)
		kit.text(r, ("%s %s bars  ·  %s/oz"):format(c.ico, c.n, kit.money(p)), 14, kit.T.ink, kit.BOLD, 1)
		kit.text(r, ("You hold %d oz worth %s. %s 1%% dealer fee each way."):format(oz, kit.money(oz * p), c.d), 12, kit.T.muted, kit.SANS, 2)
		local br = kit.buttons(r, 3)
		for _, n in ipairs({ 10, 100, 1000 }) do
			kit.pill(br, ("Buy %d oz %s"):format(n, kit.money(buy * n)), s.cash >= buy * n and "chip" or "ghost", function()
				kit.act("more", "metal", "buy", k, n)
			end)
		end
		if oz > 0 then
			kit.pill(br, "Sell all " .. kit.money(sell * oz), "solid", function()
				kit.act("more", "metal", "sell", k)
			end)
		end
	end
end
return X
