-- Player-Leader antitrust case card (web mlLeader / mlOpen's atc/{country} doc, mlSweep, mlRule, mlLeadSweep, mlPhone;
-- index.html "City Market Leader + antitrust probe" 16786-16886). When a player's market share in a city triggers a case and
-- another player leads that country (seen in the last 3 days), the case goes to that Leader: open a probe (fine), wave it through
-- (Leader approval −6) or take a deal (40% of the fine as a bribe, scandal risk). No ruling in 24 h: the AI government decides.
--
-- Record: DataStore "meridia_atc_v1", one key per country "c:<country>" (web: one Firestore doc per country; here several cases
-- per country, keyed by case id, so one player's case never overwrites another's):
--   { v = 1, ld = {{u, nm, t}} (players who lead this country, newest heartbeat first, at most LMAX),
--     cs = {[id] = {id, u, nm, c, city, share, inc, fine, by, st, at, byName?, bribe?, rt?}} (at most CMAX) }
--   id = "<accused UserId>:<city>:<time the case opened>" (idempotent: a resent case is the same case).
--   st: p = waiting for the Leader, o = probe opened, w = waved through, d = deal offered, paid / bribed = the accused settled
--   (the Leader's server credits the money once, then drops the case). rt = when the Leader's ruling (o / w / d) was written:
--   the accused applies a ruling only C.HOLD s after rt, and a Leader who left mid-ruling takes it back only within C.UNDO s,
--   so the undo can never race the accused's sweep (a wave-through without the approval hit, a bribe nobody is credited).
-- Every write is an UpdateAsync with a pure transform over a validated copy (S.Clean: bad entries are dropped, numbers NaN-safe
-- and bounded, a record from a newer build is never overwritten). Reads are cached 10 s per server.
-- Accused side (s.ml.cs / s.ml.ob, see Antitrust.lua): the state is charged first and the player's save written (ctx.save), and
-- only then is the record marked paid / bribed, so a lost write or a crash can only lose the Leader's credit, never charge twice
-- or credit money nobody paid. Every sweep and ruling stops after each DataStore yield if the player left (ctx.alive: the state is
-- still states[p] and p is still in the game). A stale save loaded on another server (no session lock) that still has the case
-- sent, or the probe opened from it, while the record says paid / bribed was never charged: its sweep charges it from the
-- record. A save that paid less than the record says (cash-limited, or it answered the probe its own way) writes what it paid
-- once it is saved, and a settled record is only ever lowered by it, so the Leader is credited no more. Leader side: s.ml.ib (open cases for the
-- Government app card), s.ml.rl (what this Leader ruled, by case id), s.ml.cr (case ids already credited), s.ml.lc / hb (the
-- country this save is listed as Leader of, last heartbeat). The credit is min(what the Leader ruled, what the accused paid).
-- A ruling saves the Leader at once at most every C.SVGAP s (C.Flush); a skipped save is owed and made within C.SVGAP s, by the
-- next sweep before any credit, or by the leave save, all before the accused applies the ruling (C.HOLD).
-- Store down: Antitrust.lua hands every new case to the AI government at once (AT.Live false), and a case already sent goes to
-- the AI an hour after its 24 h (web mlHour). Dev accounts never get a case (Antitrust open) and pay no fines (AT.Fine).
-- Pure Luau apart from C.Roblox: the store is injected, so roblox/tools/test_atcase.luau runs it headless.
local Shared = script and script.Parent
local function req(n)
	return require(Shared:WaitForChild(n))
end

local C = {}
C.VER = 1
C.CMAX = 40 -- cases kept per country record (newest first)
C.UMAX = 3 -- open cases per accused player per country
C.LMAX = 8 -- Leaders listed per country
C.IB = 10 -- cases shown on the Leader's card
C.SEEN = 3 * 86400 -- web mlLeader: a Leader seen in the last 3 days
C.BEAT = 600 -- a Leader's heartbeat is rewritten this often
C.KEEP = 7 * 86400 -- any case older than this is dropped (the accused's sweep then hands it to the AI)
C.GONE = 120 -- web mlSweep: a sent case missing from the record for 2 min goes to the AI
C.SKEW = 600 -- times up to this far ahead of our clock are held (clamped), further is junk
C.KMAX = 120 -- credited / ruled ids kept (web mlLeadSweep keeps 40): 120 so >40 unpaid rulings never drop a credit; worst
-- case ~9 KB (m.rl) + ~5 KB (m.cr) of the Leader's save, and entries older than a case can live (KEEP) are dropped first
C.ST = { p = true, o = true, w = true, d = true, paid = true, bribed = true }
C.UMAXID = 2 ^ 53 - 1
C.RCD = 2 -- seconds between one Leader's rulings
C.RES = 0.3 -- rulings leave this share of the UpdateAsync request budget to saves and sweeps
C.RT = {} -- UserId -> time of the last ruling that reached the store
C.SVGAP = 10 -- a ruling saves the Leader at once at most once per this many seconds (a save key takes ~1 write per 6 s)
C.SV = {} -- UserId -> clk of the last full save this module made
C.PS = {} -- UserId -> true: a ruling's consequences are not saved yet (rate limit or a failed save)
C.UNDO = 5 -- a Leader who left takes a ruling back only within this many seconds of writing it (the Leader server's os.time)
C.HOLD = 30 -- the accused applies a ruling only this long after its time (rt): past the undo window, the 10 s read cache and
-- clock skew between servers, so an undo never races the accused's sweep

local function fin(x)
	return type(x) == "number" and x == x and x > -math.huge and x < math.huge
end
local function int(x, lo, hi)
	return fin(x) and x == math.floor(x) and x >= lo and x <= hi
end
local function str(x, n)
	return type(x) == "string" and #x > 0 and #x <= n
end
local function r0(x)
	return math.floor(x + 0.5)
end
C.Fin = fin

function C.Key(n)
	return "c:" .. string.sub((string.gsub(tostring(n), "[^%w]", "_")), 1, 45)
end
function C.Id(u, ci, at)
	return ("%d:%d:%d"):format(u, ci, at)
end

-- one validated case, or nil. D = Antitrust.D (fineCap, bribe).
function C.Case(id, x, now, n, D)
	if type(x) ~= "table" or not str(id, 64) or x.id ~= id or not string.match(id, "^%d+:%d+:%d+$") then
		return nil
	end
	if not (int(x.u, 1, C.UMAXID) and int(x.by, 1, C.UMAXID) and x.u ~= x.by and x.c == n and C.ST[x.st]) then
		return nil
	end
	if not (int(x.city, 1, 1e6) and fin(x.fine) and x.fine >= 0 and x.fine <= D.fineCap and fin(x.at)) then
		return nil
	end
	if x.at > now + C.SKEW or now - x.at > C.KEEP then
		return nil
	end
	local c = {
		id = id,
		u = x.u,
		by = x.by,
		c = n,
		st = x.st,
		city = x.city,
		fine = r0(x.fine),
		at = math.min(x.at, now),
		nm = string.sub(type(x.nm) == "string" and x.nm or "A tycoon", 1, 20),
		share = fin(x.share) and math.clamp(r0(x.share), 0, 100) or 0,
		inc = fin(x.inc) and math.clamp(r0(x.inc), 0, 1e15) or 0,
	}
	if type(x.byName) == "string" then
		c.byName = string.sub(x.byName, 1, 20)
	end
	if fin(x.rt) and x.rt <= now + C.SKEW then
		c.rt = r0(x.rt)
	end
	if x.bribe ~= nil then
		if not (fin(x.bribe) and x.bribe >= 0) then
			return nil
		end
		-- a deal is 40% of the fine; once paid it can only be less
		c.bribe = math.min(r0(x.bribe), r0(c.fine * D.bribe))
	end
	return c
end

-- Validates a stored record. nil = missing / unreadable (treated as empty), {future = true} = newer build (never overwritten).
function C.Clean(raw, now, n, D)
	if type(raw) ~= "table" then
		return nil
	end
	if raw.v ~= C.VER then
		if fin(raw.v) and raw.v > C.VER then
			return { future = true }
		end
		return nil
	end
	local r = { v = C.VER, cs = {}, ld = {} }
	local list = {}
	if type(raw.cs) == "table" then
		local seen = 0
		for id, x in pairs(raw.cs) do
			seen += 1
			if seen > C.CMAX * 4 then
				break -- a huge record is junk: look at a bounded number of entries
			end
			local c = C.Case(id, x, now, n, D)
			if c then
				table.insert(list, c)
			end
		end
	end
	table.sort(list, function(a, b)
		if a.at ~= b.at then
			return a.at > b.at
		end
		return a.id < b.id
	end)
	for i = 1, math.min(#list, C.CMAX) do
		r.cs[list[i].id] = list[i]
	end
	local ls, got = {}, {}
	if type(raw.ld) == "table" then
		for i, l in ipairs(raw.ld) do
			if i > C.LMAX * 4 then
				break
			end
			if type(l) == "table" and int(l.u, 1, C.UMAXID) and not got[l.u] and fin(l.t) and l.t <= now + C.SKEW and now - l.t <= C.SEEN then
				got[l.u] = true
				table.insert(ls, { u = l.u, nm = string.sub(type(l.nm) == "string" and l.nm or "Leader", 1, 20), t = math.min(l.t, now) })
			end
		end
	end
	table.sort(ls, function(a, b)
		if a.t ~= b.t then
			return a.t > b.t
		end
		return a.u < b.u
	end)
	for i = 1, math.min(#ls, C.LMAX) do
		r.ld[i] = ls[i]
	end
	return r
end
local function empty()
	return { v = C.VER, cs = {}, ld = {} }
end

-- web mlLeader: the most recently seen other player who leads this country (seen in the last 3 days)
function C.Pick(rec, me, now)
	local b = nil
	for _, l in ipairs(rec.ld) do
		if l.u ~= me and now - l.t <= C.SEEN and (not b or l.t > b.t) then
			b = l
		end
	end
	return b
end

-- ---------- store helpers. st.get(key) -> ok, raw ; st.upd(key, fn, keep) -> ok. ok == nil: skipped (no request budget, or
-- less than keep (share of the full budget) left). ----------
-- f(rec) changes rec and returns true to write it, or returns nothing to leave the record as it is.
local function upd(st, n, now, D, f, keep)
	local fut = false
	local ok = st.upd(C.Key(n), function(old)
		local rec = C.Clean(old, now, n, D)
		fut = rec ~= nil and rec.future == true
		if fut then
			return nil
		end
		rec = rec or empty()
		if f(rec) then
			return rec
		end
		return nil
	end, keep)
	if ok and fut then
		return false
	end
	return ok
end
local function read(st, n, now, D)
	local ok, raw = st.get(C.Key(n))
	if ok == nil then
		return nil
	elseif not ok then
		return false
	end
	local rec = C.Clean(raw, now, n, D)
	if rec and rec.future then
		return false
	end
	return rec or empty()
end
-- drop case id if it is still mine-to-drop (who = "u" accused or "by" Leader) and in one of the given states
local function drop(st, n, now, D, id, who, me, sts)
	return upd(st, n, now, D, function(rec)
		local x = rec.cs[id]
		if x and x[who] == me and sts[x.st] then
			rec.cs[id] = nil
			return true
		end
	end)
end

local function note(log, t)
	table.insert(log, "Antitrust: " .. t)
end
-- ctx.alive() -> false once this save is no longer the player's live state (they left, or were loaded again): after every
-- DataStore yield the sweep stops before touching s. ctx.save() -> true only if s itself was written to the player's save.
-- Headless tests may leave both out (always alive, always saved).
local function live(ctx)
	return not ctx.alive or ctx.alive() == true
end
local function saved(ctx)
	if ctx.save then
		return ctx.save() == true
	end
	return live(ctx)
end
-- saved() that also records the save for the ruling rate limit and settles a ruling's owed save
local function put(ctx)
	local me = ctx.uid
	if saved(ctx) then
		C.SV[me], C.PS[me] = fin(ctx.clk) and ctx.clk or ctx.now, nil
		return true
	end
	return false
end
-- a ruling's save, at most once per C.SVGAP s per Leader; a skipped or failed one stays owed (C.PS) and is paid by
-- ctx.later (Roblox: within C.SVGAP s, well before the accused applies the ruling at C.HOLD s), the Leader's next sweep (before
-- it credits or drops anything), the autosave or the leave save
function C.Flush(ctx)
	local me = ctx.uid
	local t = fin(ctx.clk) and ctx.clk or ctx.now
	local last = C.SV[me]
	if last and t >= last and t - last < C.SVGAP then
		C.PS[me] = true
		return false
	end
	if put(ctx) then
		return true
	end
	C.PS[me] = true
	return false
end
-- an answer for this case is already queued: it was charged on this save
local function queued(m, id)
	for _, e in ipairs(m.ob) do
		if type(e) == "table" and e.id == id then
			return true
		end
	end
	return false
end
local function cityName(ci)
	local c = req("GameData").Cities[ci]
	return c and c.name or "a city"
end

-- a stale save settles a case the record says another save paid (m.cs sent, or m.pr opened from it): charged what the
-- record says (capped as on the normal path: the fine at this save's own fine, a bribe at 40% of it; auto, so cash never goes
-- below 0; dev pays nothing) and closed, all in s with no yield. An answer already queued for the case means this save was
-- charged: never twice. Charged less than the record (not enough cash, dev, the cap): an answer with what was paid is queued,
-- and step 3 lowers the record to it once this save is written, so the Leader is credited no more than this save paid.
local function settle(s, m, d, fine, n, ci, id, ctx, log)
	local AT = req("Antitrust")
	local D = AT.D
	local had = queued(m, id)
	AT.Done(s, ci)
	if had then
		return
	end
	local br = d.st == "bribed"
	local amt = br and math.min(math.max(0, d.bribe or 0), r0(math.max(0, fine) * D.bribe)) or math.min(math.max(0, d.fine), math.max(0, fine))
	local v = AT.Fine(s, amt, not br and n or nil, true, ctx.dev, log)
	note(log, (br and "You paid %s to make the %s case go away" or "Antitrust fine of %s for your dominance of %s"):format(req("Gov").Money(v), cityName(ci)))
	if v < (br and (d.bribe or 0) or d.fine) then
		table.insert(m.ob, { id = id, n = n, st = d.st, v = v, t = ctx.now })
		while #m.ob > 5 do
			table.remove(m.ob, 1)
		end
	end
end

-- ---------- one player's sweep (every 30 s while they have a case, an answer to write, or lead a country) ----------
-- ctx = {uid, name, now, dev, lead = country this save leads or nil}. Returns log lines, changed (resend the state).
function C.Sweep(s, ctx, st)
	local AT = req("Antitrust")
	local D = AT.D
	local log, now, me = {}, ctx.now, ctx.uid
	local m = AT.S(s)
	local ch = false
	local money = req("Gov").Money

	-- 1. send a new case (web mlOpen): to the Leader of that country, or the AI if there is none / the store fails
	local cs = m.cs
	if cs and cs.st == "q" then
		local ci, n = tonumber(cs.city), cs.n
		local id = C.Id(me, ci, math.floor(cs.at))
		local share = r0(AT.Share(s, ci) * 100)
		local inc = r0(math.max(0, AT.CityProfit(s, ci)))
		local res
		local ok = upd(st, n, now, D, function(rec)
			res = nil
			local had = rec.cs[id]
			if had then -- sent before and the answer was lost: the same case
				res = had.u == me and had or false
				return
			end
			local L = C.Pick(rec, me, now)
			local tot, mine = 0, 0
			for _, x in pairs(rec.cs) do
				tot += 1
				if x.u == me and (x.st == "p" or x.st == "o" or x.st == "d") then
					mine += 1
				end
			end
			if not L or tot >= C.CMAX or mine >= C.UMAX then
				res = false
				return
			end
			res = { id = id, u = me, nm = string.sub(tostring(ctx.name or "Tycoon"), 1, 20), c = n, city = ci, share = share, inc = inc, fine = cs.fine, by = L.u, st = "p", at = now, ln = L.nm }
			local x = table.clone(res)
			x.ln = nil
			rec.cs[id] = x
			return true
		end)
		if ok == nil or m.cs ~= cs or not live(ctx) then
			return log, ch -- no request budget yet (try next sweep), the case changed while the write was in flight, or I left
		end
		ch = true
		if ok and res then
			cs.st, cs.id, cs.by, cs.at = "s", id, res.by, res.at
			cs.name = string.sub(tostring(res.ln or "the Leader"), 1, 20)
			note(log, ("Antitrust case over %s sent to %s of %s"):format(cityName(ci), cs.name, n))
		else
			m.cs = nil
			AT.Ai(s, ci, cs.fine, log)
		end
	elseif cs and cs.st == "s" and type(cs.id) == "string" then
		-- 2. a sent case: follow the Leader's ruling (web mlSweep)
		local rec = read(st, cs.n, now, D)
		if not live(ctx) then
			return log, ch -- left during the read: this s was already saved and dropped, charging it would create money
		end
		if rec and m.cs == cs then
			local ci, n = tonumber(cs.city), cs.n
			local d = rec.cs[cs.id]
			if d and d.u ~= me then
				d = nil
			end
			local by = string.sub(d and d.byName or cs.name or "the Leader", 1, 20)
			-- ruled moments ago: the Leader's server may still take it back (Rule's undo), so it is applied on a later sweep
			local held = d and d.rt and (d.st == "o" or d.st == "w" or d.st == "d") and now - d.rt < C.HOLD
			if held then
				ch = false -- nothing to apply yet
			elseif not d then
				if now - cs.at > C.GONE then
					ch = true
					m.cs = nil
					AT.Ai(s, ci, cs.fine, log)
				end
			elseif d.st == "o" then
				ch = true
				AT.Probe(s, ci, cs.fine, ("%s (Leader of %s)"):format(by, n), log, cs.id)
			elseif d.st == "w" then
				ch = true
				AT.Done(s, ci)
				note(log, ("%s waved through your dominance of %s"):format(by, cityName(ci)))
				drop(st, n, now, D, cs.id, "u", me, { w = true })
			elseif d.st == "d" then
				ch = true
				-- the charge, the closed case and the answer to write change s together (no yield in between), so a save has all
				-- or none of them; an answer already queued for this case means it was charged: never charge it again
				local had = queued(m, cs.id)
				AT.Done(s, ci)
				if not had then
					local v = AT.Fine(s, math.min(math.max(0, d.bribe or 0), r0(math.max(0, cs.fine) * D.bribe)), nil, true, ctx.dev, log)
					note(log, ("You paid %s to make the %s case go away"):format(money(v), cityName(ci)))
					table.insert(m.ob, { id = cs.id, n = n, st = "bribed", v = v, t = now })
					while #m.ob > 5 do
						table.remove(m.ob, 1)
					end
				end
			elseif (d.st == "paid" or d.st == "bribed") and now - cs.at > C.GONE then
				-- a stale save against a settled record: another server charged this case and wrote paid / bribed, then this
				-- older save was loaded (no session lock) and will overwrite the charged one. A save that holds the charge has
				-- m.cs == nil (the charge and Done change s together), so this save was never charged: charge it here from the
				-- record (what the Leader is credited from). A second sweep finds m.cs == nil: never charged twice.
				ch = true
				settle(s, m, d, cs.fine, n, ci, cs.id, ctx, log)
			elseif d.st == "p" and now - d.at > D.wait then
				ch = true
				m.cs = nil
				-- the AI ruling lands in s before drop() yields (as the "w" branch closes before its drop), so a save taken
				-- while the drop is in flight has both the closed case and the ruling
				AT.Ai(s, ci, cs.fine, log, ("No ruling from the Leader in 24 h: the %s government"):format(n))
				drop(st, n, now, D, cs.id, "u", me, { p = true })
			end
		end
	elseif not cs and type(m.pr) == "table" and str(m.pr.cid, 64) and not queued(m, m.pr.cid) then
		-- 2b. an open probe from a Leader's case (web mlProbe's cid) on a stale save: another server answered this probe, charged
		-- it, saved and wrote paid to the record, then this older save was loaded (no session lock). An answer closes the probe
		-- in the same step that queues it (AT.Owe + Done), so a save that still has the probe open never paid it: charge it here
		-- from the record, before this save's own answer could pay less (sell, a lobby that works) than the Leader is credited
		local pr = m.pr
		local n, ci = AT.Country(pr), tonumber(pr.city)
		local rec = n and read(st, n, now, D)
		if not live(ctx) then
			return log, ch
		end
		local d = rec and rec.cs[pr.cid]
		if d and d.u == me and (d.st == "paid" or d.st == "bribed") and m.pr == pr and not queued(m, pr.cid) then
			ch = true
			settle(s, m, d, fin(pr.fine) and pr.fine or 0, n, ci, pr.cid, ctx, log)
		end
	end

	-- 3. write my answers back to the cases (web mlAct "paid" / mlSweep "bribed"). The Leader is credited from the record, so
	-- "paid" / "bribed" is written only once the save holding the charge was written: a failed save or a crash leaves the
	-- charge and the answer (m.ob) unsaved together, never a credit for money nobody paid. A rewrite finds the case already
	-- answered and changes nothing, unless it paid less than the record says (another save of mine settled it): then it is lowered.
	if not live(ctx) then
		return log, ch
	end
	for i = #m.ob, 1, -1 do
		local e = m.ob[i]
		if not (type(e) == "table" and str(e.id, 64) and type(e.n) == "string" and (e.st == "paid" or e.st == "bribed") and fin(e.v) and e.v >= 0 and fin(e.t) and now - e.t <= C.KEEP) then
			table.remove(m.ob, i)
			ch = true
		end
	end
	if #m.ob > 0 and not put(ctx) then
		return log, ch -- not saved (store error, or I left): the answers stay for the next sweep
	end
	for _, e in ipairs(table.clone(m.ob)) do
		local from = e.st == "paid" and "o" or "d"
		local ok = upd(st, e.n, now, D, function(rec)
			local x = rec.cs[e.id]
			if x and x.u == me and x.st == from then
				x.st = e.st
				if e.st == "paid" then
					x.fine = math.min(r0(e.v), D.fineCap)
				else
					x.bribe = math.min(r0(e.v), r0(x.fine * D.bribe))
				end
				return true
			elseif x and x.u == me and x.st == e.st then
				-- already settled by another save of mine (no session lock): this save paid only e.v, and whichever save survives,
				-- the Leader's credit (min of the ruling and this amount) must not be more than it paid. Only ever lowered.
				local k = e.st == "paid" and "fine" or "bribe"
				if (x[k] or 0) > r0(e.v) then
					x[k] = r0(e.v)
					return true
				end
			end
		end)
		if not live(ctx) then
			return log, ch
		end
		if ok then
			local i = table.find(m.ob, e)
			if i then
				table.remove(m.ob, i)
				ch = true
			end
		end
	end

	-- 4. Leader side: list me as this country's Leader, show my cases, credit settled ones (web mlListen / mlLeadSweep)
	local L = ctx.lead
	if m.lc and m.lc ~= L then
		local old = m.lc
		if upd(st, old, now, D, function(rec)
			for i, l in ipairs(rec.ld) do
				if l.u == me then
					table.remove(rec.ld, i)
					return true
				end
			end
		end) and live(ctx) then
			if m.lc == old then
				m.lc, m.hb = nil, nil
			end
		end
	end
	if not live(ctx) then
		return log, ch
	end
	if not L then
		if m.ib then
			m.ib = nil
			ch = true
		end
		return log, ch
	end
	if m.lc ~= L or now - (tonumber(m.hb) or 0) >= C.BEAT then
		if upd(st, L, now, D, function(rec)
			for i, l in ipairs(rec.ld) do
				if l.u == me then
					table.remove(rec.ld, i)
					break
				end
			end
			table.insert(rec.ld, 1, { u = me, nm = string.sub(tostring(ctx.name or "Leader"), 1, 20), t = now })
			while #rec.ld > C.LMAX do
				table.remove(rec.ld)
			end
			return true
		end) and live(ctx) then
			m.lc, m.hb = L, now
		end
	end
	if C.PS[me] then
		C.Flush(ctx) -- a ruling's owed save goes before any credit (the drop below saves again in any case)
		if not live(ctx) then
			return log, ch
		end
	end
	local rec = read(st, L, now, D)
	if not rec or not live(ctx) then
		return log, ch
	end
	m.cr = type(m.cr) == "table" and m.cr or {}
	m.rl = type(m.rl) == "table" and m.rl or {}
	local old = {}
	for _, x in ipairs(type(m.ib) == "table" and m.ib or {}) do
		if type(x) == "table" and x.id then
			old[x.id] = true
		end
	end
	local ib, done = {}, {}
	for id, x in pairs(rec.cs) do
		if x.by == me and x.u ~= me then
			if x.st == "p" and now - x.at <= D.wait then
				table.insert(ib, { id = id, nm = x.nm, city = x.city, share = x.share, inc = x.inc, fine = x.fine, at = x.at })
				if not old[id] then
					note(log, ("Antitrust case: %s dominates %s. Decide in the Government app"):format(x.nm, cityName(x.city)))
				end
			elseif x.st == "paid" or x.st == "bribed" then
				table.insert(done, id)
				if not m.cr[id] then
					m.cr[id] = now
					local r = type(m.rl[id]) == "table" and m.rl[id] or {}
					local paid = x.st == "paid"
					local mine = tonumber(paid and r.fine or r.bribe) or 0
					local got = (paid and x.fine or x.bribe) or 0
					local v = fin(mine) and math.max(0, math.min(r0(mine), r0(got))) or 0
					m.rl[id] = nil
					if v > 0 then
						s.cash += v
						table.insert(log, paid and ("Politics: Antitrust fine of %s from %s paid into the %s treasury"):format(money(v), x.nm, L) or ("Politics: You pocketed a %s bribe from %s"):format(money(v), x.nm))
					end
					ch = true
				end
			end
		end
	end
	table.sort(ib, function(a, b)
		return a.at < b.at
	end)
	while #ib > C.IB do
		table.remove(ib)
	end
	local sig = function(t)
		local k = {}
		for _, x in ipairs(t or {}) do
			table.insert(k, x.id)
		end
		return table.concat(k, ",")
	end
	if sig(ib) ~= sig(m.ib) then
		ch = true
	end
	m.ib = ib
	for _, o in ipairs({ m.cr, m.rl }) do
		C.Prune(o, now)
	end
	-- the settled cases leave the record only once the credit (and m.cr) is saved; until then m.cr stops a second credit here
	if #done > 0 and put(ctx) then
		local set = {}
		for _, id in ipairs(done) do
			set[id] = true
		end
		upd(st, L, now, D, function(r2)
			local any = false
			for id in pairs(set) do
				local x = r2.cs[id]
				if x and x.by == me and (x.st == "paid" or x.st == "bribed") then
					r2.cs[id] = nil
					any = true
				end
			end
			return any
		end)
	end
	return log, ch
end

-- keep the KMAX newest entries of an id -> (time | {t}) map, none older than a case can stay in the record (C.KEEP from its
-- opening, which is before any ruling or credit, plus clock skew): such a case can never be credited or show up again
function C.Prune(o, now)
	local ks = {}
	for k, v in pairs(o) do
		local t = tonumber(type(v) == "table" and v.t or v) or 0
		if fin(now) and now - t > C.KEEP + C.SKEW then
			o[k] = nil
		else
			table.insert(ks, { k = k, t = t })
		end
	end
	if #ks <= C.KMAX then
		return
	end
	table.sort(ks, function(a, b)
		return a.t > b.t
	end)
	for i = C.KMAX + 1, #ks do
		o[ks[i].k] = nil
	end
end

-- ---------- the Leader rules on a case (web mlRule). v = "o" open probe | "w" wave through | "d" take a deal ----------
function C.Rule(s, ctx, st, id, v, log)
	if not (str(id, 64) and (v == "o" or v == "w" or v == "d")) then
		return false, "Bad ruling"
	end
	local L = ctx.lead
	if not L then
		return false, "Only the Leader of the country can rule on this case"
	end
	local AT = req("Antitrust")
	local D = AT.D
	local now, me = ctx.now, ctx.uid
	-- only a case on my own card (web ML.inbox.find), at most one ruling per C.RCD s, before any DataStore call
	local mine = false
	for _, x in ipairs(type(AT.S(s).ib) == "table" and s.ml.ib or {}) do
		mine = mine or (type(x) == "table" and x.id == id)
	end
	if not mine then
		return false, "No such case for you"
	end
	local t = fin(ctx.clk) and ctx.clk or now
	if C.RT[me] and math.abs(t - C.RT[me]) < C.RCD then
		return false, "Wait a moment before ruling again"
	end
	C.RT[me] = t
	-- rt: when the ruling was written (this server's os.time, read inside the transform); the accused holds it C.HOLD s
	local function tm()
		return fin(ctx.tm and ctx.tm()) and ctx.tm() or now
	end
	local got, why, rt
	local ok = upd(st, L, now, D, function(rec)
		got, why = nil, nil
		local x = rec.cs[id]
		if not x or x.by ~= me or x.u == me then
			why = "No such case for you"
			return
		end
		if x.st ~= "p" or now - x.at > D.wait then
			why = "This case is no longer open"
			return
		end
		x.st = v
		x.byName = string.sub(tostring(ctx.name or "Leader"), 1, 20)
		rt = tm()
		x.rt = rt
		if v == "d" then
			x.bribe = r0(math.max(0, x.fine) * D.bribe)
		end
		got = table.clone(x)
		return true
	end, C.RES)
	if ok == nil then
		return false, "Busy, try again in a moment"
	elseif not ok then
		return false, "Couldn't record the ruling: the case record can't be reached"
	elseif not got then
		return false, why or "This case is no longer open"
	end
	if not live(ctx) then
		-- left while the ruling was written: its consequences (approval, scandal, m.rl) would land on a dropped save, so take
		-- the ruling back while the case still shows it. If this write fails or comes later than C.UNDO s, the ruling stands
		-- with no cost to the Leader (a wave-through without the approval hit; a deal the accused pays that nobody is credited)
		upd(st, L, now, D, function(rec)
			local x = rec.cs[id]
			-- only my own write and only within C.UNDO s of it: past that the accused may already have applied it (C.HOLD)
			if x and x.by == me and x.st == v and x.rt == rt and tm() - rt < C.UNDO then
				x.st, x.byName, x.bribe, x.rt = "p", nil, nil, nil
				return true
			end
		end)
		return false, "You left before the ruling was recorded"
	end
	local money = req("Gov").Money
	local m = AT.S(s)
	m.rl = type(m.rl) == "table" and m.rl or {}
	m.rl[id] = { fine = got.fine, bribe = got.bribe or 0, t = now }
	C.Prune(m.rl, now)
	for i, x in ipairs(type(m.ib) == "table" and m.ib or {}) do
		if x.id == id then
			table.remove(m.ib, i)
			break
		end
	end
	local cn = cityName(got.city)
	local p = s.pol or {}
	s.pol = p
	if v == "o" then
		table.insert(log, ("Politics: You opened an antitrust probe into %s in %s"):format(got.nm, cn))
	elseif v == "w" then
		p.appr = math.max(0, (tonumber(p.appr) or 0) - D.wave)
		table.insert(log, ("Politics: News: %s's Leader waves through %s's grip on %s. Approval −%d"):format(L, got.nm, cn, D.wave))
	else
		-- web: a scandal fine (not auto: cash may go below 0), approval −6 and an arrest. Dev accounts never roll a scandal
		-- (Roblox convention, as in Antitrust lobbying), and AT.Fine charges them nothing anyway.
		if not ctx.dev and math.random() < AT.LobbyScan(s, L) then
			local f = AT.Fine(s, got.bribe * 2, L, false, ctx.dev, log)
			p.appr = math.max(0, (tonumber(p.appr) or 0) - 6)
			table.insert(log, ("Politics: Bribery scandal: the deal with %s leaked. Fined %s"):format(got.nm, money(f)))
			local c = req("GameData").Cities[got.city]
			req("Underground").Arrest(s, "bribing officials", 12, c, true)
		else
			table.insert(log, ("Politics: You took a deal from %s: %s once they pay"):format(got.nm, money(got.bribe)))
		end
	end
	-- the consequences are in s now (no yield since the alive check), so a leave from here on saves them; saving at once also
	-- keeps them through a crash before the next autosave. At most once per C.SVGAP s: a skipped save is owed (C.Flush)
	if not C.Flush(ctx) and ctx.later then
		ctx.later()
	end
	return true, "Ruling recorded"
end

-- does this save need a sweep? (a case, a probe from a Leader's case, an answer to write, a Leader listing, or it leads a country)
function C.Needs(s, lead)
	local m = type(s.ml) == "table" and s.ml or nil
	return lead ~= nil or (m ~= nil and (m.cs ~= nil or (type(m.pr) == "table" and m.pr.cid ~= nil) or (type(m.ob) == "table" and #m.ob > 0) or m.lc ~= nil or m.ib ~= nil))
end

-- ---------- live server wiring (one line in Main.server.lua) ----------
-- E = {h = handlers, st = states, log = logLine, nt = notice, push = push, dev = function(player) -> antitrust immunity,
--      js = joinSyncing (player) -> true in the join window, sv = save (player) -> true if states[player] was written}
function C.Roblox(E)
	local AT = req("Antitrust")
	local Off = req("Office")
	local DSS = game:GetService("DataStoreService")
	local X = { ok = false, cache = {}, busy = {}, bad = nil } -- bad: os.clock of the first failed call since the last good one
	pcall(function()
		X.ds = DSS:GetDataStore("meridia_atc_v1")
	end)
	local Players = game:GetService("Players")
	Players.PlayerRemoving:Connect(function(p)
		C.RT[p.UserId], C.SV[p.UserId], C.PS[p.UserId] = nil, nil, nil -- the leave save covers an owed ruling save
	end)
	-- keep: share of the full budget (60 + 10 per player a minute) to leave unspent
	local function budget(kind, keep)
		local ok, n = pcall(function()
			return DSS:GetRequestBudgetForRequestType(Enum.DataStoreRequestType[kind])
		end)
		return not ok or type(n) ~= "number" or n >= math.max(1, (keep or 0) * (60 + 10 * #Players:GetPlayers()))
	end
	X.st = {
		get = function(k)
			local c = X.cache[k]
			if c and os.clock() - c.t < 10 then
				return true, c.v
			end
			if not budget("GetAsync") then
				return nil
			end
			local ok, v = pcall(function()
				return X.ds:GetAsync(k)
			end)
			if ok then
				X.cache[k] = { t = os.clock(), v = v }
			end
			X.bad = not ok and (X.bad or os.clock()) or nil
			return ok, v
		end,
		upd = function(k, fn, keep)
			if not budget("UpdateAsync", keep) then
				return nil
			end
			local ok = pcall(function()
				X.ds:UpdateAsync(k, function(old)
					return fn(old)
				end)
			end)
			X.cache[k] = nil
			X.bad = not ok and (X.bad or os.clock()) or nil
			return ok
		end,
	}
	-- reachable: the startup probe worked and calls haven't been failing for 10 minutes straight
	AT.Live = function()
		return X.ok and not (X.bad and os.clock() - X.bad > 600)
	end
	local function lead(s)
		return Off.Leader(s) and s.pol and type(s.pol.c) == "string" and s.pol.c or nil
	end
	-- alive / save as Send Money's XF.ctx: s is still the player's live state; save writes s itself (E.sv = Main's save, which
	-- saves states[p] and returns true only on a successful SetAsync)
	local function ctx(p, s)
		local function alive()
			return E.st[p] == s and p.Parent ~= nil -- p.Parent: a player who left (PlayerRemoving's save still yielding) is gone
		end
		local c = { uid = p.UserId, name = p.Name, now = os.time(), tm = os.time, clk = os.clock(), dev = E.dev(p), lead = lead(s), alive = alive, save = function()
			return alive() and E.sv ~= nil and E.sv(p) == true and alive() -- alive again: E.sv yields
		end }
		-- an owed ruling save: retried every C.SVGAP s while owed and the player is here (a few tries; the sweep and the leave
		-- save cover the rest)
		c.later = function()
			task.spawn(function()
				for _ = 1, 3 do
					task.wait(C.SVGAP)
					if not (C.PS[p.UserId] and alive()) or C.Flush(ctx(p, s)) then
						return
					end
				end
			end)
		end
		return c
	end
	local function report(p, s, log)
		for _, l in ipairs(log) do
			E.log(s, l)
		end
	end
	-- the probe answers on the city Business tab and the dev test tool (were in Main.server.lua)
	E.h.antitrust = function(p, s, a)
		local log = {}
		local ok, msg = AT.Act(s, a, E.dev(p), log)
		report(p, s, log)
		return ok, msg
	end
	E.h.antitrustforce = function(p, s, ci)
		if not req("Economy").IsDev(p) then
			return false, "Dev only"
		end
		local log = {}
		local ok, msg = AT.Force(s, tonumber(ci), log)
		report(p, s, log)
		return ok, msg
	end
	-- the Leader's case card in the Government app
	E.h.atrule = function(p, s, id, v)
		if not X.ok then
			return false, "Antitrust cases can't be reached on this server"
		end
		local log = {}
		local ok, msg = C.Rule(s, ctx(p, s), X.st, id, v, log)
		report(p, s, log)
		return ok, msg
	end
	task.spawn(function()
		local tryAt = -math.huge
		while true do
			local t = os.clock()
			if not X.ok and X.ds and t - tryAt >= 300 then
				tryAt = t
				X.ok = pcall(function()
					X.ds:GetAsync("probe")
				end)
				if not X.ok then
					warn("Meridia: antitrust cases unavailable (DataStore not reachable); the AI government decides every case")
				end
			end
			if X.ok then
				for p, s in pairs(E.st) do
					if not X.busy[p] and C.Needs(s, lead(s)) and not (E.js and E.js(p)) then
						X.busy[p] = true
						task.spawn(function()
							local ok, log, ch = pcall(C.Sweep, s, ctx(p, s), X.st)
							X.busy[p] = nil
							if not ok then
								warn("Meridia: antitrust case sweep failed for", p.Name, log)
							elseif E.st[p] == s then
								report(p, s, log)
								for _, l in ipairs(log) do
									E.nt(p, l)
								end
								if ch or #log > 0 then
									E.push(p)
								end
							end
						end)
					end
				end
			end
			task.wait(30)
		end
	end)
end

return C
