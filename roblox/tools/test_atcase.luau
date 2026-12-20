-- Stub tests for Shared/ATCase.lua (player-Leader antitrust case card: one DataStore record per country, meridia_atc_v1) with the
-- real Shared/Antitrust.lua and Gov.lua. Same loader as test_antitrust.luau (sources passed as arguments, fake script / require /
-- os.time / math.random). The DataStore is a stub with GetAsync / UpdateAsync semantics (JSON-like copies, a nil transform result
-- cancels, an outage flag errors, a budget flag skips). Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_atcase.luau -a "$(cat roblox/src/shared/Antitrust.lua)" "$(cat roblox/src/shared/Gov.lua)" "$(cat roblox/src/shared/ATCase.lua)"
local atSrc, govSrc, acSrc = ...
assert(type(atSrc) == "string" and #atSrc > 1000 and type(govSrc) == "string" and #govSrc > 1000 and type(acSrc) == "string" and #acSrc > 1000, "pass Antitrust.lua, Gov.lua and ATCase.lua sources as arguments (see header)")

local Data = require("../src/shared/GameData")

local pass, fail = 0, 0
local function check(name, cond, extra)
	if cond then
		pass += 1
	else
		fail += 1
		print("FAIL " .. name .. (extra ~= nil and (" :: " .. tostring(extra)) or ""))
	end
end

-- ---------- controllable clock and dice ----------
local clock = 1.8e9
local R = { q = {}, seed = 12345 }
local function lcg()
	R.seed = (R.seed * 1103515245 + 12345) % 2147483648
	return R.seed / 2147483648
end
local function force(...)
	R.q = { ... }
end
local fakeMath = setmetatable({
	random = function(a, b)
		local v = #R.q > 0 and table.remove(R.q, 1) or lcg()
		if a == nil then
			return v
		end
		if b == nil then
			a, b = 1, a
		end
		return a + math.floor(v * (b - a + 1))
	end,
}, { __index = math })
local fakeOs = setmetatable({
	time = function(t)
		return t and os.time(t) or clock
	end,
}, { __index = os })

-- ---------- stub modules ----------
local Biz = {}
for _, b in ipairs(Data.Biz) do
	Biz[b.key] = b
end
local flags = { law = false, leader = false }
local arrests = {}
local Stubs = {
	GameData = Data,
	Staff = {
		Has = function(_, k)
			return k == "law" and flags.law
		end,
		P = function()
			return 1
		end,
	},
	HQ = {
		Has = function()
			return false
		end,
		ShopProfit = function(_, x)
			return x.p or 100
		end,
	},
	Retail = {
		ByKey = Biz,
		Value = function(b, _, lv)
			return b.cost * (lv or 1)
		end,
	},
	Office = {
		P = function(s)
			s.polp = s.polp or { appr = 50 }
			return s.polp
		end,
		Leader = function()
			return flags.leader
		end,
	},
	Underground = {
		Arrest = function(s, why, sev, c, sure)
			table.insert(arrests, { why = why, sev = sev, city = c and c.name, sure = sure })
		end,
	},
}
local Shared = {
	WaitForChild = function(_, n)
		return n
	end,
}
local env = setmetatable({ script = { Parent = Shared }, math = fakeMath, os = fakeOs }, { __index = getfenv(1) })
env.require = function(n)
	local m = Stubs[n]
	assert(m ~= nil, "unstubbed module " .. tostring(n))
	return m
end
local function load(src, name)
	local f, err = loadstring(src, "=" .. name)
	assert(f, err)
	setfenv(f, env)
	return f()
end
Stubs.Gov = load(govSrc, "Gov")
local Gov = Stubs.Gov
Stubs.Antitrust = load(atSrc, "Antitrust")
local AT = Stubs.Antitrust
local D = AT.D
local Case = load(acSrc, "ATCase")
Stubs.ATCase = Case
-- a ruling is applied by the accused only Case.HOLD s after it was written: the older tests let that time pass after every
-- ruling that went through (section 16 tests the hold itself with rawRule)
local rawRule = Case.Rule
Case.Rule = function(...)
	local ok, msg = rawRule(...)
	if ok then
		clock += Case.HOLD
	end
	return ok, msg
end

-- ---------- stub DataStore (many keys) ----------
local function copy(v)
	if type(v) ~= "table" then
		return v
	end
	local t = {}
	for k, x in pairs(v) do
		t[k] = copy(x)
	end
	return t
end
local store = { val = {}, fail = false, nobudget = false, gets = 0, sets = 0, ups = 0 }
-- store.hook(kind): runs once, as if other code ran while this call yielded (e.g. the player leaves)
local function yielded(kind)
	local h = store.hook
	if h then
		store.hook = nil
		h(kind)
	end
end
local ST = {
	get = function(k)
		if store.nobudget then
			return nil
		end
		if store.fail then
			return false, "stub outage"
		end
		store.gets += 1
		local v = copy(store.val[k])
		yielded("get")
		return true, v
	end,
	upd = function(k, fn, keep)
		store.ups += 1
		store.keep = keep
		if store.nobudget then
			return nil
		end
		if store.fail then
			return false
		end
		local new = fn(copy(store.val[k]))
		if new ~= nil then
			store.val[k] = copy(new)
			store.sets += 1
		end
		yielded("upd")
		return true
	end,
}
local live = true
AT.Live = function()
	return live
end

local CI = 1
local C1 = Data.Cities[CI]
local N = C1.country
local KEY = Case.Key(N)
local A, B, X = 101, 202, 303 -- accused, Leader, another player
local function player(cash, party)
	local s = { cash = cash, shops = {}, nextId = 1 }
	for _, b in ipairs(Data.Biz) do
		if not b.co then
			table.insert(s.shops, { id = s.nextId, k = b.key, city = CI, level = 1, p = 100 })
			s.nextId += 1
		end
	end
	local g = Gov.G(s, N)
	g.party = party or "lab"
	g.favor = 0
	return s
end
local function leader(cash)
	return { cash = cash or 1e6, shops = {}, pol = { r = 3, c = N, appr = 50 } }
end
local function has(log, pat)
	for _, l in ipairs(log) do
		if string.find(l, pat, 1, true) then
			return true
		end
	end
	return false
end
local function ctxA(dev)
	return { uid = A, name = "Accused", now = clock, dev = dev or false }
end
local clk = 0 -- os.clock for the ruling cooldown: each Leader call is a few seconds after the last
local function ctxL(uid, lead, nm)
	clk += 5
	return { uid = uid or B, name = nm or "Bob", now = clock, clk = clk, dev = false, lead = lead == nil and N or lead or nil }
end
local function cases()
	local r = store.val[KEY]
	local n, list = 0, {}
	for id, x in pairs(r and r.cs or {}) do
		n += 1
		list[id] = x
	end
	return n, list
end
local function only()
	local _, l = cases()
	local _, x = next(l)
	return x
end
-- open a case for s through AT.Hour (odds roll forced), then send it with one sweep
local function openCase(s, log)
	log = log or {}
	force(0)
	AT.Hour(s, log, false)
	local l2 = Case.Sweep(s, ctxA(), ST)
	for _, l in ipairs(l2) do
		table.insert(log, l)
	end
	return log
end
local function fresh()
	store.val = {}
	store.fail, store.nobudget = false, false
	live = true
	clock += 10 * 86400
end

-- ---------- 1. no Leader listed: the AI decides ----------
do
	fresh()
	local s = player(1e7)
	force(0)
	AT.Hour(s, {}, false)
	check("live store: case queued, not decided", s.ml.cs and s.ml.cs.st == "q" and s.ml.pr == nil)
	local fine = s.ml.cs and s.ml.cs.fine
	check("queued fine = 24 h of income", fine == AT.FineFor(s, CI) and fine > 0, fine)
	check("Hour opens nothing new while a case waits", (function()
		local cs = s.ml.cs
		force(0)
		AT.Hour(s, {}, false)
		return s.ml.cs == cs
	end)())
	force(0) -- AI open roll
	local log = Case.Sweep(s, ctxA(), ST)
	check("no Leader: AI opened a probe", s.ml.pr ~= nil and s.ml.cs == nil, log[1])
	check("no Leader: no case written", cases() == 0)
	check("no Leader: probe has no case id", s.ml.pr and s.ml.pr.cid == nil)
end

-- ---------- 2. Leader listed, case open, duplicate send ----------
local s, L
do
	fresh()
	L = leader()
	local ll = Case.Sweep(L, ctxL(), ST)
	local r = store.val[KEY]
	check("Leader heartbeat listed", r and r.ld[1] and r.ld[1].u == B and r.ld[1].nm == "Bob")
	check("Leader save remembers its listing", L.ml.lc == N and L.ml.hb == clock)
	check("no cases yet: empty card", L.ml.ib and #L.ml.ib == 0 and #ll == 0)
	s = player(1e7)
	local log = openCase(s)
	local x = only()
	check("case written", cases() == 1 and x ~= nil)
	if x then
		check("case fields", x.u == A and x.by == B and x.st == "p" and x.c == N and x.city == CI and x.share == 100 and x.nm == "Accused" and x.at == clock, x.st)
		check("case id idempotent form", x.id == Case.Id(A, CI, clock), x.id)
		check("case fine = queued fine", x.fine == s.ml.cs.fine)
	end
	check("accused: case sent", s.ml.cs and s.ml.cs.st == "s" and s.ml.cs.by == B and s.ml.cs.name == "Bob")
	check("sent log (web text)", has(log, ("Antitrust case over %s sent to Bob of %s"):format(C1.name, N)), log[#log])
	-- the write's answer was lost: the case is sent again with the same id
	s.ml.cs.st = "q"
	local sets = store.sets
	Case.Sweep(s, ctxA(), ST)
	check("duplicate send: still one case", cases() == 1)
	check("duplicate send: no new write", store.sets == sets)
	check("duplicate send: case marked sent again", s.ml.cs.st == "s" and s.ml.cs.by == B)
	-- the Leader sees it on the card
	local l2 = Case.Sweep(L, ctxL(), ST)
	check("Leader card lists the case", L.ml.ib and #L.ml.ib == 1 and L.ml.ib[1].id == x.id and L.ml.ib[1].fine == x.fine)
	check("Leader told once", has(l2, "Antitrust case: Accused dominates " .. C1.name .. ". Decide in the Government app"))
	check("Leader not told twice", #Case.Sweep(L, ctxL(), ST) == 0)
	-- the accused's sweep while waiting changes nothing
	local cs = s.ml.cs
	Case.Sweep(s, ctxA(), ST)
	check("waiting: case unchanged", s.ml.cs == cs and s.ml.pr == nil)
end

-- ---------- 3. rulings: only the Leader it was sent to ----------
do
	local id = s.ml.cs.id
	local function rule(sv, c, i, v)
		return Case.Rule(sv, c, ST, i, v, {})
	end
	local Xs = leader()
	local ok, msg = rule(Xs, ctxL(X, N, "Xavier"), id, "w")
	check("another Leader of the same country refused", not ok and msg == "No such case for you", msg)
	ok, msg = rule(Xs, ctxL(X, false), id, "w")
	check("a non-Leader refused", not ok and string.find(msg, "Only the Leader", 1, true) ~= nil, msg)
	ok = rule(s, { uid = A, name = "Accused", now = clock, lead = N }, id, "w")
	check("the accused can't rule on their own case", not ok)
	ok, msg = rule(L, ctxL(B, "France"), id, "w")
	check("Leader of another country refused", not ok)
	for _, bad in ipairs({ { id, 0 / 0 }, { id, "x" }, { id, nil }, { 5, "w" }, { string.rep("1", 65), "w" }, { 0 / 0, "o" } }) do
		ok = rule(L, ctxL(), bad[1], bad[2])
		check("bad ruling args refused " .. tostring(bad[1]):sub(1, 10) .. "/" .. tostring(bad[2]), not ok)
	end
	check("case still waiting after refusals", only().st == "p")
	store.fail = true
	ok, msg = rule(L, ctxL(), id, "o")
	check("store down: ruling refused, nothing applied", not ok and only().st == "p" and (L.ml.rl == nil or L.ml.rl[id] == nil), msg)
	store.fail = false
	ok, msg = rule(L, ctxL(), id, "o")
	check("Leader opens a probe", ok and msg == "Ruling recorded", msg)
	check("record st o + byName", only().st == "o" and only().byName == "Bob")
	check("Leader remembers the ruling", L.ml.rl[id] and L.ml.rl[id].fine == only().fine)
	check("card no longer lists it", #L.ml.ib == 0)
	ok, msg = rule(L, ctxL(), id, "w")
	check("second ruling refused", not ok, msg)
	-- the accused's server picks it up
	local log = Case.Sweep(s, ctxA(), ST)
	check("accused: probe opened by the Leader", s.ml.pr and s.ml.cs == nil and s.ml.pr.cid == id, log[1])
	check("probe source names the Leader", s.ml.pr and s.ml.pr.src == ("Bob (Leader of %s)"):format(N), s.ml.pr and s.ml.pr.src)
	-- the accused pays the fine: the case is marked paid, the Leader's treasury gets it once
	local fine = s.ml.pr.fine
	local cash0 = s.cash
	local okA = AT.Act(s, "fine", false, {})
	check("fine paid", okA and s.cash == cash0 - fine)
	check("answer queued for the record", #s.ml.ob == 1 and s.ml.ob[1].st == "paid" and s.ml.ob[1].v == fine)
	store.fail = true
	Case.Sweep(s, ctxA(), ST)
	check("store down: answer kept for later", #s.ml.ob == 1 and only().st == "o")
	store.fail = false
	Case.Sweep(s, ctxA(), ST)
	check("answer written: st paid, fine = paid", only().st == "paid" and only().fine == fine and #s.ml.ob == 0)
	check("accused charged once", s.cash == cash0 - fine)
	local lc0 = L.cash
	local l3 = Case.Sweep(L, ctxL(), ST)
	check("Leader credited the fine", L.cash == lc0 + fine, L.cash - lc0)
	check("credit log", has(l3, "paid into the " .. N .. " treasury"))
	check("settled case dropped", cases() == 0)
	-- a stale record copy still showing paid can't credit twice
	store.val[KEY].cs[id] = { id = id, u = A, by = B, c = N, st = "paid", city = CI, fine = fine, at = clock, nm = "Accused" }
	Case.Sweep(L, ctxL(), ST)
	check("idempotent credit (m.cr / m.rl)", L.cash == lc0 + fine)
	check("leftover dropped", cases() == 0)
end

-- ---------- 4. wave through ----------
do
	clock += D.cd + 10
	local log = openCase(s)
	local id = s.ml.cs and s.ml.cs.id
	check("second case sent after the cooldown", id and only() and only().st == "p", log[1])
	Case.Sweep(L, ctxL(), ST)
	local appr = L.pol.appr
	local lg = {}
	local ok = Case.Rule(L, ctxL(), ST, id, "w", lg)
	check("wave: Leader approval −6", ok and L.pol.appr == appr - D.wave, L.pol.appr)
	check("wave: news line", has(lg, "waves through Accused's grip on " .. C1.name .. ". Approval −6"))
	local cash0 = s.cash
	local l2 = Case.Sweep(s, ctxA(), ST)
	check("wave: accused cleared with cooldown", s.ml.cs == nil and s.ml.pr == nil and s.ml.cd[tostring(CI)] == clock + D.cd)
	check("wave: log", has(l2, "Bob waved through your dominance of " .. C1.name))
	check("wave: nothing paid", s.cash == cash0)
	check("wave: case dropped by the accused", cases() == 0)
end

-- ---------- 5. deal (bribe), no scandal, then with a scandal ----------
do
	clock += D.cd + 10
	openCase(s)
	Case.Sweep(L, ctxL(), ST)
	local id = s.ml.cs.id
	local fine = s.ml.cs.fine
	local bribe = math.floor(fine * D.bribe + 0.5)
	local lc0 = L.cash
	force(0.99) -- no scandal
	local lg = {}
	local ok = Case.Rule(L, ctxL(), ST, id, "d", lg)
	check("deal recorded", ok and only().st == "d" and only().bribe == bribe, only().bribe)
	check("deal: no scandal, log", L.cash == lc0 and has(lg, "You took a deal from Accused"))
	local cash0 = s.cash
	local l2 = Case.Sweep(s, ctxA(), ST)
	check("deal: accused paid 40% of the fine", s.cash == cash0 - bribe, cash0 - s.cash)
	check("deal: log", has(l2, "to make the " .. C1.name .. " case go away"))
	check("deal: case closed + cooldown", s.ml.cs == nil and s.ml.cd[tostring(CI)] == clock + D.cd)
	check("deal: record bribed", only().st == "bribed" and only().bribe == bribe)
	Case.Sweep(s, ctxA(), ST)
	check("deal: no second charge", s.cash == cash0 - bribe)
	Case.Sweep(L, ctxL(), ST)
	check("deal: Leader pocketed the bribe", L.cash == lc0 + bribe)
	check("deal: case gone", cases() == 0)

	-- scandal on the Leader's side; the accused has no cash: pays 0, Leader gets 0
	clock += D.cd + 10
	openCase(s)
	Case.Sweep(L, ctxL(), ST)
	id = s.ml.cs.id
	fine = s.ml.cs.fine
	bribe = math.floor(fine * D.bribe + 0.5)
	local appr = L.pol.appr
	lc0 = L.cash
	local narr = #arrests
	force(0) -- scandal
	lg = {}
	ok = Case.Rule(L, ctxL(), ST, id, "d", lg)
	check("scandal: Leader fined 2x the bribe (cash may go below 0)", ok and L.cash == lc0 - 2 * bribe, lc0 - L.cash)
	check("scandal: approval −6 + arrest", L.pol.appr == appr - 6 and #arrests == narr + 1)
	check("scandal: log", has(lg, "Bribery scandal: the deal with Accused leaked"))
	s.cash = 0
	Case.Sweep(s, ctxA(), ST)
	check("broke accused pays 0 (auto, never below 0)", s.cash == 0)
	local lc1 = L.cash
	Case.Sweep(L, ctxL(), ST)
	check("Leader credited min(ruled, paid) = 0", L.cash == lc1)
	s.cash = 1e7
end

-- ---------- 6. timeout: no ruling in 24 h ----------
do
	clock += D.cd + 10
	openCase(s)
	Case.Sweep(L, ctxL(), ST)
	local id = s.ml.cs.id
	clock += D.wait - 5
	Case.Sweep(s, ctxA(), ST)
	check("before 24 h: still waiting", s.ml.cs and s.ml.cs.st == "s")
	clock += 10
	local ok, msg = Case.Rule(L, ctxL(), ST, id, "o", {})
	check("Leader can't rule after 24 h", not ok and msg == "This case is no longer open", msg)
	Case.Sweep(L, ctxL(), ST)
	check("expired case left the card", #L.ml.ib == 0)
	force(0) -- AI opens a probe
	local log = Case.Sweep(s, ctxA(), ST)
	check("timeout: AI decided", s.ml.cs == nil and s.ml.pr ~= nil and s.ml.pr.cid == nil)
	check("timeout: web source text", s.ml.pr and s.ml.pr.src == string.sub(("No ruling from the Leader in 24 h: the %s government"):format(N), 1, 40), s.ml.pr and s.ml.pr.src)
	check("timeout: case dropped", cases() == 0, log[1])
	AT.Act(s, "fine", false, {})
	check("AI probe answer queues nothing for the record", #s.ml.ob == 0)
end

-- ---------- 6b. accused away for two days: the Leader's ruling still applies when they come back ----------
do
	clock += D.cd + 10
	openCase(s)
	Case.Sweep(L, ctxL(), ST)
	local id = s.ml.cs.id
	Case.Rule(L, ctxL(), ST, id, "o", {})
	clock += 2 * D.wait
	AT.Hour(s, {}, false)
	check("late return: the hour doesn't override the ruling", s.ml.cs ~= nil and s.ml.pr == nil)
	Case.Sweep(s, ctxA(), ST)
	check("late return: Leader's probe opened, fresh 24 h", s.ml.pr and s.ml.pr.cid == id and s.ml.pr.at == clock)
	AT.Act(s, "sell", false, {})
	Case.Sweep(s, ctxA(), ST)
	check("sold instead: case marked paid 0", only() and only().st == "paid" and only().fine == 0)
	local lc = L.cash
	Case.Sweep(L, ctxL(), ST)
	check("Leader credited 0 for a sale", L.cash == lc and cases() == 0)
	s = player(1e7)
end

-- ---------- 7. store failures fall back to the AI / court ----------
do
	clock += D.cd + 10
	live = false
	force(0, 0)
	AT.Hour(s, {}, false)
	check("store unreachable: AI decides at once", s.ml.cs == nil and s.ml.pr ~= nil)
	AT.Act(s, "fine", false, {})
	live = true
	clock += D.cd + 10
	force(0)
	AT.Hour(s, {}, false)
	store.fail = true
	force(0)
	Case.Sweep(s, ctxA(), ST)
	check("send fails: AI decides (web set() failure)", s.ml.cs == nil and s.ml.pr ~= nil)
	store.fail = false
	AT.Act(s, "fine", false, {})
	clock += D.cd + 10
	force(0)
	AT.Hour(s, {}, false)
	store.nobudget = true
	Case.Sweep(s, ctxA(), ST)
	check("no request budget: case stays queued", s.ml.cs and s.ml.cs.st == "q")
	store.nobudget = false
	Case.Sweep(s, ctxA(), ST)
	check("then sent", s.ml.cs and s.ml.cs.st == "s")
	-- a sent case whose record can't be read: the hourly fallback an hour after the 24 h (web mlHour)
	store.fail = true
	clock += D.wait + 60
	Case.Sweep(s, ctxA(), ST)
	check("store down: nothing decided at 24 h", s.ml.cs ~= nil)
	AT.Hour(s, {}, false)
	check("not yet at 24 h + 1 min", s.ml.cs ~= nil)
	clock += 3600
	force(0)
	AT.Hour(s, {}, false)
	check("store still live: the sweep decides, not the hour fallback", s.ml.cs ~= nil)
	live = false
	force(0)
	AT.Hour(s, {}, false)
	check("store down: AI decides after 25 h", s.ml.cs == nil and s.ml.pr ~= nil)
	live = true
	store.fail = false
	AT.Act(s, "fine", false, {})
	-- sent case missing from the record: AI after 2 min (web mlSweep)
	clock += D.cd + 10
	openCase(s)
	store.val[KEY].cs = {}
	clock += 60
	Case.Sweep(s, ctxA(), ST)
	check("missing case: wait 2 min", s.ml.cs ~= nil)
	clock += 61
	force(0)
	Case.Sweep(s, ctxA(), ST)
	check("missing case: AI after 2 min", s.ml.cs == nil and s.ml.pr ~= nil)
	AT.Act(s, "fine", false, {})
	-- the accused leads the country: the courts, never a case
	flags.leader = true
	s.pol = { r = 3, c = N, appr = 50 }
	clock += D.cd + 10
	force(0, 0)
	AT.Hour(s, {}, false)
	check("Leader-is-leader: the courts, no case", s.ml.cs == nil and cases() == 0)
	flags.leader = false
	s.pol = nil
	s.ml.pr = nil
	-- dev account: no case, no fine
	clock += D.cd + 10
	local sd = player(1e7)
	force(0)
	AT.Hour(sd, {}, true)
	check("dev: no case at all", sd.ml.cs == nil and sd.ml.pr == nil and sd.ml.cd[tostring(CI)] ~= nil)
end

-- ---------- 8. bad records ignored, sizes bounded ----------
do
	local now = clock
	check("Clean: not a table", Case.Clean("x", now, N, D) == nil)
	check("Clean: old version ignored", Case.Clean({ v = 0, cs = {} }, now, N, D) == nil)
	check("Clean: newer build flagged", Case.Clean({ v = 2 }, now, N, D).future == true)
	local good = { id = "1:1:" .. now, u = 1, by = 2, c = N, st = "p", city = 1, fine = 1000, at = now, nm = "A" }
	local function with(k, v)
		local t = table.clone(good)
		t[k] = v
		return t
	end
	local bads = {
		with("fine", 0 / 0), with("fine", math.huge), with("fine", -1), with("fine", D.fineCap + 1), with("at", 0 / 0),
		with("at", now + 3600), with("at", now - Case.KEEP - 1), with("u", 1.5), with("u", 2), with("by", "2"), with("st", "zz"),
		with("c", "Narnia"), with("city", 0), with("bribe", 0 / 0), with("bribe", -5), with("id", "other"), "junk",
	}
	for i, b in ipairs(bads) do
		local r = Case.Clean({ v = 1, cs = { [good.id] = b } }, now, N, D)
		check("bad case dropped #" .. i, r and next(r.cs) == nil)
	end
	local r = Case.Clean({ v = 1, cs = { [good.id] = with("share", 0 / 0) } }, now, N, D)
	check("NaN share cleaned to 0", r.cs[good.id] and r.cs[good.id].share == 0)
	r = Case.Clean({ v = 1, cs = { [good.id] = with("bribe", 1e9) } }, now, N, D)
	check("bribe capped at 40% of the fine", r.cs[good.id].bribe == 400)
	r = Case.Clean({ v = 1, cs = { [good.id] = with("nm", string.rep("n", 99)) } }, now, N, D)
	check("name cut to 20", #r.cs[good.id].nm == 20)
	local big = { v = 1, cs = {}, ld = {} }
	for i = 1, 200 do
		local id = ("%d:1:%d"):format(1000 + i, now - i)
		big.cs[id] = { id = id, u = 1000 + i, by = 2, c = N, st = "p", city = 1, fine = 10, at = now - i, nm = "x" }
		table.insert(big.ld, { u = 5000 + i, nm = "L", t = now - i })
	end
	table.insert(big.ld, { u = 0 / 0, t = now })
	table.insert(big.ld, { u = 9, t = now - Case.SEEN - 1 })
	r = Case.Clean(big, now, N, D)
	local n = 0
	for _ in pairs(r.cs) do
		n += 1
	end
	check("cases bounded to CMAX", n == Case.CMAX, n)
	check("newest cases kept", r.cs[("%d:1:%d"):format(1001, now - 1)] ~= nil)
	check("leaders bounded to LMAX", #r.ld <= Case.LMAX, #r.ld)
	-- a full record: the new case goes to the AI, nothing written
	fresh()
	Case.Sweep(L, ctxL(), ST)
	local full = copy(store.val[KEY])
	for i = 1, Case.CMAX do
		local id = ("%d:1:%d"):format(7000 + i, clock - i)
		full.cs[id] = { id = id, u = 7000 + i, by = B, c = N, st = "p", city = 1, fine = 10, at = clock - i, nm = "x" }
	end
	store.val[KEY] = full
	local s2 = player(1e7)
	force(0)
	AT.Hour(s2, {}, false)
	force(0)
	Case.Sweep(s2, ctxA(), ST)
	check("full record: AI decides", s2.ml.cs == nil and s2.ml.pr ~= nil)
	check("full record: not written", cases() == Case.CMAX)
	-- a record from a newer build is never overwritten; the case goes to the AI
	store.val[KEY] = { v = 2, keep = true }
	local s3 = player(1e7)
	force(0)
	AT.Hour(s3, {}, false)
	force(0)
	Case.Sweep(s3, ctxA(), ST)
	check("newer record: AI decides, record untouched", s3.ml.cs == nil and s3.ml.pr ~= nil and store.val[KEY].keep == true)
	-- junk record (bad types everywhere) is read as empty: no Leader, AI
	store.val[KEY] = { v = 1, cs = "x", ld = { { u = "B", t = "now" } } }
	local s4 = player(1e7)
	force(0)
	AT.Hour(s4, {}, false)
	force(0)
	Case.Sweep(s4, ctxA(), ST)
	check("junk record: no Leader, AI decides", s4.ml.cs == nil and s4.ml.pr ~= nil)
	-- a bad save field is dropped on load (NaN fine)
	local s5 = player(1e7)
	s5.ml = { cd = {}, cs = { city = CI, n = N, fine = 0 / 0, at = clock, st = "q" }, ob = "x" }
	AT.S(s5)
	check("NaN case in the save dropped", s5.ml.cs == nil and type(s5.ml.ob) == "table")
	-- bad answer entries are dropped, never written
	fresh()
	local s6 = player(1e7)
	AT.S(s6).ob = { { id = 5, n = N, st = "paid", v = 0 / 0, t = clock }, { id = "1:1:1", n = N, st = "bribed", v = math.huge, t = clock } }
	local sets0 = store.sets
	Case.Sweep(s6, ctxA(), ST)
	check("bad answers dropped", #s6.ml.ob == 0 and store.sets == sets0, #s6.ml.ob .. " " .. store.sets)
end

-- ---------- 9. Leader listing follows the office; same-UserId never picked ----------
do
	fresh()
	local L2 = leader()
	Case.Sweep(L2, ctxL(), ST)
	check("listed", #store.val[KEY].ld == 1)
	clock += 30
	Case.Sweep(L2, ctxL(), ST)
	check("heartbeat not rewritten within BEAT", store.val[KEY].ld[1].t == clock - 30)
	local rec = Case.Clean(store.val[KEY], clock, N, D)
	check("Pick skips myself", Case.Pick(rec, B, clock) == nil and Case.Pick(rec, A, clock).u == B)
	check("Pick skips a Leader unseen for 3 days", Case.Pick(rec, A, clock + Case.SEEN + 31) == nil)
	L2.pol.r = 1
	Case.Sweep(L2, ctxL(B, false), ST)
	check("lost office: delisted, card cleared", #store.val[KEY].ld == 0 and L2.ml.lc == nil and L2.ml.ib == nil)
	check("Needs: nothing left to sweep", not Case.Needs(L2, nil))
end

-- ---------- 10. leaving or a failed save never creates money (reviewer blocker) ----------
-- a session: s is the live state while here; leave() is PlayerRemoving (saves s, drops it); save() is the transfer-style save
local function session(sv, mk)
	local S = { s = sv, here = true, saves = 0, failSave = false }
	S.ctx = function()
		local c = (mk or ctxA)()
		c.alive = function()
			return S.here
		end
		c.save = function()
			if not S.here or S.failSave then
				return false
			end
			S.saves += 1
			S.disk = copy(S.s)
			return true
		end
		return c
	end
	S.leave = function()
		S.disk = copy(S.s)
		S.here = false
	end
	return S
end
local function dealCase(sa, Ld)
	clock += D.cd + 10
	openCase(sa)
	local id = sa.ml.cs.id
	Case.Sweep(Ld, ctxL(), ST)
	force(0.99) -- no scandal
	local ok = Case.Rule(Ld, ctxL(), ST, id, "d", {})
	return ok and id, math.floor(sa.ml.cs.fine * D.bribe + 0.5)
end
do
	fresh()
	local Ld = leader()
	Case.Sweep(Ld, ctxL(), ST)
	local sa = player(1e7)
	local id, bribe = dealCase(sa, Ld)
	check("10: deal ruled", id and only().st == "d")
	local cash0, lc0 = sa.cash, Ld.cash
	-- the accused leaves while the sweep reads the record
	local S = session(sa)
	store.hook = function(k)
		if k == "get" then
			S.leave()
		end
	end
	Case.Sweep(sa, S.ctx(), ST)
	store.hook = nil
	check("left during read: record not marked bribed", only() and only().st == "d", only() and only().st)
	check("left during read: saved state uncharged, case still open", S.disk.cash == cash0 and S.disk.ml.cs and S.disk.ml.cs.st == "s")
	Case.Sweep(Ld, ctxL(), ST)
	check("left during read: no bribe credited to the Leader", Ld.cash == lc0, Ld.cash - lc0)
	-- rejoin from the saved state: charged once, written once, credited once
	local S2 = session(copy(S.disk))
	Case.Sweep(S2.s, S2.ctx(), ST)
	check("rejoin: charged the bribe once", S2.s.cash == cash0 - bribe, cash0 - S2.s.cash)
	check("rejoin: saved before the record says bribed", S2.saves >= 1 and S2.disk.cash == cash0 - bribe and only().st == "bribed")
	Case.Sweep(Ld, ctxL(), ST)
	check("rejoin: Leader credited once; no money created", Ld.cash == lc0 + bribe and S2.s.cash + Ld.cash == cash0 + lc0)

	-- the accused's save fails: the answer stays in the outbox, nothing credited, never charged twice
	sa = S2.s
	id, bribe = dealCase(sa, Ld)
	cash0, lc0 = sa.cash, Ld.cash
	local S3 = session(sa)
	S3.failSave = true
	Case.Sweep(sa, S3.ctx(), ST)
	check("save fails: charged in memory, answer kept in the outbox", sa.cash == cash0 - bribe and #sa.ml.ob == 1 and sa.ml.ob[1].id == id)
	check("save fails: record still d", only() and only().st == "d")
	Case.Sweep(Ld, ctxL(), ST)
	check("save fails: Leader credited nothing", Ld.cash == lc0)
	Case.Sweep(sa, S3.ctx(), ST)
	check("save fails again: no second charge", sa.cash == cash0 - bribe and #sa.ml.ob == 1)
	S3.failSave = false
	Case.Sweep(sa, S3.ctx(), ST)
	check("save works: record bribed, outbox empty", only() and only().st == "bribed" and #sa.ml.ob == 0)
	Case.Sweep(Ld, ctxL(), ST)
	check("save works: Leader credited once", Ld.cash == lc0 + bribe and sa.cash == cash0 - bribe)
	-- a stale save whose case was already charged (answer queued) is never charged again by a second "d" read
	sa.ml.cs = { city = CI, n = N, fine = 1000, at = clock, st = "s", id = "9:9:9", by = B }
	table.insert(sa.ml.ob, { id = "9:9:9", n = N, st = "bribed", v = 400, t = clock })
	store.val[KEY].cs["9:9:9"] = { id = "9:9:9", u = A, by = B, c = N, st = "d", city = CI, fine = 1000, bribe = 400, at = clock, nm = "Accused" }
	local c1 = sa.cash
	Case.Sweep(sa, session(sa).ctx(), ST)
	check("queued answer = already charged: no second charge", sa.cash == c1 and sa.ml.cs == nil)
	store.val[KEY].cs["9:9:9"] = nil
	sa.ml.ob = {}

	-- the accused leaves while the answer is written (after the save): consistent, no second write or charge on rejoin
	id, bribe = dealCase(sa, Ld)
	cash0, lc0 = sa.cash, Ld.cash
	local S4 = session(sa)
	store.hook = function(k)
		if k == "upd" then
			S4.leave()
		end
	end
	Case.Sweep(sa, S4.ctx(), ST)
	store.hook = nil
	check("left during the answer write: record bribed, save has the charge and the answer", only().st == "bribed" and S4.disk.cash == cash0 - bribe and #S4.disk.ml.ob == 1)
	local S5 = session(copy(S4.disk))
	Case.Sweep(S5.s, S5.ctx(), ST)
	check("rejoin: answer cleared, no second charge", #S5.s.ml.ob == 0 and S5.s.cash == cash0 - bribe)
	-- the Leader leaves while its sweep reads the record: no credit on the dropped state, the case stays for next time
	local SL = session(Ld, ctxL)
	store.hook = function(k)
		if k == "get" then
			SL.leave()
		end
	end
	Case.Sweep(Ld, SL.ctx(), ST)
	store.hook = nil
	check("Leader left during read: nothing credited, case kept", SL.disk.cash == lc0 and only() and only().st == "bribed")
	local SL2 = session(copy(SL.disk), ctxL)
	Case.Sweep(SL2.s, SL2.ctx(), ST)
	check("Leader rejoin: credited once (saved before the case is dropped)", SL2.s.cash == lc0 + bribe and SL2.disk.cash == lc0 + bribe and cases() == 0)
end

-- ---------- 11. the Leader leaves while the ruling is written ----------
do
	fresh()
	local Ld = leader()
	Case.Sweep(Ld, ctxL(), ST)
	local sa = player(1e7)
	openCase(sa)
	local id = sa.ml.cs.id
	Case.Sweep(Ld, ctxL(), ST)
	local appr = Ld.pol.appr
	local SL = session(Ld, ctxL)
	store.hook = function(k)
		if k == "upd" then
			SL.leave()
		end
	end
	local ok = Case.Rule(Ld, SL.ctx(), ST, id, "w", {})
	store.hook = nil
	check("left during Rule: not answered as recorded", not ok)
	check("left during Rule: ruling taken back, case open again", only() and only().st == "p" and only().byName == nil, only() and only().st)
	check("left during Rule: saved Leader has no ruling", SL.disk.pol.appr == appr and (SL.disk.ml.rl == nil or SL.disk.ml.rl[id] == nil))
	Case.Sweep(sa, ctxA(), ST)
	check("left during Rule: accused not cleared", sa.ml.cs and sa.ml.cs.st == "s" and sa.ml.cd[tostring(CI)] == nil)
	-- back in the game: the wave goes through, approval −6 is saved with it
	local SL2 = session(copy(SL.disk), ctxL)
	ok = Case.Rule(SL2.s, SL2.ctx(), ST, id, "w", {})
	check("rejoined Leader rules: approval −6 saved with the ruling", ok and only().st == "w" and SL2.disk and SL2.disk.pol.appr == appr - D.wave)
end

-- ---------- 12. rulings: only my own open cases, no spam, a budget reserve ----------
do
	fresh()
	local Ld = leader()
	Case.Sweep(Ld, ctxL(), ST)
	local sa = player(1e7)
	openCase(sa)
	local id = sa.ml.cs.id
	local function calls()
		return store.ups + store.gets
	end
	local c0 = calls()
	for _, junk in ipairs({ "1:1:1", "999:" .. CI .. ":" .. clock, id }) do
		local ok, msg = Case.Rule(Ld, ctxL(), ST, junk, "o", {})
		check("id not on my card refused: " .. junk, not ok and msg == "No such case for you", msg)
	end
	check("junk ids: no DataStore call", calls() == c0, calls() - c0)
	Case.Sweep(Ld, ctxL(), ST)
	c0 = calls()
	local c = ctxL()
	store.fail = true -- the first ruling reaches the store and fails
	local ok = Case.Rule(Ld, c, ST, id, "o", {})
	store.fail = false
	check("first ruling reached the store", not ok and calls() == c0 + 1)
	local again = table.clone(c)
	again.clk = c.clk + 1
	local ok2, msg2 = Case.Rule(Ld, again, ST, id, "o", {})
	check("ruling again within 2 s refused, no DataStore call", not ok2 and msg2 == "Wait a moment before ruling again" and calls() == c0 + 1, msg2)
	ok = Case.Rule(Ld, ctxL(), ST, id, "o", {})
	check("after the cooldown: ruling recorded", ok and only().st == "o")
	check("rulings keep a budget reserve", store.keep == Case.RES and Case.RES >= 0.3)
	Ld.ml.hb = 0 -- heartbeat due: the sweep writes
	local u0 = store.ups
	Case.Sweep(Ld, ctxL(), ST)
	check("sweeps spend the budget down to 1 (no reserve)", store.ups > u0 and store.keep == nil)
	local okB, msgB = Case.Rule(Ld, ctxL(), ST, id, "w", {})
	check("ruled case no longer on the card: refused", not okB and msgB == "No such case for you", msgB)
end

-- ---------- 13. dev probe while a case waits; a stale save against a finished record ----------
do
	fresh()
	local Ld = leader()
	Case.Sweep(Ld, ctxL(), ST)
	local sa = player(1e7)
	openCase(sa)
	local ok, msg = AT.Force(sa, CI, {})
	check("Force refused while a case waits", not ok and sa.ml.pr == nil and sa.ml.cs ~= nil, msg)
	-- the record says bribed (charged on a newer save) but this save still has the case sent: never charged, so charged here
	local id = sa.ml.cs.id
	local x = store.val[KEY].cs[id]
	x.st, x.bribe = "bribed", 1
	local cash0 = sa.cash
	clock += Case.GONE + 1
	Case.Sweep(sa, ctxA(), ST)
	check("stale save vs finished record: charged from the record, case closed", sa.ml.cs == nil and sa.ml.pr == nil and sa.cash == cash0 - 1 and #sa.ml.ob == 0, cash0 - sa.cash)
	check("stale save: cooldown as on the normal path", sa.ml.cd[tostring(CI)] == clock + D.cd)
end

-- ---------- 14. a stale save on a second server (no session lock) pays what the record says was paid (reviewer blocker) ----------
do
	fresh()
	local Ld = leader()
	Case.Sweep(Ld, ctxL(), ST)
	-- deal: server A charges and writes bribed; server B loaded the save from before the charge
	local sa = player(1e7)
	local id, bribe = dealCase(sa, Ld)
	local stale = copy(sa) -- B's GetAsync: the save from before A's charge
	local cash0, lc0 = sa.cash, Ld.cash
	Case.Sweep(sa, ctxA(), ST) -- A: charged, saved, record bribed
	check("14: A charged and wrote bribed", sa.cash == cash0 - bribe and only() and only().st == "bribed")
	clock += 30
	Case.Sweep(stale, ctxA(), ST)
	check("14: within the 2 min grace the stale save waits", stale.ml.cs ~= nil and stale.cash == cash0)
	clock += Case.GONE
	local lg = Case.Sweep(stale, ctxA(), ST)
	check("14: B's stale save charged the bribe from the record", stale.cash == cash0 - bribe and stale.ml.cs == nil, cash0 - stale.cash)
	check("14: B's charge logged", has(lg, "to make the " .. C1.name .. " case go away"))
	check("14: B queues no second answer", #stale.ml.ob == 0)
	Case.Sweep(Ld, ctxL(), ST)
	check("14: Leader credited at most the charge", Ld.cash - lc0 <= cash0 - stale.cash and Ld.cash == lc0 + bribe)
	check("14: money conserved (B's save survives, A's is overwritten)", stale.cash + Ld.cash == cash0 + lc0)
	local c1 = stale.cash
	Case.Sweep(stale, ctxA(), ST)
	Case.Sweep(stale, ctxA(), ST)
	check("14: a double sweep charges nothing more", stale.cash == c1)
	-- the Leader's sweep ran before B's: the case is gone from the record, B's stale save then goes to the AI (web mlSweep)

	-- probe paid: A opens the Leader's probe and pays; B's stale save has the case still sent
	clock += D.cd + 10
	sa = stale
	openCase(sa)
	id = sa.ml.cs.id
	local fine = sa.ml.cs.fine
	Case.Sweep(Ld, ctxL(), ST)
	clock += 60
	Case.Rule(Ld, ctxL(), ST, id, "o", {})
	stale = copy(sa)
	cash0, lc0 = sa.cash, Ld.cash
	clock += 60
	Case.Sweep(sa, ctxA(), ST) -- A: probe opened
	AT.Act(sa, "fine", false, {})
	Case.Sweep(sa, ctxA(), ST) -- A: paid written
	check("14p: A paid and wrote paid", sa.cash == cash0 - fine and only() and only().st == "paid" and only().fine == fine)
	clock += Case.GONE + 1
	Case.Sweep(stale, ctxA(), ST)
	check("14p: B's stale save charged the fine", stale.cash == cash0 - fine and stale.ml.cs == nil and stale.ml.pr == nil, cash0 - stale.cash)
	Case.Sweep(Ld, ctxL(), ST)
	check("14p: Leader credited the fine once, money conserved", Ld.cash == lc0 + fine and stale.cash + Ld.cash == cash0 + lc0)
	local c2 = stale.cash
	Case.Sweep(stale, ctxA(), ST)
	check("14p: a double sweep charges nothing more", stale.cash == c2)
	-- a dev account's stale save pays nothing
	local sd = copy(stale)
	clock += D.cd + 10
	sd.ml.cs = { city = CI, n = N, fine = 1000, at = clock - Case.GONE - 1, st = "s", id = "8:8:8", by = B }
	store.val[KEY].cs["8:8:8"] = { id = "8:8:8", u = A, by = B, c = N, st = "bribed", city = CI, fine = 1000, bribe = 400, at = clock - Case.GONE - 1, nm = "Accused" }
	local c3 = sd.cash
	Case.Sweep(sd, ctxA(true), ST)
	check("14d: dev stale save pays nothing, case closed", sd.cash == c3 and sd.ml.cs == nil)
	-- a stale bribe can't be more than 40% of the save's own fine
	local sb = copy(stale)
	sb.ml.cs = { city = CI, n = N, fine = 1000, at = clock - Case.GONE - 1, st = "s", id = "8:8:8", by = B }
	store.val[KEY].cs["8:8:8"].bribe = 1500
	store.val[KEY].cs["8:8:8"].fine = 5000
	local c4 = sb.cash
	Case.Sweep(sb, ctxA(), ST)
	check("14c: stale bribe capped at 40% of the save's fine", sb.cash == c4 - 400, c4 - sb.cash)
end

-- ---------- 15. no ruling in 24 h: the AI ruling is in s before the drop yields (reviewer should-fix) ----------
do
	fresh()
	local Ld = leader()
	Case.Sweep(Ld, ctxL(), ST)
	local sa = player(1e7)
	openCase(sa)
	clock += D.wait + 5
	local S = session(sa)
	local function onUpd(k)
		if k == "upd" then
			S.leave() -- left while the drop was in flight
		else
			store.hook = onUpd -- the read before it: wait for the drop's write
		end
	end
	store.hook = onUpd
	force(0) -- AI opens a probe
	Case.Sweep(sa, S.ctx(), ST)
	store.hook = nil
	check("15: left during the drop: saved case closed with the AI's probe", S.disk.ml.cs == nil and S.disk.ml.pr ~= nil and S.disk.ml.pr.cid == nil)
	check("15: case dropped from the record", cases() == 0)
	-- the AI waves it through instead: the saved state has the cooldown
	clock += D.cd + 10
	local sb = player(1e7)
	openCase(sb)
	clock += D.wait + 5
	local S2 = session(sb)
	local function onUpd(k)
		if k == "upd" then
			S2.leave()
		else
			store.hook = onUpd -- the read before it: wait for the drop's write
		end
	end
	store.hook = onUpd
	force(0.999) -- AI waves it through
	Case.Sweep(sb, S2.ctx(), ST)
	store.hook = nil
	check("15: left during the drop: saved case closed with the AI's wave (cooldown)", S2.disk.ml.cs == nil and S2.disk.ml.pr == nil and S2.disk.ml.cd[tostring(CI)] ~= nil)
end

-- ---------- 16. a fresh ruling is held, so the Leader's undo never races the accused (reviewer should-fix) ----------
do
	fresh()
	local Ld = leader()
	Case.Sweep(Ld, ctxL(), ST)
	local sa = player(1e7)
	openCase(sa)
	local id = sa.ml.cs.id
	Case.Sweep(Ld, ctxL(), ST)
	-- wave-through: the accused's sweep runs between the ruling's write and the undo
	local appr = Ld.pol.appr
	local SL = session(Ld, ctxL)
	store.hook = function(k)
		Case.Sweep(sa, ctxA(), ST) -- the accused's server, in the sub-second window
		SL.leave()
	end
	local ok = rawRule(Ld, SL.ctx(), ST, id, "w", {})
	store.hook = nil
	check("16w: left during Rule: refused", not ok)
	check("16w: the accused held the fresh ruling, case still open", sa.ml.cs and sa.ml.cs.st == "s" and sa.ml.cd[tostring(CI)] == nil)
	check("16w: undo reopened the case", only() and only().st == "p" and only().rt == nil)
	check("16w: no wave without the approval hit", SL.disk.pol.appr == appr)
	-- deal: the accused's sweep in the window charges nothing
	local SL2 = session(copy(SL.disk), ctxL)
	Ld = SL2.s
	local cash0 = sa.cash
	store.hook = function(k)
		Case.Sweep(sa, ctxA(), ST)
		SL2.leave()
	end
	force(0.99)
	ok = rawRule(Ld, SL2.ctx(), ST, id, "d", {})
	store.hook = nil
	check("16d: the accused charged nothing during the window", sa.cash == cash0 and #sa.ml.ob == 0 and sa.ml.cs and sa.ml.cs.st == "s")
	check("16d: undo reopened the case", only() and only().st == "p" and only().bribe == nil)
	-- the ruling stands: held until HOLD s after it was written, then applied
	local SL3 = session(copy(SL2.disk), ctxL)
	Ld = SL3.s
	force(0.99)
	ok = rawRule(Ld, SL3.ctx(), ST, id, "d", {})
	check("16: ruling recorded with its time", ok and only().st == "d" and only().rt == clock)
	clock += Case.HOLD - 1
	Case.Sweep(sa, ctxA(), ST)
	check("16: held just under HOLD s", sa.cash == cash0 and sa.ml.cs ~= nil)
	clock += 1
	Case.Sweep(sa, ctxA(), ST)
	local bribe = only() and only().bribe
	check("16: applied at HOLD s", sa.ml.cs == nil and only().st == "bribed" and sa.cash == cash0 - bribe)
	local lc = Ld.cash
	Case.Sweep(Ld, ctxL(), ST)
	check("16: Leader credited once", Ld.cash == lc + bribe)
	-- an undo later than UNDO s after the write is not tried: the ruling stands
	clock += D.cd + 10
	openCase(sa)
	id = sa.ml.cs.id
	Case.Sweep(Ld, ctxL(), ST)
	local SL4 = session(Ld, ctxL)
	local c4 = SL4.ctx()
	local t0 = c4.now
	local tnow = t0
	c4.tm = function()
		return tnow
	end
	store.hook = function()
		tnow = t0 + Case.UNDO -- the undo comes UNDO s after the write
		SL4.leave()
	end
	ok = rawRule(Ld, c4, ST, id, "w", {})
	store.hook = nil
	check("16late: late undo not written, ruling stands", not ok and only().st == "w" and only().rt == t0)
	check("16: HOLD covers the undo window, the cache and skew", Case.HOLD >= Case.UNDO + 10 + 10)
end

-- ---------- 17. a ruling saves the Leader at most once per SVGAP s; a skipped save is owed and paid first (reviewer low) ----------
do
	fresh()
	local Ld = leader()
	Case.SV[B], Case.PS[B] = nil, nil
	Case.Sweep(Ld, ctxL(), ST)
	local sa, sb = player(1e7), player(1e7)
	openCase(sa)
	local ida = sa.ml.cs.id
	-- a second accused (another UserId) in the same country
	force(0)
	AT.Hour(sb, {}, false)
	local cb = ctxA()
	cb.uid, cb.name = X, "Xena"
	Case.Sweep(sb, cb, ST)
	local idb = sb.ml.cs and sb.ml.cs.id
	check("17: two cases on the card", idb and Case.Sweep(Ld, ctxL(), ST) and #Ld.ml.ib == 2)
	local SL = session(Ld, ctxL)
	local later = 0
	local function c17(dclk)
		local c = SL.ctx()
		clk += dclk - 5
		c.clk = clk
		c.later = function()
			later += 1
		end
		return c
	end
	local appr = Ld.pol.appr
	local ok = rawRule(Ld, c17(20), ST, ida, "w", {})
	check("17: first ruling saved at once", ok and SL.saves == 1 and SL.disk.pol.appr == appr - D.wave and not Case.PS[B])
	force(0.99)
	ok = rawRule(Ld, c17(3), ST, idb, "d", {})
	check("17: a second ruling 3 s later: save skipped, owed, later() asked", ok and SL.saves == 1 and Case.PS[B] == true and later == 1)
	check("17: the skipped ruling is in memory, not on disk yet", Ld.ml.rl[idb] ~= nil and SL.disk.ml.rl[idb] == nil)
	-- the accused pays after the hold; the Leader's sweep pays the owed save before it credits and drops the case
	clock += Case.HOLD
	local cx = ctxA()
	cx.uid = X
	local cash0 = sb.cash
	Case.Sweep(sb, cx, ST)
	local bribe = cash0 - sb.cash
	check("17: accused paid the deal", bribe > 0 and cases() >= 1)
	local lc = Ld.cash
	local sv0 = SL.saves
	Case.Sweep(Ld, c17(4), ST) -- 7 s after the last save: the owed save is still rate-limited, the drop's save is not
	check("17: credited once and saved before the case left the record", Ld.cash == lc + bribe and SL.disk.cash == lc + bribe and SL.disk.ml.rl[idb] == nil and SL.saves > sv0)
	check("17: owed save settled by that save", not Case.PS[B])
	-- owed save with nothing to credit: the sweep pays it once the gap has passed
	clock += D.cd + 10
	local se = player(1e7)
	force(0)
	AT.Hour(se, {}, false)
	local ce = ctxA()
	ce.uid = 404
	Case.Sweep(se, ce, ST)
	local ide = se.ml.cs.id
	Case.Sweep(Ld, c17(20), ST)
	ok = rawRule(Ld, c17(20), ST, ide, "o", {})
	check("17: ruling past the gap saved at once", ok and not Case.PS[B])
	Case.PS[B] = true -- as if that save had failed
	local sv1 = SL.saves
	Case.Sweep(Ld, c17(11), ST)
	check("17: sweep pays an owed save", SL.saves == sv1 + 1 and not Case.PS[B])
	Case.SV[B], Case.PS[B] = nil, nil
end

-- ---------- 18. credited / ruled ids: 120 kept, none older than a case can live (reviewer nit) ----------
do
	local now = clock
	local rl, cr = {}, {}
	for i = 1, 130 do
		rl["1:1:" .. i] = { fine = 10, bribe = 4, t = now - i }
		cr["1:1:" .. i] = now - i
	end
	rl.old = { fine = 10, bribe = 4, t = now - Case.KEEP - Case.SKEW - 1 }
	cr.old = now - Case.KEEP - Case.SKEW - 1
	Case.Prune(rl, now)
	Case.Prune(cr, now)
	local n1, n2 = 0, 0
	for _ in pairs(rl) do
		n1 += 1
	end
	for _ in pairs(cr) do
		n2 += 1
	end
	check("18: 120 newest kept", n1 == 120 and n2 == 120 and Case.KMAX == 120, n1 .. " " .. n2)
	check("18: the 50th oldest unpaid ruling still kept", rl["1:1:50"] ~= nil and rl["1:1:120"] ~= nil and rl["1:1:121"] == nil)
	check("18: older than a case can live: dropped", rl.old == nil and cr.old == nil)
	local few = { a = now - 5, b = now - Case.KEEP - Case.SKEW - 1 }
	Case.Prune(few, now)
	check("18: aged out even under the cap", few.a ~= nil and few.b == nil)
end

-- ---------- 19. a stale save with the Leader's probe still open, against a record another save paid (reviewer blocker) ----------
do
	fresh()
	local Ld = leader()
	Case.Sweep(Ld, ctxL(), ST)
	-- the Leader opens a probe; server A's save gets it, then B loads that save (probe open, not answered)
	local function probeCase(sa)
		clock += D.cd + 10
		openCase(sa)
		local id = sa.ml.cs.id
		Case.Sweep(Ld, ctxL(), ST)
		Case.Rule(Ld, ctxL(), ST, id, "o", {})
		Case.Sweep(sa, ctxA(), ST)
		return id, sa.ml.pr and sa.ml.pr.fine
	end
	local sa = player(1e7)
	local id, fine = probeCase(sa)
	check("19: probe open with its case id", sa.ml.pr and sa.ml.pr.cid == id and fine and fine > 0)
	check("19: Needs: an open probe from a Leader's case is swept", Case.Needs(sa, nil))
	local stale = copy(sa)
	local cash0, lc0 = sa.cash, Ld.cash
	AT.Act(sa, "fine", false, {})
	Case.Sweep(sa, ctxA(), ST) -- A: paid, saved, record paid
	check("19: A paid and wrote paid", only() and only().st == "paid" and only().fine == fine)
	-- B sweeps before its player answers: charged the record's fine, probe closed
	local SB = session(stale)
	local lg = Case.Sweep(stale, SB.ctx(), ST)
	check("19: B's stale save charged the record's fine, probe closed", stale.cash == cash0 - fine and stale.ml.pr == nil, cash0 - stale.cash)
	check("19: charge logged, cooldown set, nothing queued", has(lg, "Antitrust fine of") and stale.ml.cd[tostring(CI)] == clock + D.cd and #stale.ml.ob == 0)
	check("19: B can't answer the probe again", not AT.Act(stale, "sell", false, {}))
	local c1 = stale.cash
	Case.Sweep(stale, SB.ctx(), ST)
	Case.Sweep(stale, SB.ctx(), ST)
	check("19: a double sweep charges nothing more", stale.cash == c1)
	Case.Sweep(Ld, ctxL(), ST)
	check("19: Leader credited no more than B's surviving save paid", Ld.cash - lc0 <= cash0 - stale.cash and Ld.cash == lc0 + fine)
	check("19: money conserved (B's save survives)", stale.cash + Ld.cash == cash0 + lc0)

	-- B's player answered first, differently (sold: paid nothing): no charge from the record, the record is lowered to it
	sa = stale
	id, fine = probeCase(sa)
	stale = copy(sa)
	cash0, lc0 = sa.cash, Ld.cash
	AT.Act(sa, "fine", false, {})
	Case.Sweep(sa, ctxA(), ST)
	check("19s: A paid and wrote paid", only() and only().st == "paid" and only().fine == fine)
	local shop0 = #stale.shops
	local ok = AT.Act(stale, "sell", false, {})
	local sale = stale.cash - cash0
	check("19s: B sold instead (answer queued, paid 0)", ok and #stale.shops < shop0 and #stale.ml.ob == 1 and stale.ml.ob[1].v == 0)
	SB = session(stale)
	Case.Sweep(stale, SB.ctx(), ST)
	check("19s: queued answer: no charge from the record", stale.cash == cash0 + sale and #stale.ml.ob == 0)
	check("19s: saved before the record was lowered", SB.saves >= 1 and only() and only().st == "paid" and only().fine == 0, only() and only().fine)
	Case.Sweep(stale, SB.ctx(), ST)
	check("19s: a double sweep charges nothing", stale.cash == cash0 + sale)
	Case.Sweep(Ld, ctxL(), ST)
	check("19s: Leader credited no more than B paid (0)", Ld.cash == lc0, Ld.cash - lc0)
	-- a successful lobby (paid only the lobby cost, nobody's credit) is the same: the record goes to 0
	sa = stale
	id, fine = probeCase(sa)
	stale = copy(sa)
	lc0 = Ld.cash
	AT.Act(sa, "fine", false, {})
	Case.Sweep(sa, ctxA(), ST)
	force(0.99, 0) -- no scandal, lobby works
	local c2, cost = stale.cash, Gov.LobbyCost(stale, N)
	ok = AT.Act(stale, "lobby", false, {})
	check("19l: B's lobby got the probe dropped", ok and stale.ml.pr == nil and stale.ml.ob[1] and stale.ml.ob[1].v == 0)
	Case.Sweep(stale, ctxA(), ST)
	Case.Sweep(Ld, ctxL(), ST)
	check("19l: Leader credited nothing", Ld.cash == lc0 and stale.cash == c2 - cost, Ld.cash - lc0)
end

-- ---------- 20. a stale save with less cash than the record: charged what it has, the Leader credited exactly that ----------
do
	fresh()
	local Ld = leader()
	Case.Sweep(Ld, ctxL(), ST)
	local sa = player(1e7)
	clock += D.cd + 10
	openCase(sa)
	local id = sa.ml.cs.id
	Case.Sweep(Ld, ctxL(), ST)
	Case.Rule(Ld, ctxL(), ST, id, "o", {})
	Case.Sweep(sa, ctxA(), ST)
	local fine = sa.ml.pr.fine
	local stale = copy(sa)
	stale.cash = math.floor(fine / 3) -- B's older save had less cash
	local cash0, lc0 = stale.cash, Ld.cash
	AT.Act(sa, "fine", false, {})
	Case.Sweep(sa, ctxA(), ST)
	-- B's save fails first: charged in memory, the lowering waits for the save, the record keeps A's amount
	local SB = session(stale)
	SB.failSave = true
	Case.Sweep(stale, SB.ctx(), ST)
	check("20: charged only the cash it had, never below 0", stale.cash == 0 and stale.ml.pr == nil)
	check("20: lowering queued, not written before the save", #stale.ml.ob == 1 and stale.ml.ob[1].v == cash0 and only().fine == fine)
	SB.failSave = false
	Case.Sweep(stale, SB.ctx(), ST)
	check("20: saved, then the record lowered to what was paid", SB.disk ~= nil and SB.disk.cash == 0 and only() and only().st == "paid" and only().fine == cash0 and #stale.ml.ob == 0, only() and only().fine)
	Case.Sweep(stale, SB.ctx(), ST)
	check("20: a double sweep charges nothing more", stale.cash == 0)
	Case.Sweep(Ld, ctxL(), ST)
	check("20: Leader credited exactly what B paid", Ld.cash == lc0 + cash0, Ld.cash - lc0)
	check("20: nothing created", stale.cash + Ld.cash == cash0 + lc0)
	-- the same for a stale save with the case still sent against a bribed record
	clock += D.cd + 10
	local sc = player(1e7)
	local bribe
	openCase(sc)
	id = sc.ml.cs.id
	Case.Sweep(Ld, ctxL(), ST)
	force(0.99)
	Case.Rule(Ld, ctxL(), ST, id, "d", {})
	stale = copy(sc)
	Case.Sweep(sc, ctxA(), ST)
	bribe = only().bribe
	check("20b: A paid the deal", only().st == "bribed" and bribe > 0)
	stale.cash = math.floor(bribe / 2)
	cash0, lc0 = stale.cash, Ld.cash
	clock += Case.GONE + 1
	Case.Sweep(stale, ctxA(), ST)
	check("20b: charged what it had; record bribe lowered", stale.cash == 0 and stale.ml.cs == nil and only() and only().bribe == cash0, only() and only().bribe)
	Case.Sweep(Ld, ctxL(), ST)
	check("20b: Leader credited exactly that, nothing created", Ld.cash == lc0 + cash0 and stale.cash + Ld.cash == cash0 + lc0, Ld.cash - lc0)
	-- a later answer can only lower a settled record, never raise it
	local r = { id = "7:7:7", u = A, by = B, c = N, st = "paid", city = CI, fine = 100, at = clock, nm = "Accused" }
	store.val[KEY].cs["7:7:7"] = r
	local sx = player(1e7)
	sx.ml = { cd = {}, ob = { { id = "7:7:7", n = N, st = "paid", v = 500, t = clock } } }
	Case.Sweep(sx, ctxA(), ST)
	check("20: a larger answer never raises a settled record", store.val[KEY].cs["7:7:7"].fine == 100 and #sx.ml.ob == 0)
end

print(("atcase: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("atcase tests failed")
end
