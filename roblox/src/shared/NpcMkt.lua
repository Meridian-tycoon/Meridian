-- Player market: NPC buyers for your listings (web index.html "player market: list goods, NPCs buy minute by minute when local
-- stock runs low": S.lst, S.mkt, S.mlast, MIN, LOW, FEE, mkey, mT, mCons, mRefill, mRef, mLevel, maxPay, mState, mFill, runMarket,
-- marketHtml, data-mk post / cancel, pmBack; player sales set the city price: S.mpx, pmSold, pmF (in Economy.CityF)).
-- Solo per save like the web: the listings, the local shelf levels and the sale prices live in the player's own save and only that
-- player's server changes them. Money moves once: runMarket adds each sale to s.cash in the same save as the listing it lowers.
-- Offline catch-up is the web's: runMarket walks every missed minute (at most 2880 = 2 days) the next time the save is ticked.
-- Save fields (all defaulted before use, old saves load):
--   s.lst   = { {id, city, g, q, p, sold, src = "lc", doneAt, log} }   listings (web S.lst; city = Roblox city index)
--   s.nmk   = { ["<ci>:<g>"] = {L, t} }                                 local shelf levels (web S.mkt; Roblox s.mkt is the stock market)
--   s.mlast = os.time() of the last market minute walked (web S.mlast, seconds here)
--   s.mpx   = { ["<ci>:<g>"] = {p, t} }                                 last player sale price per city and good (web S.mpx)
--   s.lstN  = next listing id (web S.nid, a separate counter here)
-- Roblox-only guard: at most NM.MAXL listings at a time and a price at most 1e9 a unit (web has no cap; maxPay caps every sale).
local Shared = script.Parent
local function req(n)
	return require(Shared:WaitForChild(n))
end
local Data = req("GameData")

local NM = { KEY = "npcm", APP = { "npcmkt", "Market listings", "0f766e", "🏷️" } }
NM.MIN, NM.LOW, NM.FEE = 60, 0.6, 0.02 -- web MIN (60000 ms), LOW, FEE
NM.CATCH = 2880 -- web runMarket: at most 2880 minutes walked
NM.DAY = 3600 -- web DAYMS: sold-out listings stay one game day
NM.MAXL = 60

local function city(ci)
	return Data.Cities[tonumber(ci) or 0]
end
local function good(g)
	return Data.Goods[g]
end
local function gname(g)
	return good(g) and good(g).name or tostring(g)
end
function NM.gq(q) -- web gq
	q = tonumber(q) or 0
	return q >= 100 and tostring(math.floor(q + 0.5)) or (("%.2f"):format(q):gsub("%.?0+$", ""))
end
function NM.money(v)
	v = tonumber(v) or 0
	local a = math.abs(v)
	local t = a >= 1e9 and ("%.2fB"):format(a / 1e9) or a >= 1e6 and ("%.2fM"):format(a / 1e6) or a >= 1e4 and ("%.1fK"):format(a / 1e3) or ("%.2f"):format(a)
	return (v < 0 and "-$" or "$") .. t
end
local function tier(g)
	return good(g) and good(g).tier or "fin"
end
local function key(ci, g)
	return tostring(ci) .. ":" .. g
end
NM.Key = key
function NM.Init(s)
	s.lst = type(s.lst) == "table" and s.lst or {}
	s.nmk = type(s.nmk) == "table" and s.nmk or {}
	s.lstN = tonumber(s.lstN) or 1
	return s.lst
end

-- web depth (same as Sites.Depth): units that move the city price by 1/e
function NM.Depth(c, g)
	local t = tier(g)
	return (t == "raw" and 3000 or t == "mid" and 800 or 400) * (0.5 + 0.3 * ((c and c.size) or 3))
end
-- web mT: units that make a "full" local market
function NM.T(c, g)
	return math.max(20, NM.Depth(c, g) / 3)
end
-- web mCons: share of stock used up per minute
function NM.Cons(c, g)
	return (0.004 + 0.002 * ((c and c.size) or 3)) * (({ raw = 0.7, mid = 0.8, fin = 1.2 })[tier(g)] or 1)
end
-- web mRefill: NPC suppliers restock rate (web c.id is 0-based: Roblox city index - 1; GK index 0-based)
local GK = {}
for i, g in ipairs(Data.GoodOrder or {}) do
	GK[g] = i - 1
end
if next(GK) == nil then
	local ks = {}
	for g in pairs(Data.Goods) do
		table.insert(ks, g)
	end
	table.sort(ks)
	for i, g in ipairs(ks) do
		GK[g] = i - 1
	end
end
function NM.Refill(ci, g)
	return 0.008 + ((((tonumber(ci) - 1) * 131 + (GK[g] or 0) * 17) % 97) / 97) * 0.02
end
-- web mRef: G[g][1] x cityF(c, g) (cityF includes the player sale factor pmF)
function NM.Ref(s, ci, g)
	return req("Economy").SellPrice(g, city(ci), s)
end
-- web px(c, g): the local sell price with this save's market depth factor (S.px)
function NM.Px(s, ci, g)
	local p = type(s.px) == "table" and type(s.px[tostring(ci)]) == "table" and s.px[tostring(ci)] or {}
	return NM.Ref(s, ci, g) * (tonumber(p[g]) or 1)
end
-- web mLevel(c, g, now): shelves move toward eq = 1 - mCons / mRefill at rate mRefill per minute
function NM.Level(s, ci, g, now)
	NM.Init(s)
	now = now or os.time()
	local k = key(ci, g)
	local m = s.nmk[k]
	if type(m) ~= "table" or not tonumber(m.L) then
		m = { L = 0.7, t = now }
		s.nmk[k] = m
	end
	local c = city(ci)
	local mins = math.max(0, (now - (tonumber(m.t) or now)) / NM.MIN)
	local kk = NM.Refill(ci, g)
	local eq = 1 - NM.Cons(c, g) / kk
	m.L = math.min(1, math.max(0, eq + (m.L - eq) * math.exp(-kk * mins)))
	m.t = now
	return m.L
end
-- web maxPay: never above the local shop price +15%; the emptier the shelves, the more buyers pay
-- Both caps use the price WITHOUT pmF (web pxB / cityFb), so selling at the cap can't ratchet the city price up.
function NM.MaxPay(s, ci, g, lv)
	local p = type(s.px) == "table" and type(s.px[tostring(ci)]) == "table" and s.px[tostring(ci)] or {}
	local ref = req("Economy").SellPrice(g, city(ci))
	return math.min(ref * (tonumber(p[g]) or 1) * 1.15, ref * (1 + math.max(0, NM.LOW - lv) * 1.5))
end
-- web mState
function NM.State(lv)
	if lv < 0.3 then
		return "Very low", "bust"
	elseif lv < NM.LOW then
		return "Low", "bust"
	elseif lv < 0.85 then
		return "Normal", ""
	end
	return "Saturated", "boom"
end
-- web mFill: dumping on the spot market (sellGood) fills local shelves too
function NM.Fill(s, ci, g, q)
	if not good(g) or good(g).gov or not city(ci) or not (tonumber(q) and q > 0) then
		return
	end
	local lv = NM.Level(s, ci, g)
	s.nmk[key(ci, g)].L = math.min(1, lv + q / NM.T(city(ci), g))
end
-- web pmSold: a player listing sold, the city price follows it (gov goods never)
function NM.Sold(s, ci, g, p, t)
	if not good(g) or good(g).gov then
		return
	end
	s.mpx = type(s.mpx) == "table" and s.mpx or {}
	s.mpx[key(ci, g)] = { p = p, t = t or os.time() }
end

-- web pmBack: to the logistics center it came from, else the warehouse
function NM.Back(s, ci, g, q, src)
	if not city(ci) or not (q > 0) then
		return "warehouse"
	end
	local L = req("LogiCenter").Get(s, ci)
	if src == "lc" and L then
		L.inv = L.inv or {}
		L.inv[g] = (L.inv[g] or 0) + q
		return "logistics center"
	end
	local F = req("Fleet")
	F.EnsureWh(s, ci)
	local inv = F.Inv(s, ci)
	inv[g] = (inv[g] or 0) + q
	return "warehouse"
end

-- web data-mk "post": list q of g from the city's logistics center at p each (needs an HQ there and a center)
function NM.Post(s, ci, g, q, p)
	NM.Init(s)
	ci, q, p = tonumber(ci), tonumber(q), tonumber(p)
	local c = city(ci)
	if not c then
		return false, "Unknown city"
	end
	if not req("HQ").Has(s, c) then
		return false, ("Open an HQ in %s to post listings"):format(c.name)
	end
	local LC = req("LogiCenter")
	local L = LC.Get(s, ci)
	if not L then
		return false, "Open a logistics center here first"
	end
	if type(g) ~= "string" or not good(g) or good(g).gov then
		return false, "Pick a good"
	end
	if not (q and p) or q ~= q or p ~= p then
		return false, "Enter a quantity and a price"
	end
	q = math.min(q, (L.inv or {})[g] or 0)
	if not (q >= 1) or not (p > 0) or p > 1e9 then
		return false, "Enter a quantity and a price"
	end
	if #s.lst >= NM.MAXL then
		return false, ("At most %d listings at a time"):format(NM.MAXL)
	end
	LC.Sub(L, g, q)
	local id = s.lstN
	s.lstN += 1
	table.insert(s.lst, { id = id, city = ci, g = g, q = q, p = p, sold = 0, src = "lc" })
	LC.Log(L, ("Listed %s %s on the market at %s (#%d)"):format(NM.gq(q), string.lower(gname(g)), NM.money(p), id))
	return true, ("Listed %d %s at %s each"):format(math.floor(q), string.lower(gname(g)), NM.money(p))
end
-- web data-mk "cancel": goods go back (pmBack)
function NM.Cancel(s, id)
	NM.Init(s)
	id = tonumber(id)
	for i, l in ipairs(s.lst) do
		if l.id == id then
			table.remove(s.lst, i)
			local q = math.max(0, tonumber(l.q) or 0)
			local w = NM.Back(s, l.city, l.g, q, l.src)
			if l.src == "lc" then
				req("LogiCenter").Log(req("LogiCenter").Get(s, l.city), ("Listing #%d cancelled: %s %s back"):format(l.id, NM.gq(q), string.lower(gname(l.g))))
			end
			return true, "Listing cancelled, goods back in the " .. w
		end
	end
	return false, "That listing is gone"
end

-- web runMarket(now): every whole minute since s.mlast, for each city:good with listings, if the shelves are below LOW, buyers want
-- a quarter of the gap to 80% and take the cheapest listings at or under maxPay; each sale pays p x (1 - FEE) and sets the city price.
-- Returns the log lines (web toast / S.log).
function NM.Run(s, now, log)
	NM.Init(s)
	now = now or os.time()
	log = log or {}
	if #s.lst == 0 then
		s.mlast = now
		return log
	end
	s.mlast = tonumber(s.mlast) or now
	if s.mlast > now then
		s.mlast = now -- a clock that went back sells nothing
	end
	local mins = math.min(NM.CATCH, math.floor((now - s.mlast) / NM.MIN))
	if mins < 1 then
		return log
	end
	-- listings that point at a missing city or good are handed back first (web lxLoad-style sanitising)
	for i = #s.lst, 1, -1 do
		local l = s.lst[i]
		if type(l) ~= "table" or not city(l.city) or not good(l.g) or not tonumber(l.q) or not tonumber(l.p) then
			table.remove(s.lst, i)
		end
	end
	local sold, order = {}, {}
	for i = 1, mins do
		local t = s.mlast + i * NM.MIN
		local keys, seen = {}, {}
		for _, l in ipairs(s.lst) do
			local k = key(l.city, l.g)
			if not seen[k] then
				seen[k] = true
				table.insert(keys, { l.city, l.g, k })
			end
		end
		for _, kk in ipairs(keys) do
			local ci, g, k = kk[1], kk[2], kk[3]
			local c = city(ci)
			local lv = NM.Level(s, ci, g, t)
			if lv < NM.LOW then
				local want = (0.8 - lv) * NM.T(c, g) * 0.25
				local cap = NM.MaxPay(s, ci, g, lv)
				local offers = {}
				for _, l in ipairs(s.lst) do
					if l.city == ci and l.g == g and l.q > 0 and l.p <= cap then
						table.insert(offers, l)
					end
				end
				table.sort(offers, function(a, b)
					return a.p < b.p
				end)
				for _, l in ipairs(offers) do
					if want <= 0 then
						break
					end
					local n = math.min(l.q, want)
					l.q -= n
					l.sold = (tonumber(l.sold) or 0) + n
					NM.Sold(s, ci, g, l.p, t)
					want -= n
					local v = n * l.p * (1 - NM.FEE)
					if l.src == "lc" then
						l.log = type(l.log) == "table" and l.log or { 0, 0 }
						l.log[1] += n
						l.log[2] += v
					end
					s.cash = (s.cash or 0) + v
					s.earned = (s.earned or 0) + v
					s.nmk[k].L = math.min(1, s.nmk[k].L + n / NM.T(c, g))
					local sk = c.name .. "|" .. g
					if not sold[sk] then
						sold[sk] = { 0, 0 }
						table.insert(order, sk)
					end
					sold[sk][1] += n
					sold[sk][2] += v
				end
			end
		end
	end
	s.mlast += mins * NM.MIN
	local LC = req("LogiCenter")
	for _, l in ipairs(s.lst) do
		if type(l.log) == "table" and l.log[1] > 0 then
			local L = LC.Get(s, l.city)
			if L then
				LC.Log(L, ("NPCs bought %s %s from listing #%d: +%s"):format(NM.gq(l.log[1]), string.lower(gname(l.g)), l.id, NM.money(l.log[2])))
			end
		end
		l.log = nil
	end
	for _, l in ipairs(s.lst) do
		if l.q < 1e-6 and not l.doneAt then
			l.doneAt = now
			table.insert(log, ("Listing sold out: %d %s in %s"):format(math.floor(l.sold + 0.5), string.lower(gname(l.g)), city(l.city).name))
		end
	end
	for i = #s.lst, 1, -1 do
		local l = s.lst[i]
		if l.doneAt and now - l.doneAt > NM.DAY then
			table.remove(s.lst, i)
		end
	end
	if #order > 0 and mins < 5 then
		local cn, g = string.match(order[1], "^(.*)|(.-)$")
		table.insert(log, ("NPCs bought %s %s in %s · +%s"):format(NM.gq(sold[order[1]][1]), string.lower(gname(g)), cn, NM.money(sold[order[1]][2])))
	elseif #order > 0 then
		local tot = 0
		for _, k in ipairs(order) do
			tot += sold[k][2]
		end
		table.insert(log, "Market sales while away: " .. NM.money(tot))
	end
	return log
end

-- worth of goods sitting in listings (web counts them nowhere: they are out of the center; kept at 0 like the web)

function NM.Tick(s, log, ctx)
	NM.Run(s, ctx and ctx.now or os.time(), log)
end
function NM.Act(s, ctx, a, x, y, z, w)
	if a == "post" then
		return NM.Post(s, x, y, z, w)
	elseif a == "cancel" then
		return NM.Cancel(s, x)
	end
	return false, "Unknown action"
end

-------------------------------------------------------------------------------------------------------------------------------
-- UI (client): the city tab section (web marketHtml "Player market · 2% fee") and the phone app (web phone "market": your listings)
local form = { g = nil, q = "", p = "", ci = nil }
local function box(kit, parent, order, ph, val, on)
	local T = kit.T
	local b = kit.make("TextBox", {
		Text = val,
		PlaceholderText = ph,
		ClearTextOnFocus = false,
		TextSize = 14,
		Font = kit.SANS,
		TextColor3 = T.ink,
		PlaceholderColor3 = T.muted,
		BackgroundColor3 = T.chip,
		TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(1, 0, 0, 32),
		LayoutOrder = order,
	}, parent)
	kit.make("UICorner", { CornerRadius = UDim.new(0, 8) }, b)
	kit.make("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, b)
	b:GetPropertyChangedSignal("Text"):Connect(function()
		on(b.Text)
	end)
	return b
end
local function money(kit, v)
	return kit.money and kit.money(v) or NM.money(v)
end
-- the city's "Player market · 2% fee" block; returns the next order
function NM.CityRows(parent, kit, order, s, ci)
	local T = kit.T
	local c = city(ci)
	if not c then
		return order
	end
	local function nx()
		order += 1
		return order
	end
	kit.section(parent, ("Player market · %d%% fee"):format(NM.FEE * 100), nx())
	if not req("HQ").Has(s, c) then
		kit.text(parent, ("Open an HQ in %s to post listings. NPC buyers come by every minute, but only for goods the city is running low on."):format(c.name), 12, T.muted, kit.SANS, nx())
		return order
	end
	local now = os.time()
	for _, l in ipairs(type(s.lst) == "table" and s.lst or {}) do
		if l.city == ci then
			local copy = { nmk = { [key(ci, l.g)] = s.nmk and s.nmk[key(ci, l.g)] and table.clone(s.nmk[key(ci, l.g)]) or nil }, px = s.px, mpx = s.mpx }
			local lv = NM.Level(copy, ci, l.g, now)
			local mp = NM.MaxPay(s, ci, l.g, lv)
			local st = NM.State(lv)
			local ok = l.p <= mp
			local r = kit.row(parent, nx())
			kit.text(r, ("%s · %s left · %s"):format(gname(l.g), NM.gq(l.q), l.q < 1e-6 and "Sold out" or (ok and lv < NM.LOW) and "<font color=\"#4ade80\">Selling</font>" or "Waiting"), 14, T.ink, kit.BOLD, 1)
			kit.text(r, ("Asking %s · %s sold · stock here %d%% (%s)%s"):format(money(kit, l.p), NM.gq(l.sold or 0), math.floor(lv * 100 + 0.5), st, lv < NM.LOW and (" · buyers pay up to " .. money(kit, mp)) or " · buyers wait until stock drops below 60%"), 12, T.muted, kit.SANS, 2)
			if l.q >= 1e-6 then
				kit.pill(kit.buttons(r, 3), "Cancel", "ghost", function()
					kit.act("more", NM.KEY, "cancel", l.id)
				end)
			end
		end
	end
	local L = req("LogiCenter").Get(s, ci)
	local inv = L and L.inv or {}
	local goods = {}
	for g, q in pairs(inv) do
		if (tonumber(q) or 0) >= 1 and good(g) and not good(g).gov then
			table.insert(goods, g)
		end
	end
	table.sort(goods)
	if #goods == 0 then
		kit.text(parent, L and ("Nothing in the %s logistics center to list. Move goods in from the warehouse (Depot tab) or ship them here."):format(c.name) or ("Listings ship out of your logistics center, so every sale can be tracked there. Open one in %s from the Depot tab first."):format(c.name), 12, T.muted, kit.SANS, nx())
		return order
	end
	if form.ci ~= ci or not table.find(goods, form.g) then
		form = { ci = ci, g = goods[1], q = "", p = "" }
	end
	local g0 = form.g
	local copy = { nmk = { [key(ci, g0)] = s.nmk and s.nmk[key(ci, g0)] and table.clone(s.nmk[key(ci, g0)]) or nil }, px = s.px, mpx = s.mpx }
	local lv = NM.Level(copy, ci, g0, now)
	local ref = NM.Ref(s, ci, g0)
	local r = kit.row(parent, nx())
	kit.text(r, "New listing", 14, T.ink, kit.BOLD, 1)
	kit.text(r, ("Stock here %d%% (%s) · reference price %s%s"):format(math.floor(lv * 100 + 0.5), (NM.State(lv)), money(kit, ref), lv < NM.LOW and (" · buyers pay up to " .. money(kit, NM.MaxPay(s, ci, g0, lv)) .. " right now") or ""), 12, T.muted, kit.SANS, 2)
	local br = kit.buttons(r, 3)
	for _, g in ipairs(goods) do
		kit.pill(br, ("%s (%s)"):format(gname(g), NM.gq(inv[g])), g == g0 and "chipOn" or "chip", function()
			form.g, form.q, form.p = g, "", ""
			kit.repaint()
		end)
	end
	box(kit, parent, nx(), ("Quantity (max %d)"):format(math.floor(inv[g0])), form.q, function(t)
		form.q = t
	end)
	box(kit, parent, nx(), ("Price each (suggested %.2f)"):format(ref * 1.1), form.p, function(t)
		form.p = t
	end)
	local pr = kit.row(parent, nx())
	kit.pill(kit.buttons(pr, 1), "Post listing", "solid", function()
		local q = tonumber(form.q) or math.floor(inv[g0])
		local p = tonumber(form.p) or tonumber(("%.2f"):format(ref * 1.1))
		kit.act("more", NM.KEY, "post", ci, g0, q, p)
		form.q, form.p = "", ""
	end)
	return order
end
-- phone app (web phone "market": Your NPC listings, each with its city's stock level)
function NM.UI(body, kit)
	local s, T = kit.state, kit.T
	local n = 0
	local function nx()
		n += 1
		return n
	end
	kit.section(body, "Your NPC listings", nx())
	local lst = type(s.lst) == "table" and s.lst or {}
	if #lst == 0 then
		kit.text(body, "No listings. Post them from a city's Land tab (Player market · needs an HQ and a logistics center there).", 12, T.muted, kit.SANS, nx())
	end
	local now = os.time()
	for _, l in ipairs(lst) do
		local c = city(l.city)
		if c then
			local copy = { nmk = { [key(l.city, l.g)] = s.nmk and s.nmk[key(l.city, l.g)] and table.clone(s.nmk[key(l.city, l.g)]) or nil } }
			local lv = NM.Level(copy, l.city, l.g, now)
			local r = kit.row(body, nx())
			kit.text(r, ("%s · %s"):format(gname(l.g), c.name), 14, T.ink, kit.BOLD, 1)
			kit.text(r, ("%s · %s sold · stock %d%%"):format(l.q < 1e-6 and "Sold out" or (NM.gq(l.q) .. " left at " .. money(kit, l.p)), NM.gq(l.sold or 0), math.floor(lv * 100 + 0.5)), 12, T.muted, kit.SANS, 2)
			if l.q >= 1e-6 then
				kit.pill(kit.buttons(r, 3), "Cancel", "ghost", function()
					kit.act("more", NM.KEY, "cancel", l.id)
				end)
			end
		end
	end
	kit.text(body, ("NPC buyers come every minute for goods a city is running low on (stock under 60%%) and pay up to 15%% over the local price; each sale sets that city's price for the good (0.5x-2x) until the next one. %d%% market fee."):format(NM.FEE * 100), 12, T.muted, kit.SANS, nx())
end

return NM
