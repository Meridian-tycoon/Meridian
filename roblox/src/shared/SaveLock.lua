-- Player-save session lock (ProfileService-style, simple): one player's save ("u<UserId>" in Config.DataStoreName) is open on one
-- server at a time, so a server-hopper's old server can't overwrite (or double-count) the new server's changes with its late
-- PlayerRemoving save. ATCase and Send Money can rely on "the save is only written by the server that holds the lock".
--
-- Record: DataStore "meridia_lock_v1", key "l<UserId>", value { j = JobId ("studio" in Studio), t = os.time of last write }.
-- Every write is an UpdateAsync, so two servers can never both win the lock.
--   Acquire(uid)  takes the lock unless another server holds a live one (t less than TTL s ago); while locked it retries every RETRY s
--                 for up to WAIT s (the old server frees it at PlayerRemoving), then returns false (Main kicks the player).
--   Held(uid)     true while we hold it; false once lost (the heartbeat found another server's live lock) or released. Main's save()
--                 and the other player-save writers write nothing while it is false.
--   Release(uid)  clears the key only when it is still ours (j == our id); ReleaseAll() at BindToClose.
--   Beat()        every BEAT s (one task loop) rewrites t for every held uid with the same transform; finding another server's live
--                 lock marks that uid lost.
-- Fail open: no DataStore (Studio without API access) or a request that errors = the lock counts as held (warned once), so the game
-- keeps working exactly as before this module; a heartbeat error never marks a lock lost.
-- Clock skew: a lock stamped up to SKEW s ahead of our clock (the holder's clock runs fast) is live (now - t < 0 < TTL); further ahead
-- is junk and free, so a crashed server with a far-fast clock can't block a player forever. A holder whose clock runs SLOWER than
-- ours by more than TTL - BEAT s looks expired to us and can lose the lock; we accept that (comparing with TTL + SKEW would keep a
-- crashed server's lock for 11+ minutes, worse for players than the rare skewed-clock steal; the loser then stops saving).
-- Pure Luau: the DataStore, server id, clock and wait are injected, so roblox/tools/test_savelock.luau runs it headless.
local L = {}
L.TTL = 90 -- s without a rewrite before another server may take the lock
L.BEAT = 30 -- heartbeat rewrite interval
L.RETRY = 2 -- s between tries while another server holds it
L.WAIT = 25 -- s to wait for the other server to release before giving up
L.SKEW = 600 -- a stamp up to this far ahead of our clock is live; further ahead is junk (free)

function L.Key(uid)
	return "l" .. tostring(uid)
end

local function live(old, me, now)
	return type(old) == "table" and type(old.j) == "string" and old.j ~= me and type(old.t) == "number" and old.t == old.t
		and old.t <= now + L.SKEW and now - old.t < L.TTL
end
L.Live = live

-- UpdateAsync transform for Acquire and Beat: nil (cancel) when another server holds a live lock, else our stamp.
function L.Take(old, me, now)
	if live(old, me, now) then
		return nil
	end
	return { j = me, t = now }
end

-- o = { ds (DataStore or nil), id (server id), now (function -> s), wait (function(s)), warn (function) }
function L.new(o)
	local self = { held = {}, want = {}, failOpen = o.ds == nil }
	local ds, me, now, wait = o.ds, o.id, o.now, o.wait
	local wrn, warned = o.warn or function() end, false
	local function note(err)
		if not warned then
			warned = true
			wrn("Meridia: save lock store not reachable, saves run unlocked:", err)
		end
	end
	if self.failOpen then
		note("no DataStore")
	end
	-- one try: "ok", "locked" or "err"
	local function try(uid)
		local got = false
		local ok, err = pcall(function()
			ds:UpdateAsync(L.Key(uid), function(old)
				local new = L.Take(old, me, now())
				got = new ~= nil
				return new
			end)
		end)
		if not ok then
			note(err)
			return "err"
		end
		return got and "ok" or "locked"
	end
	function self.Acquire(uid)
		if self.failOpen then
			return true
		end
		self.want[uid] = true
		local t0 = now()
		while true do
			local r = try(uid)
			if r ~= "locked" then -- "ok", or "err" = fail open
				self.want[uid] = nil
				self.held[uid] = true
				return true
			end
			if now() - t0 >= L.WAIT then
				self.want[uid] = nil
				return false
			end
			wait(L.RETRY)
		end
	end
	function self.Held(uid)
		return self.failOpen or self.held[uid] == true
	end
	function self.Release(uid)
		self.held[uid] = nil
		if self.failOpen then
			return
		end
		pcall(function()
			ds:UpdateAsync(L.Key(uid), function(old)
				-- re-acquired on this server meanwhile (fast rejoin), or not ours: keep it
				if self.held[uid] or self.want[uid] or type(old) ~= "table" or old.j ~= me then
					return nil
				end
				return {} -- cleared (an empty table, so no other server's lock is ever mistaken for it)
			end)
		end)
	end
	function self.ReleaseAll()
		local u = {}
		for uid, h in pairs(self.held) do
			if h then
				table.insert(u, uid)
			end
		end
		for _, uid in ipairs(u) do
			self.Release(uid)
		end
	end
	function self.Beat()
		if self.failOpen then
			return
		end
		local u = {}
		for uid, h in pairs(self.held) do
			if h then
				table.insert(u, uid)
			end
		end
		for _, uid in ipairs(u) do
			local r = self.held[uid] and try(uid)
			if r == "locked" and self.held[uid] then -- still held after the yield (not released meanwhile)
				self.held[uid] = false -- lost: another server took it; this server must not save this player again
				wrn("Meridia: save lock lost for", uid, "- another server has this save open; not saving here")
			end
		end
	end
	return self
end

-- the live server's instance: DataStore "meridia_lock_v1", this server's JobId ("studio" in Studio), heartbeat loop started
function L.Roblox()
	local ok, ds = pcall(function()
		return game:GetService("DataStoreService"):GetDataStore("meridia_lock_v1")
	end)
	local self = L.new({
		ds = ok and ds or nil,
		id = game.JobId ~= "" and game.JobId or "studio",
		now = os.time,
		wait = task.wait,
		warn = warn,
	})
	task.spawn(function()
		while true do
			task.wait(L.BEAT)
			pcall(self.Beat)
		end
	end)
	return self
end

return L
