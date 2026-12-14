-- World Council (web WCR, wcS, wcW, wcAI, wcTally, wcPass, wcActive, wcBiz, wcUp, wcArms, wcVote, WCLCFG, wclBuy, wclSet, wcCut).
-- A season is one real UTC week (Monday to Monday). Office holders vote yes/no once per rule; when the week ends every rule
-- with more yes than no is in force for the next season. Nine AI governments vote too, seeded by week and rule like the web.
-- The World Council Leader (one seat, $10T, needs a government office) sets a decree that overrides the vote and can end a season early.
-- Not ported: online tallies across players (each Roblox save counts the AI votes plus its own), handing the seat to another player.
-- s.wc = {v = {[week] = {rule = 0|1}}, off}; s.wcl = {at, dec = {w, v}}
local C = {}
C.R = {
	nuke = { n = "Nuclear ban", i = "☢", p = 0.55, fx = "No nuclear warhead or ICBM strikes by anyone" },
	carbon = { n = "Carbon tax", i = "🏭", p = 0.5, fx = "Coal mines, coal power, oil wells, refineries, plastics and steel pay +25% upkeep (solar and nuclear −10%); gas stations, trucking and airlines earn −15% (rail and buses +10%)" },
	arms = { n = "Arms embargo", i = "🚫", p = 0.45, fx = "Missiles, gas, warheads and ICBMs cost +25% to build" },
}
C.K = { "nuke", "carbon", "arms" }
C.AI = 9
C.PRICE = 10e12
C.DIRTY = { gasstation = true, trucking = true, airline = true }
C.GREEN = { rail = true, busline = true }
C.DOP = { coalmine = true, powerplant = true, oilwell = true, refinery = true, plastic = true, steel = true }
C.GOP = { solar = true, nuclear = true }
C.NUKES = { nuke = true, hbomb = true, icbm = true }
local WEEK = 7 * 86400

function C.S(s)
	s.wc = type(s.wc) == "table" and s.wc or {}
	s.wc.v = s.wc.v or {}
	s.wc.off = s.wc.off or 0
	return s.wc
end
-- UTC week number (Mondays), plus seasons the Leader ended early
function C.W(s, t)
	return math.floor(((t or os.time()) - 4 * 86400) / WEEK) + (s and C.S(s).off or 0)
end
function C.End(s)
	return (math.floor((os.time() - 4 * 86400) / WEEK) + 1) * WEEK + 4 * 86400
end
local function rnd(w, k, i)
	local h = 2166136261
	local str = w .. ":" .. k .. ":" .. i
	for j = 1, #str do
		h = bit32.bxor(h, string.byte(str, j))
		-- h * 16777619 mod 2^32 (16777619 = 2^24 + 403), exact in doubles
		h = (h * 403 + bit32.lshift(h, 24)) % 4294967296
	end
	return (h % 10000) / 10000
end
function C.Tally(s, w)
	local t = {}
	for _, k in ipairs(C.K) do
		local y = 0
		for i = 0, C.AI - 1 do
			if rnd(w, k, i) < C.R[k].p then
				y += 1
			end
		end
		t[k] = { y, C.AI - y }
	end
	local mine = C.S(s).v[tostring(w)]
	if mine then
		for _, k in ipairs(C.K) do
			if mine[k] == 1 then
				t[k][1] += 1
			elseif mine[k] == 0 then
				t[k][2] += 1
			end
		end
	end
	return t
end
function C.Active(s)
	local w = C.W(s) - 1
	local t, o = C.Tally(s, w), {}
	for _, k in ipairs(C.K) do
		o[k] = t[k][1] > t[k][2]
	end
	local d = s.wcl and s.wcl.dec
	if d and d.w == w and d.v then
		for _, k in ipairs(C.K) do
			if d.v[k] == 0 or d.v[k] == 1 then
				o[k] = d.v[k] == 1
			end
		end
	end
	return o
end
function C.On(s, k)
	return s and C.Active(s)[k] or false
end
-- effects (the developer account pays no carbon tax or embargo, like web spDev; the nuclear ban applies to everyone)
function C.Biz(s, k)
	if not C.On(s, "carbon") then
		return 1
	end
	if C.DIRTY[k] then
		return s.devp and 1 or 0.85
	end
	return C.GREEN[k] and 1.1 or 1
end
function C.Up(s, k)
	if not C.On(s, "carbon") then
		return 1
	end
	if C.DOP[k] then
		return s.devp and 1 or 1.25
	end
	return C.GOP[k] and 0.9 or 1
end
function C.Arms(s)
	return (C.On(s, "arms") and not s.devp) and 1.25 or 1
end
function C.Mine(s)
	return s.wcl ~= nil and s.wcl.at ~= nil
end
local function money(n)
	n = math.floor(n + 0.5)
	return "$" .. tostring(n):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
end

-- a = "vote" (k, yes), "buy", "dec" (k, 0|1|nil), "cut"
function C.Act(s, a, k, v)
	local p = s.pol or {}
	local w = C.W(s)
	if a == "vote" then
		if not C.R[k] then
			return false, "Pick a rule"
		end
		if not (p.r and p.r >= 1 and p.c) then
			return false, "Only office holders can vote in the World Council"
		end
		local m = C.S(s).v
		m[tostring(w)] = m[tostring(w)] or {}
		m[tostring(w)][k] = v and 1 or 0
		for wk in pairs(m) do
			if tonumber(wk) < w - 3 then
				m[wk] = nil
			end
		end
		return true, ("World Council: you voted %s on the %s"):format(v and "YES" or "NO", C.R[k].n)
	elseif a == "buy" then
		if C.Mine(s) then
			return false, "You already hold the seat"
		end
		if not (p.r and p.r >= 1) then
			return false, "You need a government office first (Government app)"
		end
		if s.cash < C.PRICE then
			return false, "The seat costs " .. money(C.PRICE)
		end
		s.cash -= C.PRICE
		s.wcl = { at = os.time() }
		return true, "🌐 You are the World Council Leader"
	elseif a == "dec" then
		if not C.Mine(s) or not C.R[k] then
			return false, "Only the World Council Leader can decree"
		end
		local d = s.wcl.dec
		if not (d and d.w == w) then
			d = { w = w, v = {} }
			s.wcl.dec = d
		end
		d.v[k] = (v == 0 or v == 1) and v or nil
		return true, v == 1 and (C.R[k].n .. " will be in force next season") or v == 0 and (C.R[k].n .. " is blocked next season") or (C.R[k].n .. " goes back to the vote")
	elseif a == "cut" then
		if not C.Mine(s) then
			return false, "Only the World Council Leader can end a season"
		end
		C.S(s).off += 1
		return true, ("🌐 You ended season %d early. Its votes are in force now"):format(w)
	end
	return false, "Unknown"
end
return C
