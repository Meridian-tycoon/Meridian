-- Stock Exchange (web EXC, exOwn, exAct, exGross, exBoost, exIncome, exMove, exBuy/exFound). One exchange per server, in New York:
-- the owner's Roblox user id is kept in the server DataStore (key "nyse") and shown to everyone (ReplicatedStorage attribute NyseOwner).
-- Income: base fees scale with how much the market moves today (Act), plus AI funds trading through it (0.1% commission).
-- A manager adds 25%. Income lands in the exchange account (s.exch.cap); deposit or withdraw any time.
-- Not ported: player trades routed through another player's exchange, selling the exchange to another player, Office exchange head.
-- s.exch = {name, at, mgr, cap, tot, t}
local X = {}
X.C = { city = "New York", cost = 2e9, base = 15e6, com = 0.001, mgrHire = 100e6, mgrSal = 750e3, mgrBoost = 1.25, ai = 15e9 }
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
function X.Boost(s)
	return (X.Own(s) and s.exch.mgr == 1) and X.C.mgrBoost or 1
end
function X.Gross(s, act)
	if not X.Own(s) then
		return 0
	end
	local b = X.Boost(s)
	return X.C.base * act * b + X.C.ai * act * b * X.C.com
end
function X.Hr(s, act)
	if not X.Own(s) then
		return 0
	end
	return X.Gross(s, act) - (s.exch.mgr == 1 and X.C.mgrSal or 0)
end
function X.Tick(s, hours, act)
	if not X.Own(s) then
		return
	end
	local v = X.Hr(s, act) * hours
	s.exch.cap = (s.exch.cap or 0) + v
	s.exch.tot = (s.exch.tot or 0) + math.max(0, v)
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
		return true, "Exchange manager hired: +25% fees"
	elseif a == "fire" then
		x.mgr = 0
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
