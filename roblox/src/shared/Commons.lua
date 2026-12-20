-- Shared online world across every Roblox server (wave 7 part 2). Web systems (index.html):
--   rivals on the leaderboard (wrPubData / wrPublish / S.rivals rows in the leaderboard), launch countdown (LCFG, govRival, lnStart,
--   lnPub, lnTick, lnSpec, lnWarn), the war-funding board and player backer offers (world/wfund, wfund queue, wfPush, WPO, wpoSend,
--   wpoAnswer, wpoCheck), player alliances (PACFG, palliance, paInvite, paAccept, paEnd, paIntel, paDefend, PAG / wfAllied),
--   other players' air defence (adPub, adParse, adGovs, adPeer, adUse), the government chat (govChatDash, Roblox TextChatService),
--   shared terraforming (TF, tfApply, tfFund, world/terra) and Mars licences (MBLIC, mbLicGovs, mbLicFee, mbLicAsk, mbLicDecide,
--   mbLicSweep), player-decided research licences (RSQ, uranGov, uranIGov, rsApply, rsCancel, rsSweep, uranRule).
-- Stores (all pcall'd, throttled, retried with backoff; Studio without API access: everything shared is off and the solo rules stay):
--   MemoryStore sorted map "meridia_pdir_v1"   player directory: {u, n, c, r, ad, adc, mb, al, t, pk, pt, sy, sa} per player in government (TTL 3 days),
--                                              written at most once a minute per player (every 10 min unchanged), read every 60 s.
--   MemoryStore sorted map "meridia_wfund_v1"  war-funding board records {id, k, to, vs, amt, t} with NO sender (TTL 7 days), read 60 s.
--   DataStore "meridia_world_v1"               key "terra" {tot, top, feed, ids} (UpdateAsync, idempotent by id), key "rivals"
--                                              (written by the dev account's server only, web wrPublish), both read every 120 s.
--   DataStore "meridia_deals_v1"               key "d<UserId>": the deal inbox of a player {q = {entry}}: licence and permit requests,
--                                              backer offers and alliances addressed to that player.
--   MessagingService "meridia_cmn"             live pings: launch notices (k = "l") and "your deal inbox changed" (k = "d").
-- Save safety (same rules as Shared/Online.lua): a player's save is only ever changed by that player's own server. Escrow (licence fee,
--   offer money) is taken and the outgoing deal stored in the sender's save (s.dout) and SAVED before the deal is written to the other
--   player's inbox; the sender's server is the only one that inserts or removes its entries and refunds only after it has moved the
--   entry to a final state (UpdateAsync p -> x), so an entry can never be both refunded and paid. The receiver credits a payout once:
--   the id goes into s.dpaid in the same save as the cash, and only after that save is the entry marked paid (gp). Entries the sender
--   has settled are marked sd and removed once both flags are set.
local Shared = script.Parent
local function req(n)
	return require(Shared:WaitForChild(n))
end
local Data = req("GameData")

local CM = { KEY = "cmn", APP = { "world", "Online World", "0e7490", "🌐" } }
CM.DIR = { ttl = 3 * 86400, pub = 60, keep = 600, max = 200 }
CM.LCFG = { ms = 30 } -- web LCFG.ms (seconds here)
CM.PACFG = { max = 5, keys = 30 }
CM.DL = { wait = 3 * 86400, wpo = 6 * 86400, al = 7 * 86400, qmax = 30, out = 12, cap = 1e13 }
CM.MBLIC = { min = 1e12, gdp = 5 }
CM.RSQ = 5e6
CM.TFC = { feed = 12, top = 30, ids = 300 }
CM.WFB = { ttl = 7 * 86400, list = 60, seen = 300 }
CM.Back = { 5, 15, 60, 300 }
CM.KIND = { ml = "Mars licence", rp = "Research licence", wo = "Backer offer", al = "Alliance", cs = "Country sale" }
-- kinds whose accepted entry is settled by the receiver (credit / ownership) before it can be removed (gp)
CM.PAID = { ml = true, wo = true, cs = true }

local function clean(x, n)
	x = tostring(x or ""):gsub("[%c<>&\"]", "")
	return x:sub(1, n or 40)
end
CM.clean = clean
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
	local n = math.floor(tonumber(v) or 0)
	if n ~= n or n == math.huge or n == -math.huge then
		return 0
	end
	return n
end
local function isC(n)
	return type(n) == "string" and req("War").SCALE[n] ~= nil
end
local function gov(s)
	local p = s.pol
	return p and (p.r or -1) >= 1 and p.c or nil
end
CM.Gov = gov
local function S(s)
	s.dout = type(s.dout) == "table" and s.dout or {}
	s.dpaid = type(s.dpaid) == "table" and s.dpaid or {}
	s.pal = type(s.pal) == "table" and s.pal or {}
	return s
end
CM.S = S

-- ===== Player directory (web players/{uid} govC / govR / ad, onPublish) =====
-- web PCW.ad "Other player governments": how many cities a directory entry defends (PDIR nad, public count only)
function CM.AdN(ad)
	local n = 0
	for _, v in pairs(type(ad) == "table" and ad or {}) do
		if (tonumber(v) or 0) > 0 then
			n += 1
		end
	end
	return n > 0 and n or nil
end
-- web adPub: batteries over up to 59 cities + the charge count
function CM.AdPub(s)
	local m = s.pol and s.pol.mil
	local ad = m and type(m.ad) == "table" and m.ad or {}
	local o, n = {}, 0
	for id, b in pairs(ad) do
		local ci = tonumber(id)
		if ci and Data.Cities[ci] and type(b) == "table" and (tonumber(b.pat) or 0) > 0 and n < 59 then
			o[tostring(ci)] = math.min(10, math.floor(b.pat))
			n += 1
		end
	end
	return n > 0 and o or nil, math.floor(tonumber(m and m.adc) or 0)
end
-- the entry this server publishes for a player (from the save and the server's Player only)
function CM.DirEntry(s, uid, name, now, dev)
	local c = gov(s)
	if not c then
		return nil
	end
	local ad, adc = CM.AdPub(s)
	local al = {}
	for _, a in pairs(type(s.pal) == "table" and s.pal or {}) do
		if type(a) == "table" and isC(a.c) and #al < CM.PACFG.max then
			table.insert(al, a.c)
		end
	end
	local mb = type(s.mb) == "table" and s.mb.crew and type(s.mb.b) == "table" and #s.mb.b > 0 and 1 or nil
	-- w = net worth in $K and s = time in office for the cabinet seat rules (Shared/Cabinet.lua, web players/{uid} nw / govS)
	local w = CM.nwOf and math.floor((tonumber(CM.nwOf(s)) or 0) / 1000) or nil
	-- pk/pt: the dev's parked God's Scythe (web scyPub pk) so strikes on that country are blocked on every server (Deep.ScyGuard);
	-- published only for the server-verified dev account (web scyPub runs only under scyDev), never from another save's s.scy
	local z = dev == true and type(s.scy) == "table" and s.scy
	local pk = z and z.on == true and type(z.pk) == "string" and (tonumber(z.till) or 0) > now and z.pk or nil
	return { u = uid, n = clean(name, 20), c = c, r = s.pol.r, ad = ad, adc = ad and adc or nil, mb = mb, al = #al > 0 and al or nil, w = w, s = tonumber(s.pol.since) or 0, t = now, pk = pk, pt = pk and z.till or nil, sy = z and z.on == true and (tonumber(z.till) or 0) > now and math.floor(z.till) or nil, sa = (tonumber(s.sats) or 0) >= 1 and math.floor(s.sats) or nil }
end
function CM.DirValid(e, now)
	return type(e) == "table" and type(e.u) == "number" and isC(e.c) and type(e.r) == "number" and type(e.t) == "number" and now - e.t < CM.DIR.ttl
end
-- web uranGov / govRival / wpoGovs: the player who governs country c (highest office, most recent), not me
function CM.GovOf(dir, c, me)
	local b
	for _, e in pairs(dir or {}) do
		if e.c == c and e.u ~= me and (not b or e.r > b.r or (e.r == b.r and e.t > b.t)) then
			b = e
		end
	end
	return b
end
-- web PAG: allied pairs of player governments, from every directory entry
function CM.Pag(dir)
	local o = {}
	local WF = req("WarFund")
	for _, e in pairs(dir or {}) do
		for _, c in ipairs(type(e.al) == "table" and e.al or {}) do
			if isC(c) and c ~= e.c then
				o[WF.Pair(e.c, c)] = true
			end
		end
	end
	return o
end
-- web adPeer(k, c): another player government's Patriot batteries over the target city roll against your strike (dev strikes are never
-- stopped). Returns the directory entry of the government that shot it down, or nil.
function CM.Peer(dir, k, ci, me, dev, rnd)
	if dev then
		return nil
	end
	local AD = req("Army").AD
	local y = AD.s.pat
	if not (y and y.k[k]) then
		return nil
	end
	for _, e in pairs(dir or {}) do
		local lv = e.u ~= me and type(e.ad) == "table" and tonumber(e.ad[tostring(ci)]) or 0
		if lv > 0 and (tonumber(e.adc) or 0) >= 1 then
			local q = (1 - y.p) ^ math.min(AD.max, lv)
			return ((rnd or math.random()) < 1 - q) and e or nil
		end
	end
	return nil
end
-- web adUse: our batteries stopped another player's strike (shared feed record with pd = my UserId): one charge, once per strike
function CM.AdUse(s, recs, me)
	local m = s.pol and s.pol.mil
	if not m then
		return 0
	end
	s.adu = type(s.adu) == "table" and s.adu or {}
	local n = 0
	for _, r in ipairs(recs or {}) do
		if type(r) == "table" and r.pd == me and r.i == 1 and type(r.id) == "string" and not s.adu[r.id] then
			s.adu[r.id] = r.t or 0
			if (m.adc or 0) > 0 then
				m.adc -= 1
				m.ads = m.ads or { n = 0, h = 0 }
				m.ads.n += 1
				m.ads.h += 1
				n += 1
			end
		end
	end
	local ids = {}
	for id, t in pairs(s.adu) do
		table.insert(ids, { id, tonumber(t) or 0 })
	end
	if #ids > 300 then
		table.sort(ids, function(a, b)
			return a[2] > b[2]
		end)
		for i = 301, #ids do
			s.adu[ids[i][1]] = nil
		end
	end
	return n
end

-- ===== Launch countdown (web LCFG, lnStart, lnTick) =====
-- A strike (or barrage) on a country another player governs waits LCFG.ms; their leader is warned. Dev strikes skip it (web wpnFast).
function CM.LnStart(s, k, ci, n, r, now)
	local c = Data.Cities[ci]
	local W = req("Army").W[k]
	if not (c and W) then
		return false, "Pick a target"
	end
	s.launch = type(s.launch) == "table" and s.launch or {}
	for _, x in ipairs(s.launch) do
		if x.city == ci and x.k == k and x.n == n then
			return false, ("A launch at %s is already counting down"):format(c.name)
		end
	end
	if #s.launch >= 6 then
		return false, "Too many launches counting down"
	end
	local x = { k = k, city = ci, n = n, at = now + CM.LCFG.ms, pub = 0 }
	table.insert(s.launch, x)
	return true, ("%s Launch sequence: %s%s at %s in %ds%s"):format(W.i, n > 1 and (n .. " × ") or "", W.n, c.name, CM.LCFG.ms, r and (" · " .. r.n .. " has been warned") or ""), x
end
function CM.LnDue(s, now)
	local due = {}
	if type(s.launch) ~= "table" then
		return due
	end
	for i = #s.launch, 1, -1 do
		local x = s.launch[i]
		if type(x) ~= "table" or (tonumber(x.at) or 0) <= now then
			table.remove(s.launch, i)
			if type(x) == "table" then
				table.insert(due, 1, x)
			end
		end
	end
	return due
end
-- Army.PreFire hook: (s, k, ci, dev, now, n, go, countOnly) -> waitMessage | nil, peerEntry | nil
CM.dir = {}
function CM.PreFire(s, k, ci, dev, now, n, go, countOnly)
	local c = Data.Cities[ci]
	if not c then
		return nil
	end
	if not go and not dev then
		local r = CM.GovOf(CM.dir, c.country, CM.uidOf and CM.uidOf(s))
		if r then
			local ok, msg = CM.LnStart(s, k, ci, n or 1, r, now)
			return ok and msg or (msg or "Launch refused"), nil
		end
	end
	if countOnly then
		return nil
	end
	return nil, CM.Peer(CM.dir, k, ci, CM.uidOf and CM.uidOf(s), dev)
end

-- ===== Deals: licence/permit requests, backer offers, alliances (one inbox per receiver) =====
local function due(e, now)
	local w = e.k == "wo" and CM.DL.wpo or e.k == "al" and CM.DL.al or CM.DL.wait
	return now - (tonumber(e.at) or 0) > w
end
CM.Due = due
local function outN(s, k)
	local n = 0
	for _, r in pairs(s.dout) do
		if not k or r.k == k then
			n += 1
		end
	end
	return n
end
-- sender side, first step: validate, hold the escrow and keep the record in the save. The caller saves (and undoes on failure).
function CM.Make(s, ctx, k, to, tn, amt, c, d)
	S(s)
	to = tonumber(to)
	amt = whole(amt)
	if not CM.KIND[k] or not to or to <= 0 or to >= 2 ^ 53 or to ~= math.floor(to) or to == ctx.uid then
		return nil, "Pick a player"
	end
	if outN(s) >= CM.DL.out then
		return nil, "Too many requests waiting"
	end
	if amt < 0 or amt > CM.DL.cap then
		return nil, "Bad amount"
	end
	if (s.cash or 0) < amt then
		return nil, "Not enough cash: need " .. money(amt)
	end
	for _, r in pairs(s.dout) do
		if r.to == to and r.k == k and r.c == c and not r.done then
			return nil, "Already waiting for an answer"
		end
	end
	local id = ctx.id()
	local rec = { id = id, k = k, f = ctx.uid, fn = clean(ctx.name, 20), to = to, tn = clean(tn, 20), amt = amt, c = clean(c), d = d, at = ctx.now, w = 0 }
	s.cash -= amt
	s.dout[id] = rec
	return rec
end
function CM.Undo(s, rec)
	if s.dout[rec.id] == rec then
		s.dout[rec.id] = nil
		s.cash += rec.amt
	end
end
-- the inbox entry for a record (what the receiver sees)
function CM.Entry(rec)
	return { id = rec.id, k = rec.k, f = rec.f, fn = rec.fn, to = rec.to, amt = rec.amt, c = rec.c, d = rec.d, at = rec.at, st = "p" }
end
local function find(box, id)
	for i, e in ipairs(type(box) == "table" and type(box.q) == "table" and box.q or {}) do
		if type(e) == "table" and e.id == id then
			return e, i
		end
	end
end
CM.Find = find
-- sender pass transform on the receiver's box. Returns newBox|nil (nil = no change), snapshot entry|nil, outcome
--   outcomes: "sent" (inserted), "full", "wait", "y" (accepted), "n" (declined/expired: refund or AI), "gone" (missing after send), "drop" (settled)
function CM.SPass(old, rec, now)
	local box = type(old) == "table" and old or {}
	box.q = type(box.q) == "table" and box.q or {}
	local e, i = find(box, rec.id)
	if rec.done then
		-- settled and saved: remove the entry (paid kinds wait for the receiver's gp; the receiver removes it then)
		if not e then
			return nil, nil, "drop"
		end
		if e.st == "y" and CM.PAID[e.k] and not e.gp then
			if e.sd then
				return nil, e, "wait"
			end
			e.sd = 1
			return box, e, "wait"
		end
		table.remove(box.q, i)
		return box, e, "drop"
	end
	if not e then
		if rec.w == 1 then
			return nil, nil, "gone"
		end
		if due(rec, now) then
			return nil, nil, "n"
		end
		if #box.q >= CM.DL.qmax then
			return nil, nil, "full"
		end
		e = CM.Entry(rec)
		table.insert(box.q, e)
		return box, e, "sent"
	end
	if e.st == "p" then
		if due(e, now) then
			e.st = "x"
			return box, e, "n"
		end
		return nil, e, "wait"
	elseif e.st == "y" then
		return nil, e, "y"
	elseif e.st == "e" then
		return nil, e, "gone"
	end
	return nil, e, "n"
end
-- apply a sender outcome to the save (after the box change committed). Returns true when the save changed.
function CM.SApply(s, rec, out, e, now, log, dev)
	S(s)
	if out == "sent" then
		rec.w = 1
		return false
	elseif out == "drop" then
		s.dout[rec.id] = nil
		return true
	elseif out == "y" then
		if rec.k == "al" then
			if not s.pal[rec.id] then
				s.pal[rec.id] = { u = rec.to, n = rec.tn, c = e and isC(e.bc) and e.bc or "?", net = e and e.ib }
				table.insert(log, ("🛡 Allied with %s (%s)"):format(rec.tn, s.pal[rec.id].c))
			elseif e and isC(e.bc) then
				s.pal[rec.id].c, s.pal[rec.id].net = e.bc, e.ib
			end
			rec.w = 1
			return false
		end
		rec.done = true
		if rec.k == "ml" then
			local Mars = req("Mars")
			local m = Mars.S(s)
			m.lic = { c = rec.c, st = "ok", at = now }
			m.crew = m.crew or { at = now, lic = 1 }
			table.insert(log, ("📜 %s granted your Mars licence: you can build on Mars now"):format(rec.c))
		elseif rec.k == "rp" then
			s.gov = s.gov or {}
			local g = s.gov[rec.c] or {}
			s.gov[rec.c] = g
			g.rPermit, g.rReq = true, nil
			table.insert(log, ("Politics: %s of %s approved your research licence"):format(rec.tn, rec.c))
		elseif rec.k == "wo" then
			table.insert(log, ("Politics: The government of %s took your %s"):format(rec.c, money(rec.amt)))
		elseif rec.k == "cs" then
			-- web tkSweep: the buyer paid; the country leaves my save and I get the price (once: rec.done is set in the same save)
			local p = CM.TkP(rec)
			local own = CM.TkOwn(s)
			own[rec.c] = nil
			s.cash += p
			table.insert(log, ("Politics: %s bought %s from you for %s"):format(rec.tn, rec.c, money(p)))
		end
		return true
	elseif out == "n" or out == "gone" then
		if rec.k == "al" then
			s.dout[rec.id] = nil
			if s.pal[rec.id] then
				table.insert(log, ("Alliance with %s ended"):format(s.pal[rec.id].c or rec.tn))
				s.pal[rec.id] = nil
			end
			return true
		end
		rec.done = true
		local exp = e == nil or e.st == "x"
		if rec.k == "rp" then
			-- web rsSweep: refused = refund; not answered in time = the AI government decides with the fee already paid (rsAiDecide)
			s.gov = s.gov or {}
			local g = s.gov[rec.c] or {}
			s.gov[rec.c] = g
			g.rReq = nil
			if exp and (dev or math.random() < req("Gov").AiOdds(s, rec.c)) then
				g.rPermit = true
				table.insert(log, ("Politics: %s grants you an advanced research licence"):format(rec.c))
				return true
			end
			if exp then
				g.rDen = now + req("Gov").CD
			end
		elseif rec.k == "cs" then
			local o = CM.TkOwn(s)[rec.c]
			if type(o) == "table" and o.hold == rec.id then
				o.hold = nil
			end
		elseif rec.k == "ml" then
			local m = type(s.mb) == "table" and s.mb
			if m and type(m.lic) == "table" and m.lic.st == "p" and m.lic.id == rec.id then
				m.lic = nil
			end
		end
		s.cash += rec.amt
		if rec.k == "cs" then
			table.insert(log, ("Politics: %s %s your offer for %s"):format(rec.tn, exp and "did not answer" or "declined", rec.c))
			return true
		end
		table.insert(log, ("%s %s by %s: %s refunded"):format(CM.KIND[rec.k], exp and "not answered" or "refused", rec.c ~= "" and rec.c or rec.tn, money(rec.amt)))
		return true
	end
	return false
end
-- receiver decides (transform on my own box). Returns newBox|nil, entry snapshot, why|nil
function CM.Decide(old, id, me, yes, now, myC, myName, net, price)
	local box = type(old) == "table" and old or {}
	local e = find(box, id)
	if not e or e.to ~= me then
		return nil, nil, "That request has expired"
	end
	if e.st ~= "p" then
		return nil, e, e.st == "y" and "Already accepted" or "That request has expired"
	end
	-- the sender refunds itself once the wait is over: never accept near that point (web mbLicDecide)
	if yes and due({ k = e.k, at = (tonumber(e.at) or 0) - 3600 }, now) then
		return nil, e, "This request is too old: the sender has been refunded. They can ask again"
	end
	if yes and e.k == "cs" and CM.TkP(e) ~= price then
		return nil, e, "That offer changed"
	end
	if yes and e.k ~= "al" and e.k ~= "cs" and myC ~= e.c then
		return nil, e, "Only the government of " .. tostring(e.c) .. " can answer"
	end
	e.st = yes and "y" or "n"
	if e.k == "al" and yes then
		e.bc, e.bn, e.ib = myC, clean(myName, 20), net
	end
	return box, e, nil
end
-- receiver credit for an accepted paid entry (Mars licence fee, backer offer). Idempotent through s.dpaid.
function CM.Credit(s, e, now, log)
	S(s)
	if s.dpaid[e.id] or not CM.PAID[e.k] or e.st ~= "y" then
		return false
	end
	if e.k == "cs" then
		-- buyer: the price was taken and saved (s.csb) before the entry was accepted; the country is granted once with the held price
		s.dpaid[e.id] = now
		local h = type(s.csb) == "table" and s.csb[e.id]
		if not h then
			warn("Commons: accepted country sale with nothing held", e.id)
			return true
		end
		s.csb[e.id] = nil
		CM.TkOwn(s)[h.c] = { since = now, buy = h.p }
		table.insert(log, ("Politics: You bought %s from %s for %s"):format(h.c, clean(e.fn, 20), money(h.p)))
		pcall(function()
			req("Pulse").Ann(s, h.c, "transfer", nil, now) -- web govAnn(o.c, "transfer")
		end)
		return true
	end
	local amt = math.max(0, math.min(CM.DL.cap, whole(e.amt)))
	s.dpaid[e.id] = now
	s.cash += amt
	if e.k == "wo" then
		s.earned = (s.earned or 0) + amt
		local d = type(e.d) == "table" and e.d or {}
		if isC(e.c) and isC(d.vs) and e.c ~= d.vs then
			local WF = req("WarFund")
			if not WF.AtWar(s, e.c, d.vs) then
				WF.Apply(s, { k = "e", to = e.c, vs = d.vs, amt = amt }, false, false, log)
				CM.WfQueue(s, { k = "e", to = e.c, vs = d.vs, amt = amt }, now)
			end
		end
		table.insert(log, ("Politics: Took %s from a player government against %s"):format(money(amt), tostring(d.vs)))
	else
		table.insert(log, ("📜 Mars licence fee received: %s"):format(money(amt)))
	end
	return true
end
-- receiver pass transform on my own box: mark paid entries (gp) whose credit is saved, remove settled ones and ended alliances.
-- saved = ids whose s.dpaid entry is known to be in the saved game. Returns newBox|nil, list of entries to credit, list of ended alliance ids
function CM.RPass(old, me, s, saved, now)
	local box = type(old) == "table" and old or nil
	if not box or type(box.q) ~= "table" then
		return nil, {}, {}
	end
	local credit, ended, changed, keep = {}, {}, false, {}
	for _, e in ipairs(box.q) do
		local drop = false
		if type(e) ~= "table" or e.to ~= me then
			drop = true
		elseif e.st == "e" then
			table.insert(ended, e.id)
			drop = true
		elseif e.st == "y" and CM.PAID[e.k] then
			if not s.dpaid[e.id] then
				table.insert(credit, e)
			elseif saved[e.id] and not e.gp then
				e.gp = 1
				changed = true
			end
			if e.gp and e.sd then
				drop = true
			end
		elseif e.st == "p" and now - (tonumber(e.at) or 0) > 30 * 86400 then
			drop = true -- abandoned for a month (the sender never came back): nothing was paid
		end
		if drop then
			changed = true
		else
			table.insert(keep, e)
		end
	end
	if changed then
		box.q = keep
		return box, credit, ended
	end
	return nil, credit, ended
end
-- receiver: alliance on/ended from my own inbox
function CM.RAlly(s, box, me, log)
	S(s)
	local on = {}
	for _, e in ipairs(type(box) == "table" and type(box.q) == "table" and box.q or {}) do
		if type(e) == "table" and e.k == "al" and e.st == "y" and e.to == me then
			on[e.id] = true
			local a = s.pal[e.id]
			if not a then
				s.pal[e.id] = { u = e.f, n = clean(e.fn, 20), c = isC(e.c) and e.c or "?", net = type(e.d) == "table" and e.d.ia or nil, inb = 1 }
			else
				a.c, a.net = isC(e.c) and e.c or a.c, type(e.d) == "table" and e.d.ia or a.net
			end
		end
	end
	for id, a in pairs(s.pal) do
		if a.inb and not on[id] then
			s.pal[id] = nil
			table.insert(log, ("Alliance with %s ended"):format(a.c or a.n))
		end
	end
end
-- web paIntel: allied players' spy networks [{c, l, by}]
function CM.PaIntel(s)
	local o = {}
	for _, a in pairs(type(s.pal) == "table" and s.pal or {}) do
		for c, l in pairs(type(a.net) == "table" and a.net or {}) do
			l = math.floor(tonumber(l) or 0)
			if isC(c) and l > 0 then
				table.insert(o, { c = c, l = math.min(10, l), by = a.n or "Ally" })
			end
		end
	end
	return o
end
-- web paNet: my spy networks {country = level}, max PACFG.keys
function CM.PaNet(s)
	local o, n = {}, 0
	local net = type(s.intel) == "table" and type(s.intel.net) == "table" and s.intel.net or {}
	for c, l in pairs(net) do
		l = math.floor(tonumber(l) or 0)
		if isC(c) and l > 0 and n < CM.PACFG.keys then
			o[c] = math.min(10, l)
			n += 1
		end
	end
	return o
end
-- web paDefend (daily, from Diplomacy.Day): your army defends allied players' countries in local wars (level 3+), free of charge
function CM.PaDefend(s, ws, me, say)
	if not me or type(s.pal) ~= "table" or not next(s.pal) then
		return 0
	end
	local ok, str = pcall(function()
		return req("Army").Str(s)
	end)
	if not ok or not ((tonumber(str) or 0) > 0) then
		return 0
	end
	local n = 0
	for _, a in pairs(s.pal) do
		local c = a.c
		if isC(c) and c ~= me then
			for _, w in ipairs(ws) do
				if (w.l or 0) >= 3 and (w.a == c or w.b == c) and w.a ~= me and w.b ~= me and not w.inv and not (w.al and w.al[me]) then
					local sd = w.a == c and "a" or "b"
					local en = sd == "a" and w.b or w.a
					if en ~= me then
						w.al = w.al or {}
						w.al[me] = sd
						n += 1
						say(("🛡 Alliance: your troops defend %s against %s"):format(c, en))
					end
				end
			end
		end
	end
	return n
end
-- web mbLicFee: 5 × the country's GDP ($bn), at least $1T
function CM.MbLicFee(s, c)
	local g = 0
	pcall(function()
		g = tonumber(req("Diplomacy").S(s).gdp[c]) or 0
	end)
	return math.max(CM.MBLIC.min, math.floor(g * CM.MBLIC.gdp + 0.5) * 1e9)
end

-- ===== War-funding board (web world/wfund feed + the wfund queue; no sender id) =====
function CM.WfQueue(s, o, now)
	s.wfo = type(s.wfo) == "table" and s.wfo or {}
	if #s.wfo >= 20 then
		table.remove(s.wfo, 1)
	end
	local amt = math.min(CM.DL.cap, whole(o.amt))
	if amt <= 0 or not isC(o.to) or not isC(o.vs) then
		return false
	end
	table.insert(s.wfo, { k = o.k == "p" and "p" or "e", to = o.to, vs = o.vs, amt = amt, t = now, n = math.random(1, 1e9) })
	return true
end
function CM.WfValid(r, now)
	return type(r) == "table" and type(r.id) == "string" and (r.k == "e" or r.k == "p") and isC(r.to) and isC(r.vs) and r.to ~= r.vs
		and type(r.amt) == "number" and r.amt > 0 and r.amt <= CM.DL.cap and type(r.t) == "number" and now - r.t < CM.WFB.ttl
end
-- apply other players' records to my world once (web: the master world applies wfund docs; here each world does). Records sent before
-- this save first saw the board are skipped (s.wfj), and my own records are already applied (s.wfmine).
function CM.WfIn(s, recs, now, log)
	s.wfs = type(s.wfs) == "table" and s.wfs or {}
	s.wfj = tonumber(s.wfj) or now
	local WF = req("WarFund")
	local n = 0
	for _, r in ipairs(recs or {}) do
		if CM.WfValid(r, now) and not s.wfs[r.id] and r.t >= s.wfj then
			s.wfs[r.id] = r.t
			if not (type(s.wfmine) == "table" and s.wfmine[r.id]) then
				if WF.AtWar(s, r.to, r.vs) and r.k == "e" then
					-- web: a gift whose rivalry is now a war still lands (wfApply k = e refused) - nothing to do in this world
				else
					WF.Apply(s, { k = r.k, to = r.to, vs = r.vs, amt = r.amt }, true, true, log)
				end
				n += 1
			end
		end
	end
	local all = {}
	for id, t in pairs(s.wfs) do
		table.insert(all, { id, tonumber(t) or 0 })
	end
	if #all > CM.WFB.seen then
		table.sort(all, function(a, b)
			return a[2] > b[2]
		end)
		for i = CM.WFB.seen + 1, #all do
			s.wfs[all[i][1]] = nil
		end
	end
	return n
end
-- board totals by pair (display)
function CM.WfTot(recs, now)
	local o = {}
	for _, r in ipairs(recs or {}) do
		if CM.WfValid(r, now) then
			local k = req("WarFund").Pair(r.to, r.vs)
			o[k] = (o[k] or 0) + r.amt
		end
	end
	return o
end

-- ===== Shared terraforming (web tfApply on world/terra) =====
function CM.TfApply(doc, e)
	local d = type(doc) == "table" and doc or {}
	d.tot = math.min(1e15, math.max(0, tonumber(d.tot) or 0))
	d.top = type(d.top) == "table" and d.top or {}
	d.feed = type(d.feed) == "table" and d.feed or {}
	d.ids = type(d.ids) == "table" and d.ids or {}
	if table.find(d.ids, e.id) then
		return d, false
	end
	local amt = math.max(0, math.min(1e13, whole(e.amt)))
	local c = clean(e.c, 40)
	d.tot = math.min(1e15, d.tot + amt)
	d.top[c] = (tonumber(d.top[c]) or 0) + amt
	table.insert(d.feed, 1, { t = e.t, x = ("%s funded %s"):format(c, money(amt)) })
	while #d.feed > CM.TFC.feed do
		table.remove(d.feed)
	end
	table.insert(d.ids, e.id)
	while #d.ids > CM.TFC.ids do
		table.remove(d.ids, 1)
	end
	-- keep the 30 biggest funders
	local all = {}
	for k, v in pairs(d.top) do
		table.insert(all, { k, v })
	end
	if #all > CM.TFC.top then
		table.sort(all, function(a, b)
			return a[2] > b[2]
		end)
		for i = CM.TFC.top + 1, #all do
			d.top[all[i][1]] = nil
		end
	end
	return d, true
end
-- Mars.lua calls this from its tf action: queue my funding for the shared meter (web: terra/{id} doc)
function CM.TfQueue(s, c, amt, now)
	s.tfo = type(s.tfo) == "table" and s.tfo or {}
	if #s.tfo >= 20 then
		return false
	end
	table.insert(s.tfo, { c = clean(c, 40), amt = amt, t = now, n = math.random(1, 1e9) })
	return true
end

-- ===== Rivals on the shared leaderboard (web wrPubData; the dev save is the master world) =====
function CM.RivPub(s)
	local R = req("Retail")
	local o = {}
	for i, r in ipairs(R.Rivals(s)) do
		local cs = {}
		for _, id in ipairs(r.cities or {}) do
			if #cs < (R.RIVAL_MAXC or 40) and tonumber(id) then
				table.insert(cs, tonumber(id))
			end
		end
		table.insert(o, { i = i, nw = math.floor(math.max(-1e15, math.min(1e15, tonumber(r.nw) or 0))), c = #cs, cs = cs })
	end
	return o
end
-- leaderboard rows: players (LB) + AI rivals (world rivals, else my own), sorted by net worth
function CM.Board(lb, wriv, s)
	local R = req("Retail")
	local o = {}
	for _, e in ipairs(lb or {}) do
		table.insert(o, { n = tostring(e.n), v = tonumber(e.v) or 0, u = e.u })
	end
	local list = type(wriv) == "table" and #wriv > 0 and wriv or (s and CM.RivPub(s)) or {}
	for _, r in ipairs(list) do
		local d = R.RIVALS[tonumber(r.i) or 0]
		if d then
			table.insert(o, { n = d.n, v = tonumber(r.nw) or 0, ai = true, c = r.c })
		end
	end
	table.sort(o, function(a, b)
		return a.v > b.v
	end)
	return o
end

-- ===== Country sales (web TKCFG, tkOwn, tkPrice, tkBuy, tkSellAi, tkOffer, tkAccept, tkDecline, tkSweep) =====
-- s.pol.own[country] = {since, buy, hold = deal id while a player offer waits}. Owned countries are kept apart from the sphere (s.pol.ctrl).
-- A player sale is a "cs" deal in the buyer's inbox (amt 0: the seller holds the country, not money). The buyer's price is taken and
-- SAVED in s.csb[id] before the entry is accepted (UpdateAsync p -> y); the entry's final state alone decides ownership or refund
-- (only the buyer's server can set y, and an unclear accept is settled by an atomic p -> n before refunding). The seller is paid
-- once (rec.done in the same save), the buyer gets the country once (s.dpaid), the entry is removed after both.
CM.TK = { min = 1e12, perBn = 1e10, step = 0.25, ai = 0.6, maxP = 1e15, mul = { 0.5, 1, 2, 4 } }
function CM.TkOwn(s)
	s.pol = type(s.pol) == "table" and s.pol or {}
	s.pol.own = type(s.pol.own) == "table" and s.pol.own or {}
	return s.pol.own
end
-- the agreed price of a cs record / entry (stored by the seller's server, clamped)
function CM.TkP(r)
	return math.clamp(whole(type(r.d) == "table" and r.d.p or 0), 0, CM.TK.maxP)
end
-- web tkPrice(n): $1T + GDP($bn) x $10B x (0.75 + approval/200), x (1 + 25% per country already owned)
function CM.TkPrice(s, n)
	local d = type(s.dip) == "table" and type(s.dip.gdp) == "table" and s.dip.gdp or {}
	local g = tonumber(d[n]) or 0
	if g <= 0 then
		g = req("Diplomacy").Base(n)
	end
	local gv = type(s.gov) == "table" and s.gov[n]
	local a = gv and tonumber(gv.appr) or 50
	local k = 0
	for _ in pairs(type(s.pol) == "table" and type(s.pol.own) == "table" and s.pol.own or {}) do
		k += 1
	end
	return math.floor((CM.TK.min + g * CM.TK.perBn * (0.75 + a / 200)) * (1 + CM.TK.step * k) + 0.5)
end
-- web tkBuy (Leader only, never a country you are at war with or occupy)
function CM.TkWhy(s, n)
	local p = s.pol
	if not (p and p.r == #req("Office").O) then
		return "Only a country's Leader can take over another country"
	end
	if not isC(n) or n == p.c or CM.TkOwn(s)[n] then
		return "Pick a country"
	end
	if CM.CsbOn(s, n) then
		return ("Your purchase of %s from a player is still going through"):format(n)
	end
	local m = type(p.mil) == "table" and p.mil or {}
	if (type(m.wars) == "table" and m.wars[n]) or (type(m.occ) == "table" and m.occ[n]) then
		return ("You are at war with %s: no takeover deals"):format(n)
	end
	return nil
end
-- a held player purchase (s.csb) of country n: no AI buy or second purchase while it settles (one country, paid once)
function CM.CsbOn(s, n)
	for _, h in pairs(type(s.csb) == "table" and s.csb or {}) do
		if type(h) == "table" and h.c == n then
			return true
		end
	end
	return false
end
function CM.TkBuy(s, n, now, log)
	local why = CM.TkWhy(s, n)
	if why then
		return false, why
	end
	local c = CM.TkPrice(s, n)
	if (s.cash or 0) < c then
		return false, ("Taking over %s costs %s"):format(n, money(c))
	end
	s.cash -= c
	CM.TkOwn(s)[n] = { since = now, buy = c }
	if type(s.dip) == "table" and type(s.dip.ruler) == "table" then
		s.dip.ruler[n] = nil
	end
	table.insert(log, ("Politics: You bought %s for %s"):format(n, money(c)))
	pcall(function()
		req("Pulse").Ann(s, n, "buy", nil, now) -- web govAnn(n, "buy")
	end)
	return true, ("🏛 %s is now yours (%s)"):format(n, money(c))
end
function CM.TkSellAi(s, n, log)
	local o = CM.TkOwn(s)[n]
	if type(o) ~= "table" then
		return false, "You don't own " .. tostring(n)
	end
	if o.hold then
		return false, "Cancel the player offer first"
	end
	local v = math.floor(math.min(CM.TkPrice(s, n), tonumber(o.buy) or math.huge) * CM.TK.ai + 0.5) -- capped at the price paid: no buy-big-then-stack profit loop
	s.cash += v
	CM.TkOwn(s)[n] = nil
	table.insert(log, ("Politics: You sold %s to the AI for %s"):format(n, money(v)))
	return true, ("%s sold to the AI for %s"):format(n, money(v))
end
-- buyer: settle a held price whose accept is unclear. fin = the entry's final state (after an atomic p -> n): "y" grants, else refund.
function CM.TkSettle(s, id, fin, now, log)
	local h = type(s.csb) == "table" and s.csb[id]
	if not h or s.dpaid[id] then
		return false
	end
	if fin == "y" then
		return CM.Credit(s, { id = id, k = "cs", st = "y", fn = h.fn }, now, log)
	end
	s.csb[id] = nil
	s.cash += h.p
	table.insert(log, ("Politics: Purchase of %s not completed: %s refunded"):format(h.c, money(h.p)))
	return true
end

-- ===== Player actions (handlers.more key "cmn"). Server functions CM.srv are set by CM.Install; nil in Studio without API access =====
CM.busy = {}
local OFF = "The online world is unavailable right now"
function CM.Act(s, ctx, a, x, y, z)
	S(s)
	local srv = CM.srv
	if a == "lnabort" then
		-- cancel a launch still counting down (nothing was used)
		local i = tonumber(x)
		if type(s.launch) == "table" and i and s.launch[i] then
			table.remove(s.launch, i)
			return true, "Launch cancelled"
		end
		return false, "Nothing to cancel"
	end
	if a == "gaseen" then
		-- web gaShow Close: S.gaSeen keeps the last 50 closed announcement ids (Shared/Pulse.lua client)
		local id = type(x) == "string" and #x <= 60 and clean(x, 60) or nil
		if not id then
			return false
		end
		s.gaSeen = type(s.gaSeen) == "table" and s.gaSeen or {}
		if not table.find(s.gaSeen, id) then
			table.insert(s.gaSeen, id)
			while #s.gaSeen > 50 do
				table.remove(s.gaSeen, 1)
			end
		end
		return true
	end
	if a == "tkbuy" or a == "tkai" then
		-- buying from / selling to the AI needs nothing shared (works in Studio too)
		local log = {}
		local ok, msg
		if a == "tkbuy" then
			ok, msg = CM.TkBuy(s, tostring(x), ctx.now, log)
		else
			ok, msg = CM.TkSellAi(s, tostring(x), log)
		end
		if #log > 0 and CM.report and ctx.player then
			CM.report(ctx.player, s, log)
		end
		return ok, msg
	end
	if not srv then
		return false, OFF
	end
	local uid = ctx.player and ctx.player.UserId
	if not uid or CM.busy[uid] then
		return false, "Busy, try again in a moment"
	end
	CM.busy[uid] = true
	local r = table.pack(pcall(CM._act, s, ctx, srv, uid, a, x, y, z))
	CM.busy[uid] = nil
	if not r[1] then
		warn("Commons:", r[2])
		return false, "Something went wrong"
	end
	return table.unpack(r, 2, r.n)
end
-- send a new deal: hold the escrow, save, then deliver (the 60 s pass retries a failed delivery)
local function send(s, ctx, srv, uid, k, to, tn, amt, c, d, okMsg)
	local rec, why = CM.Make(s, { uid = uid, name = ctx.player.Name, now = ctx.now, id = srv.id }, k, to, tn, amt, c, d)
	if not rec then
		return false, why
	end
	local own = k == "cs" and CM.TkOwn(s)[c]
	if own then
		own.hold = rec.id -- saved with the offer: no AI sale or second offer while it waits
	end
	if not srv.save(ctx.player, s) then
		CM.Undo(s, rec)
		if own then
			own.hold = nil
		end
		return false, "Couldn't send, nothing was taken (your game couldn't be saved). Try again in a moment"
	end
	if k == "ml" then
		local m = req("Mars").S(s)
		m.lic = { c = c, fee = amt, st = "p", at = ctx.now, id = rec.id }
	elseif k == "rp" then
		s.gov = s.gov or {}
		s.gov[c] = s.gov[c] or {}
		s.gov[c].rReq = { at = ctx.now, by = to, name = rec.tn, id = rec.id }
	end
	srv.spass(ctx.player, s, rec)
	return true, okMsg
end
CM.Send = send
function CM._act(s, ctx, srv, uid, a, x, y, z)
	local me = gov(s)
	if a == "ally" then
		-- web paInvite: only players in government, at most 5 alliances and offers
		if not me then
			return false, "Only players in government can form alliances"
		end
		local n = 0
		for _ in pairs(s.pal) do
			n += 1
		end
		if n + outN(s, "al") >= CM.PACFG.max then
			return false, ("At most %d alliances and offers"):format(CM.PACFG.max)
		end
		local e = CM.dir[tonumber(x) or 0]
		if not e or e.c == me then
			return false, "That player is no longer in government"
		end
		for _, al in pairs(s.pal) do
			if al.u == e.u then
				return false, "Already allied"
			end
		end
		return send(s, ctx, srv, uid, "al", e.u, e.n, 0, me, { ia = CM.PaNet(s) }, ("🛡 Alliance offer sent to %s"):format(e.n))
	elseif a == "allyend" then
		local id = tostring(x)
		local rec, al = s.dout[id], s.pal[id]
		if not rec and not al then
			return false, "No such alliance"
		end
		local boxOf = rec and rec.to or uid
		local ok = srv.dupd(boxOf, function(old)
			local e = find(old, id)
			if not e then
				return nil
			end
			e.st = "e"
			return old
		end)
		if not ok then
			return false, OFF
		end
		s.pal[id] = nil
		if rec then
			s.dout[id] = nil
		end
		srv.ping(rec and rec.to or (al and al.u))
		return true, "Alliance ended"
	elseif a == "mblic" then
		-- web mbLicAsk: a company (not a government) asks a player government with a Mars base
		if me then
			return false, "Governments build with a crew ship, not a licence"
		end
		local m = req("Mars").S(s)
		if m.lic and (m.lic.st == "ok" or m.lic.st == "p") then
			return false, m.lic.st == "ok" and "You already hold a Mars licence" or "Your licence request is waiting for an answer"
		end
		local e
		for _, d in pairs(CM.dir) do
			if d.c == x and d.mb and d.u ~= uid then
				e = d
			end
		end
		if not e then
			return false, "That government has no Mars base online"
		end
		local fee = CM.MbLicFee(s, x)
		return send(s, ctx, srv, uid, "ml", e.u, e.n, fee, x, nil, ("📜 Mars licence request sent to %s"):format(x))
	elseif a == "tkoff" then
		-- web tkOffer: offer an owned country to another player at a multiple of today's price
		local n = tostring(x)
		local o = CM.TkOwn(s)[n]
		if type(o) ~= "table" then
			return false, "You don't own " .. n
		end
		if o.hold then
			return false, "You already have an offer out for " .. n
		end
		local m = CM.TK.mul[tonumber(z) or 0]
		local to = tonumber(y)
		if not m or not to then
			return false, "Pick a buyer"
		end
		local tn
		local e = CM.dir[to]
		if e then
			tn = e.n
		else
			for _, pl in ipairs(game:GetService("Players"):GetPlayers()) do
				if pl.UserId == to then
					tn = pl.Name
				end
			end
		end
		if not tn then
			return false, "Pick a buyer"
		end
		local price = math.min(CM.TK.maxP, math.floor(CM.TkPrice(s, n) * m + 0.5))
		return send(s, ctx, srv, uid, "cs", to, tn, 0, n, { p = price }, ("Offer sent: %s to %s for %s"):format(n, tn, money(price)))
	elseif a == "decide" and y == true and type(CM.inbox[uid]) == "table" and CM.TkFind(CM.inbox[uid], tostring(x)) then
		-- web tkAccept: hold and save the price first, then accept atomically; an unclear answer is settled by the next round
		local ie = CM.TkFind(CM.inbox[uid], tostring(x))
		local n, price = ie.c, whole(ie.p)
		if not isC(n) or n == (s.pol and s.pol.c) or CM.TkOwn(s)[n] or CM.CsbOn(s, n) then
			return false, "You can't buy " .. tostring(n)
		end
		if (s.cash or 0) < price then
			return false, "Needs " .. money(price)
		end
		s.csb = type(s.csb) == "table" and s.csb or {}
		if s.csb[ie.id] then
			return false, "Already being bought"
		end
		s.csb[ie.id] = { c = n, p = price, at = ctx.now, fn = clean(ie.fn, 20) }
		s.cash -= price
		if not srv.save(ctx.player, s) then
			s.csb[ie.id] = nil
			s.cash += price
			return false, "Couldn't buy, nothing was taken (your game couldn't be saved). Try again in a moment"
		end
		local snap, why
		local ok = srv.dupd(uid, function(old)
			local nb
			nb, snap, why = CM.Decide(old, ie.id, uid, true, ctx.now, me, ctx.player.Name, nil, price)
			return nb
		end)
		if not ok then
			return false, "Waiting for the online world: the purchase completes or is refunded within a few minutes"
		end
		local log = {}
		if why then
			-- nothing was accepted by this call: settle on the entry's final state (an earlier lost accept may have set y)
			local fin = snap and snap.st
			if fin == "p" then
				local ok2 = srv.dupd(uid, function(old)
					local e2 = find(old, ie.id)
					fin = e2 and e2.st or "gone"
					if e2 and e2.st == "p" then
						e2.st, fin = "n", "n"
						return old
					end
					return nil
				end)
				if not ok2 then
					return false, why
				end
			end
			CM.TkSettle(s, ie.id, fin or "gone", ctx.now, log)
		else
			CM.Credit(s, snap, ctx.now, log)
		end
		if srv.save(ctx.player, s) then
			srv.saved[ie.id] = true
		end
		srv.ping(ie.f)
		if CM.report and #log > 0 then
			CM.report(ctx.player, s, log)
		end
		return why == nil, why or ("🏛 %s is now yours"):format(n)
	elseif a == "decide" then
		local yes = y == true
		local snap, why
		local ok = srv.dupd(uid, function(old)
			local nb
			nb, snap, why = CM.Decide(old, tostring(x), uid, yes, ctx.now, me, ctx.player.Name, CM.PaNet(s))
			return nb
		end)
		if not ok then
			return false, OFF
		end
		if why then
			return false, why
		end
		local log = {}
		if yes and (snap.k == "ml" or snap.k == "wo") then
			CM.Credit(s, snap, ctx.now, log)
			if srv.save(ctx.player, s) then
				srv.saved[snap.id] = true
			end
		elseif yes and snap.k == "al" then
			CM.RAlly(s, { q = { snap } }, uid, log)
		end
		srv.ping(snap.f)
		srv.ping(uid) -- refresh my inbox list on the next round
		local K = CM.KIND[snap.k]
		return true, yes and (snap.k == "wo" and ("%s received from %s"):format(money(snap.amt), snap.fn) or ("%s approved for %s"):format(K, snap.fn)) or ("%s refused for %s"):format(K, snap.fn)
	elseif a == "cancel" then
		-- web rsCancel: withdraw a waiting request; the fee is refunded once the entry is closed
		local rec = s.dout[tostring(x)]
		if not rec or rec.done or rec.k == "al" then
			return false, "Nothing to withdraw"
		end
		-- exactly one refund: the loop's sender pass skips players in CM.busy (held here across the UpdateAsync yield), and every
		-- refund path sets rec.done before crediting with no yield in between
		local res, mine
		local ok = srv.dupd(rec.to, function(old)
			local e = find(old, rec.id)
			res, mine = nil, false
			if not e then
				res = "gone"
				return nil
			end
			if e.st ~= "p" then
				res = e.st
				return nil
			end
			e.st = "x"
			res, mine = "x", true
			return old
		end)
		if not ok then
			return false, OFF
		end
		if rec.done or s.dout[rec.id] ~= rec then
			return false, "Already settled"
		end
		if res == "y" then
			return false, "Already accepted"
		end
		-- an rp request left unanswered past the wait settles like the sender pass (web rsSweep -> rsAiDecide): the AI government decides, fee spent
		if rec.k == "rp" and rec.w == 1 and ((not mine and (res == "x" or res == "gone")) or (mine and due(rec, ctx.now))) then
			local log = {}
			CM.SApply(s, rec, "gone", nil, ctx.now, log, ctx.dev == true)
			srv.save(ctx.player, s)
			return true, log[1] or "Application closed"
		end
		-- mine: this call closed the entry; otherwise it is gone/declined/expired and no sender pass has refunded it yet
		rec.done = true
		if rec.k == "rp" and s.gov and s.gov[rec.c] then
			s.gov[rec.c].rReq = nil
		end
		if rec.k == "ml" and type(s.mb) == "table" then
			s.mb.lic = nil
		end
		if rec.k == "cs" then
			local o = CM.TkOwn(s)[rec.c]
			if type(o) == "table" and o.hold == rec.id then
				o.hold = nil
			end
		end
		s.cash += rec.amt
		srv.save(ctx.player, s)
		return true, rec.k == "cs" and ("Offer for %s withdrawn"):format(rec.c) or ("Withdrawn, " .. money(rec.amt) .. " refunded")
	end
	return false, "Unknown action"
end
-- Gov.Act rpermit hook (web rsApply): self-approve when you govern there and no higher player does; an application with the fee held
-- when another player governs it; nil = no player government there (the AI decides, Gov.lua)
function CM.Permit(s, n, uid, name, now)
	S(s)
	local g = s.gov and s.gov[n]
	if g and g.rReq then
		return "withdraw", g.rReq.id
	end
	local o = CM.GovOf(CM.dir, n, uid)
	local p = s.pol
	if p and p.c == n and (p.r or -1) >= 1 and (not o or o.r <= p.r) then
		return "self"
	end
	if o then
		return "ask", o
	end
	return nil
end

function CM.TkFind(list, id)
	for _, e in ipairs(list) do
		if e.id == id and e.k == "cs" then
			return e
		end
	end
end
-- ===== DataStore budget per player per minute (Roblox: 60 + 10/player per server per minute for each request type) =====
--   sender passes: at most CM.SCAP UpdateAsync, rotating; accepted/live alliances polled every CM.ALPOLL s
--   inbox: 1 GetAsync, UpdateAsync only when the read shows a change; terraforming drain: 1 UpdateAsync per CM.TFGAP s
CM.SCAP, CM.ALPOLL, CM.TFGAP, CM.CSWAIT = 2, 15 * 60, 20, 120
CM.alAt = {} -- [rec id] = last poll of a settled-in alliance (os.time)
CM.rot = {} -- [uid] = rotation offset
-- one minute's sender passes for one player; skipped while an action of theirs holds CM.busy. Returns the passes made.
function CM.SRound(player, s, srv, uid, now)
	if CM.busy[uid] then
		return 0
	end
	local ids = {}
	for id, rec in pairs(s.dout) do
		if not rec.done or rec.k ~= "al" then
			local live = rec.k == "al" and rec.w == 1 and s.pal[id] ~= nil
			if not live or now - (CM.alAt[id] or 0) >= CM.ALPOLL then
				table.insert(ids, id)
			end
		end
	end
	if #ids == 0 then
		return 0
	end
	table.sort(ids)
	local off = (CM.rot[uid] or 0) % #ids
	CM.rot[uid] = off + CM.SCAP
	CM.busy[uid] = true
	local n = 0
	local okP, err = pcall(function()
		for j = 1, math.min(CM.SCAP, #ids) do
			local id = ids[(off + j - 1) % #ids + 1]
			local rec = s.dout[id]
			if rec then
				if rec.k == "al" then
					CM.alAt[id] = now
				end
				n += 1
				srv.spass(player, s, rec)
			end
		end
	end)
	CM.busy[uid] = nil
	if not okP then
		warn("Commons:", err)
	end
	return n
end

-- ===== Tick (More registry, every 5 s, in the player's server): nothing shared here; the server loop does the I/O =====
function CM.Tick(s, log, ctx) end

-- deep copy (entries too): RPass edits the box it is given in place
local function dcopy(v)
	if type(v) ~= "table" then
		return v
	end
	local o = {}
	for k, x in pairs(v) do
		o[k] = dcopy(x)
	end
	return o
end
CM.dcopy = dcopy
-- receiver round on my own box (srv: dget, dupd, save, saved). Returns ok, the read box after a local pass (a copy), log
function CM.RRound(player, s, srv, uid, now)
	local okG, box = srv.dget(uid)
	if not okG then
		return false
	end
	local raw = dcopy(box)
	box = dcopy(box)
	local log = {}
	S(s)
	CM.RAlly(s, box, uid, log)
	local view = dcopy(box)
	local _, credit = CM.RPass(view, uid, s, srv.saved, now)
	for _, e in ipairs(credit) do
		CM.Credit(s, e, now, log)
	end
	-- country purchases whose accept was unclear (lost answer): settle on the entry's final state, once
	if type(s.csb) == "table" and next(s.csb) and not CM.busy[uid] then
		CM.busy[uid] = true
		local okS, errS = pcall(function()
			for id, h in pairs(s.csb) do
				if type(h) ~= "table" then
					s.csb[id] = nil
				elseif now - (tonumber(h.at) or 0) > CM.CSWAIT then
					local e = find(view, id)
					local fin = e and e.st or "gone"
					if fin == "p" then
						local okU = srv.dupd(uid, function(old)
							local e2 = find(old, id)
							fin = e2 and e2.st or "gone"
							if e2 and e2.st == "p" then
								e2.st, fin = "n", "n"
								return old
							end
							return nil
						end)
						if not okU then
							fin = nil
						end
					end
					if fin then
						CM.TkSettle(s, id, fin, now, log)
					end
				end
			end
		end)
		CM.busy[uid] = nil
		if not okS then
			warn("Commons:", errS)
		end
	end
	local need = false
	for id in pairs(s.dpaid) do
		if not srv.saved[id] then
			need = true
		end
	end
	if need or #log > 0 then
		if srv.save(player, s) then
			for id in pairs(s.dpaid) do
				srv.saved[id] = true
			end
		end
	end
	-- write only when a pass over a copy of the read shows a change (gp marks, drops, ended alliances); the write re-runs RPass on the stored value
	local ended = {}
	if CM.RPass(dcopy(box), uid, s, srv.saved, now) ~= nil then
		srv.dupd(uid, function(old)
			local nb, _, en = CM.RPass(old, uid, s, srv.saved, now)
			ended = en
			return nb
		end)
	end
	for _, id in ipairs(ended) do
		if s.pal[id] then
			table.insert(log, ("Alliance with %s ended"):format(s.pal[id].c or s.pal[id].n))
			s.pal[id] = nil
		end
	end
	return true, view, log, raw
end

-- ===== Server =====
-- deps = { states, joinOk(player), dev(player), save(player, s) -> ok, report(player, s, log), army(player, s, ...) }
function CM.Install(deps)
	pcall(function()
		require(Shared:WaitForChild("Royo")).Install(deps) -- royalty offers between players (web royoffer)
	end)
	local RS = game:GetService("ReplicatedStorage")
	local Http = game:GetService("HttpService")
	local Players = game:GetService("Players")
	local MsgS = game:GetService("MessagingService")
	local st = {}
	pcall(function()
		local MS = game:GetService("MemoryStoreService")
		st.dir = MS:GetSortedMap("meridia_pdir_v1")
		st.wfb = MS:GetSortedMap("meridia_wfund_v1")
	end)
	pcall(function()
		local DS = game:GetService("DataStoreService")
		st.world = DS:GetDataStore("meridia_world_v1")
		st.deals = DS:GetDataStore("meridia_deals_v1")
	end)
	local function J(v)
		local ok, r = pcall(Http.JSONEncode, Http, v)
		return ok and r or "[]"
	end
	local function set(a, v)
		pcall(function()
			RS:SetAttribute(a, J(v))
		end)
	end
	local uidOf = setmetatable({}, { __mode = "k" })
	CM.uidOf = function(s)
		return uidOf[s]
	end
	local back = {} -- [key] = {n, till}
	local function okNow(key)
		local b = back[key]
		return not b or os.clock() >= b.till
	end
	local function fail(key)
		local n = back[key] and back[key].n + 1 or 1
		back[key] = { n = n, till = os.clock() + CM.Back[math.min(n, #CM.Back)] }
	end
	local function good(key)
		back[key] = nil
	end
	local srv = { saved = {} }
	srv.id = function()
		return Http:GenerateGUID(false):gsub("-", ""):sub(1, 20)
	end
	srv.save = function(player, s)
		return deps.states[player] == s and deps.save(player, s) == true
	end
	srv.dget = function(uid)
		if not st.deals then
			return false
		end
		return pcall(function()
			local o = Instance.new("DataStoreGetOptions")
			o.UseCache = false
			return st.deals:GetAsync("d" .. uid, o)
		end)
	end
	srv.dupd = function(uid, fn)
		if not st.deals then
			return false
		end
		return (pcall(function()
			st.deals:UpdateAsync("d" .. uid, function(old)
				return fn(old)
			end)
		end))
	end
	srv.ping = function(uid)
		if tonumber(uid) then
			pcall(function()
				MsgS:PublishAsync("meridia_cmn", J({ k = "d", u = tonumber(uid) }))
			end)
		end
	end
	local function playerOf(uid)
		for p, s in pairs(deps.states) do
			if p.UserId == uid then
				return p, s
			end
		end
	end
	-- one sender pass for one outgoing record
	srv.spass = function(player, s, rec)
		if not okNow("s" .. rec.id) then
			return
		end
		local snap, out
		local ok = srv.dupd(rec.to, function(old)
			local nb
			nb, snap, out = CM.SPass(old, rec, os.time())
			return nb
		end)
		if not ok then
			fail("s" .. rec.id)
			return
		end
		good("s" .. rec.id)
		if out == "full" then
			out = "n"
		end
		local log = {}
		if CM.SApply(s, rec, out, snap, os.time(), log, deps.dev(player)) then
			srv.save(player, s)
		end
		if out == "sent" then
			srv.ping(rec.to)
		end
		if #log > 0 then
			deps.report(player, s, log)
		end
	end
	-- the receiver pass on my own box
	local function rpass(player, s)
		local uid = player.UserId
		if not okNow("r" .. uid) then
			return
		end
		local okG, box, log, raw = CM.RRound(player, s, srv, uid, os.time())
		if not okG then
			fail("r" .. uid)
			return
		end
		good("r" .. uid)
		-- forget paid ids a month old that are no longer in the box (the stored box as read, not the pass's view)
		local inb = {}
		for _, e in ipairs(type(raw) == "table" and type(raw.q) == "table" and raw.q or {}) do
			if type(e) == "table" then
				inb[e.id] = true
			end
		end
		for id, t in pairs(s.dpaid) do
			if not inb[id] and os.time() - (tonumber(t) or 0) > 30 * 86400 then
				s.dpaid[id] = nil
			end
		end
		CM.inbox[uid] = {}
		for _, e in ipairs(type(box) == "table" and type(box.q) == "table" and box.q or {}) do
			if type(e) == "table" and e.st == "p" and e.to == uid then
				table.insert(CM.inbox[uid], { id = e.id, k = e.k, f = e.f, fn = clean(e.fn, 20), amt = whole(e.amt), c = e.c, vs = type(e.d) == "table" and e.d.vs or nil, p = e.k == "cs" and CM.TkP(e) or nil, at = e.at })
			end
		end
		player:SetAttribute("CMIN", J(CM.inbox[uid]))
		if #log > 0 then
			deps.report(player, s, log)
		end
	end
	CM.inbox = {}
	local nextR = {}
	MsgS = MsgS
	pcall(function()
		MsgS:SubscribeAsync("meridia_cmn", function(m)
			local ok, d = pcall(Http.JSONDecode, Http, m.Data)
			if not ok or type(d) ~= "table" then
				return
			end
			if d.k == "d" and tonumber(d.u) then
				nextR[tonumber(d.u)] = 0 -- sweep that player on the next round
			elseif d.k == "l" and type(d.r) == "table" then
				CM.lnAdd(d.r)
			end
		end)
	end)
	-- launches (web launch/{id}): live notices for the target's leader and spectators, mirrored to attribute "LNCH"
	local lnList = {}
	function CM.lnAdd(r)
		if type(r) ~= "table" or not Data.Cities[tonumber(r.city) or 0] or type(r.at) ~= "number" or not req("Army").W[r.k] then
			return
		end
		for _, x in ipairs(lnList) do
			if x.id == r.id then
				return
			end
		end
		table.insert(lnList, { id = clean(r.id, 40), from = tonumber(r.from), name = clean(r.name, 20), fc = clean(r.fc), tc = clean(r.tc), city = tonumber(r.city), k = r.k, n = math.clamp(whole(r.n), 1, 99), at = r.at })
		local now = os.time()
		for i = #lnList, 1, -1 do
			if lnList[i].at < now - 10 then
				table.remove(lnList, i)
			end
		end
		set("LNCH", lnList)
	end
	-- Army.PreFire (launch countdown + other players' batteries)
	local Army = req("Army")
	Army.PreFire = CM.PreFire
	-- WarFund hooks: allied player pairs, offers to player governments, board queue
	local WF = req("WarFund")
	WF.PAG = {}
	WF.Wpo = function(s, o, amt, now)
		local uid = uidOf[s]
		local e = uid and CM.GovOf(CM.dir, o.to, uid)
		local me = gov(s)
		if not (e and me and o.to ~= me) then
			return nil
		end
		local player = playerOf(uid)
		if not player then
			return nil
		end
		return send(s, { player = player, now = now }, srv, uid, "wo", e.u, e.n, amt, o.to, { vs = o.vs, k = o.k }, ("Offer of %s sent to the government of %s"):format(money(amt), o.to))
	end
	WF.Push = CM.WfQueue
	-- Gov research licence hook
	local Gov = req("Gov")
	Gov.PermitHook = function(s, n, dev)
		local uid = uidOf[s]
		local player = uid and playerOf(uid)
		if not player then
			return nil
		end
		local how, o = CM.Permit(s, n, uid, player.Name, os.time())
		if how == "withdraw" then
			return CM.Act(s, { player = player, now = os.time() }, "cancel", o)
		elseif how == "self" then
			if s.cash < CM.RSQ then
				return false, "Need " .. money(CM.RSQ) .. " for the licence"
			end
			s.cash -= CM.RSQ
			s.gov[n] = s.gov[n] or {}
			s.gov[n].rPermit = true
			return true, "You govern here: licence granted"
		elseif how == "ask" and not dev then
			if CM.busy[uid] then
				return false, "Busy, try again in a moment"
			end
			CM.busy[uid] = true
			local r = table.pack(pcall(send, s, { player = player, now = os.time() }, srv, uid, "rp", o.u, o.n, CM.RSQ, n, nil, ("Application sent to %s. Fee held until they decide."):format(o.n)))
			CM.busy[uid] = nil
			if r[1] then
				return r[2], r[3]
			end
			return false, OFF
		end
		return nil
	end
	-- Mars shared meter
	local Mars = req("Mars")
	Mars.Queue = CM.TfQueue
	-- Government chat (TextChatService): a "Government" channel for players in office (Leaders and other office holders) in this
	-- server. Roblox filters every message and applies each player's chat settings. Not across servers (see port notes).
	local ch
	pcall(function()
		local TCS = game:GetService("TextChatService")
		local parent = TCS:FindFirstChild("TextChannels") or TCS
		ch = Instance.new("TextChannel")
		ch.Name = "Government"
		ch.Parent = parent
		local tabs = TCS:FindFirstChildOfClass("ChannelTabsConfiguration")
		if tabs then
			tabs.Enabled = true
		end
	end)
	local member = {}
	local function chatSync()
		if not ch then
			return
		end
		for p, s in pairs(deps.states) do
			local want = gov(s) ~= nil or deps.dev(p)
			local src = member[p]
			if want and not (src and src.Parent) then
				local ok, so, added = pcall(ch.AddUserAsync, ch, p.UserId)
				if ok and added and so then
					member[p] = so
				end
			elseif not want and src then
				pcall(src.Destroy, src)
				member[p] = nil
			end
		end
		for p, src in pairs(member) do
			if not deps.states[p] then
				pcall(src.Destroy, src)
				member[p] = nil
			end
		end
	end
	-- shared reads
	local cache = { wfb = {}, terra = nil, wriv = {} }
	local function readDir()
		if not st.dir or not okNow("dir") then
			return
		end
		local ok, items = pcall(function()
			return st.dir:GetRangeAsync(Enum.SortDirection.Ascending, CM.DIR.max)
		end)
		if not ok then
			return fail("dir")
		end
		good("dir")
		local now, d, pub = os.time(), {}, {}
		for _, it in ipairs(items or {}) do
			local e = it.value
			if CM.DirValid(e, now) then
				if (e.pk or e.sy) and not deps.dev({ UserId = tonumber(e.u) }) then
					e.pk, e.pt, e.sy = nil, nil, nil -- only a dev's Scythe counts (pre-fix entries from other players are ignored)
				end
				d[e.u] = e
				-- pk/pt/sy: the dev's God's Scythe (parked country / in orbit until), drawn on every globe (GlobeFx.ScyAt, web scyPub)
				table.insert(pub, { u = e.u, n = e.n, c = e.c, r = e.r, mb = e.mb, sa = tonumber(e.sa), pk = type(e.pk) == "string" and e.pk or nil, pt = tonumber(e.pt), sy = tonumber(e.sy), nad = CM.AdN(e.ad) })
			end
		end
		CM.dir = d
		WF.PAG = CM.Pag(d)
		set("PDIR", pub)
	end
	local function readBoard()
		if not st.wfb or not okNow("wfb") then
			return
		end
		local ok, items = pcall(function()
			return st.wfb:GetRangeAsync(Enum.SortDirection.Ascending, CM.WFB.list)
		end)
		if not ok then
			return fail("wfb")
		end
		good("wfb")
		local o = {}
		for _, it in ipairs(items or {}) do
			if CM.WfValid(it.value, os.time()) then
				table.insert(o, it.value)
			end
		end
		cache.wfb = o
		set("WFB", { tot = CM.WfTot(o, os.time()), feed = o })
	end
	local function readWorld()
		if not st.world or not okNow("world") then
			return
		end
		local ok, t = pcall(function()
			return st.world:GetAsync("terra")
		end)
		local ok2, rv = pcall(function()
			return st.world:GetAsync("rivals")
		end)
		if not (ok and ok2) then
			return fail("world")
		end
		good("world")
		if type(t) == "table" then
			cache.terra = { tot = tonumber(t.tot) or 0, top = t.top, feed = t.feed }
			Mars.TFW = cache.terra
			set("TFW", cache.terra)
		end
		if type(rv) == "table" and type(rv.list) == "table" then
			cache.wriv = rv.list
			set("WRIV", rv.list)
			-- web wrMirror: every save but the master world's copies the world rivals (cities + net worth)
			for _, p in ipairs(Players:GetPlayers()) do
				local s = deps.states[p]
				if s and not deps.dev(p) then
					local first = not req("Retail").Shared[s]
					local okM, lines = pcall(req("Retail").Mirror, s, rv.list, first)
					if okM and #lines > 0 then
						pcall(deps.report, p, s, lines)
					end
				end
			end
		end
	end
	local pubAt, pubSig, tfAt = {}, {}, setmetatable({}, { __mode = "k" })
	local function perPlayer(p, s, now, minute)
		uidOf[s] = p.UserId
		S(s)
		if cache.wriv and not req("Retail").Shared[s] and not deps.dev(p) then
			pcall(req("Retail").Mirror, s, cache.wriv, true) -- web wrMirror(true) at sign-in
		end
		-- launches due (web lnTick)
		for _, x in ipairs(CM.LnDue(s, now)) do
			Army.go = true
			local ok, okA, msg = pcall(deps.army, p, s, x.n > 1 and "barrage" or "fire", x.k, x.city, 1)
			Army.go = false
			deps.report(p, s, { ok and msg or "Launch failed" })
			local _ = okA
		end
		for _, x in ipairs(type(s.launch) == "table" and s.launch or {}) do
			if x.pub == 0 then
				x.pub = 1
				local c = Data.Cities[x.city]
				local r = { id = p.UserId .. "_" .. x.at .. "_" .. x.city, from = p.UserId, name = clean(p.Name, 20), fc = gov(s) or "", tc = c and c.country or "", city = x.city, k = x.k, n = x.n, at = x.at }
				CM.lnAdd(r)
				pcall(function()
					MsgS:PublishAsync("meridia_cmn", J({ k = "l", r = r }))
				end)
			end
		end
		if not (deps.joinOk == nil or deps.joinOk(p)) then
			return
		end
		-- directory (web onPublish: at most once a minute, refreshed every 10 min)
		if st.dir and now - (pubAt[p] or 0) >= CM.DIR.pub then
			local e = CM.DirEntry(s, p.UserId, p.Name, now, deps.dev and deps.dev(p) == true)
			local sig = e and J({ e.c, e.r, e.ad, e.adc, e.mb, e.al, e.pk, e.sa, e.sy }) or "none"
			if sig ~= pubSig[p] or now - (pubAt[p] or 0) >= CM.DIR.keep then
				pubAt[p] = now
				local ok = pcall(function()
					if e then
						st.dir:SetAsync(tostring(p.UserId), e, CM.DIR.ttl)
					elseif pubSig[p] then
						st.dir:RemoveAsync(tostring(p.UserId))
					end
				end)
				if ok then
					pubSig[p] = sig
					if e then
						CM.dir[p.UserId] = e
					else
						CM.dir[p.UserId] = nil
					end
				end
			end
		end
		-- war board drain (one record per player per round)
		if st.wfb and type(s.wfo) == "table" and #s.wfo > 0 and okNow("wo" .. p.UserId) then
			local o = s.wfo[1]
			local id = ("%d_%d"):format(math.floor(o.t), o.n)
			local rec = { id = id, k = o.k, to = o.to, vs = o.vs, amt = o.amt, t = o.t }
			local ok = pcall(function()
				st.wfb:SetAsync(("%011d_%s"):format(math.max(0, 99999999999 - math.floor(o.t)), id), rec, CM.WFB.ttl)
			end)
			if ok then
				good("wo" .. p.UserId)
				table.remove(s.wfo, 1)
				s.wfmine = type(s.wfmine) == "table" and s.wfmine or {}
				s.wfmine[id] = o.t
				local n = 0
				for k2, t in pairs(s.wfmine) do
					n += 1
					if now - (tonumber(t) or 0) > CM.WFB.ttl then
						s.wfmine[k2] = nil
					end
				end
				table.insert(cache.wfb, 1, rec)
			else
				fail("wo" .. p.UserId)
			end
		end
		-- terraforming drain (UpdateAsync, idempotent by id)
		if st.world and type(s.tfo) == "table" and #s.tfo > 0 and okNow("tf" .. p.UserId) and now - (tfAt[p] or 0) >= CM.TFGAP then
			tfAt[p] = now
			local o = s.tfo[1]
			local e = { id = ("%d_%d_%d"):format(p.UserId, math.floor(o.t), o.n), c = o.c, amt = o.amt, t = o.t }
			local doc
			local ok = pcall(function()
				st.world:UpdateAsync("terra", function(old)
					local d, ch2 = CM.TfApply(old, e)
					doc = d
					return ch2 and d or nil
				end)
			end)
			if ok then
				good("tf" .. p.UserId)
				table.remove(s.tfo, 1)
				if doc then
					cache.terra = { tot = doc.tot, top = doc.top, feed = doc.feed }
					Mars.TFW = cache.terra
					set("TFW", cache.terra)
				end
			else
				fail("tf" .. p.UserId)
			end
		end
		if minute then
			-- deals: my outgoing records, then my inbox
			CM.SRound(p, s, srv, p.UserId, now)
			rpass(p, s)
			-- the shared war board into my world, other players' strikes my batteries stopped
			local log = {}
			if CM.WfIn(s, cache.wfb, now, log) > 0 then
				table.insert(log, "Politics: Anonymous war funding from other players moved the tension meters")
			end
			local okP, Pulse = pcall(req, "Pulse")
			if okP and Pulse.cache and CM.AdUse(s, Pulse.cache.s, p.UserId) > 0 then
				table.insert(log, "🛡 Your air defence shot down another player's strike (1 interceptor charge used)")
			end
			if #log > 0 then
				deps.report(p, s, log)
			end
		end
	end
	task.spawn(function()
		readDir()
		readBoard()
		readWorld()
		local tMin, tWorld, tRiv = os.clock(), os.clock(), 0
		while true do
			task.wait(5)
			local now = os.time()
			local minute = false
			if os.clock() - tMin >= 60 then
				tMin = os.clock()
				minute = true
				readDir()
				readBoard()
			end
			if os.clock() - tWorld >= 120 then
				tWorld = os.clock()
				readWorld()
			end
			for _, p in ipairs(Players:GetPlayers()) do
				local s = deps.states[p]
				if s then
					local pm = minute or nextR[p.UserId] == 0
					nextR[p.UserId] = nil
					local ok, err = pcall(perPlayer, p, s, now, pm and (deps.joinOk == nil or deps.joinOk(p)))
					if not ok then
						warn("Commons:", err)
					end
					-- the dev account's world is the master for the rivals (web wrPublish, every 5 min)
					if st.world and deps.dev(p) and os.clock() - tRiv >= 300 then
						tRiv = os.clock()
						local list = CM.RivPub(s)
						pcall(function()
							st.world:SetAsync("rivals", { list = list, t = now })
						end)
						set("WRIV", list)
					end
				end
			end
			pcall(chatSync)
		end
	end)
	Players.PlayerRemoving:Connect(function(p)
		pubAt[p], pubSig[p] = nil, nil
		CM.inbox[p.UserId] = nil
	end)
	CM.srv = (st.deals and srv) or nil
	CM.report = deps.report
	CM.cache = cache
	CM.nwOf = deps.nw
	-- wave 9: cabinet + bills, shared wars / World War (own modules, same deps, the directory read here)
	local cdeps = setmetatable({ devUid = function(u) return deps.dev({ UserId = u }) end, dir = function() return CM.dir end, uidOf = CM.uidOf }, { __index = deps })
	local okC, errC = pcall(function() req("Cabinet").Install(cdeps) end)
	if not okC then warn("Cabinet install:", errC) end
	local okW, errW = pcall(function() req("WWar").Install(cdeps) end)
	if not okW then warn("WWar install:", errW) end
	-- wave 10: shared auction house + event board, Moon PvP + Mars list, Station Aurora (own modules, same deps)
	for _, n in ipairs({ "Weekly", "SpaceNet", "Aurora" }) do
		local okX, errX = pcall(function() req(n).Install(cdeps) end)
		if not okX then warn(n .. " install:", errX) end
	end
	req("Office").SeatHook = function(s, n, r, isDev)
		local uid = uidOf[s]
		if not uid then
			return nil
		end
		return req("Cabinet").Seat(CM.dir, n, r, uid, cdeps.devUid, isDev)
	end
end

-- ===== Client =====
local function attr(a)
	local ok, v = pcall(function()
		return game:GetService("HttpService"):JSONDecode(game:GetService("ReplicatedStorage"):GetAttribute(a) or "null")
	end)
	return ok and v or nil
end
CM.Attr = attr
-- launch warning (web lnWarn) for the target's leader, launch banner for everyone else (web lnSpec); shared terraforming meter for Mars UI
function CM.Client(ctx)
	local RS = game:GetService("ReplicatedStorage")
	local me = game:GetService("Players").LocalPlayer
	local seen = {}
	local function onLn()
		local now = os.time()
		for _, v in ipairs(attr("LNCH") or {}) do
			local c = Data.Cities[tonumber(v.city) or 0]
			local W = req("Army").W[v.k]
			if c and W and not seen[v.id] and v.from ~= me.UserId and v.at > now then
				seen[v.id] = true
				local mine = ctx.state and ctx.state() and gov(ctx.state()) == v.tc
				ctx.toast(mine and ("⚠ INCOMING %s%s: %s (%s) launched at %s · impact in %ds · get to a bunker or evacuate"):format(v.n > 1 and (v.n .. " × ") or "", string.upper(W.n), v.name, v.fc, c.name, v.at - now)
					or ("%s %s (%s) launched %s%s at %s, %s · impact in %ds"):format(W.i, v.name, v.fc, v.n > 1 and (v.n .. " × ") or "", string.lower(W.n), c.name, c.country, v.at - now))
			end
		end
	end
	local function onTf()
		local t = attr("TFW")
		if type(t) == "table" then
			req("Mars").TFW = { tot = tonumber(t.tot) or 0, top = t.top, feed = t.feed }
		end
	end
	RS:GetAttributeChangedSignal("LNCH"):Connect(onLn)
	RS:GetAttributeChangedSignal("TFW"):Connect(onTf)
	onLn()
	onTf()
end
-- web Government panel "Take over a country" / "Countries you own" / "Countries offered to you" (tkBuy, tkSellAi, tkOffer, tkAccept)
function CM.TkUI(body, kit, s, nx, txt, dir, inbox, me)
	local T = kit.T
	for _, e in ipairs(inbox) do
		if e.k == "cs" then
			local r = kit.row(body, nx())
			kit.text(r, ("🏛 %s offers you %s · %s"):format(e.fn, tostring(e.c), kit.money(e.p or 0)), 13, T.ink, kit.SANS, 1)
			local b = kit.buttons(r, 2)
			kit.pill(b, "Buy", "solid", function()
				kit.act("more", CM.KEY, "decide", e.id, true)
			end)
			kit.pill(b, "Decline", "ghost", function()
				kit.act("more", CM.KEY, "decide", e.id, false)
			end)
		end
	end
	local own = type(s.pol) == "table" and type(s.pol.own) == "table" and s.pol.own or {}
	local names = {}
	for n in pairs(own) do
		table.insert(names, n)
	end
	table.sort(names)
	if #names > 0 then
		kit.section(body, "🏛 Countries you own", nx())
		local buyers, seen = {}, { [me] = true }
		for _, e in ipairs(dir) do
			if not seen[e.u] and #buyers < 8 then
				seen[e.u] = true
				table.insert(buyers, { u = e.u, n = e.n })
			end
		end
		for _, pl in ipairs(game:GetService("Players"):GetPlayers()) do
			if not seen[pl.UserId] and #buyers < 8 then
				seen[pl.UserId] = true
				table.insert(buyers, { u = pl.UserId, n = pl.Name })
			end
		end
		CM.tkSel = CM.tkSel or {}
		for _, n in ipairs(names) do
			local o = own[n]
			local r = kit.row(body, nx())
			local held
			for _, rec in pairs(type(s.dout) == "table" and s.dout or {}) do
				if rec.k == "cs" and rec.c == n and not rec.done then
					held = rec
				end
			end
			kit.text(r, ("Leader of %s%s"):format(n, held and (" · offered to %s for %s"):format(held.tn, kit.money(CM.TkP(held))) or ""), 13, T.ink, kit.BOLD, 1)
			local b = kit.buttons(r, 2)
			if held then
				kit.pill(b, "Cancel", "ghost", function()
					kit.act("more", CM.KEY, "cancel", held.id)
				end)
			elseif type(o) == "table" and not o.hold then
				kit.pill(b, "Sell to AI " .. kit.money(math.floor(CM.TkPrice(s, n) * CM.TK.ai + 0.5)), "ghost", function()
					kit.act("more", CM.KEY, "tkai", n)
				end)
				if #buyers > 0 then
					local sel = CM.tkSel[n] or { b = 1, m = 2 }
					CM.tkSel[n] = sel
					local by = buyers[math.min(sel.b, #buyers)]
					local r2 = kit.row(body, nx())
					local b2 = kit.buttons(r2, 1)
					kit.pill(b2, "To: " .. by.n, "ghost", function()
						sel.b = sel.b % #buyers + 1
						kit.repaint()
					end)
					kit.pill(b2, ("Price: %s"):format(kit.money(math.floor(CM.TkPrice(s, n) * CM.TK.mul[sel.m] + 0.5))), "ghost", function()
						sel.m = sel.m % #CM.TK.mul + 1
						kit.repaint()
					end)
					kit.pill(b2, "Offer", "solid", function()
						kit.act("more", CM.KEY, "tkoff", n, by.u, sel.m)
					end)
				end
			end
		end
	end
	local p = s.pol
	if p and p.r == #req("Office").O then
		kit.section(body, "🏛 Take over a country", nx())
		txt(("Price = $1T + GDP x $10B x (0.75 + approval/200), +25%% per country you already own. Sell to the AI later for %d%% of today's price."):format(CM.TK.ai * 100))
		local list = {}
		local m = type(p.mil) == "table" and p.mil or {}
		for n in pairs(req("War").SCALE) do
			if n ~= p.c and not own[n] and not (type(m.wars) == "table" and m.wars[n]) and not (type(m.occ) == "table" and m.occ[n]) then
				table.insert(list, { n, CM.TkPrice(s, n) })
			end
		end
		table.sort(list, function(a, b)
			return a[2] < b[2]
		end)
		for i = 1, math.min(12, #list) do
			local r = kit.row(body, nx())
			kit.text(r, list[i][1], 13, T.ink, kit.SANS, 1)
			kit.pill(kit.buttons(r, 2), "Buy " .. kit.money(list[i][2]), (s.cash or 0) >= list[i][2] and "solid" or "ghost", function()
				kit.act("more", CM.KEY, "tkbuy", list[i][1])
			end)
		end
	end
end
-- phone app: Online World
function CM.UI(body, kit)
	local s, T = kit.state, kit.T
	local n = 0
	local function nx()
		n += 1
		return n
	end
	local function txt(t, col, size, font)
		return kit.text(body, t, size or 12, col or T.muted, font or kit.SANS, nx())
	end
	local me = game:GetService("Players").LocalPlayer.UserId
	local myC = gov(s)
	local dir = attr("PDIR") or {}
	local inbox = {}
	pcall(function()
		inbox = game:GetService("HttpService"):JSONDecode(game:GetService("Players").LocalPlayer:GetAttribute("CMIN") or "[]")
	end)
	-- launches counting down
	if type(s.launch) == "table" and #s.launch > 0 then
		kit.section(body, "🚀 Launches counting down", nx())
		for i, x in ipairs(s.launch) do
			local c = Data.Cities[x.city]
			local r = kit.row(body, nx())
			kit.text(r, ("%s%s at %s · %ds"):format(x.n > 1 and (x.n .. " × ") or "", x.k, c and c.name or "?", math.max(0, (x.at or 0) - os.time())), 13, T.ink, kit.BOLD, 1)
			kit.pill(kit.buttons(r, 2), "Abort", "ghost", function()
				kit.act("more", CM.KEY, "lnabort", i)
			end)
		end
	end
	-- requests waiting for my answer
	kit.section(body, "📥 Requests for you", nx())
	if #inbox == 0 then
		txt("Nothing waiting. Companies ask your government for Mars and research licences; other governments send backer offers and alliance offers.")
	end
	for _, e in ipairs(inbox) do
		if e.k == "cs" then
			continue -- country offers: own section (CM.TkUI)
		end
		local r = kit.row(body, nx())
		local what = e.k == "ml" and ("asks for a Mars licence · %s"):format(kit.money(e.amt)) or e.k == "rp" and ("asks for a research licence in %s (paid %s)"):format(tostring(e.c), kit.money(e.amt))
			or e.k == "wo" and ("offers %s against %s"):format(kit.money(e.amt), tostring(e.vs)) or ("offers an alliance (%s)"):format(tostring(e.c))
		kit.text(r, ("%s %s"):format(e.fn, what), 13, T.ink, kit.SANS, 1)
		local b = kit.buttons(r, 2)
		kit.pill(b, e.k == "wo" and "Take" or "Approve", "solid", function()
			kit.act("more", CM.KEY, "decide", e.id, true)
		end)
		kit.pill(b, e.k == "wo" and "Decline" or "Refuse", "ghost", function()
			kit.act("more", CM.KEY, "decide", e.id, false)
		end)
	end
	-- my requests
	local any = false
	for id, rec in pairs(type(s.dout) == "table" and s.dout or {}) do
		if not rec.done and rec.k ~= "al" and rec.k ~= "cs" then
			if not any then
				kit.section(body, "📤 Your requests", nx())
				any = true
			end
			local r = kit.row(body, nx())
			kit.text(r, ("%s to %s (%s) · %s held · waiting"):format(CM.KIND[rec.k], rec.tn, rec.c, kit.money(rec.amt)), 13, T.ink, kit.SANS, 1)
			kit.pill(kit.buttons(r, 2), "Withdraw", "ghost", function()
				kit.act("more", CM.KEY, "cancel", id)
			end)
		end
	end
	CM.TkUI(body, kit, s, nx, txt, dir, inbox, me)
	-- alliances (web Alliances panel)
	kit.section(body, "🛡 Player alliances", nx())
	txt(("Two player governments ally, share spy networks and defend each other in wars. At most %d alliances and offers."):format(CM.PACFG.max))
	for id, a in pairs(type(s.pal) == "table" and s.pal or {}) do
		local r = kit.row(body, nx())
		kit.text(r, ("%s · %s"):format(a.n or "Ally", a.c or "?"), 13, T.ink, kit.BOLD, 1)
		kit.pill(kit.buttons(r, 2), "End", "ghost", function()
			kit.act("more", CM.KEY, "allyend", id)
		end)
	end
	for id, rec in pairs(type(s.dout) == "table" and s.dout or {}) do
		if rec.k == "al" and not (s.pal and s.pal[id]) then
			local r = kit.row(body, nx())
			kit.text(r, ("Offer to %s · waiting"):format(rec.tn), 13, T.muted, kit.SANS, 1)
			kit.pill(kit.buttons(r, 2), "Withdraw", "ghost", function()
				kit.act("more", CM.KEY, "allyend", id)
			end)
		end
	end
	for _, i in ipairs(CM.PaIntel(s)) do
		txt(("🕵 %s's spy network in %s · level %d"):format(i.by, i.c, i.l))
	end
	if myC then
		local have = {}
		for _, a in pairs(type(s.pal) == "table" and s.pal or {}) do
			have[a.u] = true
		end
		for _, rec in pairs(type(s.dout) == "table" and s.dout or {}) do
			if rec.k == "al" then
				have[rec.to] = true
			end
		end
		local k = 0
		for _, e in ipairs(dir) do
			if e.u ~= me and e.c ~= myC and not have[e.u] and k < 20 then
				k += 1
				local r = kit.row(body, nx())
				kit.text(r, ("%s · governs %s"):format(e.n, e.c), 13, T.ink, kit.SANS, 1)
				kit.pill(kit.buttons(r, 2), "Offer alliance", "solid", function()
					kit.act("more", CM.KEY, "ally", e.u)
				end)
			end
		end
		if k == 0 then
			txt("No other player governments online to ally with.")
		end
	else
		txt("Only players in government can form alliances.")
	end
	-- Mars licences (web mbShareCard)
	kit.section(body, "📜 Mars licences", nx())
	local lic = type(s.mb) == "table" and s.mb.lic
	if myC then
		txt("Companies can ask your government for a Mars licence; you keep the fee. Requests appear above.")
	elseif lic and lic.st == "ok" then
		txt(("Mars licence from %s · Active"):format(tostring(lic.c)), T.ink)
	elseif lic and lic.st == "p" then
		txt(("Licence request to %s (%s held) · Waiting"):format(tostring(lic.c), kit.money(lic.fee or 0)), T.ink)
	else
		local k = 0
		for _, e in ipairs(dir) do
			if e.mb and e.u ~= me then
				k += 1
				local r = kit.row(body, nx())
				kit.text(r, e.c, 13, T.ink, kit.SANS, 1)
				kit.pill(kit.buttons(r, 2), "Ask · " .. kit.money(CM.MbLicFee(s, e.c)), "solid", function()
					kit.act("more", CM.KEY, "mblic", e.c)
				end)
			end
		end
		txt(k > 0 and ("Ask a player government with a Mars base for a licence. Fee: %d× that country's GDP, at least %s, paid to the government; refunded if they refuse or don't answer within 3 days."):format(CM.MBLIC.gdp, kit.money(CM.MBLIC.min))
			or "No player government has a Mars base yet, so there's nobody to ask for a licence.")
	end
	-- shared terraforming meter
	local tf = attr("TFW")
	if type(tf) == "table" then
		kit.section(body, "🌱 Mars terraforming (all players)", nx())
		local Mars = req("Mars")
		txt(("%.2f%% · %s of %s"):format(math.min(100, (tonumber(tf.tot) or 0) / Mars.TF.goal * 100), kit.money(tonumber(tf.tot) or 0), kit.money(Mars.TF.goal)), T.ink, 13, kit.BOLD)
		local top = {}
		for k, v in pairs(type(tf.top) == "table" and tf.top or {}) do
			table.insert(top, { k, tonumber(v) or 0 })
		end
		table.sort(top, function(a, b)
			return a[2] > b[2]
		end)
		for i = 1, math.min(8, #top) do
			txt(("%d. %s · %s"):format(i, top[i][1], kit.money(top[i][2])))
		end
		for i, f in ipairs(type(tf.feed) == "table" and tf.feed or {}) do
			if i <= 5 then
				txt(tostring(f.x))
			end
		end
	end
	-- war-funding board
	local wb = attr("WFB")
	if type(wb) == "table" then
		kit.section(body, "💰 War funding board (all players, anonymous)", nx())
		local all = {}
		for k, v in pairs(type(wb.tot) == "table" and wb.tot or {}) do
			table.insert(all, { k, tonumber(v) or 0 })
		end
		table.sort(all, function(a, b)
			return a[2] > b[2]
		end)
		for i = 1, math.min(10, #all) do
			txt(("%s · %s this week"):format(all[i][1]:gsub("|", " vs "), kit.money(all[i][2])), T.ink)
		end
		if #all == 0 then
			txt("No anonymous funding this week.")
		end
	end
	-- government chat note
	kit.section(body, "💬 Government chat", nx())
	txt(myC and "You're in the Government channel of the chat window (players in office in this server). Roblox filters every message."
		or "Players in office get a Government channel in the chat window.")
end
return CM
