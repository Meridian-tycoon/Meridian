-- Cabinet and bills shared by every office holder of a country across all Roblox servers (wave 9). Web (index.html):
--   CAB / cabOthers / cabFull / cabWeak / cabCheck / cabHtml (seats: 6 Councillors, 3 Ministers, 1 Leader per country, from the online
--   player list seen in the last 3 days), CABCFG / CB / cabSeats / cabState / cabTitle / cabApply / cabPropose / cabVote / cabVeto /
--   cabMove (fund / withdraw) / cabCost / cabFundOf / cabRun / cabDash (Military dashboard "Cabinet" page) and the cabinet chat (cabSay).
-- Roblox:
--   Seats come from the player directory (Shared/Commons.lua, MemoryStore "meridia_pdir_v1", 3-day TTL = web's 3 days); the directory
--   entry carries net worth (w) and time in office (s) so cabCheck can drop the weakest older holder on every server. A full office makes
--   Office "run" challenge the weakest holder (Office.SeatHook). The dev account is immune (web GOV_IMMUNE).
--   Bills and funds live in DataStore "meridia_cab_v1", key "c<country>": {b = {bill}, f = {war, arms, wto}, dep = {[uid] = {war, arms,
--   wto}}, ops = {[op id] = {a, why, t}}}. Every write is one UpdateAsync. Votes, proposals and vetoes are written at once.
--   Money moves exactly once with an op queue in the player's own save (s.cabq): the op is stored (and, for a deposit, the cash taken)
--   and the save WRITTEN before the shared doc is touched; the doc applies an op id once and keeps its result in ops[id]; the player's
--   server applies that result to the save and drops the op in the same table change. A lost answer is retried and reads the stored
--   result, so a deposit is never taken twice, a withdrawal never paid twice and a passed bill never carried out twice.
--   Passed law and embargo bills apply once on each member's own save (s.pol.cabA, web cabApply), read every 60 s.
--   Cabinet chat: a TextChatService channel per country for the office holders in this server (Roblox filters it); not across servers,
--   same reason as the Government chat in Commons (free text between servers needs a filtered, moderated store).
-- Budget: one GetAsync per governed country per server per minute; per player at most CB.W.max cabinet writes in a rolling minute
--   (actions and the op drain share it). pcall everywhere, failed writes back off (CB.Back). Studio without API access: the cabinet
--   says the online world is unavailable (web cabGate), nothing is taken.
local Shared = script.Parent
local function req(n)
	return require(Shared:WaitForChild(n))
end
local Data = req("GameData")

local CB = { KEY = "cab", APP = { "cabinet", "Cabinet", "7f1d1d", "🏛️" } }
CB.SEATS = { 6, 3, 1 } -- web CAB (index 0..2 there, office 1..3 here)
CB.C = { billHrs = 24 * 3600, warWin = 0.42, warCost = 0.5, maxFund = 1e12, open = 8, keep = 20, min = 1000, opKeep = 400 * 86400, opMax = 300 * 86400, cabA = 60, opCap = 20000 }
CB.W = { max = 2, win = 60 } -- writes per player per rolling minute
CB.Back = { 5, 15, 60, 300 }
CB.FUNDS = { "war", "arms", "wto" }
CB.FN = { war = "wars", arms = "arms", wto = "take-over" }
CB.KINDS = { { "law", "Law or tax" }, { "emb", "Trade embargo" }, { "unemb", "Lift an embargo" }, { "war", "Resolve a war" }, { "arms", "Buy arms" }, { "wto", "World take-over step" } }
CB.AMTS = { 1e6, 1e7, 1e8, 1e9, 1e10, 1e11 }

local function clean(x, n)
	x = tostring(x or ""):gsub("[%c<>&\"]", "")
	return x:sub(1, n or 40)
end
local function whole(v)
	local n = math.floor(tonumber(v) or 0)
	if n ~= n or n == math.huge or n == -math.huge then
		return 0
	end
	return n
end
local function money(v)
	local a = math.abs(v)
	for _, u in ipairs({ { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }) do
		if a >= u[1] then
			return ("$%.2f%s"):format(a / u[1], u[2])
		end
	end
	return ("$%d"):format(math.floor(a))
end
CB.money = money
local function isC(n)
	return type(n) == "string" and req("War").SCALE[n] ~= nil
end
-- the country whose cabinet this save sits in (any office: Councillor, Minister or Leader)
local function myC(s)
	local p = s.pol
	return p and (tonumber(p.r) or -1) >= 1 and p.c or nil
end
CB.MyC = myC
local function leader(s)
	return s.pol ~= nil and s.pol.r == #CB.SEATS
end

-- ===== Seats (web cabOthers / cabFull / cabWeak / cabSeats / cabCheck) =====
function CB.Others(dir, c, r, me)
	local o = {}
	for _, e in pairs(dir or {}) do
		if type(e) == "table" and e.c == c and e.r == r and e.u ~= me then
			table.insert(o, e)
		end
	end
	table.sort(o, function(a, b)
		return (a.u or 0) < (b.u or 0)
	end)
	return o
end
function CB.Seats(dir, c, me, iAmIn)
	local n = 0
	for r = 1, #CB.SEATS do
		n += #CB.Others(dir, c, r, me)
	end
	if iAmIn then
		n += 1
	end
	return math.max(1, n)
end
-- weakest holder that can be challenged (immune: the dev account)
function CB.Weak(dir, c, r, me, devUid)
	local b
	for _, e in ipairs(CB.Others(dir, c, r, me)) do
		if not (devUid and devUid(e.u)) and (not b or (tonumber(e.w) or 0) < (tonumber(b.w) or 0)) then
			b = e
		end
	end
	return b
end
-- Office.SeatHook: nil = a free seat; entry = the holder you challenge; string = refused
function CB.Seat(dir, c, r, me, devUid, isDev)
	if isDev then
		return nil
	end
	local o = CB.Others(dir, c, r, me)
	if #o < CB.SEATS[r] then
		return nil
	end
	local w = CB.Weak(dir, c, r, me, devUid)
	if not w then
		return ("Every %s seat in %s is held by immune players"):format(req("Office").O[r].n, c)
	end
	return w
end
-- web cabCheck: more holders than seats: the newest keeps the seat, the lowest net worth of the rest loses it. Returns true if I lost mine.
function CB.Check(s, dir, me, nw, devUid, log)
	local p = s.pol
	local c = myC(s)
	if not c or s.devp then
		return false
	end
	local o = CB.Others(dir, c, p.r, me)
	if #o < CB.SEATS[p.r] then
		return false
	end
	local mine = { nw = nw or 0, s = tonumber(p.since) or 0, me = true }
	local all = { mine }
	for _, e in ipairs(o) do
		table.insert(all, { nw = (tonumber(e.w) or 0) * 1000, s = tonumber(e.s) or 0, imm = devUid and devUid(e.u) or false, u = e.u })
	end
	local newest = all[1]
	for _, x in ipairs(all) do
		if x.s > newest.s or (x.s == newest.s and x ~= newest and (x.u or 0) > (newest.u or 0)) then
			newest = x
		end
	end
	local pool = {}
	for _, x in ipairs(all) do
		if x ~= newest and not x.imm then
			table.insert(pool, x)
		end
	end
	table.sort(pool, function(a, b)
		if a.nw ~= b.nw then
			return a.nw < b.nw
		end
		return (a.u or 0) > (b.u or 0)
	end)
	for i = 1, #all - CB.SEATS[p.r] do
		if pool[i] == mine then
			local n = req("Office").O[p.r].n
			if req("Office").Fall(s) then
				table.insert(log, ("Politics: You lost your seat as %s of %s: a challenger beat you for it"):format(n, c))
				return true
			end
		end
	end
	return false
end

-- ===== Bills (web cabState / cabTitle / cabCost / cabFundOf) =====
function CB.State(b, now)
	if b.st ~= "open" then
		return b.st
	end
	local y, n, s = #(b.yes or {}), #(b.no or {}), math.max(1, tonumber(b.seats) or 1)
	if y * 2 > s then
		return "passed"
	end
	if s - n <= s / 2 or now > (tonumber(b.exp) or 0) then
		return "failed"
	end
	return "open"
end
function CB.Title(b)
	local G, A = req("Gov"), req("Army")
	if b.k == "law" and G.LAWS[b.key] then
		return ("%s: %s"):format(G.LAWS[b.key].n, G.LAWS[b.key].v[(tonumber(b.val) or 0) + 1] or "?")
	elseif b.k == "war" then
		return ("Resolve the war with %s (%d%% chance)"):format(tostring(b.tg), math.floor(CB.C.warWin * 100 + 0.5))
	elseif b.k == "arms" then
		return ("Buy %d %s"):format(A.C.batch, (A.C.units[b.key] or { n = "units" }).n)
	elseif b.k == "wto" then
		return ("Take-over step: bring %s under our influence"):format(tostring(b.tg))
	elseif b.k == "emb" then
		return "Embargo: block all imports from " .. tostring(b.tg)
	elseif b.k == "unemb" then
		return "Lift the embargo on " .. tostring(b.tg)
	end
	return "Bill"
end
function CB.FundOf(b)
	return b.k == "war" and "war" or b.k == "arms" and "arms" or "wto"
end
function CB.Cost(s, b)
	local A = req("Army")
	if b.k == "war" then
		return math.floor(A.AnnexCost(s, b.tg) * A.C.warMob * CB.C.warCost + 0.5)
	elseif b.k == "arms" then
		local U = A.C.units[b.key]
		return U and math.floor(U.cost * A.C.batch * (1 - A.Pfx(s, "cost")) + 0.5) or 0
	elseif b.k == "wto" then
		return A.AnnexCost(s, b.tg)
	end
	return 0
end
-- a clean bill from the player's choice (web cabPropose checks); nil, why when refused
function CB.Bill(s, k, x, y)
	local G = req("Gov")
	local c = myC(s)
	if not c then
		return nil, "Only office holders can table bills"
	end
	local d = { k = k, key = "", val = 0, tg = "" }
	local emb = type(s.gov) == "table" and type(s.gov[c]) == "table" and type(s.gov[c].emb) == "table" and s.gov[c].emb or {}
	if k == "law" then
		local L = G.LAWS[x]
		if not L then
			return nil, "Pick a law"
		end
		d.key, d.val = x, math.clamp(whole(y), 0, #L.v - 1)
	elseif k == "arms" then
		if not req("Army").C.units[x] then
			return nil, "Pick a unit"
		end
		d.key = x
	elseif k == "emb" or k == "unemb" or k == "war" or k == "wto" then
		if not isC(x) or x == c then
			return nil, "Pick a country"
		end
		if k == "emb" and emb[x] then
			return nil, "We already embargo " .. x
		elseif k == "unemb" and not emb[x] then
			return nil, "We have no embargo on that country"
		end
		d.tg = x
	else
		return nil, "Pick a kind of bill"
	end
	return d
end
local function docOf(old)
	local d = type(old) == "table" and old or {}
	d.b = type(d.b) == "table" and d.b or {}
	d.f = type(d.f) == "table" and d.f or {}
	for _, k in ipairs(CB.FUNDS) do
		d.f[k] = math.max(0, whole(d.f[k]))
	end
	d.dep = type(d.dep) == "table" and d.dep or {}
	d.ops = type(d.ops) == "table" and d.ops or {}
	return d
end
CB.Doc = docOf
local function bill(doc, id)
	for _, b in ipairs(doc.b) do
		if type(b) == "table" and b.id == id then
			return b
		end
	end
end
CB.Find = bill
-- UpdateAsync transforms: return newDoc | nil (no write), outcome / why
function CB.TPropose(old, d, now)
	local doc = docOf(old)
	local open = 0
	for _, b in ipairs(doc.b) do
		if CB.State(b, now) == "open" then
			open += 1
		end
	end
	if open >= CB.C.open then
		return nil, "Too many open bills: vote on those first"
	end
	if bill(doc, d.id) then
		return nil, "dup"
	end
	table.insert(doc.b, 1, d)
	while #doc.b > CB.C.keep do
		table.remove(doc.b)
	end
	return doc, "ok"
end
function CB.TVote(old, id, uid, yes, now)
	local doc = docOf(old)
	local b = bill(doc, id)
	if not b or CB.State(b, now) ~= "open" then
		return nil, "That bill is closed"
	end
	b.yes, b.no = type(b.yes) == "table" and b.yes or {}, type(b.no) == "table" and b.no or {}
	if table.find(b.yes, uid) or table.find(b.no, uid) then
		return nil, "You already voted"
	end
	table.insert(yes and b.yes or b.no, uid)
	local y, n, s = #b.yes, #b.no, math.max(1, tonumber(b.seats) or 1)
	b.st = y * 2 > s and "passed" or (s - n <= s / 2) and "failed" or "open"
	return doc, b.st
end
function CB.TVeto(old, id, now)
	local doc = docOf(old)
	local b = bill(doc, id)
	if not b or CB.State(b, now) ~= "open" then
		return nil, "That bill is closed"
	end
	b.st = "vetoed"
	return doc, "vetoed"
end
-- money ops, applied once per op id: dep {k, amt}, wd {k, want, lead}, run {bill, k, amt}
function CB.TOp(old, op, uid, now)
	local doc = docOf(old)
	for id, r in pairs(doc.ops) do
		if type(r) ~= "table" or now - (tonumber(r.t) or 0) > CB.C.opKeep then
			doc.ops[id] = nil
		end
	end
	local had = doc.ops[op.id]
	if had then
		return nil, had
	end
	-- Roblox only: the doc is one DataStore key (4 MB). An op result is ~80-110 bytes of JSON (GUID key + {a, t[, why]}), so 20,000
	-- kept results are ~2 MB; past that new money ops are refused (nothing stored, the save refunds / cancels) until old ones age out.
	local n = 0
	for _ in pairs(doc.ops) do
		n += 1
	end
	if n >= CB.C.opCap then
		return nil, { a = 0, why = "the treasury is busy: try again later" }
	end
	-- stale op rule: results are kept opKeep (400 d) and an op older than opMax (300 d) with no stored result is refused, never applied
	-- (a deposit is refunded, a withdrawal or bill run cancelled). opMax < opKeep, so an op that WAS applied still finds its result above
	-- and is never refunded; one that never reached the doc can't re-apply against a much later fund.
	if now - (tonumber(op.at) or now) > CB.C.opMax then
		local r = { a = 0, why = "the request is too old", t = now }
		doc.ops[op.id] = r
		return doc, r
	end
	local k = op.k
	if not table.find(CB.FUNDS, k) then
		return nil, { a = 0, why = "bad fund" }
	end
	local key = tostring(uid)
	local dp = type(doc.dep[key]) == "table" and doc.dep[key] or nil
	local res
	if op.t == "dep" then
		local amt = whole(op.amt)
		if amt < 1 or doc.f[k] + amt > CB.C.maxFund then
			res = { a = 0, why = "the fund is full" }
		else
			doc.f[k] += amt
			dp = dp or {}
			dp[k] = whole(dp[k]) + amt
			doc.dep[key] = dp
			res = { a = amt }
		end
	elseif op.t == "wd" then
		local f, d = doc.f[k], dp and whole(dp[k]) or 0
		local amt = math.min(whole(op.want), op.lead and f or d, f)
		if amt < 1 then
			res = { a = 0, why = "nothing to withdraw" }
		else
			doc.f[k] -= amt
			if dp then
				dp[k] = math.max(0, d - amt)
			end
			res = { a = amt }
		end
	elseif op.t == "run" then
		local b = bill(doc, op.bill)
		local amt = whole(op.amt)
		if not b or b.done or CB.State(b, now) ~= "passed" then
			res = { a = 0, why = "the bill can't be carried out" }
		elseif doc.f[k] < amt then
			res = { a = 0, why = "fund too small" }
		else
			doc.f[k] -= amt
			b.done = true
			res = { a = amt }
		end
	else
		return nil, { a = 0, why = "bad op" }
	end
	res.t = now
	doc.ops[op.id] = res
	return doc, res
end
-- re-check the Leader right of a withdrawal on this server's own save at apply time: a player who lost the Leader seat after queueing
-- only takes back what they deposited (op.lead cleared before CB.TOp)
function CB.Recheck(s, op)
	if type(op) == "table" and op.t == "wd" and op.lead and not (leader(s) and type(s.pol) == "table" and s.pol.c == op.c) then
		op.lead = false
	end
	return op
end
-- apply an op's stored result to the save once (the op leaves s.cabq in the same change). Returns a message.
function CB.Settle(s, op, res, ctx, log)
	s.cabq = type(s.cabq) == "table" and s.cabq or {}
	if s.cabq[op.id] ~= op then
		return nil
	end
	s.cabq[op.id] = nil
	local a = whole(res and res.a)
	local why = res and res.why or "refused"
	if op.t == "dep" then
		if a < 1 then
			s.cash += whole(op.amt)
			return ("Funding refused (%s): %s back"):format(why, money(whole(op.amt)))
		end
		return ("%s added to the %s fund"):format(money(a), CB.FN[op.k])
	elseif op.t == "wd" then
		if a < 1 then
			return "Withdrawal refused: " .. why
		end
		s.cash += a
		return ("%s withdrawn from the %s fund"):format(money(a), CB.FN[op.k])
	end
	if a < 1 then
		return "Couldn't carry it out: " .. why
	end
	-- web cabRun: the fund pays, then the bill runs through the normal mechanics
	local b = op.b or {}
	local A = req("Army")
	if b.k == "war" then
		local L = {}
		if (ctx.rnd or math.random)() < CB.C.warWin then
			A.EndWar(s, b.tg, "win", L)
		else
			A.Kill(s, 0.15)
			A.EndWar(s, b.tg, "wePay", L)
			table.insert(L, ("The push on %s failed"):format(tostring(b.tg)))
		end
		for _, l in ipairs(L) do
			table.insert(log, l)
		end
		return ("Cabinet war bill carried out (%s from the war fund)"):format(money(a))
	elseif b.k == "arms" then
		s.cash += a
		local ok, msg = A.Act(s, "rec", b.key, nil, nil, false, ctx.dev)
		return ok and ("Cabinet arms bill: " .. tostring(msg)) or ("Arms fund paid out %s, but: %s"):format(money(a), tostring(msg))
	end
	s.cash += a
	local ok, msg = req("Office").Annex(s, b.tg, ctx.now or os.time(), ctx.dev)
	return (ok and "Cabinet take-over step: " or ("Take-over fund paid out %s, but: "):format(money(a))) .. tostring(msg)
end
-- web cabApply: passed laws and embargoes apply once on every member's save
function CB.Apply(s, doc, now, log)
	local c = myC(s)
	if not c or type(doc) ~= "table" or type(doc.b) ~= "table" then
		return 0
	end
	local p, G = s.pol, req("Gov")
	p.cabA = type(p.cabA) == "table" and p.cabA or {}
	local n = 0
	for i = #doc.b, 1, -1 do
		local b = doc.b[i]
		if type(b) == "table" and type(b.id) == "string" and not table.find(p.cabA, b.id) and CB.State(b, now) == "passed" then
			if b.k == "law" and G.LAWS[b.key] then
				local v = math.clamp(whole(b.val), 0, #G.LAWS[b.key].v - 1)
				G.G(s, c).laws[b.key] = v
				if b.key == "tax" then
					p.tax = v
				end
			elseif (b.k == "emb" or b.k == "unemb") and isC(b.tg) and b.tg ~= c then
				local g = G.G(s, c)
				g.emb = type(g.emb) == "table" and g.emb or {}
				g.emb[b.tg] = b.k == "emb" and now or nil
			else
				continue
			end
			table.insert(p.cabA, 1, b.id)
			n += 1
			table.insert(log, "Government: Cabinet passed: " .. CB.Title(b))
		end
	end
	while #p.cabA > CB.C.cabA do
		table.remove(p.cabA)
	end
	return n
end
-- the doc as the client sees it (my deposits only)
function CB.View(doc, c, uid, now)
	doc = docOf(doc)
	local bills = {}
	for _, b in ipairs(doc.b) do
		if type(b) == "table" then
			table.insert(bills, { id = b.id, k = b.k, key = b.key, val = b.val, tg = b.tg, bn = clean(b.bn, 20), seats = b.seats, y = #(b.yes or {}), n = #(b.no or {}), me = (table.find(b.yes or {}, uid) or table.find(b.no or {}, uid)) and 1 or nil, st = CB.State(b, now), done = b.done and 1 or nil, exp = b.exp })
		end
	end
	local dp = doc.dep[tostring(uid)] or {}
	return { c = c, b = bills, f = doc.f, d = { war = whole(dp.war), arms = whole(dp.arms), wto = whole(dp.wto) }, t = now }
end

-- ===== Actions (handlers.more key "cab") =====
CB.busy, CB.wt = {}, {}
local OFF = "The online world is unavailable right now"
-- per-player rolling-minute write token
function CB.Tok(uid, now, take)
	local l = CB.wt[uid] or {}
	for i = #l, 1, -1 do
		if now - l[i] >= CB.W.win then
			table.remove(l, i)
		end
	end
	CB.wt[uid] = l
	if #l >= CB.W.max then
		return false
	end
	if take then
		table.insert(l, now)
	end
	return true
end
function CB.Act(s, ctx, a, x, y, z)
	local srv = CB.srv
	if not srv then
		return false, OFF
	end
	local uid = ctx.player and ctx.player.UserId
	if not uid or CB.busy[uid] then
		return false, "Busy, try again in a moment"
	end
	local c = myC(s)
	if not c then
		return false, "Only office holders (Councillor, Minister or Leader) can use the cabinet. Run for office in the Government app"
	end
	if not CB.Tok(uid, ctx.now, false) then
		return false, "One cabinet change every few seconds: try again shortly"
	end
	CB.busy[uid] = true
	local r = table.pack(pcall(CB._act, s, ctx, srv, uid, c, a, x, y, z))
	CB.busy[uid] = nil
	if not r[1] then
		warn("Cabinet:", r[2])
		return false, "Something went wrong"
	end
	return table.unpack(r, 2, r.n)
end
function CB._act(s, ctx, srv, uid, c, a, x, y, z)
	local now = ctx.now
	if a == "prop" then
		local d, why = CB.Bill(s, tostring(x), y, z)
		if not d then
			return false, why
		end
		d.id = srv.id()
		d.by, d.bn, d.at, d.exp = uid, clean(ctx.player.Name, 20), now, now + CB.C.billHrs
		d.seats = math.min(10, CB.Seats(CB.dir and CB.dir() or {}, c, uid, true))
		d.yes, d.no, d.st, d.done = { uid }, {}, "open", false
		CB.Tok(uid, now, true)
		local out
		local ok = srv.cupd(c, function(old)
			local nd
			nd, out = CB.TPropose(old, d, now)
			return nd
		end)
		if not ok then
			return false, "Bill refused: the cabinet couldn't be reached"
		end
		srv.refresh(c)
		if out ~= "ok" then
			return false, out
		end
		return true, d.seats <= 1 and "Bill tabled and passed (you hold the only seat)" or "Bill tabled"
	elseif a == "vote" or a == "veto" then
		if a == "veto" and not leader(s) then
			return false, "Only the Leader can veto"
		end
		local id = tostring(x)
		CB.Tok(uid, now, true)
		local out
		local ok = srv.cupd(c, function(old)
			local nd
			if a == "veto" then
				nd, out = CB.TVeto(old, id, now)
			else
				nd, out = CB.TVote(old, id, uid, y == true, now)
			end
			return nd
		end)
		if not ok then
			return false, "Refused: the cabinet couldn't be reached"
		end
		srv.refresh(c)
		if out == "open" then
			return true, "Vote cast"
		elseif out == "passed" or out == "failed" or out == "vetoed" then
			return true, "Bill " .. out
		end
		return false, out
	elseif a == "fund" or a == "wd" or a == "run" then
		s.cabq = type(s.cabq) == "table" and s.cabq or {}
		if next(s.cabq) then
			return false, "Your last cabinet payment is still going through"
		end
		local op = { id = srv.id(), c = c, at = now }
		if a == "fund" or a == "wd" then
			local k, amt = tostring(x), whole(y)
			if not table.find(CB.FUNDS, k) then
				return false, "Pick a fund"
			end
			if amt < CB.C.min or amt > CB.C.maxFund then
				return false, "Enter at least 1,000"
			end
			op.k = k
			if a == "fund" then
				if (s.cash or 0) < amt then
					return false, "Not enough cash"
				end
				op.t, op.amt = "dep", amt
				s.cash -= amt
			else
				local v = CB.view and CB.view[uid]
				local have = v and v.c == c and (leader(s) and whole(v.f[k]) or math.min(whole(v.d[k]), whole(v.f[k]))) or 0
				if have < CB.C.min then
					return false, "You have nothing to withdraw from this fund"
				end
				op.t, op.want, op.lead = "wd", amt, leader(s)
			end
		else
			if not leader(s) then
				return false, "Only the Leader carries out bills"
			end
			local v = CB.view and CB.view[uid]
			local b
			for _, x2 in ipairs(v and v.c == c and v.b or {}) do
				if x2.id == x then
					b = x2
				end
			end
			if not b or b.st ~= "passed" or b.done or not (b.k == "war" or b.k == "arms" or b.k == "wto") then
				return false, "That bill can't be carried out"
			end
			local k, cost = CB.FundOf(b), CB.Cost(s, b)
			local m = s.pol.mil or {}
			if b.k == "war" and not (type(m.wars) == "table" and m.wars[b.tg]) then
				return false, ("You are not at war with %s"):format(tostring(b.tg))
			end
			if b.k == "wto" and ((type(s.pol.ctrl) == "table" and s.pol.ctrl[b.tg]) or b.tg == c) then
				return false, tostring(b.tg) .. " is already ours"
			end
			if b.k == "wto" and now < (tonumber(s.pol.acd) or 0) and not ctx.dev then
				return false, ("Influence cooldown: %d min"):format(math.ceil((s.pol.acd - now) / 60))
			end
			if b.k == "arms" and not req("Army").AtHome(s) then
				return false, "Recruit from " .. c
			end
			if whole(v.f[k]) < cost then
				return false, ("The %s fund needs %s"):format(k == "wto" and "take-over" or k, money(cost))
			end
			op.t, op.k, op.bill, op.amt, op.b = "run", k, b.id, cost, { k = b.k, tg = b.tg, key = b.key }
		end
		s.cabq[op.id] = op
		if not srv.save(ctx.player, s) then
			s.cabq[op.id] = nil
			if op.t == "dep" then
				s.cash += op.amt
			end
			return false, "Couldn't go ahead, nothing was taken (your game couldn't be saved). Try again in a moment"
		end
		CB.Tok(uid, now, true)
		local msg = srv.drain(ctx.player, s, op)
		return true, msg or "Sent to the cabinet: it goes through within a minute"
	end
	return false, "Unknown action"
end
function CB.Tick() end

-- ===== Server =====
-- deps = { states, dev(player), devUid(uid), save(player, s) -> ok, report(player, s, log), nw(s), joinOk(player), dir() -> directory }
function CB.Install(deps)
	local Http = game:GetService("HttpService")
	local Players = game:GetService("Players")
	local st
	pcall(function()
		st = game:GetService("DataStoreService"):GetDataStore("meridia_cab_v1")
	end)
	CB.dir = deps.dir
	local back = {}
	local function okNow(k)
		local b = back[k]
		return not b or os.clock() >= b.till
	end
	local function fail(k)
		local n = back[k] and back[k].n + 1 or 1
		back[k] = { n = n, till = os.clock() + CB.Back[math.min(n, #CB.Back)] }
	end
	local cache = {}
	CB.view = {}
	local srv = {}
	srv.id = function()
		return Http:GenerateGUID(false):gsub("-", ""):sub(1, 16)
	end
	srv.save = function(player, s)
		return deps.states[player] == s and deps.save(player, s) == true
	end
	srv.cupd = function(c, fn)
		if not st then
			return false
		end
		local doc
		local ok = pcall(function()
			st:UpdateAsync("c" .. c, function(old)
				local nd = fn(old)
				doc = nd or old
				return nd
			end)
		end)
		if ok then
			cache[c] = docOf(doc)
		end
		return ok
	end
	local function J(v)
		local ok, r = pcall(Http.JSONEncode, Http, v)
		return ok and r or "null"
	end
	local function publish(p, s)
		local c = myC(s)
		local doc = c and cache[c]
		CB.view[p.UserId] = doc and CB.View(doc, c, p.UserId, os.time()) or nil
		pcall(function()
			p:SetAttribute("CAB", J(CB.view[p.UserId] or false))
		end)
	end
	srv.refresh = function(c)
		for p, s in pairs(deps.states) do
			if myC(s) == c then
				publish(p, s)
			end
		end
	end
	-- run one op through the shared doc and settle it (UpdateAsync is atomic; a lost answer is retried later and reads ops[id])
	srv.drain = function(player, s, op)
		if not okNow("o" .. op.id) then
			return nil
		end
		CB.Recheck(s, op)
		local res
		local ok = srv.cupd(op.c, function(old)
			local nd
			nd, res = CB.TOp(old, op, player.UserId, os.time())
			return nd
		end)
		if not ok or type(res) ~= "table" then
			fail("o" .. op.id)
			return nil
		end
		local log = {}
		local msg = CB.Settle(s, op, res, { dev = deps.dev(player), now = os.time() }, log)
		if msg then
			table.insert(log, 1, "Government: " .. msg)
			srv.save(player, s)
			deps.report(player, s, log)
		end
		srv.refresh(op.c)
		return msg
	end
	CB.srv = st and srv or nil
	-- cabinet chat channels (TextChatService), one per country, this server only
	local chans, member = {}, {}
	local function chatSync()
		local TCS = game:GetService("TextChatService")
		local parent = TCS:FindFirstChild("TextChannels") or TCS
		for p, s in pairs(deps.states) do
			local c = myC(s)
			local m = member[p]
			if m and (m.c ~= c or not (m.so and m.so.Parent)) then
				pcall(function()
					m.so:Destroy()
				end)
				member[p], m = nil, nil
			end
			if c and not m then
				local ch = chans[c]
				if not ch then
					ch = Instance.new("TextChannel")
					ch.Name = ("Cabinet %s"):format(c):sub(1, 50)
					ch.Parent = parent
					chans[c] = ch
				end
				local ok, so, added = pcall(ch.AddUserAsync, ch, p.UserId)
				if ok and added and so then
					member[p] = { c = c, so = so }
				end
			end
		end
		for p, m in pairs(member) do
			if not deps.states[p] then
				pcall(function()
					m.so:Destroy()
				end)
				member[p] = nil
			end
		end
	end
	task.spawn(function()
		local tMin = -1e9
		while true do
			task.wait(5)
			local now = os.time()
			if os.clock() - tMin >= 60 then
				tMin = os.clock()
				-- read each governed country's doc once
				local cs = {}
				for p, s in pairs(deps.states) do
					local c = myC(s)
					if c then
						cs[c] = true
					end
				end
				for c in pairs(cs) do
					if st and okNow("r" .. c) then
						local ok, d = pcall(function()
							local o = Instance.new("DataStoreGetOptions")
							o.UseCache = false
							return st:GetAsync("c" .. c, o)
						end)
						if ok then
							cache[c] = docOf(d)
						else
							fail("r" .. c)
						end
					end
				end
				for p, s in pairs(deps.states) do
					if deps.joinOk == nil or deps.joinOk(p) then
						local okP, err = pcall(function()
							local log = {}
							local c = myC(s)
							if c and cache[c] then
								CB.Apply(s, cache[c], now, log)
							end
							CB.Check(s, CB.dir and CB.dir() or {}, p.UserId, deps.nw and deps.nw(s) or 0, deps.devUid, log)
							if #log > 0 then
								deps.report(p, s, log)
							end
							publish(p, s)
						end)
						if not okP then
							warn("Cabinet:", err)
						end
					end
				end
			end
			-- op drain: one pending op per player when the token allows
			for p, s in pairs(deps.states) do
				if type(s.cabq) == "table" and next(s.cabq) and not CB.busy[p.UserId] and CB.Tok(p.UserId, now, false) and (deps.joinOk == nil or deps.joinOk(p)) then
					local _, op = next(s.cabq)
					if type(op) == "table" and type(op.id) == "string" and isC(op.c) then
						if okNow("o" .. op.id) then
							CB.busy[p.UserId] = true
							CB.Tok(p.UserId, now, true)
							local okD, err = pcall(srv.drain, p, s, op)
							CB.busy[p.UserId] = nil
							if not okD then
								warn("Cabinet:", err)
							end
						end
					else
						s.cabq = {} -- malformed (never written by this code)
					end
				end
			end
			pcall(chatSync)
		end
	end)
	Players.PlayerRemoving:Connect(function(p)
		CB.view[p.UserId] = nil
		CB.wt[p.UserId] = nil
	end)
end

-- ===== Client (phone app "Cabinet", web cabDash) =====
local ui = { k = "law", law = "tax", val = 0, tg = nil, unit = "inf", amt = 1e6, ann = nil }
function CB.Mine()
	local ok, v = pcall(function()
		return game:GetService("HttpService"):JSONDecode(game:GetService("Players").LocalPlayer:GetAttribute("CAB") or "false")
	end)
	return ok and type(v) == "table" and v or nil
end
function CB.UI(body, kit)
	local s, T = kit.state, kit.T
	local n = 0
	local function nx()
		n += 1
		return n
	end
	local function txt(t, col, size, font)
		return kit.text(body, t, size or 12, col or T.muted, font or kit.SANS, nx())
	end
	local G, A = req("Gov"), req("Army")
	local Off = req("Office")
	local c = myC(s)
	local p = s.pol or {}
	local lead = leader(s)
	-- sphere of influence and owned countries (Office: polAnnex / polLoyal / polRelease / presSwitch), Leaders only
	if lead then
		Off.UI(body, kit, nx)
	end
	if not c then
		kit.section(body, "🏛️ Cabinet", nx())
		txt("Only office holders (Councillor, Minister or Leader) can use the cabinet. Run for office in the Government app.")
		return
	end
	local v = CB.Mine()
	local me = game:GetService("Players").LocalPlayer.UserId
	local dir = req("Commons").Attr("PDIR") or {}
	kit.section(body, "🏛️ Cabinet of " .. c, nx())
	for r = #CB.SEATS, 1, -1 do
		local a = {}
		if p.r == r then
			table.insert(a, "You")
		end
		for _, e in ipairs(CB.Others(dir, c, r, me)) do
			table.insert(a, clean(e.n, 20))
		end
		txt(("%ss %d/%d: %s"):format(Off.O[r].n, #a, CB.SEATS[r], #a > 0 and table.concat(a, ", ") or "open"), T.ink, 13)
	end
	txt(("A bill passes when more than half the seats vote yes (seats counted when it is tabled). It fails after %d h. The Leader can veto any open bill. Cabinet chat: the \"Cabinet %s\" channel in the chat window (office holders in this server)."):format(CB.C.billHrs // 3600, c))
	if not v or v.c ~= c then
		txt("Loading the cabinet… (the online world must be reachable)")
		return
	end
	-- bills
	kit.section(body, "📜 Bills and laws", nx())
	local kb = kit.buttons(body, nx())
	for _, kd in ipairs(CB.KINDS) do
		kit.pill(kb, kd[2], ui.k == kd[1] and "solid" or "ghost", function()
			ui.k, ui.tg = kd[1], nil
			kit.repaint()
		end)
	end
	local emb = ((s.gov or {})[c] or {}).emb or {}
	if ui.k == "law" then
		local lb = kit.buttons(body, nx())
		for _, k in ipairs(G.LORDER) do
			kit.pill(lb, G.LAWS[k].n, ui.law == k and "solid" or "ghost", function()
				ui.law, ui.val = k, 0
				kit.repaint()
			end)
		end
		local vb = kit.buttons(body, nx())
		for i, t in ipairs((G.LAWS[ui.law] or G.LAWS.tax).v) do
			kit.pill(vb, t, ui.val == i - 1 and "solid" or "ghost", function()
				ui.val = i - 1
				kit.repaint()
			end)
		end
	elseif ui.k == "arms" then
		local ub = kit.buttons(body, nx())
		for _, k in ipairs(A.ORDER) do
			kit.pill(ub, A.C.units[k].n, ui.unit == k and "solid" or "ghost", function()
				ui.unit = k
				kit.repaint()
			end)
		end
	else
		local opts = {}
		local m = p.mil or {}
		if ui.k == "war" and lead and next(m.wars or {}) then
			for w in pairs(m.wars) do
				table.insert(opts, w)
			end
		else
			for _, x in ipairs(req("War").COUNTRIES) do
				if x ~= c and (ui.k ~= "emb" or not emb[x]) and (ui.k ~= "unemb" or emb[x]) then
					table.insert(opts, x)
				end
			end
		end
		table.sort(opts)
		if not table.find(opts, ui.tg) then
			ui.tg = opts[1]
		end
		local tb = kit.buttons(body, nx())
		for i, x in ipairs(opts) do
			if i > 40 then
				break
			end
			kit.pill(tb, x, ui.tg == x and "solid" or "ghost", function()
				ui.tg = x
				kit.repaint()
			end)
		end
	end
	kit.pill(kit.buttons(body, nx()), "Table bill", "solid", function()
		if ui.k == "law" then
			kit.act("more", CB.KEY, "prop", "law", ui.law, ui.val)
		elseif ui.k == "arms" then
			kit.act("more", CB.KEY, "prop", "arms", ui.unit)
		elseif ui.tg then
			kit.act("more", CB.KEY, "prop", ui.k, ui.tg)
		end
	end)
	if #v.b == 0 then
		txt("No bills yet.")
	end
	for _, b in ipairs(v.b) do
		local r = kit.row(body, nx())
		local stN = ({ open = "Open", passed = "Passed", failed = "Failed", vetoed = "Vetoed" })[b.st] or tostring(b.st)
		kit.text(r, CB.Title(b), 13, T.ink, kit.BOLD, 1)
		kit.text(r, ("%s · %d yes / %d no of %d seats · by %s"):format(stN, b.y or 0, b.n or 0, b.seats or 1, tostring(b.bn)), 12, T.muted, kit.SANS, 2)
		local br = kit.buttons(r, 3)
		if b.st == "open" then
			if b.me then
				kit.text(r, "You voted", 12, T.muted, kit.SANS, 4)
			else
				kit.pill(br, "Yes", "solid", function()
					kit.act("more", CB.KEY, "vote", b.id, true)
				end)
				kit.pill(br, "No", "ghost", function()
					kit.act("more", CB.KEY, "vote", b.id, false)
				end)
			end
			if lead then
				kit.pill(br, "Veto", "ghost", function()
					kit.act("more", CB.KEY, "veto", b.id)
				end)
			end
		elseif b.st == "passed" and (b.k == "war" or b.k == "arms" or b.k == "wto") then
			local cost = CB.Cost(s, b)
			if b.done then
				kit.text(r, "Carried out", 12, T.muted, kit.SANS, 4)
			elseif lead then
				kit.pill(br, "Carry out (" .. money(cost) .. ")", "solid", function()
					kit.act("more", CB.KEY, "run", b.id)
				end)
			else
				kit.text(r, "Waiting for the Leader · needs " .. money(cost), 12, T.muted, kit.SANS, 4)
			end
		end
	end
	-- embargoes (web embHtml)
	kit.section(body, "🚫 Trade embargoes", nx())
	local mine = {}
	for x in pairs(emb) do
		table.insert(mine, x)
	end
	table.sort(mine)
	txt("We block imports from: " .. (#mine > 0 and table.concat(mine, ", ") or "Nobody"), T.ink, 13)
	txt("Table a \"Trade embargo\" bill to block every import from a country. Our businesses earn a little less per embargo we hold, and each embargo against a country cuts its business revenue.")
	-- funds (web cabMove)
	kit.section(body, "💰 Funds", nx())
	txt(("War fund (resolves wars at %d%%): %s · Arms fund: %s · World take-over fund: %s"):format(math.floor(CB.C.warWin * 100 + 0.5), money(v.f.war or 0), money(v.f.arms or 0), money(v.f.wto or 0)), T.ink, 13)
	txt(("Your deposits: wars %s · arms %s · take-over %s. %s"):format(money(v.d.war or 0), money(v.d.arms or 0), money(v.d.wto or 0), lead and "As Leader you can withdraw anything in the funds." or "You can withdraw what you deposited while the fund still holds it."))
	if type(s.cabq) == "table" and next(s.cabq) then
		txt("⏳ A cabinet payment is going through…", T.ink)
	end
	local ab = kit.buttons(body, nx())
	for _, a in ipairs(CB.AMTS) do
		kit.pill(ab, money(a), ui.amt == a and "solid" or "ghost", function()
			ui.amt = a
			kit.repaint()
		end)
	end
	local fb = kit.buttons(body, nx())
	for _, k in ipairs(CB.FUNDS) do
		kit.pill(fb, "Fund " .. CB.FN[k], (s.cash or 0) >= ui.amt and "solid" or "ghost", function()
			kit.act("more", CB.KEY, "fund", k, ui.amt)
		end)
	end
	local wb = kit.buttons(body, nx())
	for _, k in ipairs(CB.FUNDS) do
		local have = lead and (v.f[k] or 0) or math.min(v.d[k] or 0, v.f[k] or 0)
		if have >= CB.C.min then
			kit.pill(wb, "Withdraw " .. CB.FN[k], "ghost", function()
				kit.act("more", CB.KEY, "wd", k, math.min(ui.amt, have))
			end)
		end
	end
	-- world take-over (web cabDash card)
	local ctl, goal, need = 0, #req("War").COUNTRIES - 1, 0
	local m = p.mil or {}
	for _ in pairs(p.ctrl or {}) do
		ctl += 1
	end
	for _ in pairs(m.occ or {}) do
		ctl += 1
	end
	for _, x in ipairs(req("War").COUNTRIES) do
		if x ~= c and not (p.ctrl or {})[x] and not (m.occ or {})[x] then
			need += A.AnnexCost(s, x)
		end
	end
	kit.section(body, "🌍 World take-over", nx())
	txt(("Countries under our control: %d / %d (%d%%) · influence cost for the rest %s · the take-over fund covers %d%%"):format(ctl, goal, math.floor(100 * ctl / math.max(1, goal) + 0.5), money(need), math.min(100, math.floor(100 * (v.f.wto or 0) / math.max(1, need) + 0.5))), T.ink, 13)
	txt("Table \"World take-over step\" bills to spend the fund on influence campaigns, one country at a time.")
end
return CB
