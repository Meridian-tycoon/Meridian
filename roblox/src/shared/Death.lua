-- Death / GAME OVER and the dev Revive (web BUNKCFG.fatal/cashLoss 7764, bunkPlayer 7791, S.dead, showGameOver 7722,
-- startNewGame 1133, rvHtml/rvSend/rvTick 6224-6235, devAct "dome" 6267).
-- A nuke, hydrogen bomb or ICBM that lands on the city you are standing in (s.loc, not on a trip) kills you unless your bunker
-- survives it: s.dead = {city, name, country, by, t, k, foe}. While dead, every server tick, the offline catch-up and every action
-- except "death" stop (web: accrue/every(1000) return on S.dead and the GAME OVER card covers the screen). Nothing is erased:
-- the save stays as it was until the player presses "Start a new game" (D.NewGame, only while dead) or the developer revives them
-- (D.Revive: dead cleared, hunger at least 50, empire untouched, cash lost in the strike not refunded).
-- Revive reaches another player through the Send Money inbox (Online.lua O.Grant with rv = 1), like the dev cash grant; a dead
-- developer can revive themself from the GAME OVER card (Roblox addition: web needs a second device).
-- Missiles, cluster, gas and EMP never kill: unprotected you lose BUNKCFG.cashLoss of your cash and hunger drops to 10.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local D = {}
D.FATAL = { msl = false, clu = false, gas = false, emp = false, nuke = true, hbomb = true, icbm = true } -- web BUNKCFG.fatal
-- kept by Start a new game: money already in flight between players and shared-world ownership the other servers still know about
-- pmk/pauc (wave 6): player-market and business-auction lots, escrow, unsettled buys, payouts owed and paid-sale ids live in the
-- shared DataStores too (web: the Firestore listings outlive startNewGame); wiping them could pay a sale twice or lose a refund
D.KEEP = { "xf", "xfo", "xfd", "exch", "exb", "exfd", "exlg", "exo", "exoff", "exlf", "pmk", "pauc", "dout", "dpaid", "csb" }
-- actions allowed while dead
D.ALLOW = { death = true }

local function money(v)
	local a = math.abs(v)
	for _, u in ipairs({ { 1e15, "Q" }, { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }) do
		if a >= u[1] then
			return ("$%.2f%s"):format(a / u[1], u[2])
		end
	end
	return ("$%d"):format(math.floor(a))
end
local function wpn(k)
	local ok, A = pcall(function()
		return require(Shared:WaitForChild("Army"))
	end)
	local W = ok and type(A) == "table" and A.W
	return W and (W[k] or W.msl) or { n = "Strike", i = "💥" }
end
local function say(s, log, t)
	table.insert(log, "Government: " .. t)
end

function D.Dead(s)
	return type(s) == "table" and type(s.dead) == "table"
end
-- Action.OnServerInvoke: is this action allowed while dead?
function D.Allow(kind)
	return D.ALLOW[kind] == true
end
-- web present(c): standing in city ci, not on a trip
function D.Present(s, ci)
	return s.trip == nil and s.loc ~= nil and s.loc.city == ci
end

-- web bunkPlayer(k, c, by, quiet, mine): apply a landed strike k on city ci to the player. by = the government that fired;
-- mine = your own strike; dev = server-verified developer. rnd for tests. sid = in-flight strike id (evac alert match). Returns {here, inside, surv, alive, dome, evac, dead}.
function D.Hit(s, k, ci, by, mine, dev, log, rnd, now, sid)
	rnd = rnd or math.random
	now = now or os.time()
	local c = Data.Cities[ci]
	if not c then
		return { here = 0 }
	end
	local W = wpn(k)
	if not D.Present(s, ci) then
		return { here = 0 }
	end
	-- web: Iron Dome shields the developer from strikes they didn't order while it is on (S.dome !== 0); the web checks this
	-- before present(c) but only toasts, so the line is logged only when you are in the city
	if not mine and dev == true and s.dome ~= 0 then -- server-verified ctx.dev only, never the saved s.devp
		say(s, log, ("🛡 Iron Dome shielded you from the %s on %s"):format(string.lower(W.n), c.name))
		return { here = 0, dome = 1 }
	end
	local Deep = require(Shared:WaitForChild("Deep"))
	local b = Deep.Bunk(s)
	local kk = k == "gas" and "nuke" or k
	local inside = b.inb == true and b.city == ci and b.lv > 0
	local surv = inside and ((Deep.BUNK.surv[b.lv] or {})[kk] or 0) or 0
	-- web evLand: Air One Evacuation first (Roblox keeps evAlert: not when the bunker is sure to hold)
	if surv < 1 then
		local okT, Travel = pcall(function()
			return require(Shared:WaitForChild("Travel"))
		end)
		if okT and type(Travel) == "table" and Travel.Evac and Travel.Evac(s, k, ci, now, log, nil, sid) then
			return { here = 0, evac = 1 }
		end
	end
	local r = { here = 1, inside = inside and 1 or 0, surv = surv, alive = rnd() < surv and 1 or 0 }
	if r.alive == 1 then
		say(s, log, ("🛡 You survived the %s in your bunker in %s: your cash is safe"):format(string.lower(W.n), c.name))
		return r
	end
	local lost = surv > 0 and 0 or math.floor(math.max(0, s.cash or 0) * (Deep.BUNK.loss[k] or 0))
	s.cash = (s.cash or 0) - lost
	if D.FATAL[k] then
		s.dead = { city = ci, name = c.name, country = c.country, by = tostring(by or ""), t = now, k = k, foe = not mine }
		say(s, log, ("☠ GAME OVER: the %s on %s killed you"):format(string.lower(W.n), c.name))
		r.dead = 1
		return r
	end
	s.need = type(s.need) == "table" and s.need or { h = 100, f = 100, m = 100 }
	s.need.h = math.min(s.need.h or 100, 10)
	say(
		s,
		log,
		("%s You were badly wounded by the %s in %s%s%s"):format(
			W.i,
			string.lower(W.n),
			c.name,
			inside and " (your bunker didn't hold)" or "",
			lost > 0 and (": lost %s in the chaos"):format(money(lost)) or ""
		)
	)
	return r
end

-- web showGameOver text
function D.Text(s)
	local d = s.dead
	if type(d) ~= "table" then
		return nil
	end
	local W = wpn(d.k or "icbm")
	local wn = W.n
	local an = wn:match("^[AEIOU]") and "An" or "A"
	local p = s.pol
	local you = d.by ~= "" and p and d.by == p.c and not d.foe
	local t
	if you then
		t = ("%s %s launched on your orders hit %s, %s, while you were standing in it."):format(an, wn, d.name, d.country)
	elseif d.by ~= "" then
		t = ("%s struck back with %s %s that hit %s, %s, while you were standing in it."):format(d.by, string.lower(an), wn, d.name, d.country)
	else
		t = ("%s %s hit %s, %s, while you were standing in it."):format(an, wn, d.name, d.country)
	end
	return t .. (d.k == "nuke" and " You didn't make it." or " Nobody survived.")
end

-- web rvTick: the developer brought you back. Returns true if you were dead.
function D.Revive(s, log)
	if not D.Dead(s) then
		return false
	end
	local c = tostring(s.dead.name or "the city")
	s.dead = nil
	s.need = type(s.need) == "table" and s.need or { h = 100, f = 100, m = 100 }
	s.need.h = math.max(s.need.h or 0, 50)
	table.insert(log, "❤ The developer brought you back to life after the strike on " .. c)
	return true
end

-- web startNewGame: only while dead. fresh = a new save table (Main newState()). Wipes s in place, keeping D.KEEP.
function D.NewGame(s, fresh, now)
	if not D.Dead(s) then
		return false, "You are alive: nothing to restart"
	end
	local keep = {}
	for _, k in ipairs(D.KEEP) do
		keep[k] = s[k]
	end
	for k in pairs(s) do
		s[k] = nil
	end
	for k, v in pairs(fresh) do
		s[k] = v
	end
	for k, v in pairs(keep) do
		s[k] = v
	end
	s.offT = now or os.time()
	s.log = { "A new game begins" }
	return true, "A new game begins. Good luck!"
end

-- Server: handlers.death(player, s, a, x). deps = {newState, save, isDev(player)}
function D.Install(handlers, deps)
	function handlers.death(player, s, a, x)
		local dev = deps.isDev(player)
		if a == "new" then
			if x ~= "RESTART" then
				return false, "Confirm first"
			end
			local ok, msg = D.NewGame(s, deps.newState(), os.time())
			if ok then
				task.spawn(deps.save, player)
			end
			return ok, msg
		elseif a == "revive" then
			-- the developer reviving themself from the GAME OVER card
			if not dev then
				return false, "Developer only"
			end
			local log = {}
			if not D.Revive(s, log) then
				return false, "You are alive"
			end
			s.log = s.log or {}
			table.insert(s.log, 1, log[1])
			task.spawn(deps.save, player)
			return true, "❤ You've been revived. Welcome back!"
		elseif a == "dome" then
			-- web devAct "dome": Iron Dome on/off (dev only)
			if not dev then
				return false, "Developer only"
			end
			s.dome = s.dome ~= 0 and 0 or 1
			return true, s.dome == 1 and "🛡 Iron Dome on" or "Iron Dome off"
		end
		return false, "Unknown action"
	end
end
return D
