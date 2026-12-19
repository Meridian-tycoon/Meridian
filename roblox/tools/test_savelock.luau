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
local function mk(ds, id, nowf)
	return L.new({
		ds = ds,
		id = id,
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
local function save(lock, saves, uid, v)
	if not lock.Held(uid) then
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
	check("A acquires", A.Acquire(1) == true)
	check("A holds", A.Held(1))
	check("stored", ds.vals["l1"].j == "A" and ds.vals["l1"].t == clock.t)
	local t0 = clock.t
	check("B refused after waiting", B.Acquire(1) == false)
	check("B waited WAIT s", clock.t - t0 >= L.WAIT and clock.t - t0 <= L.WAIT + L.RETRY, clock.t - t0)
	check("B not held", not B.Held(1))
	check("A still owner", ds.vals["l1"].j == "A")
	check("A reacquire ok", A.Acquire(1) == true and A.Held(1))
	check("other uid free for B", B.Acquire(2) == true and B.Held(2))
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
	check("B takes expired lock", B.Acquire(1) == true and ds.vals["l1"].j == "B")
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
	check("B acquires at once", B.Acquire(1) == true and clock.t == t0 and ds.vals["l1"].j == "B")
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
	check("B acquires after A releases", B.Acquire(1) == true)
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
	check("error fails open", A.Acquire(1) == true and A.Held(1))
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
	check("no store: acquire true", N.Acquire(5) == true)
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

print(("savelock: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("savelock tests failed")
end
