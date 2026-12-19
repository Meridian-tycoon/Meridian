-- Stub tests for Shared/Offline.lua (offline catch-up on join, plan task 22). Offline.lua is pure (callbacks injected).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_offline.luau
local O = require("../src/shared/Offline")

local pass, fail = 0, 0
local function check(name, cond, extra)
	if cond then
		pass += 1
	else
		fail += 1
		print("FAIL " .. name .. (extra ~= nil and (" :: " .. tostring(extra)) or ""))
	end
end
local function near(a, b)
	return math.abs(a - b) < 1e-6 * math.max(1, math.abs(b))
end

local H, NOW = 3600, 1.8e9

-- ---------- window ----------
check("no stamp, no catch-up", O.Span({}, NOW, nil) == 0)
check("new save stamp now", O.Span({ offT = NOW }, NOW, nil) == 0)
check("future stamp", O.Span({ offT = NOW + 50 }, NOW, nil) == 0)
check("NaN stamp", O.Span({ offT = 0 / 0 }, NOW, nil) == 0)
check("10 h away", O.Span({ offT = NOW - 10 * H }, NOW, nil) == 10 * H)
do
	local d, cap = O.Span({ offT = NOW - 40 * 24 * H }, NOW, nil)
	check("capped at web OFFCAP 720 h", d == 720 * H and cap == true, d)
	local d2, cap2 = O.Span({ offT = NOW - 720 * H }, NOW, nil)
	check("exactly 720 h not flagged capped", d2 == 720 * H and cap2 == false)
end
-- ledger: a stale/duplicate save loaded again never pays the same hours twice
check("ledger later than stamp wins", O.Span({ offT = NOW - 10 * H }, NOW, NOW - 2 * H) == 2 * H)
check("ledger older than stamp ignored", O.Span({ offT = NOW - 2 * H }, NOW, NOW - 10 * H) == 2 * H)
check("ledger == now (re-join same save) pays 0", O.Span({ offT = NOW - 10 * H }, NOW, NOW) == 0)
check("ledger garbage ignored", O.Span({ offT = NOW - H }, NOW, "x") == H)
check("Led moves forward", O.Led(NOW - 5, NOW) == NOW and O.Led(nil, NOW) == NOW and O.Led("bad", NOW) == NOW)
check("Led never moves back", O.Led(NOW + 100, NOW) == NOW + 100)
do
	-- two joins racing with the same stale save: the ledger hands the second one an empty window
	local led = nil
	local s1, s2 = { offT = NOW - 5 * H }, { offT = NOW - 5 * H }
	local p1 = led
	led = O.Led(p1, NOW)
	local p2 = led
	led = O.Led(p2, NOW + 1)
	check("first join pays 5 h", O.Span(s1, NOW, p1) == 5 * H)
	check("duplicate join pays 1 s only", O.Span(s2, NOW + 1, p2) == 1)
end

-- ---------- run ----------
local function ctx(t)
	return t
end
do
	local s = { cash = 1000 }
	local r = O.Run(s, 10 * H, ctx({ inc = function()
		return 100
	end }))
	check("income x hours", near(s.cash, 2000) and near(r.got, 1000) and r.cost == 0 and near(r.hrs, 10), s.cash)
end
do
	-- fractional hours: 2.5 h of income, bank only for the 2 whole hours
	local s, bank = { cash = 0 }, 0
	O.Run(s, 2.5 * H, { inc = function()
		return 40
	end, hour = function()
		bank += 1
		return {}
	end })
	check("2.5 h income", near(s.cash, 100), s.cash)
	check("bank runs per whole hour", bank == 2, bank)
end
do
	-- shops pay into company accounts; got counts them; upkeep is a cost
	local s = { cash = 500, co = 0 }
	local r = O.Run(s, 4 * H, {
		shops = function(x, h)
			x.co += 50 * h
		end,
		bal = function(x)
			return x.co
		end,
		upk = function()
			return 10
		end,
	})
	check("shop profit into company", near(s.co, 200) and near(r.got, 200))
	check("upkeep charged", near(s.cash, 460) and near(r.cost, 40), s.cash)
end
do
	-- never below 0: bills larger than the cash stop the catch-up at that hour
	local s = { cash = 25 }
	local r = O.Run(s, 10 * H, { inc = function()
		return 5
	end, upk = function()
		return 20
	end })
	check("no negative cash", s.cash == 0, s.cash)
	check("stopped early", r.stopped and r.hrs < 10, r.hrs)
	check("cost never more than cash had", r.cost <= 25 + r.got + 1e-9, r.cost)
end
do
	-- already in debt: never lower than where it started
	local s = { cash = -300 }
	O.Run(s, 5 * H, { upk = function()
		return 10
	end })
	check("negative start never lower", s.cash == -300, s.cash)
end
do
	-- loans paid only from cash and only up to their balance (Bank.Hour-like stub)
	local s = { cash = 0, loan = 250 }
	local r = O.Run(s, 10 * H, {
		inc = function()
			return 100
		end,
		hour = function(x)
			local due = math.min(100, x.loan)
			if x.cash >= due then
				x.cash -= due
				x.loan -= due
			end
			return {}
		end,
	})
	check("loan paid to zero, not past", s.loan == 0 and near(s.cash, 1000 - 250), s.cash)
	check("loan counted as cost", near(r.cost, 250), r.cost)
end
do
	-- a NaN rate is ignored, never poisons cash
	local s = { cash = 10 }
	O.Run(s, 3 * H, { inc = function()
		return 0 / 0
	end })
	check("NaN rate ignored", s.cash == 10)
	local s2 = { cash = 0 / 0 }
	local r2 = O.Run(s2, 3 * H, { inc = function()
		return 1
	end })
	check("NaN cash untouched", r2.hrs == 0)
end
do
	-- run longer than CAP is cut to CAP
	local s = { cash = 0 }
	local r = O.Run(s, 1000 * H, { inc = function()
		return 1
	end })
	check("run capped at 720 h", near(r.hrs, 720) and near(s.cash, 720))
	check("zero window does nothing", O.Run({ cash = 5 }, 0, { inc = function()
		return 1
	end }).hrs == 0)
end
do
	-- never more money than straight web saleTick (inc x hours) for a pure income save
	local s = { cash = 0 }
	O.Run(s, 37.3 * H, { inc = function()
		return 123
	end })
	check("matches inc x hours", near(s.cash, 123 * 37.3), s.cash)
end
do
	-- yield callback every O.YIELD simulated hours (not after the last hour); same result as without it
	local s, n = { cash = 0 }, 0
	local r = O.Run(s, 100 * H, { inc = function()
		return 2
	end, yield = function()
		n += 1
	end })
	check("yields every 48 h", n == 2 and near(r.hrs, 100) and near(s.cash, 200), n)
	n = 0
	O.Run({ cash = 0 }, 96 * H, { yield = function()
		n += 1
	end })
	check("no yield after the last hour", n == 1, n)
end

-- ---------- line ----------
check("no line under 5 min", O.Line(4 * 60, { got = 100, cost = 0 }) == nil)
check("no line when nothing happened", O.Line(3 * H, { got = 0, cost = 0 }) == nil)
check("web text, hours", O.Line(5.25 * H, { got = 12345, cost = 0 }) == "While you were away (5.2 h): $12,345 earned" or O.Line(5.25 * H, { got = 12345, cost = 0 }) == "While you were away (5.3 h): $12,345 earned", O.Line(5.25 * H, { got = 12345, cost = 0 }))
check("minutes", O.Line(30 * 60, { got = 50, cost = 0 }) == "While you were away (30 min): $50 earned")
check("bills + cap", O.Line(800 * H, { got = 1e6, cost = 2000 }, true) == "While you were away (800.0 h): $1,000,000 earned, $2,000 in bills (paid up to 30 days)", O.Line(800 * H, { got = 1e6, cost = 2000 }, true))
check("stopped note", (O.Line(2 * H, { got = 5, cost = 30, stopped = true }) or ""):find("cash ran out") ~= nil)

-- ---------- simulated time passed to inc (t0) ----------
do
	local seen = {}
	O.Run({ cash = 0 }, 3 * H, { t0 = NOW - 3 * H, inc = function(_, t)
		table.insert(seen, t)
		return 0
	end })
	check("inc gets each hour's simulated time", #seen == 3 and seen[1] == NOW - 3 * H and seen[3] == NOW - H, #seen)
	local nt = "x"
	O.Run({ cash = 0 }, H, { inc = function(_, t)
		nt = t
		return 0
	end })
	check("no t0: inc gets nil (now)", nt == nil)
end

do -- wave 6: the vehicle / Auto-line hook (web alRun) runs once per simulated hour with that hour's start time
	local calls = {}
	local s = { cash = 100 }
	O.Run(s, 3.5 * 3600, { t0 = 1000, fleet = function(_, h, t)
		table.insert(calls, { h, t })
	end })
	check("fleet hook per hour", #calls == 4 and calls[1][2] == 1000 and calls[2][2] == 4600 and math.abs(calls[4][1] - 0.5) < 1e-9)
	local n = 0
	O.Run({ cash = 100 }, 3600, { fleet = function()
		n += 1
	end })
	check("fleet hook needs t0", n == 0)
end

print(("test_offline: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("test_offline failed")
end
