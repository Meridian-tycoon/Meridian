-- Stock Exchange (web EXC, exOwn, exAct, exGross, exBoost, exIncome, exMove, exBuy/exFound). One exchange per server, in New York:
-- the owner's Roblox user id is kept in the server DataStore (key "nyse") and shown to everyone (ReplicatedStorage attribute NyseOwner).
-- Income: base fees scale with how much the market moves today (Act), plus AI funds trading through it (0.1% commission).
-- A manager adds 25%. Income lands in the exchange account (s.exch.cap); deposit or withdraw any time.
-- The manager is the head office Exchange head (web OFD exch, exBoost, exMgrSal): only the exchange owner can hire it; its boost grows
-- with level (Staff.Lv from s.exch.mat: +25% at level 1 up to +50% at level 5) and its salary is the head's pay (web ofPay("exch")).
-- Players trading through the exchange (owner's stock, Buy/Sell with the 0.4% fee, exchange accounts and pool, "Where your trades go"
-- routing and commissions): Shared/ExStock.lua. Buying the exchange claims world_nyse atomically (web exClaim, Main.server.lua).
-- Selling the exchange to another player (web exOffer / exUnoffer / exAccept / exPaid): Shared/ExStock.lua Offer / Unoffer / Accept
-- (world_nyse holds the offer record while one is open).
-- Dashboard day stats (web exDay / exTick): s.exch.d = {day, vol, fee, com, n, ai} for the current exchange day (web DAYMS = one real
-- hour, X.DAY) and s.exch.h = the last 14 days {vol, fee}; lfee / lst = listing fees (web exListFee, 1% of every IPO), cl = the last
-- player commissions. Shown by the exchange dashboard (Shared/ExDash.lua, Shared/Dash.lua D.exch).
-- s.exch = {name, at, mgr, mat (manager hired at), cap, tot, t, d, h, lfee, lst, cl}
local X = {}
X.C = { city = "New York", cost = 2e9, base = 15e6, take = 0.0005, com = 0.001, mgrHire = 100e6, mgrSal = 750e3, mgrBoost = 1.25, ai = 15e9, lfee = 0.01 }
X.DAY = 3600 -- web DAYMS: one exchange day
X.HIST = 14
local function num(v)
	v = tonumber(v)
	return (v and v == v and v > -math.huge and v < math.huge) and v or 0
end
function X.Own(s)
	return type(s.exch) == "table" and s.exch.name ~= nil
end
-- px/open: ticker -> price, from the shared market
function X.Act(assets, px, open)
	local sum, n = 0, 0
	for _, a in ipairs(assets) do
		if a.t == "s" and px[a.s] then
			local o = open[a.s] or px[a.s]
			sum += math.abs(px[a.s] / o - 1)
			n += 1
		end
	end
	return math.clamp(0.7 + (n > 0 and sum / n or 0) * 40, 0.7, 1.6)
end
local function staff()
	return require(script.Parent:WaitForChild("Staff"))
end
-- web exBoost: 1 + (mgrBoost - 1) x max(1, ofP("exch")); ofP = 1 + 0.25 x (level - 1), level 1..5 from the hire time
function X.MgrLv(s)
	if not (X.Own(s) and s.exch.mgr == 1) then
		return 0
	end
	return staff().Lv({ at = tonumber(s.exch.mat) or os.time() })
end
function X.Boost(s)
	local lv = X.MgrLv(s)
	if lv <= 0 then
		return 1
	end
	return 1 + (X.C.mgrBoost - 1) * math.max(1, 1 + 0.25 * (lv - 1))
end
-- web exMgrSal = ofPay("exch"): WAGECUT x 750k x (1 + 0.1 x (level - 1)), 15% less with an HR head
function X.MgrSal(s)
	local lv = X.MgrLv(s)
	if lv <= 0 then
		return 0
	end
	return math.floor(0.95 * X.C.mgrSal * (1 + 0.1 * (lv - 1)) * (staff().Has(s, "hr") and 0.85 or 1) + 0.5)
end
-- web ipoHash (FNV-1a, 0..1), as ExDash.Hash
local function fnv(str)
	local h = 2166136261
	for i = 1, #str do
		h = bit32.bxor(h, string.byte(str, i))
		local lo, hi = h % 65536, h // 65536
		h = (lo * 16777619 + ((hi * 16777619) % 65536) * 65536) % 4294967296
	end
	return (h % 100000) / 100000
end
-- web exAiVol: wobble x0.85-1.15 that changes every real hour (ipoHash("exai:" + hour)); the same for every server
function X.Wob(now)
	return 0.85 + 0.3 * fnv("exai:" .. math.floor((tonumber(now) or os.time()) / 3600))
end
-- web exAiVol: AI funds' volume an hour through your exchange (now optional: os.time())
function X.AiVol(s, act, now)
	if not X.Own(s) then
		return 0
	end
	return X.C.ai * act * X.Boost(s) * X.Wob(now)
end
function X.Gross(s, act, now)
	if not X.Own(s) then
		return 0
	end
	return X.C.base * act * X.Boost(s) + X.AiVol(s, act, now) * X.C.com
end
-- web exDay: today's stats; a new day moves yesterday into the 14-day history. Old saves get the fields here.
function X.Day(s, now)
	if not X.Own(s) then
		return nil
	end
	local x = s.exch
	local day = math.floor(num(now or os.time()) / X.DAY)
	local h = {}
	for _, e in ipairs(type(x.h) == "table" and x.h or {}) do
		if type(e) == "table" then
			table.insert(h, { vol = num(e.vol), fee = num(e.fee) })
		end
	end
	x.h = h
	local d = type(x.d) == "table" and x.d or {}
	if num(d.day) ~= day then
		if num(d.day) > 0 then
			table.insert(x.h, { vol = math.floor(num(d.vol) + 0.5), fee = math.floor(num(d.fee) + num(d.com) + 0.5) })
		end
		d = { day = day, vol = 0, fee = 0, com = 0, n = 0, ai = 0 }
	else
		for _, f in ipairs({ "vol", "fee", "com", "n", "ai" }) do
			d[f] = num(d[f])
		end
	end
	while #x.h > X.HIST do
		table.remove(x.h, 1)
	end
	x.d = d
	return x
end
function X.Hr(s, act, now)
	if not X.Own(s) then
		return 0
	end
	return X.Gross(s, act, now) - X.MgrSal(s)
end
function X.Tick(s, hours, act, now)
	if not X.Own(s) then
		return
	end
	if s.exch.mgr == 1 and not tonumber(s.exch.mat) then
		s.exch.mat = os.time() -- old saves: the manager's levels count from now
	end
	local v = X.Hr(s, act, now) * hours
	s.exch.cap = num(s.exch.cap) + v
	s.exch.tot = num(s.exch.tot) + math.max(0, v)
	-- web exTick: fee income, volume (base fees / EXC.take + AI volume) and AI volume of the period go to today's stats
	local x = X.Day(s, now)
	local hr = math.max(0, num(hours))
	local g, ai = X.Gross(s, act, now) * hr, X.AiVol(s, act, now) * hr
	x.d.fee += g
	x.d.vol += (g - ai * X.C.com) / X.C.take + ai
	x.d.ai += ai
end
-- add a player trade / commission / listing fee to today's stats (web exOnTrade "me", exCollect)
function X.Rec(s, now, vol, com)
	local x = X.Day(s, now)
	if not x then
		return
	end
	x.d.vol += math.max(0, num(vol))
	x.d.com += math.max(0, num(com))
	x.d.n += 1
end
local function money(n)
	n = math.floor(n + 0.5)
	return "$" .. tostring(n):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
end
local function clean(n)
	n = tostring(n or ""):gsub("[^%w &%.'%-]", ""):gsub("%s+", " ")
	return n:match("^%s*(.-)%s*$"):sub(1, 30)
end
-- a = "buy" (name), "mgr", "fire", "in" (amt), "out" (amt). owner = current server owner id or nil; uid = this player's id.
function X.Act2(s, a, v, owner, uid, cityName)
	local x = s.exch
	if a == "buy" then
		if X.Own(s) then
			return false, "You already own the stock exchange"
		end
		if owner and owner ~= uid then
			return false, "Another player owns the exchange"
		end
		if cityName ~= X.C.city then
			return false, "Travel to New York to open the exchange"
		end
		local n = clean(v)
		if #n < 3 then
			n = "Meridia Stock Exchange"
		end
		if s.cash < X.C.cost then
			return false, "The exchange costs " .. money(X.C.cost)
		end
		s.cash -= X.C.cost
		s.exch = { name = n, at = os.time(), mgr = 0, cap = 0, tot = 0 }
		return true, "🏛 " .. n .. " opens its doors on Wall Street"
	end
	if not X.Own(s) then
		return false, "You don't own the exchange"
	end
	if a == "mgr" then
		if x.mgr == 1 then
			return false, "Already hired"
		end
		if s.cash < X.C.mgrHire then
			return false, "Hiring costs " .. money(X.C.mgrHire)
		end
		s.cash -= X.C.mgrHire
		x.mgr = 1
		x.mat = os.time()
		return true, "Exchange manager hired: +25% fees (up to +50% as they level up)"
	elseif a == "fire" then
		x.mgr = 0
		x.mat = nil
		return true, "Manager let go"
	elseif a == "in" or a == "out" then
		local amt = math.floor(tonumber(v) or 0)
		if a == "out" then
			amt = math.min(amt, math.floor(x.cap or 0))
			if amt <= 0 then
				return false, "The account is empty"
			end
			x.cap -= amt
			s.cash += amt
			return true, "🏛 Withdrew " .. money(amt)
		end
		amt = math.min(amt, math.floor(s.cash))
		if amt <= 0 then
			return false, "Not enough cash"
		end
		s.cash -= amt
		x.cap = (x.cap or 0) + amt
		return true, "🏛 Deposited " .. money(amt)
	end
	return false, "Unknown"
end
return X
