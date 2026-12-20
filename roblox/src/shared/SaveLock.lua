-- Player-save session lock (ProfileService-style, simple): one player's save ("u<UserId>" in Config.DataStoreName) is open on one
-- server at a time, so a server-hopper's old server can't overwrite (or double-count) the new server's changes with its late
-- PlayerRemoving save. ATCase and Send Money can rely on "the save is only written by the server that holds the lock".
--
-- Record: DataStore "meridia_lock_v1", key "l<UserId>", value { j = server id, t = os.time of last write }.
-- Every write is an UpdateAsync, so two servers can never both win the lock.
--   Acquire(uid, cancel, loading) -> token or false. Takes the lock unless another server holds a live one (t less than TTL s ago) or this
--                 server still has an older session of the same player open (not yet released: Closing .. Release, or a rejoin
--                 whose PlayerAdded fires before the old PlayerRemoving; its last save lands first, so the rejoin never loads
--                 stale data); while blocked it retries every RETRY s for up to WAIT s, then returns false
--                 (Main kicks). cancel() true (player gone) stops it: false, no lock left. Each Acquire starts a new session (token);
--                 loading = true: PlayerAdded's session, loading until Loaded.
--   Held(uid [, tok]) true while the current session holds it (tok given: only that session); false once lost or released.
--   Closing(uid, tok) PlayerRemoving's first step (before its save): a rejoin's Acquire waits until Release(uid, tok).
--   Release(uid, tok [, loader]) clears the key when still ours; a token of an older session is a no-op (a slow PlayerRemoving
--                 can't free a rejoin's lock). While PlayerAdded still loads (Acquire .. Loaded) PlayerRemoving's Release is
--                 deferred: PlayerAdded's exit path releases with loader = true, after its own save. Released once per session.
--   Loaded(uid, tok) PlayerAdded is done loading; false = the player already left (do the exit path instead).
--   Beat()        every BEAT s rewrites t for every held uid (a transform that cancels unless that session still holds it);
--                 finding another server's live lock marks the uid lost and calls onLost(uid, tok) (Main kicks the player).
--                 A session still loading (or closing) after STUCK s is released and onLost(uid, tok) called, so a loader or a
--                 PlayerRemoving that errored or hangs never holds the lock forever. Releasing a stuck closing session can't stop a
--                 save (SetAsync) it already has in flight: that write may still land after the release.
--   Mine(p, tok)  Main's onLost check: kick p only when its session is tok (p:GetAttribute("SLk")), never a rejoiner still in Acquire
--                 (no SLk yet) or one that already holds a newer session.
--   Read(store, key) Main's load(): the saved table, or nil for a new player / no store; a GetAsync error raises (never a fresh save).
--   Two Acquires of one uid on one server (a duplicate PlayerAdded): the second waits like a rejoin; only one gets a session.
-- Fail open: no DataStore (Studio without API access) or a request that errors = the lock counts as held (warned at most every
-- WARNGAP s), so the game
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
L.WARNGAP = 30 -- s between fail-open warnings
L.STUCK = 120 -- s a session may stay loading (Acquire .. Loaded) or closing (Closing .. Release) before the heartbeat frees it

-- server id: the JobId; in Studio (empty JobId) "studio-" plus a per-session random suffix, so two Studio sessions exclude each other
function L.Id(job, rnd)
	return job ~= "" and job or ("studio-" .. tostring(rnd))
end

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

function L.Mine(p, tok)
	return p ~= nil and tok ~= nil and p:GetAttribute("SLk") == tok
end

-- Main load(): GetAsync errors raise so PlayerAdded releases the lock and kicks, instead of playing (and autosaving) a fresh save over
-- the real one; a missing or non-table value is nil (new player); no store (Studio without API access) is nil too.
function L.Read(store, key)
	if not store then
		return nil
	end
	local ok, res = pcall(function()
		return store:GetAsync(key)
	end)
	if not ok then
		error("save read failed: " .. tostring(res), 0)
	end
	return type(res) == "table" and res or nil
end

-- o = { ds (DataStore or nil), id (server id), now (function -> s), wait (function(s)), warn (function), onLost (function(uid, tok)) }
function L.new(o)
	-- sess[uid] = current session token, held[uid] = true / false (lost) / nil, want[uid] = Acquires in progress,
	-- pending[uid] = token being closed, loading[uid] = token still in PlayerAdded, deferred[uid] = token whose Release waits for it,
	-- at[uid] = when the current session started loading or closing (STUCK check), acq[uid] = an Acquire's try is in flight
	local self = { held = {}, want = {}, sess = {}, pending = {}, loading = {}, deferred = {}, at = {}, acq = {}, failOpen = o.ds == nil,
		onLost = o.onLost, Mine = L.Mine, Read = L.Read }
	local ds, me, now, wait = o.ds, o.id, o.now, o.wait
	local wrn, lastW, n = o.warn or function() end, -math.huge, 0
	local function note(err)
		local t = now()
		if t - lastW >= L.WARNGAP then
			lastW = t
			wrn("Meridia: save lock store not reachable, saves run unlocked:", err)
		end
	end
	if self.failOpen then
		note("no DataStore")
	end
	-- one try: "ok", "locked", "gone" (tok given and that session no longer holds it) or "err"
	local function try(uid, tok)
		local got, gone = false, false
		local ok, err = pcall(function()
			ds:UpdateAsync(L.Key(uid), function(old)
				if tok and (self.held[uid] ~= true or self.sess[uid] ~= tok) then
					gone = true -- released or lost meanwhile: never re-stamp
					return nil
				end
				local new = L.Take(old, me, now())
				got = new ~= nil
				return new
			end)
		end)
		if not ok then
			note(err)
			return "err"
		end
		return gone and "gone" or got and "ok" or "locked"
	end
	function self.Acquire(uid, cancel, loading)
		self.want[uid] = (self.want[uid] or 0) + 1
		local t0 = now()
		while true do
			if cancel and cancel() then
				self.want[uid] -= 1
				return false
			end
			local r = "locked"
			-- an older session of this uid still open on this server (closing, or its PlayerRemoving not fired yet): wait for its Release
			-- (or another Acquire of this uid is mid-try: it yields, so re-check after ours too)
			if not self.pending[uid] and self.held[uid] == nil and not self.acq[uid] then
				self.acq[uid] = true
				r = self.failOpen and "ok" or try(uid)
				self.acq[uid] = nil
				if self.pending[uid] or self.held[uid] ~= nil then
					r = "locked"
				end
			end
			if r ~= "locked" then -- "ok", or "err" = fail open
				n += 1
				local tok = n
				self.sess[uid], self.held[uid], self.loading[uid], self.deferred[uid], self.at[uid] = tok, true, loading and tok or nil, nil, now()
				self.want[uid] -= 1
				if cancel and cancel() then -- left while the request ran: give it back
					self.Release(uid, tok, true)
					return false
				end
				return tok
			end
			if now() - t0 >= L.WAIT then
				self.want[uid] -= 1
				return false
			end
			wait(L.RETRY)
		end
	end
	function self.Held(uid, tok)
		return (tok == nil or self.sess[uid] == tok) and (self.failOpen or self.held[uid] == true)
	end
	function self.Closing(uid, tok)
		if tok and self.sess[uid] == tok and self.held[uid] ~= nil then
			self.pending[uid], self.at[uid] = tok, now()
		end
	end
	function self.Loaded(uid, tok)
		if self.deferred[uid] == tok or self.sess[uid] ~= tok or self.held[uid] == nil then
			return false -- left meanwhile, or released as stuck (no lock: never play unsaved)
		end
		if self.loading[uid] == tok then
			self.loading[uid] = nil
		end
		return true
	end
	function self.Release(uid, tok, loader)
		tok = tok or self.sess[uid]
		if tok == nil or self.sess[uid] ~= tok or self.held[uid] == nil then
			return -- an older session, or already released
		end
		if self.loading[uid] == tok then
			if not loader then
				self.deferred[uid] = tok -- PlayerAdded is still loading: its exit path releases
				return
			end
			self.loading[uid], self.deferred[uid] = nil, nil
		end
		self.held[uid] = nil
		if not self.failOpen then
			pcall(function()
				ds:UpdateAsync(L.Key(uid), function(old)
					-- re-acquired on this server meanwhile (fast rejoin), or not ours: keep it
					if self.sess[uid] ~= tok or self.held[uid] or (self.want[uid] or 0) > 0 or type(old) ~= "table" or old.j ~= me then
						return nil
					end
					return {} -- cleared (an empty table, so no other server's lock is ever mistaken for it)
				end)
			end)
		end
		if self.pending[uid] == tok then
			self.pending[uid] = nil
		end
	end
	function self.ReleaseAll()
		local u = {}
		for uid, h in pairs(self.held) do
			if h ~= nil then
				table.insert(u, uid)
			end
		end
		for _, uid in ipairs(u) do
			self.Release(uid, nil, true)
		end
	end
	function self.Beat()
		local st = {}
		for uid, tok in pairs(self.sess) do
			if self.held[uid] ~= nil and (self.loading[uid] == tok or self.pending[uid] == tok) and now() - (self.at[uid] or now()) >= L.STUCK then
				table.insert(st, { uid, tok })
			end
		end
		for _, e in ipairs(st) do
			wrn("Meridia: save session stuck loading or closing for", e[1], "- releasing its lock")
			self.Release(e[1], e[2], true)
			if self.onLost then
				pcall(self.onLost, e[1], e[2])
			end
		end
		if self.failOpen then
			return
		end
		local u = {}
		for uid, h in pairs(self.held) do
			if h == true then
				table.insert(u, { uid, self.sess[uid] })
			end
		end
		for _, e in ipairs(u) do
			local uid, tok = e[1], e[2]
			if try(uid, tok) == "locked" and self.held[uid] == true and self.sess[uid] == tok then
				self.held[uid] = false -- lost: another server took it; this server must not save this player again
				wrn("Meridia: save lock lost for", uid, "- another server has this save open; not saving here")
				if self.onLost then
					pcall(self.onLost, uid, tok)
				end
			end
		end
	end
	return self
end

-- the live server's instance: DataStore "meridia_lock_v1", L.Id server id, heartbeat loop started
function L.Roblox()
	local ok, ds = pcall(function()
		return game:GetService("DataStoreService"):GetDataStore("meridia_lock_v1")
	end)
	local self = L.new({
		ds = ok and ds or nil,
		id = L.Id(game.JobId, game:GetService("HttpService"):GenerateGUID(false)),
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
