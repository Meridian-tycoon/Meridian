-- Shared weekly auction house and world-event leaderboard across every Roblox server (wave 10). Web systems (index.html):
--   auction house aucBE / aucBid / aucCheck / aucSweep / aucListen (Firestore auc/{week}_{lot} = {hi, uid, name, at}) and the world-event
--   board wevBE / wevSync / wevFetch / wevBoard / wevRank / wevClaim / wevPayOut (Firestore evt/{w}/score/{uid}).
-- The lots, the event kind and every price factor stay in Shared/Bazaar.lua (seeded by the UTC week, the same on every server). This module
-- only replaces the rival companies with real players once the shared stores answer; Studio without API access keeps the solo rules.
-- Stores (all pcall'd, throttled, backoff 5/15/60/300 s):
--   DataStore "meridia_auc_v1"            key "a<week>_<lot>" = {hi, u, n, at}: the high bid of one lot (UpdateAsync; refuses a bid that
--                                         does not beat hi by 5% or comes after the week ends). Read every 60 s per server (3 keys).
--   OrderedDataStore "meridia_evt_v1"     scope "w<week>", key "<UserId>" = points ($1,000 each), never lowered (UpdateAsync max), written
--                                         at most once a minute per player, at most +WEVCAP per write (web wevSync). Board read every 120 s
--                                         (up to 300 rows) and once more after the week ends (final board for the rewards).
-- Budget per player per minute (writes): a bid is 1 save + 1 UpdateAsync, at most one bid every 30 s (4/min); score 1/min. Total <= 5/min.
-- Money exactly once (s.auc.bids[id] = {amt, wk, i, n, sh = 1, pend = os.time() | nil, old = previous held amount}):
--   the bid's cash leaves the save and the save is written BEFORE the shared write; a refused write refunds at once; a lost answer keeps
--   pend and the 60 s sweep settles it from a fresh read 30 s later: the doc shows my amount = confirmed; it shows my old amount = the raise
--   did not land (refund the difference); anything else = refund all. A confirmed bid is refunded once when the doc shows someone else, and
--   becomes a won lot once the week is over and the doc still shows me with that amount (s.auc.own entries are unique by lot id).
-- Event rewards: paid once per week from the final board (s.evt.paid[week] set in the same tick as the cash), scaled to the player's own
--   net worth as on the web; cash never moves between saves.
local Shared = script.Parent
local W = { BIDGAP = 30, PEND = 30, BACK = { 5, 15, 60, 300 }, ROWS = 300 }
local function B()
	return require(Shared:WaitForChild("Bazaar"))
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
local function whole(v)
	v = tonumber(v)
	if not v or v ~= v or v == math.huge or v == -math.huge then
		return 0
	end
	return math.floor(v)
end
local function clean(x, n)
	return (tostring(x or ""):gsub("[%c<>&\"]", "")):sub(1, n or 20)
end
W.clean = clean

-- ===== auction house =====
-- a doc as stored, or nil
function W.Doc(v)
	if type(v) ~= "table" or whole(v.hi) <= 0 then
		return nil
	end
	return { hi = whole(v.hi), u = whole(v.u), n = clean(v.n, 20), at = whole(v.at) }
end
-- web aucMin: 5% over the high bid (+1), else the opening price
function W.Min(o, v)
	v = W.Doc(v)
	return v and math.floor(v.hi * 105 / 100) + 1 or o.base
end
-- the UpdateAsync transform of a bid (web be.bid transaction): returns the new doc, or nil and why
function W.BidTx(old, amt, uid, name, now, wkEnd)
	local v = W.Doc(old)
	if now >= wkEnd then
		return nil, "This auction has closed"
	end
	if v and amt * 100 <= v.hi * 105 then
		return nil, "Someone bid higher, try again"
	end
	return { hi = amt, u = uid, n = clean(name, 20), at = now }
end
local function aucLog(a, m, now)
	table.insert(a.log, 1, { t = now, m = m })
	while #a.log > 20 do
		table.remove(a.log)
	end
end
local function lotOf(id)
	local lw = tonumber(tostring(id):match("^(-?%d+)_"))
	for _, x in ipairs(lw and B().Lots(lw) or {}) do
		if x.id == id then
			return x
		end
	end
	return nil
end
W.lotOf = lotOf
-- web aucCheck, plus the lost-answer cases: settle one shared bid against the doc as read (v may be nil = no bid on the lot)
function W.Check(s, id, v, me, now, log)
	local A = B().Auc(s)
	local b = A.bids[id]
	if type(b) ~= "table" or not b.sh then
		return "none"
	end
	v = W.Doc(v)
	local o = lotOf(id)
	local name = o and o.n or (b.n or "a lot")
	local amt = whole(b.amt)
	if b.pend then
		if now - whole(b.pend) < W.PEND then
			return "wait"
		end
		if v and v.u == me and v.hi == amt then
			b.pend, b.old = nil, nil
			aucLog(A, ("Bid %s on %s"):format(money(amt), name), now)
			-- falls through: it may already be over
		elseif whole(b.old) > 0 and v and v.u == me and v.hi == whole(b.old) then
			local back = amt - whole(b.old)
			s.cash += back
			b.amt, b.pend, b.old = whole(b.old), nil, nil
			table.insert(log, ("🔨 Your raise on %s did not go through: %s back, your %s bid stands"):format(name, money(back), money(b.amt)))
			return "kept"
		else
			s.cash += amt
			A.bids[id] = nil
			table.insert(log, ("🔨 Your bid on %s did not go through: %s back"):format(name, money(amt)))
			return "refund"
		end
	end
	amt = whole(b.amt)
	if not v or v.u ~= me or v.hi ~= amt then
		if v and v.u == me and v.hi > amt and now < B().WkEnd(whole(b.wk)) then
			return "wait" -- a newer bid of mine (another device) is on top: settle later
		end
		s.cash += amt
		A.bids[id] = nil
		aucLog(A, ("Outbid on %s%s: %s refunded"):format(name, v and (" by " .. v.n) or "", money(amt)), now)
		table.insert(log, ("🔨 Outbid on %s%s. Your %s is back"):format(name, v and (" by " .. v.n) or "", money(amt)))
		return "refund"
	end
	if now >= B().WkEnd(whole(b.wk)) then
		A.bids[id] = nil
		local have = false
		for _, x in ipairs(A.own) do
			if x.id == id then
				have = true
			end
		end
		if o and not have then
			table.insert(A.own, { id = id, k = o.k, t = o.t, n = o.n, inc = o.inc, pb = o.pb, lb = o.lb, city = o.city, paid = amt, wk = o.wk })
			aucLog(A, ("Won %s for %s"):format(o.n, money(amt)), now)
			table.insert(log, ("🔨 You won the auction: %s for %s · %s"):format(o.n, money(amt), B().Perk(o)))
		elseif not o then
			s.cash += amt -- unknown lot (data changed): give the money back
		end
		return "won"
	end
	return "top"
end
-- the escrow side of a bid before the shared write (web aucBid up to be.bid). Returns the bid record, or nil and why.
function W.Take(s, o, amt, v, now)
	if not o then
		return nil, "No such lot"
	end
	if now >= B().WkEnd(o.wk) then
		return nil, "This auction has closed"
	end
	amt = whole(amt)
	local min = W.Min(o, v)
	if amt < min then
		return nil, "Minimum bid is " .. money(min)
	end
	if amt > 9e15 then
		return nil, "That bid is too large"
	end
	local A = B().Auc(s)
	local prev = A.bids[o.id]
	if type(prev) == "table" and prev.pend then
		return nil, "Your last bid on this lot is still being confirmed"
	end
	if type(prev) == "table" and not prev.sh then
		return nil, "Your bid against the rivals on this lot is still open"
	end
	local held = type(prev) == "table" and whole(prev.amt) or 0
	local need = amt - held
	if need <= 0 then
		return nil, "Bid more than your current bid"
	end
	if s.cash < need then
		return nil, ("You need %s cash to back this bid"):format(money(need))
	end
	s.cash -= need
	local b = { amt = amt, wk = o.wk, i = o.i, n = o.n, sh = 1, pend = now, old = held > 0 and held or nil }
	A.bids[o.id] = b
	return b, need, held
end
-- a refused write: put the escrow back as it was
function W.Undo(s, o, need, held)
	local A = B().Auc(s)
	s.cash += need
	A.bids[o.id] = held > 0 and { amt = held, wk = o.wk, i = o.i, n = o.n, sh = 1 } or nil
end

-- ===== event board =====
function W.Row(r)
	if type(r) ~= "table" then
		return nil
	end
	local u = whole(r.u)
	if u <= 0 then
		return nil
	end
	return { u = u, n = clean(r.n, 20), s = math.max(0, whole(r.s)) }
end
-- web wevSum
function W.Sum(rows)
	local out, tot = {}, 0
	for _, r in ipairs(rows) do
		local x = W.Row(r)
		if x and x.s > 0 then
			table.insert(out, x)
			tot += x.s
		end
	end
	table.sort(out, function(a, b)
		return a.s > b.s or (a.s == b.s and a.u < b.u)
	end)
	local top = {}
	for i = 1, math.min(10, #out) do
		top[i] = out[i]
	end
	return { top = top, rows = out, tot = tot, n = #out }
end
function W.Rank(bd, uid)
	for i, x in ipairs(bd and bd.rows or {}) do
		if x.u == uid then
			return i, x.s
		end
	end
	return 0, 0
end
-- next score write (web wevSync): nil, or the value to write (never more than WEVCAP over what was sent)
function W.Next(E, w, now, t1)
	local loc = math.floor(tonumber(E.s[tostring(w)]) or 0)
	local sent = whole((E.sent or {})[tostring(w)])
	if loc <= sent or now > t1 - 60 then
		return nil
	end
	return math.min(loc, sent + B().WEVCAP)
end
-- web wevPayOut: pay one ended week from its final board, once (E.paid[key]). Returns the cash paid.
function W.PayOut(s, key, bd, me, nw, log)
	local Bz = B()
	local E = Bz.Evt(s)
	if E.paid[key] then
		return 0
	end
	local w = tonumber(key)
	local e = Bz.WEVK[(w * 5) % 6 + 1]
	local r, rs = W.Rank(bd, me)
	local mine = math.max(whole((E.sent or {})[key]), rs)
	local ok = bd.tot >= e.goal
	local rp, title = 0, nil
	if r > 0 and r <= 10 and mine > 0 then
		for _, R in ipairs(Bz.WEVR) do
			if r >= R.a and r <= R.b then
				rp = math.floor(math.min(Bz.WEVRCAP, math.max(R.min, nw * R.pct)) + 0.5)
				title = R.t .. " " .. R.n
			end
		end
	end
	local gp = (ok and mine > 0) and math.floor(math.min(Bz.WEVGB.cap, math.max(Bz.WEVGB.min, nw * Bz.WEVGB.pct)) + 0.5) or 0
	local pay = rp + gp
	E.paid[key] = true
	if pay > 0 then
		s.cash += pay
		table.insert(log, ("%s %s: %s%s. Reward %s"):format(e.i, e.n, rp > 0 and ("you finished #%d (%s)"):format(r, title) or "the world reached the goal", (ok and rp > 0) and " and the goal was reached" or "", money(pay)))
	elseif mine > 0 then
		table.insert(log, ("%s %s results: %s%s"):format(e.i, e.n, r > 0 and ("#" .. r) or "outside the top 10", ok and "" or ", goal missed"))
	end
	table.insert(E.log, 1, { w = w, k = e.k, rank = mine > 0 and r or 0, s = math.floor(math.max(mine, tonumber(E.s[key]) or 0)), pay = pay, ok = ok, tot = bd.tot, sh = 1 })
	while #E.log > 8 do
		table.remove(E.log)
	end
	return pay
end

-- ===== server =====
function W.Install(deps)
	local RS = game:GetService("ReplicatedStorage")
	local Http = game:GetService("HttpService")
	local Players = game:GetService("Players")
	local st = {}
	pcall(function()
		local DS = game:GetService("DataStoreService")
		st.auc = DS:GetDataStore("meridia_auc_v1")
		st.ods = function(w)
			return DS:GetOrderedDataStore("meridia_evt_v1", "w" .. w)
		end
	end)
	if not st.auc then
		return
	end
	local back = {}
	local function okNow(k)
		return not back[k] or os.clock() >= back[k].till
	end
	local function fail(k)
		local n = back[k] and back[k].n + 1 or 1
		back[k] = { n = n, till = os.clock() + W.BACK[math.min(n, #W.BACK)] }
	end
	local function good(k)
		back[k] = nil
	end
	local function set(a, v)
		pcall(function()
			RS:SetAttribute(a, Http:JSONEncode(v))
		end)
	end
	local docs, live = {}, false -- [lot id] = doc as last read
	local function get(id)
		local ok, v = pcall(function()
			local o = Instance.new("DataStoreGetOptions")
			o.UseCache = false
			return st.auc:GetAsync("a" .. id, o)
		end)
		return ok, v
	end
	local function readLots()
		if not okNow("lots") then
			return
		end
		local Bz = B()
		local out = { wk = Bz.Wk(), lots = {} }
		for _, o in ipairs(Bz.Lots(out.wk)) do
			local ok, v = get(o.id)
			if not ok then
				return fail("lots")
			end
			docs[o.id] = W.Doc(v)
			out.lots[o.id] = docs[o.id] or false
		end
		good("lots")
		live = true
		Bz.ShOn = true
		set("AUCW", out)
	end
	local busy, lastBid = {}, {}
	-- the bid action (Bazaar.Act "bid" calls this once the shared store has answered)
	B().ShBid = function(s, ctx, i, amt)
		local player = ctx.player
		if not (live and player) then
			return nil
		end
		local uid = player.UserId
		if deps.joinOk and not deps.joinOk(player) then
			return false, "Online bidding opens a few seconds after you join"
		end
		if busy[uid] then
			return false, "Busy, try again in a moment"
		end
		if os.clock() - (lastBid[uid] or -1e9) < W.BIDGAP then
			return false, ("One bid every %d s"):format(W.BIDGAP)
		end
		local Bz = B()
		local now = os.time()
		local o = Bz.Lots(Bz.Wk(now))[whole(i)]
		local b, need, held = W.Take(s, o, amt, o and docs[o.id], now)
		if not b then
			return false, need
		end
		busy[uid] = true
		lastBid[uid] = os.clock()
		-- save the escrow first (so a crash can never leave a doc bid with the cash still in an older save)
		if not deps.save(player, s) then
			W.Undo(s, o, need, held)
			busy[uid] = nil
			return false, "Couldn't save your game, bid not placed"
		end
		local why
		local ok = pcall(function()
			st.auc:UpdateAsync("a" .. o.id, function(old)
				local nv, w = W.BidTx(old, b.amt, uid, player.Name, os.time(), Bz.WkEnd(o.wk))
				why = w
				return nv
			end)
		end)
		busy[uid] = nil
		if deps.states[player] ~= s then
			return false, "You left" -- the pend record is in the save; the next sweep settles it
		end
		if not ok then
			return true, ("🔨 Bid of %s sent on %s; confirming it (your cash is held until then)"):format(money(b.amt), o.n)
		end
		if why then
			W.Undo(s, o, need, held)
			return false, "Bid refused: " .. why
		end
		b.pend, b.old = nil, nil
		docs[o.id] = { hi = b.amt, u = uid, n = clean(player.Name, 20), at = os.time() }
		aucLog(Bz.Auc(s), ("Bid %s on %s"):format(money(b.amt), o.n), os.time())
		return true, ("🔨 You're the top bidder on %s with %s"):format(o.n, money(b.amt))
	end
	-- web aucSweep: settle every shared bid of one player (fresh reads for past weeks and pending bids)
	local function sweep(player, s)
		local A = type(s.auc) == "table" and s.auc or nil
		if not A or type(A.bids) ~= "table" or busy[player.UserId] then
			return
		end
		local now, log = os.time(), {}
		local wk = B().Wk(now)
		for id, b in pairs(A.bids) do
			if type(b) == "table" and b.sh and okNow("b" .. id) then
				local v
				if not b.pend and whole(b.wk) == wk and docs[id] ~= nil and now < B().WkEnd(wk) then
					v = docs[id]
				else
					local ok
					ok, v = get(id)
					if not ok then
						fail("b" .. id)
						continue
					end
					good("b" .. id)
				end
				W.Check(s, id, v, player.UserId, now, log)
			end
		end
		if #log > 0 then
			deps.save(player, s)
			deps.report(player, s, log)
		end
	end

	-- ===== event board =====
	local boards, fin, names = {}, {}, {}
	local function nameOf(uid)
		if names[uid] == nil then
			local ok, n = pcall(function()
				return Players:GetNameFromUserIdAsync(uid)
			end)
			names[uid] = ok and clean(n, 20) or ("Player " .. uid)
		end
		return names[uid]
	end
	local function readBoard(w)
		if not okNow("ev" .. w) then
			return nil
		end
		local ok, rows = pcall(function()
			local pages = st.ods(w):GetSortedAsync(false, 100)
			local out = {}
			while true do
				for _, e in ipairs(pages:GetCurrentPage()) do
					table.insert(out, { u = tonumber(e.key), s = e.value })
				end
				if pages.IsFinished or #out >= W.ROWS then
					break
				end
				pages:AdvanceToNextPageAsync()
			end
			return out
		end)
		if not ok then
			fail("ev" .. w)
			return nil
		end
		good("ev" .. w)
		for i, r in ipairs(rows) do
			if i <= 10 and r.u then
				r.n = nameOf(r.u)
			end
		end
		local bd = W.Sum(rows)
		bd.w, bd.at = w, os.time()
		return bd
	end
	-- Bazaar's evTick asks for the final board of an ended week (nil = not read yet: the reward waits)
	B().ShBoard = function(w)
		return fin[w]
	end
	local synced = {}
	local function evPlayer(player, s, now)
		local Bz = B()
		local c = Bz.EvCur(now)
		local E = type(s.evt) == "table" and Bz.Evt(s) or nil
		if not (c and E) then
			return
		end
		E.sent = type(E.sent) == "table" and E.sent or {}
		local key, uid = tostring(c.w), player.UserId
		local ods = st.ods(c.w)
		if not synced[uid .. ":" .. key] then
			-- web wevSync first pass: adopt a higher score written earlier (another device / a lost save)
			local ok, v = pcall(function()
				return ods:GetAsync(tostring(uid))
			end)
			if not ok then
				return
			end
			synced[uid .. ":" .. key] = true
			v = whole(v)
			if v > whole(E.sent[key]) then
				E.sent[key] = v
			end
			if v > (tonumber(E.s[key]) or 0) then
				E.s[key] = v
			end
		end
		local val = W.Next(E, c.w, now, c.t1)
		if not val or not okNow("es" .. uid) then
			return
		end
		local ok = pcall(function()
			ods:UpdateAsync(tostring(uid), function(old)
				return math.max(whole(old), val)
			end)
		end)
		if ok then
			good("es" .. uid)
			E.sent[key] = math.max(whole(E.sent[key]), val)
		else
			fail("es" .. uid)
		end
	end
	Players.PlayerRemoving:Connect(function(p)
		busy[p.UserId], lastBid[p.UserId] = nil, nil
		for k in pairs(synced) do
			if k:match("^" .. p.UserId .. ":") then
				synced[k] = nil
			end
		end
	end)
	task.spawn(function()
		local tB = -1e9
		while true do
			pcall(readLots)
			local Bz = B()
			local now = os.time()
			local wk = Bz.Wk(now)
			if os.clock() - tB >= 120 then
				tB = os.clock()
				local c = Bz.EvCur(now)
				if c then
					local bd = readBoard(c.w)
					if bd then
						boards[c.w] = bd
						Bz.ShEv = true
						set("EVTB", { w = c.w, top = bd.top, tot = bd.tot, n = bd.n, at = bd.at, rk = {} })
					end
				end
				-- final boards of the last 3 weeks, read once each after the week ended (+10 min)
				for pw = wk - 3, wk do
					if not fin[pw] and now >= (pw * 7 + 10) * 86400 + 600 then
						local bd = readBoard(pw)
						if bd then
							fin[pw] = bd
							Bz.ShEv = true
						end
					end
				end
			end
			for _, p in ipairs(Players:GetPlayers()) do
				local s = deps.states[p]
				if s and (deps.joinOk == nil or deps.joinOk(p)) then
					pcall(sweep, p, s)
					pcall(evPlayer, p, s, now)
					-- my rank on the live board (attribute per player: rank and score as the board saw them)
					local c = Bz.EvCur(now)
					local bd = c and boards[c.w]
					if bd then
						local r, sc = W.Rank(bd, p.UserId)
						p:SetAttribute("EVRK", r .. ":" .. sc)
					end
				end
			end
			task.wait(60)
		end
	end)
end

-- ===== client (Bazaar phone screens read these) =====
local function attr(a)
	local ok, v = pcall(function()
		return game:GetService("HttpService"):JSONDecode(game:GetService("ReplicatedStorage"):GetAttribute(a) or "null")
	end)
	return ok and v or nil
end
W.Attr = attr
return W
