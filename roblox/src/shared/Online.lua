-- Online features that work across Roblox servers and players (web leaderboard / onPublish, xfSend / xfClaim with XF_MIN / XF_CAP / XF_DEV_CAP).
-- Leaderboard: the server writes each player's net worth to an OrderedDataStore and mirrors the top 25 to ReplicatedStorage attribute "LB" (JSON).
-- Send money (web xfSend): to any player, in this server or another one or offline, $1 to $500B a transfer (developer $100T), no fee.
--   Web writes Firestore transfers/{id} and the recipient's client claims and deletes it (xfClaim, deduped by S.xfer.seen).
--   Roblox: each recipient has an inbox in a DataStore (key "x<UserId>", value {q = {entry}, done = {id = t}}), written with UpdateAsync.
--   Send: check, take the cash, write the sender's save (stop and undo if that fails), then add the entry to the inbox (idempotent by id).
--         The entry stays in the sender's save (s.xfo) until the inbox has it, and Flush retries it, so a crash between the two is put right.
--   Sweep (recipient's server, on join, every minute and on a MessagingService ping): credit entries not in s.xfd, write the save, and only
--         then clear them from the inbox (their ids go to the inbox's done list). An id stays in s.xfd while the inbox still holds it, so a
--         failed save or crash is replayed exactly once and nothing is paid twice.
-- Rules and flow only here; no Roblox services are touched at load, storage is injected (roblox/tools/test_online.luau):
--   st  = { qget(uid) -> ok, box|nil ; qupdate(uid, fn) -> ok }   fn(oldBox) returns the new box, or nil to leave it
--   ctx = { uid, name, dev, now, save() -> ok, id() -> unique string, devUid(uid) -> bool, devPending() -> bool (optional) }
--   devPending: true while the server is still looking up the dev UserIds (Config.DevUsernames). Sweep then leaves entries above O.CAP
--   in the inbox instead of dropping them unpaid, because their sender may be the dev (paid up to O.DEVCAP once the ids are known).
-- Business auctions between players live in Shared/PAuction.lua (phone Biz Auctions).
-- The player goods exchange lives in Shared/PMarket.lua (phone Player Market). Not ported: fuel market, ore exchange, shared wars and cabinets
-- (a Roblox server holds separate worlds per player; those need a shared world first).
local O = { KEY = "online" }
O.MIN, O.CAP, O.DEVCAP = 1, 5e11, 1e14 -- XF_MIN, XF_CAP, XF_DEV_CAP
-- web gcSend takes any finite amount ("e.g. 8e18"); a dev grant / Set cash is capped only at O.GCAP so a typo can't write inf
O.GCAP = 1e30
O.AMT = { 1e5, 1e6, 1e7, 1e8, 1e9, 1e10, 1e11, 5e11 }
O.QMAX = 200 -- entries an inbox holds before new transfers are refused (refunded)
O.KEEP = 30 * 86400 -- claimed ids are remembered at least this long (and in s.xfd until the inbox no longer holds them)
O.DONEMAX = 5000 -- claimed-id tombstones kept in an inbox
O.HIST = 10 -- web xfLog keeps 10
O.busy, O.pend, O.sweeping, O.flushing = {}, {}, {}, {}
O.JOIN = 20 -- seconds after joining before sends and sweeps run (the last server's leave-save may still land)
O.SYNC = "Your bank is syncing, try again in a few seconds"
O.UIDMAX = 2 ^ 53 -- Roblox UserIds are whole numbers below this (inf / 1e300 are refused)

-- whole-dollar amount like web Math.floor(+XF.amt||0): NaN (tonumber("nan"), a NaN remote arg) becomes 0; ±inf stays and is refused by Check
local function whole(v)
	local n = math.floor(tonumber(v) or 0)
	if n ~= n then
		return 0
	end
	return n
end
O.whole = whole
local function finite(n)
	return type(n) == "number" and n == n and n > -math.huge and n < math.huge
end
-- run f with flag tbl[key] set, and clear it even if f errors (the error is passed on)
local function guarded(tbl, key, f, ...)
	tbl[key] = true
	local r = table.pack(pcall(f, ...))
	tbl[key] = nil
	if not r[1] then
		error(r[2], 0)
	end
	return table.unpack(r, 2, r.n)
end

local function money(v)
	local a = math.abs(v)
	for _, u in ipairs({ { 1e15, "Q" }, { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }) do
		if a >= u[1] then
			return ("$%.2f%s"):format(a / u[1], u[2])
		end
	end
	return ("$%d"):format(math.floor(a + 0.5))
end
O.money = money

-- the dev UserIds known at server start: cfg.DevUserIds, plus the place owner (a user-owned place) only when cfg.PlaceOwnerIsDev
-- is true. Off by default: whoever owns a copy of the place would otherwise get every dev power. Config.DevUsernames are looked
-- up by the server afterwards and added to this list.
function O.DevIds(cfg, creatorIsUser, creatorId)
	local ids = {}
	for _, id in ipairs(type(cfg) == "table" and type(cfg.DevUserIds) == "table" and cfg.DevUserIds or {}) do
		if tonumber(id) and not table.find(ids, tonumber(id)) then
			table.insert(ids, tonumber(id))
		end
	end
	local cid = tonumber(creatorId)
	if type(cfg) == "table" and cfg.PlaceOwnerIsDev == true and creatorIsUser == true and cid and cid > 0 and not table.find(ids, cid) then
		table.insert(ids, cid)
	end
	return ids
end

function O.S(s)
	s.xf = type(s.xf) == "table" and s.xf or {} -- recent transfers (web S.xfer.hist)
	s.xfo = type(s.xfo) == "table" and s.xfo or {} -- sent, not yet in the recipient's inbox
	s.xfd = type(s.xfd) == "table" and s.xfd or {} -- claimed ids -> time (web S.xfer.seen)
	return s
end
local function hist(s, e)
	table.insert(s.xf, 1, e)
	while #s.xf > O.HIST do
		table.remove(s.xf)
	end
end
local function cleanNote(n)
	n = type(n) == "string" and n or ""
	n = n:gsub("[%c<>]", ""):match("^%s*(.-)%s*$") or ""
	return n:sub(1, 40)
end
-- web xfSend's checks, same order and caps
function O.Check(s, dev, amt)
	if type(amt) ~= "number" or amt ~= amt or amt == -math.huge then
		return ("Minimum transfer is %s"):format(money(O.MIN))
	end
	if dev and amt > O.DEVCAP then
		return ("Dev account: max %s per transfer"):format(money(O.DEVCAP))
	end
	if amt < O.MIN then
		return ("Minimum transfer is %s"):format(money(O.MIN))
	end
	if not dev and amt > O.CAP then
		return ("Maximum per transfer is %s"):format(money(O.CAP))
	end
	if not finite(amt) then
		return ("Maximum per transfer is %s"):format(money(dev and O.DEVCAP or O.CAP))
	end
	if amt > (s.cash or 0) then
		return ("You only have %s in cash"):format(money(math.max(0, s.cash or 0)))
	end
	return nil
end

-- add one entry to the recipient's inbox; "ok" (now there, or was already there or claimed), "full", or "err" (not reached; retry later)
function O.Deliver(st, e)
	local res = "err"
	local ok = st.qupdate(e.to, function(old)
		local box = type(old) == "table" and old or {}
		box.q = type(box.q) == "table" and box.q or {}
		box.done = type(box.done) == "table" and box.done or {}
		if box.done[e.id] then
			res = "ok"
			return nil
		end
		for _, x in ipairs(box.q) do
			if type(x) == "table" and x.id == e.id then
				res = "ok"
				return nil
			end
		end
		if #box.q >= O.QMAX then
			res = "full"
			return nil
		end
		table.insert(box.q, e)
		res = "ok"
		return box
	end)
	if not ok then
		return "err"
	end
	return res
end

-- web xfSend: to = recipient UserId, toName = their name
function O.Send(s, ctx, st, to, toName, amt, note)
	O.S(s)
	to = tonumber(to)
	amt = whole(amt)
	if not to or to <= 0 or to >= O.UIDMAX or to ~= math.floor(to) then
		return false, "Pick who to send to"
	end
	if to == ctx.uid then
		return false, "That is you"
	end
	local why = O.Check(s, ctx.dev, amt)
	if why then
		return false, why
	end
	if ctx.syncing then
		return false, O.SYNC
	end
	if O.busy[ctx.uid] then
		return false, "A transfer is already being sent"
	end
	return guarded(O.busy, ctx.uid, O._send, s, ctx, st, to, toName, amt, note)
end
function O._send(s, ctx, st, to, toName, amt, note)
	toName = string.sub(tostring(toName or "Player"), 1, 20)
	local id = ctx.id()
	local e = { id = id, f = ctx.uid, fn = string.sub(tostring(ctx.name or "Player"), 1, 20), to = to, tn = toName, v = amt, t = ctx.now }
	local n = cleanNote(note)
	if n ~= "" then
		e.n = n
	end
	-- 1. take the cash and keep the entry in my save; stop and undo if the save fails (the inbox is not touched)
	O.pend[id] = true
	s.cash -= amt
	s.xfo[id] = e
	local okSave, saved = pcall(ctx.save)
	if not (okSave and saved) then
		s.cash += amt
		s.xfo[id] = nil
		O.pend[id] = nil
		return false, "Transfer failed, nothing was sent (your game couldn't be saved). Try again in a moment"
	end
	-- 2. deliver to the recipient's inbox
	local okD, r = pcall(O.Deliver, st, e)
	O.pend[id] = nil
	if not okD then
		r = "err" -- the entry stays in s.xfo (saved) and Flush retries it
	end
	local ent = { to = toName, u = to, v = amt, t = ctx.now, note = e.n }
	hist(s, ent)
	if r == "ok" then
		s.xfo[id] = nil
		return true, ("💸 Sent %s to %s"):format(money(amt), toName), r
	elseif r == "full" then
		s.xfo[id] = nil
		s.cash += amt
		ent.fail = true
		ctx.save()
		return false, ("%s has too many transfers waiting. Refunded %s"):format(toName, money(amt)), r
	end
	ent.q = true
	return true, ("💸 Sent %s to %s. It's on its way (the bank is slow right now)"):format(money(amt), toName), r
end

-- web gcSend (dev tool "💰 grant cash", Mark 2026-11-06): the developer adds cash to another player without paying it.
-- Web writes Firestore grant/{uid} and the player's client adds it (gcTick). Roblox: the same inbox as Send Money, entry marked g = 1
-- and sent from the dev UserId, so the recipient's sweep pays it up to O.DEVCAP (ctx.devUid; a non-dev entry is capped at O.CAP).
-- Same save-first / outbox retry as Send, but nothing is taken from the dev's cash and a full inbox refunds nothing.
-- web gcSend(1) "Set cash": amt = {set = n} sends sc = 1, the recipient's sweep sets cash to n (0 allowed) instead of adding.
-- Grants and Set cash go up to O.GCAP (web: any finite amount); Send Money keeps O.DEVCAP.
function O.Grant(s, ctx, st, to, toName, amt, note)
	O.S(s)
	if not ctx.dev then
		return false, "Developer only"
	end
	to = tonumber(to)
	-- web rvSend: amt == "revive" sends a revive (rv = 1, no cash); the recipient's sweep clears their GAME OVER (Death.Revive)
	local rv = amt == "revive"
	local sc = type(amt) == "table" and amt.set ~= nil
	if sc then
		local v = tonumber(amt.set)
		if not v or v ~= v or v < 0 or v == math.huge then
			return false, "Enter a cash amount"
		end
	end
	amt = rv and 0 or whole(sc and amt.set or amt)
	if not to or to <= 0 or to >= O.UIDMAX or to ~= math.floor(to) then
		return false, "Pick who to grant to"
	end
	if to == ctx.uid then
		return false, "That is you"
	end
	if rv then
		-- skip the cash checks
	elseif not finite(amt) or amt < (sc and 0 or O.MIN) then
		return false, "Type an amount, e.g. 1000000"
	end
	if amt > O.GCAP then
		return false, ("Max %s per grant"):format(money(O.GCAP))
	end
	if ctx.syncing then
		return false, O.SYNC
	end
	if O.busy[ctx.uid] then
		return false, "A transfer is already being sent"
	end
	return guarded(O.busy, ctx.uid, function()
		toName = string.sub(tostring(toName or "Player"), 1, 20)
		local id = ctx.id()
		local e = { id = id, f = ctx.uid, fn = "The developer", to = to, tn = toName, v = amt, t = ctx.now, g = 1, rv = rv and 1 or nil, sc = sc and 1 or nil }
		local n = cleanNote(note)
		if n ~= "" then
			e.n = n
		end
		O.pend[id] = true
		s.xfo[id] = e
		local okSave, saved = pcall(ctx.save)
		if not (okSave and saved) then
			s.xfo[id] = nil
			O.pend[id] = nil
			return false, "Grant not sent (your game couldn't be saved). Try again in a moment"
		end
		local okD, r = pcall(O.Deliver, st, e)
		O.pend[id] = nil
		if not okD then
			r = "err"
		end
		-- dev-side history row (g = grant: nothing was taken from the dev); q = still on its way, fail = not sent
		local ent = { to = toName, u = to, v = amt, t = ctx.now, note = rv and "☠→❤ revive" or e.n, g = 1 }
		hist(s, ent)
		if r == "ok" then
			s.xfo[id] = nil
			ctx.save()
			return true, rv and ("☠→❤ %s will be revived next time their game is open"):format(toName) or sc and ("💰 %s's cash will be set to %s next time their game is open"):format(toName, money(amt)) or ("💰 %s will reach %s next time their game is open"):format(money(amt), toName), r
		elseif r == "full" then
			s.xfo[id] = nil
			ent.fail = true
			ctx.save()
			return false, ("%s has too many transfers waiting. Grant not sent"):format(toName), r
		end
		ent.q = true
		return true, ("💰 Grant of %s to %s is on its way (the bank is slow right now)"):format(money(amt), toName), r
	end)
end

-- retry entries in my save that haven't reached their inbox yet (after a crash or a failed DataStore call)
function O.Flush(s, ctx, st)
	O.S(s)
	local log = {}
	if O.flushing[ctx.uid] or not next(s.xfo) then
		return log
	end
	return guarded(O.flushing, ctx.uid, O._flush, s, ctx, st, log)
end
function O._flush(s, ctx, st, log)
	local ids = {}
	for id in pairs(s.xfo) do
		if not O.pend[id] then
			table.insert(ids, id)
		end
	end
	for _, id in ipairs(ids) do
		local e = s.xfo[id]
		if type(e) ~= "table" or not tonumber(e.to) then
			s.xfo[id] = nil
		else
			local r = O.Deliver(st, e)
			local ev = whole(e.v) -- a corrupted entry (v not a number) must not make money() error and stall this Flush every minute
			if e.g and (r == "ok" or r == "full") then
				-- a dev grant (O.Grant): nothing was taken, so nothing is refunded
				s.xfo[id] = nil
				for _, h in ipairs(s.xf) do
					if h.to and h.g and h.u == e.to and h.v == e.v and h.t == e.t then
						h.q = nil
						if r == "full" then
							h.fail = true
						end
					end
				end
				table.insert(log, r == "ok" and ("💰 Your grant of %s to %s was delivered"):format(money(ev), tostring(e.tn)) or ("💰 %s had too many transfers waiting. Grant not sent"):format(tostring(e.tn)))
			elseif r == "ok" then
				s.xfo[id] = nil
				-- sent rows only (h.to, not a grant): a received row with the same player, amount and second is not this transfer
				for _, h in ipairs(s.xf) do
					if h.to and not h.g and h.u == e.to and h.v == e.v and h.t == e.t then
						h.q = nil
					end
				end
				table.insert(log, ("💸 Your %s to %s was delivered"):format(money(ev), tostring(e.tn)))
			elseif r == "full" then
				s.xfo[id] = nil
				local v = whole(e.v)
				if finite(v) and v > 0 then
					s.cash += v
				end
				-- mark the original "on its way" row as failed; add a row only if it has scrolled out of the history
				local row
				for _, h in ipairs(s.xf) do
					if h.to and not h.g and h.u == e.to and h.v == e.v and h.t == e.t and not h.fail then
						row = h
						break
					end
				end
				if row then
					row.q, row.fail = nil, true
				else
					hist(s, { to = tostring(e.tn), u = e.to, v = e.v, t = ctx.now, fail = true })
				end
				table.insert(log, ("💸 %s had too many transfers waiting. Refunded %s"):format(tostring(e.tn), money(finite(v) and v > 0 and v or 0)))
			end
		end
	end
	if #log > 0 then
		ctx.save()
	end
	return log
end

-- web xfClaim: credit my inbox (deduped by s.xfd), save, then clear the claimed entries from the inbox
function O.Sweep(s, ctx, st)
	O.S(s)
	local log = {}
	if O.sweeping[ctx.uid] or ctx.syncing then
		return log
	end
	return guarded(O.sweeping, ctx.uid, O._sweep, s, ctx, st, log)
end
function O._sweep(s, ctx, st, log)
	local okQ, box = st.qget(ctx.uid)
	if not okQ then
		return log
	end
	local q = type(box) == "table" and type(box.q) == "table" and box.q or {}
	local inq, claim, any = {}, {}, false
	-- while the dev UserIds are still being looked up a dev sender looks like a normal player: leave entries above O.CAP (up to
	-- O.DEVCAP) in the inbox for a later sweep instead of tombstoning them unpaid
	local pend = type(ctx.devPending) == "function" and ctx.devPending() == true
	for _, e in ipairs(q) do
		if type(e) == "table" and type(e.id) == "string" then
			inq[e.id] = true
			local amt = whole(e.v)
			local f = tonumber(e.f)
			if
				pend
				and not s.xfd[e.id]
				and tonumber(e.to) == ctx.uid
				and finite(amt)
				and amt > O.CAP
				and amt <= (e.g and O.GCAP or O.DEVCAP)
				and not (f and ctx.devUid(f))
			then
				continue -- kept for later: not paid, not claimed, not tombstoned
			end
			if not s.xfd[e.id] and e.rv and tonumber(e.to) == ctx.uid and f and ctx.devUid(f) then
				-- web rvTick: a developer's revive clears GAME OVER (nothing happens if you're alive); never pays cash
				require(script.Parent:WaitForChild("Death")).Revive(s, log)
				s.xfd[e.id] = ctx.now
			elseif not s.xfd[e.id] and e.rv and pend then
				continue -- the dev UserIds are still being looked up: keep it for a later sweep
			end
			if not s.xfd[e.id] then
				-- same check as xfClaim: addressed to me, $1 up to the sender's cap (NaN and ±inf are never paid)
				local dv = f and ctx.devUid(f)
				if e.sc and e.g and dv and tonumber(e.to) == ctx.uid and finite(amt) and amt >= 0 and amt <= O.GCAP then
					-- web gcTick st: the developer set your cash (applied once, like a grant)
					s.cash = amt
					hist(s, { from = "Developer", u = f, v = amt, t = ctx.now, note = "Set cash" })
					table.insert(log, ("💰 The developer set your cash to %s"):format(money(amt)))
				elseif e.sc and pend then
					continue
				elseif not e.sc and tonumber(e.to) == ctx.uid and finite(amt) and amt >= O.MIN and amt <= (dv and (e.g and O.GCAP or O.DEVCAP) or O.CAP) then
					s.cash += amt
					local fn = string.sub(tostring(e.fn or "Player"), 1, 20)
					hist(s, { from = fn, u = f, v = amt, t = ctx.now, note = type(e.n) == "string" and e.n:sub(1, 40) or nil })
					table.insert(log, e.g and ("💰 The developer granted you %s"):format(money(amt)) or ("💸 Received %s from %s"):format(money(amt), fn))
				end
				s.xfd[e.id] = ctx.now -- a bad entry is dropped without paying
			end
			claim[e.id] = true
			any = true
		end
	end
	if any and ctx.save() then
		-- the money is in the saved game: now the entries can leave the inbox
		local left
		local okU = st.qupdate(ctx.uid, function(old)
			left = {}
			local b = type(old) == "table" and old or {}
			local keep = {}
			b.done = type(b.done) == "table" and b.done or {}
			for _, e in ipairs(type(b.q) == "table" and b.q or {}) do
				if type(e) == "table" and type(e.id) == "string" and claim[e.id] then
					b.done[e.id] = ctx.now
				elseif type(e) == "table" and type(e.id) == "string" then
					table.insert(keep, e)
					left[e.id] = true
				end
			end
			b.q = keep
			-- forget old tombstones; keep at most DONEMAX (newest)
			local all = {}
			for id, t in pairs(b.done) do
				if ctx.now - (tonumber(t) or 0) > O.KEEP * 12 then
					b.done[id] = nil
				else
					table.insert(all, { id, tonumber(t) or 0 })
				end
			end
			if #all > O.DONEMAX then
				table.sort(all, function(x, y)
					return x[2] > y[2]
				end)
				for i = O.DONEMAX + 1, #all do
					b.done[all[i][1]] = nil
				end
			end
			return b
		end)
		if okU and left then
			inq = left
		end
	end
	-- claimed ids older than KEEP are forgotten once the inbox no longer holds them
	for id, t in pairs(s.xfd) do
		if ctx.now - (tonumber(t) or 0) > O.KEEP and not inq[id] then
			s.xfd[id] = nil
		end
	end
	return log
end

-- Same-server only fallback, used when the DataStores aren't reachable (Studio without API access): direct, nothing saved here.
function O.Act(s, ctx, a, x, y)
	if a == "send" then
		O.S(s)
		local uid, amt = tonumber(x), whole(y)
		if not ctx.direct then
			return false, "Use the Send Money app"
		end
		if not (uid and ctx.peer) then
			return false, "Pick who to send to"
		end
		if ctx.player and ctx.player.UserId == uid then
			return false, "That is you"
		end
		local why = O.Check(s, ctx.dev, amt)
		if why then
			return false, why
		end
		local t, name = ctx.peer(uid)
		if not t then
			return false, "That player is not in this server (transfers to other servers need the bank, which is offline here)"
		end
		O.S(t)
		s.cash -= amt
		t.cash = (t.cash or 0) + amt
		hist(s, { to = name, u = uid, v = amt, t = ctx.now })
		hist(t, { from = ctx.player and ctx.player.Name or "A player", u = ctx.player and ctx.player.UserId, v = amt, t = ctx.now })
		return true, ("💸 Sent %s to %s"):format(money(amt), name)
	end
	return false, "Unknown action"
end
local function board()
	local ok, list = pcall(function()
		local js = game:GetService("ReplicatedStorage"):GetAttribute("LB")
		return js and game:GetService("HttpService"):JSONDecode(js) or {}
	end)
	return ok and type(list) == "table" and list or {}
end
local function ranksUI(body, kit)
	local T = kit.T
	local n = 0
	local function txt(t, col, size, font)
		n += 1
		return kit.text(body, t, size or 12, col or T.muted, font or kit.SANS, n)
	end
	txt("🏆 Leaderboard", T.ink, 15, kit.BOLD)
	txt("The 25 richest tycoons on Meridia and the AI rival companies, by net worth. Updated every few minutes.")
	local me
	pcall(function()
		me = game:GetService("Players").LocalPlayer.UserId
	end)
	-- web leaderboard: players and the AI rivals together (world rivals from the dev save, else your own; Shared/Commons.lua)
	local CM = require(script.Parent:WaitForChild("Commons"))
	local list = CM.Board(board(), CM.Attr("WRIV"), kit.state)
	for i, e in ipairs(list) do
		if i > 100 then
			break
		end
		txt(("%d. %s%s · %s"):format(i, tostring(e.n), e.ai and (" · AI rival · " .. tostring(e.c or 0) .. " cities") or "", kit.money(tonumber(e.v) or 0)), e.u == me and T.accent or (e.ai and T.muted or T.ink), 13, e.u == me and kit.BOLD or kit.SANS)
	end
	if #list == 0 then
		txt("No rankings yet. They appear a minute after the server starts.")
	end
end
-- client-side picks only (the server checks everything again)
local ui = { to = nil, tn = nil, q = "", amt = "", note = "" }
local function esc(t)
	return (tostring(t):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end
local function box(kit, parent, order, placeholder, value, onChange)
	local T = kit.T
	local b = kit.make("TextBox", {
		Text = value,
		PlaceholderText = placeholder,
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
		onChange(b.Text)
	end)
	return b
end
local function sendUI(body, kit)
	local s, T = kit.state, kit.T
	local n = 0
	local function txt(t, col, size, font)
		n += 1
		return kit.text(body, t, size or 12, col or T.muted, font or kit.SANS, n)
	end
	local cap = kit.dev and O.DEVCAP or O.CAP
	txt("💸 Send money", T.ink, 15, kit.BOLD)
	txt(("To any player, in this server or not · %s–%s per transfer · no fee"):format(money(O.MIN), money(cap)))
	-- pick: by username, players here, or the leaderboard
	local me
	local seen, list = {}, {}
	pcall(function()
		local P = game:GetService("Players")
		me = P.LocalPlayer.UserId
		for _, p in ipairs(P:GetPlayers()) do
			if p ~= P.LocalPlayer then
				seen[p.UserId] = true
				table.insert(list, { id = p.UserId, n = p.Name, w = "In this server" })
			end
		end
	end)
	for i, e in ipairs(board()) do
		local id = tonumber(e.u)
		if id and id ~= me and not seen[id] then
			seen[id] = true
			table.insert(list, { id = id, n = tostring(e.n), w = ("Rank #%d · %s"):format(i, kit.money(tonumber(e.v) or 0)) })
		end
	end
	n += 1
	box(kit, body, n, "Search players or type a username", ui.q, function(v)
		ui.q = v
	end)
	n += 1
	local fb = kit.buttons(body, n)
	kit.pill(fb, "Search", "ghost", function()
		kit.repaint()
	end)
	local q = string.lower((ui.q:gsub("^%s+", ""):gsub("%s+$", "")))
	if q:match("^[%w_]+$") and #q >= 3 and #q <= 20 then
		kit.pill(fb, "Send to @" .. q, "chip", function()
			ui.to, ui.tn = q, q
			kit.repaint()
		end)
	end
	local shown = 0
	for _, p in ipairs(list) do
		if shown < 8 and (q == "" or string.find(string.lower(p.n), q, 1, true)) then
			shown += 1
			n += 1
			local r = kit.row(body, n)
			kit.text(r, ("<b>%s</b> · %s"):format(esc(p.n), p.w), 13, ui.to == p.id and T.accent or T.ink, kit.SANS, 1)
			local b = kit.buttons(r, 2)
			kit.pill(b, ui.to == p.id and "Picked" or "Pick", ui.to == p.id and "chipOn" or "solid", function()
				ui.to, ui.tn = p.id, p.n
				kit.repaint()
			end)
		end
	end
	if shown == 0 then
		txt("No players found. Type their exact Roblox username to send to them.")
	end
	if ui.to then
		n += 1
		box(kit, body, n, "Amount ($)", ui.amt, function(v)
			ui.amt = v
		end)
		n += 1
		box(kit, body, n, "Note (optional)", ui.note, function(v)
			ui.note = string.sub(v, 1, 40)
		end)
		n += 1
		local ab = kit.buttons(body, n)
		for _, v in ipairs(O.AMT) do
			if v <= (s.cash or 0) and v <= cap then
				kit.pill(ab, money(v), "chip", function()
					ui.amt = tostring(v)
					kit.repaint()
				end)
			end
		end
		n += 1
		local sb = kit.buttons(body, n)
		kit.pill(sb, "Send to " .. tostring(ui.tn), "solid", function()
			local amt = math.floor(tonumber((ui.amt:gsub("[,%s%$]", ""))) or 0)
			if kit.act("xfer", "send", ui.to, amt, ui.note) then
				ui.to, ui.tn, ui.amt, ui.note = nil, nil, "", ""
			end
			kit.repaint()
		end)
		if kit.dev then
			-- web rvHtml "💰 grant cash" (dev tools): adds cash without taking it from the dev account (O.Grant)
			kit.pill(sb, "💰 Dev: grant (free)", "chip", function()
				local amt = math.floor(tonumber((ui.amt:gsub("[,%s%$]", ""))) or 0)
				if kit.act("xfer", "grant", ui.to, amt, ui.note) then
					ui.to, ui.tn, ui.amt, ui.note = nil, nil, "", ""
				end
				kit.repaint()
			end)
			-- web rvHtml "Set cash" (gcSend(1)): the player's cash becomes the amount typed (0 allowed)
			kit.pill(sb, "💰 Dev: set cash", "chip", function()
				local amt = math.floor(tonumber((ui.amt:gsub("[,%s%$]", ""))) or -1)
				if amt >= 0 and kit.act("xfer", "setcash", ui.to, amt, ui.note) then
					ui.to, ui.tn, ui.amt, ui.note = nil, nil, "", ""
				end
				kit.repaint()
			end)
			-- web rvHtml "☠ Revive": brings back a player killed by a nuke, H-bomb or ICBM next time their game is open
			kit.pill(sb, "☠ Dev: revive", "chip", function()
				if kit.act("xfer", "revive", ui.to) then
					ui.to, ui.tn = nil, nil
				end
				kit.repaint()
			end)
		end
		kit.pill(sb, "Cancel", "ghost", function()
			ui.to, ui.tn = nil, nil
			kit.repaint()
		end)
	end
	local out = 0
	for _ in pairs(type(s.xfo) == "table" and s.xfo or {}) do
		out += 1
	end
	if out > 0 then
		txt(("%d transfer%s on the way (retried every minute until delivered)"):format(out, out == 1 and "" or "s"), T.accent)
	end
	if #(s.xf or {}) > 0 then
		n += 1
		kit.section(body, "Recent transfers", n)
		for _, x in ipairs(s.xf) do
			local v = tonumber(x.v) or 0
			local line = x.to and (x.g and ("💰 granted %s to %s"):format(kit.money(v), esc(x.to)) or ("−%s to %s"):format(kit.money(v), esc(x.to)))
				or ("+%s from %s"):format(kit.money(v), esc(tostring(x.from)))
			if x.q then
				line ..= " · on its way"
			end
			if x.fail then
				line ..= " · failed"
			end
			if x.note then
				line ..= " · " .. esc(x.note)
			end
			txt(line, x.fail and T.bad or (x.to and T.ink or T.good))
		end
	end
end
O.APPS = { ranks = { { "ranks", "Leaderboard", "b45309", "🏆" }, ranksUI }, xfer = { { "xfer", "Send Money", "047857", "💸" }, sendUI } }
return O
