-- Stub tests for Shared/SaveLock.lua (player-save session lock, DataStore meridia_lock_v1, key "l<UserId>"). The DataStore is a stub
-- with UpdateAsync semantics (JSON-like copies in and out, a nil transform result cancels, an outage flag errors); the clock and wait
-- are fake (wait advances the clock and runs a hook, so another server can act during a wait). Two servers A and B share the store.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_savelock.luau
local L = require("../src/shared/SaveLock")

local pass, fail = 0, 0
local function check(name, cond, extra)
	if cond then
		pass += 1
	else
		fail += 1
		print("FAIL " .. name .. (extra ~= nil and (" :: " .. tostring(extra)) or ""))
	end
end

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

local function newStore()
	local st = { vals = {}, fail = false, writes = 0 }
	st.UpdateAsync = function(self, key, fn)
		if self.fail then
			error("DataStore request was rejected (stub outage)")
		end
		local new = fn(copy(self.vals[key]))
		if new == nil then
			return nil
		end
		self.writes += 1
		self.vals[key] = copy(new)
		return copy(new)
	end
	return st
end

local clock = { t = 1000000, hook = nil, waited = 0 }
local function now()
	return clock.t
end
local function wait(s)
	clock.t += s
	clock.waited += s
	if clock.hook then
		clock.hook()
	end
end
local warns = {}
local function mk(ds, id, nowf, onLost)
	return L.new({
		ds = ds,
		id = id,
		onLost = onLost,
		now = nowf or now,
		wait = wait,
		warn = function(...)
			table.insert(warns, table.concat({ ... }, " "))
		end,
	})
end
local function reset()
	clock.t, clock.hook, clock.waited = 1000000, nil, 0
	table.clear(warns)
end

-- a mini save(): Main's guard (write only while the lock is held)
local function save(lock, saves, uid, v, tok)
	if not lock.Held(uid, tok) then
		return false
	end
	saves[uid] = v
	return true
end

-- ---------- pure transform ----------
do
	check("take empty", L.Take(nil, "A", 100).j == "A")
	check("take cleared", L.Take({}, "A", 100).j == "A")
	check("take own", L.Take({ j = "A", t = 90 }, "A", 100).t == 100)
	check("take other live -> cancel", L.Take({ j = "B", t = 50 }, "A", 100) == nil)
	check("take other expired", L.Take({ j = "B", t = 100 - L.TTL }, "A", 100).j == "A")
	check("take other just alive", L.Take({ j = "B", t = 100 - L.TTL + 1 }, "A", 100) == nil)
	check("fast clock within skew = live", L.Take({ j = "B", t = 100 + 300 }, "A", 100) == nil)
	check("far-future stamp = junk, free", L.Take({ j = "B", t = 100 + L.SKEW + 1 }, "A", 100).j == "A")
	check("bad stamp = free", L.Take({ j = "B", t = "x" }, "A", 100).j == "A")
	check("nan stamp = free", L.Take({ j = "B", t = 0 / 0 }, "A", 100).j == "A")
	check("key", L.Key(42) == "l42")
end

-- ---------- lock excludes the other server; same-server reacquire ----------
do
	reset()
	local ds = newStore()
	local A, B = mk(ds, "A"), mk(ds, "B")
	check("A acquires", A.Acquire(1) ~= false)
	check("A holds", A.Held(1))
	check("stored", ds.vals["l1"].j == "A" and ds.vals["l1"].t == clock.t)
	local t0 = clock.t
	check("B refused after waiting", B.Acquire(1) == false)
	check("B waited WAIT s", clock.t - t0 >= L.WAIT and clock.t - t0 <= L.WAIT + L.RETRY, clock.t - t0)
	check("B not held", not B.Held(1))
	check("A still owner", ds.vals["l1"].j == "A")
	A.Release(1)
	check("A reacquire after release ok", A.Acquire(1) ~= false and A.Held(1))
	check("other uid free for B", B.Acquire(2) ~= false and B.Held(2))
end

-- ---------- TTL expiry lets B take over; A then loses it at its heartbeat and stops saving ----------
do
	reset()
	local ds = newStore()
	local A, B = mk(ds, "A"), mk(ds, "B")
	local saves = {}
	A.Acquire(1)
	check("A saves", save(A, saves, 1, "a1"))
	clock.t += L.TTL -- A froze (no heartbeat) for TTL s
	check("B takes expired lock", B.Acquire(1) ~= false and ds.vals["l1"].j == "B")
	A.Beat()
	check("A lost after heartbeat", A.Held(1) == false)
	check("lost warned", #warns >= 1)
	check("A save skipped", save(A, saves, 1, "a-late") == false and saves[1] == "a1")
	check("B saves", save(B, saves, 1, "b1") and saves[1] == "b1")
	check("store still B", ds.vals["l1"].j == "B")
	A.Beat()
	check("lost stays lost (no re-take by heartbeat)", A.Held(1) == false and ds.vals["l1"].j == "B")
	A.Release(1) -- PlayerRemoving on A: not its lock, keep B's
	check("A release of lost lock leaves B's", ds.vals["l1"].j == "B" and B.Held(1))
end

-- ---------- release then B acquires; release by non-owner does nothing ----------
do
	reset()
	local ds = newStore()
	local A, B = mk(ds, "A"), mk(ds, "B")
	A.Acquire(1)
	B.Release(1)
	check("non-owner release keeps A", ds.vals["l1"].j == "A" and A.Held(1))
	A.Release(1)
	check("A released", not A.Held(1) and ds.vals["l1"].j == nil)
	local t0 = clock.t
	check("B acquires at once", B.Acquire(1) ~= false and clock.t == t0 and ds.vals["l1"].j == "B")
	A.Release(1)
	check("A release after B took it does nothing", ds.vals["l1"].j == "B")
end

-- ---------- heartbeat keeps A past TTL ----------
do
	reset()
	local ds = newStore()
	local A, B = mk(ds, "A"), mk(ds, "B")
	A.Acquire(1)
	for _ = 1, 10 do
		clock.t += L.BEAT
		A.Beat()
	end
	check("A still held after 300 s", A.Held(1) and ds.vals["l1"].t == clock.t)
	clock.t += L.BEAT
	check("B still refused", B.Acquire(1) == false and A.Held(1))
end

-- ---------- wait-retry: A releases during B's wait ----------
do
	reset()
	local ds = newStore()
	local A, B = mk(ds, "A"), mk(ds, "B")
	A.Acquire(1)
	local n = 0
	clock.hook = function()
		n += 1
		if n == 3 then
			A.Release(1) -- A's PlayerRemoving lands 6 s into B's wait
		end
	end
	local t0 = clock.t
	check("B acquires after A releases", B.Acquire(1) ~= false)
	check("after ~6 s", clock.t - t0 == 3 * L.RETRY, clock.t - t0)
	check("B owner", ds.vals["l1"].j == "B" and B.Held(1) and not A.Held(1))
	clock.hook = nil
end

-- ---------- DataStore errors / no DataStore fail open ----------
do
	reset()
	local ds = newStore()
	ds.fail = true
	local A = mk(ds, "A")
	check("error fails open", A.Acquire(1) ~= false and A.Held(1))
	check("warned once", #warns == 1)
	A.Acquire(2)
	check("still one warning", #warns == 1)
	A.Beat()
	check("heartbeat error does not mark lost", A.Held(1))
	A.Release(1) -- errors inside pcall, no throw
	check("release on outage ok", not A.Held(1))
	ds.fail = false
	A.Beat()
	check("heartbeat after outage writes the lock", ds.vals["l2"] and ds.vals["l2"].j == "A")

	reset()
	local N = mk(nil, "A")
	check("no store: acquire true", N.Acquire(5) ~= false)
	check("no store: held (fail open)", N.Held(5) and N.Held(6))
	N.Release(5)
	N.ReleaseAll()
	N.Beat()
	check("no store: one warning", #warns == 1)
end

-- ---------- ReleaseAll, fast rejoin on the same server ----------
do
	reset()
	local ds = newStore()
	local A = mk(ds, "A")
	A.Acquire(1)
	A.Acquire(2)
	A.ReleaseAll()
	check("release all", ds.vals["l1"].j == nil and ds.vals["l2"].j == nil and not A.Held(1) and not A.Held(2))

	-- Release's transform runs while the same player is re-acquiring on this server: the lock is kept
	A.Acquire(3)
	local ds2 = ds
	local orig = ds2.UpdateAsync
	local once = true
	ds2.UpdateAsync = function(self, key, fn)
		if once then
			once = false
			ds2.UpdateAsync = orig
			A.Acquire(3) -- rejoin lands before the old Release commits
		end
		return orig(self, key, fn)
	end
	A.Release(3)
	check("rejoin keeps lock", A.Held(3) and ds.vals["l3"].j == "A")
end

-- ---------- slower clock on B (documented limit): within TTL - BEAT skew B still sees A as live ----------
do
	reset()
	local ds = newStore()
	local A = mk(ds, "A")
	local B = mk(ds, "B", function()
		return clock.t + (L.TTL - L.BEAT - 1) -- B's clock runs 59 s fast relative to A
	end)
	A.Acquire(1)
	clock.t += L.BEAT - 1
	A.Beat()
	check("skewed B refused while A beats", B.Acquire(1) == false and A.Held(1))
end

-- ---------- B1: rejoin on the same server while the old session's PlayerRemoving is still saving ----------
do
	reset()
	local ds = newStore()
	local A = mk(ds, "A")
	local saves = {}
	local t1 = A.Acquire(1, nil, true)
	check("token is a number", type(t1) == "number")
	check("loaded", A.Loaded(1, t1) == true)
	save(A, saves, 1, "v1", t1)
	A.Closing(1, t1) -- PlayerRemoving starts; its save() yields
	local n, seen = 0, nil
	clock.hook = function()
		n += 1
		if n == 1 then -- the old save lands, then the old Release
			save(A, saves, 1, "v2", t1)
			A.Release(1, t1)
		end
	end
	local t0 = clock.t
	local t2 = A.Acquire(1, nil, true) -- rejoin
	seen = saves[1] -- load() after Acquire
	clock.hook = nil
	check("rejoin waited for the old release", t2 and clock.t - t0 == L.RETRY, clock.t - t0)
	check("new session token", t2 ~= t1)
	check("rejoin loads the old session's last save", seen == "v2", seen)
	check("rejoin holds", A.Held(1) and A.Held(1, t2) and ds.vals["l1"].j == "A")
	check("old token no longer held", not A.Held(1, t1))
	check("old token save refused", save(A, saves, 1, "stale", t1) == false and saves[1] == "v2")
	A.Release(1, t1) -- a late duplicate of the old release
	check("old release is a no-op", A.Held(1, t2) and ds.vals["l1"].j == "A")
	A.Loaded(1, t2)
	check("new session saves", save(A, saves, 1, "v3", t2) and saves[1] == "v3")
end

-- ---------- S-B: rejoin's PlayerAdded fires before the old PlayerRemoving (same server) ----------
do
	reset()
	local ds = newStore()
	local A = mk(ds, "A")
	local saves = {}
	local t1 = A.Acquire(1, nil, true)
	A.Loaded(1, t1)
	save(A, saves, 1, "v1", t1)
	local n = 0
	clock.hook = function()
		n += 1
		if n == 2 then -- the old PlayerRemoving fires 4 s into the rejoin's wait: Closing -> save -> Release
			A.Closing(1, t1)
			save(A, saves, 1, "v2", t1)
			A.Release(1, t1)
		end
	end
	local t0 = clock.t
	local t2 = A.Acquire(1, nil, true)
	local seen = saves[1]
	clock.hook = nil
	check("rejoin first: waits for the old session", t2 and t2 ~= t1 and clock.t - t0 == 2 * L.RETRY, clock.t - t0)
	check("rejoin first: loads the old session's last save", seen == "v2", seen)
	check("rejoin first: holds the lock", A.Held(1, t2) and not A.Held(1, t1) and ds.vals["l1"].j == "A")
	check("rejoin first: old closing cleared", A.pending[1] == nil)
	check("rejoin first: Loaded", A.Loaded(1, t2) == true)
	A.Release(1, t1)
	check("rejoin first: late old release is a no-op", A.Held(1, t2) and ds.vals["l1"].j == "A")

	-- no Closing / Release at all: the second Acquire gives up after WAIT s, the first session keeps its lock
	reset()
	local C = mk(newStore(), "C")
	local u1 = C.Acquire(4, nil, true)
	C.Loaded(4, u1)
	t0 = clock.t
	check("open old session: rejoin refused after WAIT", C.Acquire(4, nil, true) == false and clock.t - t0 >= L.WAIT and clock.t - t0 <= L.WAIT + L.RETRY, clock.t - t0)
	check("open old session: first keeps it", C.Held(4, u1) and C.want[4] == 0)
	C.Closing(4, u1)
	C.Release(4, u1)
	t0 = clock.t
	local u2 = C.Acquire(4, nil, true)
	check("after its release: new token at once", u2 and u2 ~= u1 and clock.t == t0)
	-- the session's own heartbeat never blocks or loses itself
	C.Beat()
	check("own heartbeat keeps the session", C.Held(4, u2))

	-- a closing that never releases: a rejoin waits at most WAIT s, then gives up (kick)
	reset()
	local B = mk(newStore(), "B")
	local u1 = B.Acquire(2, nil, true)
	B.Loaded(2, u1)
	B.Closing(2, u1)
	t0 = clock.t
	check("stuck closing: rejoin refused after WAIT", B.Acquire(2, nil, true) == false and clock.t - t0 >= L.WAIT)
end

-- ---------- S1: a heartbeat queued before a release can't re-stamp the released lock ----------
do
	reset()
	local ds = newStore()
	local A = mk(ds, "A")
	A.Acquire(1)
	local orig = ds.UpdateAsync
	local once = true
	ds.UpdateAsync = function(self, key, fn)
		if once then
			once = false
			ds.UpdateAsync = orig
			A.Release(1) -- the release lands while the heartbeat request is queued
		end
		return orig(self, key, fn)
	end
	local w0 = #warns
	A.Beat()
	check("stale heartbeat cancelled", ds.vals["l1"].j == nil and not A.Held(1))
	check("stale heartbeat is not a loss", #warns == w0)
end

-- ---------- S2: player leaves during the offline catch-up ----------
do
	reset()
	local ds = newStore()
	local A = mk(ds, "A")
	local saves = {}
	local gone = false
	local tok = A.Acquire(1, function()
		return gone
	end, true)
	-- catch-up running (yields); the player leaves: PlayerRemoving (no state yet, so its save writes nothing)
	gone = true
	A.Closing(1, tok)
	A.Release(1, tok)
	check("release deferred while loading", A.Held(1, tok) and ds.vals["l1"].j == "A")
	-- a rejoin meanwhile waits for the catch-up's own save
	local rejoin
	clock.hook = function()
		if not rejoin then
			rejoin = true
			check("loader sees the leave", A.Loaded(1, tok) == false)
			check("catch-up save allowed", save(A, saves, 1, "caught-up", tok))
			A.Release(1, tok, true)
		end
	end
	local t2 = A.Acquire(1, nil, true)
	clock.hook = nil
	check("loader released after its save", rejoin and saves[1] == "caught-up")
	check("rejoin after the catch-up save", t2 and A.Held(1, t2) and not A.Held(1, tok))
	A.Release(1, tok, true)
	A.Release(1, tok)
	check("released exactly once (no-op repeats)", A.Held(1, t2) and ds.vals["l1"].j == "A")

	-- no leave: Loaded true, PlayerRemoving releases normally
	reset()
	local ds2 = newStore()
	local C = mk(ds2, "C")
	local tc = C.Acquire(5, nil, true)
	check("Loaded true", C.Loaded(5, tc) == true)
	C.Closing(5, tc)
	C.Release(5, tc)
	check("normal release after load", not C.Held(5) and ds2.vals["l5"].j == nil and C.pending[5] == nil)
	-- left during the load / ledger write (before the catch-up): exit path releases
	local td = C.Acquire(6, nil, true)
	C.Closing(6, td)
	C.Release(6, td)
	C.Release(6, td, true)
	check("load exit path releases", not C.Held(6) and ds2.vals["l6"].j == nil and C.pending[6] == nil)
end

-- ---------- S3: a lost lock kicks the player (onLost) ----------
do
	reset()
	local ds = newStore()
	local kicked = {}
	local A = mk(ds, "A", nil, function(uid)
		table.insert(kicked, uid)
	end)
	local B = mk(ds, "B")
	A.Acquire(1)
	A.Acquire(2)
	clock.t += L.TTL
	B.Acquire(1)
	A.Beat()
	check("onLost called once for the lost uid", #kicked == 1 and kicked[1] == 1)
	A.Beat()
	check("no second kick", #kicked == 1)
	check("other uid kept", A.Held(2))
	A.onLost = function()
		error("kick failed")
	end
	clock.t += L.TTL
	B.Acquire(2)
	local ok = pcall(A.Beat)
	check("onLost error does not break the heartbeat", ok and A.Held(2) == false)
end

-- ---------- S-C: a loader that errors or hangs never holds the lock forever ----------
do
	-- error path: PlayerAdded releases with loader = true (also when PlayerRemoving already deferred to it)
	reset()
	local ds = newStore()
	local A = mk(ds, "A")
	local t1 = A.Acquire(1, nil, true)
	A.Release(1, t1, true) -- pcall caught a load error
	check("load error releases", not A.Held(1, t1) and ds.vals["l1"].j == nil and A.loading[1] == nil)
	local t2 = A.Acquire(2, nil, true)
	A.Closing(2, t2)
	A.Release(2, t2) -- PlayerRemoving: deferred
	A.Release(2, t2, true) -- then the loader errors
	check("load error after leave releases", not A.Held(2) and ds.vals["l2"].j == nil and A.pending[2] == nil)

	-- a loader stuck past STUCK s: the heartbeat releases it, kicks (onLost) and keeps beating others
	reset()
	local ds2 = newStore()
	local kicked = {}
	local B = mk(ds2, "B", nil, function(uid)
		table.insert(kicked, uid)
	end)
	local u1 = B.Acquire(1, nil, true) -- never reaches Loaded
	local u2 = B.Acquire(2, nil, true)
	B.Loaded(2, u2)
	clock.t += L.STUCK - 1
	B.Beat()
	check("loader under STUCK s kept", B.Held(1, u1) and #kicked == 0 and ds2.vals["l1"].j == "B")
	clock.t += 1
	local w0 = #warns
	B.Beat()
	check("stuck loader released", not B.Held(1, u1) and ds2.vals["l1"].j == nil and B.loading[1] == nil)
	check("stuck loader kicked and warned", #kicked == 1 and kicked[1] == 1 and #warns == w0 + 1)
	check("loaded session untouched", B.Held(2, u2) and ds2.vals["l2"].j == "B" and ds2.vals["l2"].t == clock.t)
	check("late Loaded of the stuck loader is false", B.Loaded(1, u1) == false)
	B.Release(1, u1, true)
	local t0 = clock.t
	local u3 = B.Acquire(1, nil, true)
	check("rejoin after a stuck loader at once", u3 and u3 ~= u1 and clock.t == t0 and B.Held(1, u3))
	B.Beat()
	check("no second kick", #kicked == 1)

	-- a closing (PlayerRemoving) stuck past STUCK s is released too; a fail-open server also frees stuck sessions
	B.Loaded(1, u3)
	B.Closing(1, u3)
	clock.t += L.STUCK
	B.Beat()
	check("stuck closing released", not B.Held(1, u3) and B.pending[1] == nil and ds2.vals["l1"].j == nil)
	reset()
	local N = mk(nil, "N")
	local n1 = N.Acquire(7, nil, true)
	clock.t += L.STUCK
	N.Beat()
	check("fail-open: stuck loader freed", N.held[7] == nil and N.Loaded(7, n1) == false)
end

-- ---------- N1: cancel predicate ----------
do
	reset()
	local ds = newStore()
	local A, B = mk(ds, "A"), mk(ds, "B")
	A.Acquire(1)
	local n = 0
	clock.hook = function()
		n += 1
	end
	local t0 = clock.t
	check("cancel stops the wait", B.Acquire(1, function()
		return n >= 2
	end) == false and clock.t - t0 == 2 * L.RETRY)
	clock.hook = nil
	check("cancelled: no lock for B", not B.Held(1) and ds.vals["l1"].j == "A")
	-- cancel turns true while the request runs: the lock is given back
	local gone = false
	local orig = ds.UpdateAsync
	ds.UpdateAsync = function(self, key, fn)
		ds.UpdateAsync = orig
		gone = true
		return orig(self, key, fn)
	end
	check("cancel after take returns false", B.Acquire(3, function()
		return gone
	end, true) == false)
	check("cancel after take leaves no lock", not B.Held(3) and ds.vals["l3"].j == nil)
end

-- ---------- N3: Studio ids; N4: rate-limited warning ----------
do
	reset()
	check("JobId used", L.Id("job-1", "x") == "job-1")
	local s1, s2 = L.Id("", "a1"), L.Id("", "b2")
	check("studio ids differ", s1 ~= s2 and s1:sub(1, 7) == "studio-")
	local ds = newStore()
	local S1, S2 = mk(ds, s1), mk(ds, s2)
	S1.Acquire(1)
	check("two Studio sessions exclude each other", S2.Acquire(1) == false)

	reset()
	local bad = newStore()
	bad.fail = true
	local A = mk(bad, "A")
	A.Acquire(1)
	clock.t += 10
	A.Acquire(2)
	check("warn rate-limited", #warns == 1)
	clock.t += L.WARNGAP
	A.Acquire(3)
	check("warns again after WARNGAP", #warns == 2)
end

-- ---------- R4-1: onLost gets the session token; Main kicks only the player whose SLk is that token (L.Mine) ----------
do
	-- a fake Players: players[uid] = { a = attributes }, Main's onLost as in Main.server.lua (SL.Mine then Kick)
	local function fakeP(tok)
		return {
			a = { SLk = tok },
			GetAttribute = function(self, k)
				return self.a[k]
			end,
		}
	end
	local players, kicked, got = {}, {}, {}
	local function onLost(uid, tok)
		table.insert(got, { uid, tok })
		local p = players[uid]
		if L.Mine(p, tok) then
			table.insert(kicked, p)
		end
	end
	check("Mine: nil player / nil tok", not L.Mine(nil, 1) and not L.Mine(fakeP(nil), nil))

	-- lost lock: tok passed; the player of that session is kicked, a player holding another session is not
	reset()
	local ds = newStore()
	local A, B = mk(ds, "A", nil, onLost), mk(ds, "B")
	local t1, t2 = A.Acquire(1), A.Acquire(2)
	players[1], players[2] = fakeP(t1), fakeP(t2 + 100)
	clock.t += L.TTL
	B.Acquire(1)
	B.Acquire(2)
	A.Beat()
	check("lost: onLost gets uid and tok", #got == 2 and ((got[1][1] == 1 and got[1][2] == t1) or (got[2][1] == 1 and got[2][2] == t1)))
	check("lost: only the matching session's player kicked", #kicked == 1 and kicked[1] == players[1])

	-- stuck loader whose player is still in game (SLk == tok): kicked
	reset()
	table.clear(kicked)
	table.clear(got)
	local ds2 = newStore()
	local C = mk(ds2, "C", nil, onLost)
	local u1 = C.Acquire(1, nil, true)
	players[1] = fakeP(u1)
	clock.t += L.STUCK
	C.Beat()
	check("stuck loader still in game kicked", #kicked == 1 and kicked[1] == players[1] and got[1][2] == u1)

	-- a stuck closing whose player rejoined and is still waiting in Acquire (new Player, no SLk yet): not kicked, rejoin goes on
	reset()
	table.clear(kicked)
	table.clear(got)
	local ds3 = newStore()
	local D = mk(ds3, "D", nil, onLost)
	local o1 = D.Acquire(5, nil, true)
	D.Loaded(5, o1)
	D.Closing(5, o1) -- PlayerRemoving hangs in its save
	clock.t += L.STUCK - 10
	players[5] = fakeP(nil) -- the rejoiner, PlayerAdded waiting in Acquire
	local t0 = clock.t
	clock.hook = function()
		D.Beat()
	end
	local n1 = D.Acquire(5, nil, true)
	clock.hook = nil
	check("stuck closing: onLost(uid, old tok) called", #got == 1 and got[1][1] == 5 and got[1][2] == o1)
	check("rejoiner waiting in Acquire not kicked", #kicked == 0)
	check("rejoiner gets the lock after the stuck release", n1 and n1 ~= o1 and D.Held(5, n1) and ds3.vals["l5"].j == "D"
		and clock.t - t0 <= L.WAIT)
end

-- ---------- R4-5: Read (Main load): store error raises, new player / no store is nil ----------
do
	local st = { vals = { u1 = { cash = 5 }, u3 = "junk" }, fail = false }
	st.GetAsync = function(self, k)
		if self.fail then
			error("DataStore request was rejected (stub outage)")
		end
		return self.vals[k]
	end
	check("Read: saved table", L.Read(st, "u1").cash == 5)
	check("Read: new player is nil", L.Read(st, "u2") == nil)
	check("Read: non-table is nil", L.Read(st, "u3") == nil)
	check("Read: no store is nil (Studio, no kick)", L.Read(nil, "u1") == nil)
	st.fail = true
	local ok, err = pcall(L.Read, st, "u1")
	check("Read: GetAsync error raises", not ok and tostring(err):find("save read failed", 1, true) ~= nil, err)
	-- Main's PlayerAdded path: the raise is caught, the lock released (loader), the player kicked, nothing saved
	reset()
	local ds = newStore()
	local A = mk(ds, "A")
	local saves = {}
	local tok = A.Acquire(1, nil, true)
	local okP = pcall(function()
		local s = A.Read(st, "u1") or { fresh = true }
		save(A, saves, 1, s, tok)
	end)
	if not okP then
		A.Release(1, tok, true)
	end
	check("load error: no save written, lock released", not okP and saves[1] == nil and not A.Held(1) and ds.vals["l1"].j == nil)
end

-- ---------- R4-2: two Acquires of one uid at once on one server: only one session ----------
do
	reset()
	local ds = newStore()
	local A = mk(ds, "A")
	local inner
	local orig = ds.UpdateAsync
	ds.UpdateAsync = function(self, key, fn)
		ds.UpdateAsync = orig
		inner = A.Acquire(1, nil, true) -- a second PlayerAdded runs while the first one's request yields
		return orig(self, key, fn)
	end
	local outer = A.Acquire(1, nil, true)
	check("concurrent Acquire: the second waits and gives up", inner == false)
	check("concurrent Acquire: the first holds", outer and A.Held(1, outer) and A.sess[1] == outer and ds.vals["l1"].j == "A")
	check("concurrent Acquire: no try flag left", A.acq[1] == nil and A.want[1] == 0)
	-- the same with the second Acquire finishing its try first (both requests in flight): re-check after try
	reset()
	local ds2 = newStore()
	local B = mk(ds2, "B")
	local second
	local o2 = ds2.UpdateAsync
	ds2.UpdateAsync = function(self, key, fn)
		ds2.UpdateAsync = o2
		B.acq[1] = nil -- as if the flag were bypassed: the post-try re-check must still stop a double session
		second = B.Acquire(1, nil, true)
		return o2(self, key, fn)
	end
	local first = B.Acquire(1, nil, true)
	check("re-check: only one session", (first == false) ~= (second == false) and B.Held(1) and (B.sess[1] == first or B.sess[1] == second))
end

print(("savelock: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("savelock tests failed")
end
