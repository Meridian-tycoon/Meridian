-- Space program (web SPC, SPT, SPAI, SP, spHp, spFail, spPorts, spRate, spEta, spDur, spAcc, spLaunch, spDeorbit,
-- spH, spAiAt, spAiSats, spFeed: the seeded world launch registry, both directions).
-- s.space = {fl = {{id, t, at}}, log, seq, inc}; s.sats = satellites in orbit (+0.5% demand each, up to +50%).
-- Launches come from Spaceport output ("Orbital launches", a government-only good) in your depot; the government pays per launch.
-- Moon colonies and the Space manager live in Colony.lua, the Mars base in Mars.lua; the Space phone shows the mission
-- control panel (launch rate, next launch ETA, AI program cadence, upcoming and recent AI launches).
-- Not ported yet: the full mission control window (web spOpen/spDraw tabs, Fleet orbit table, Player space programs card),
-- the spaceport power bonus (web s.pw, no power grid in Roblox).
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))

local SP = {}
SP.C = { fail = 0.03, navCut = 0.005, navMax = 4, marsCut = 0.01, life = 200, comms = 2000, eo = 4, cap = 120 }
SP.T = {
	comms = { "Comms", "📡", "+0.5% demand (like every satellite) and $2,000/hr data fees at full health" },
	eo = { "Earth observation", "🌍", "+4 research points/hr at full health" },
	nav = { "Navigation", "🧭", "−0.5% launch failure chance each (up to 4 sats)" },
	spy = { "Spy", "🕵", "Shows the payloads and outcomes of rival programs' launches" },
}
SP.ORDER = { "comms", "eo", "nav", "spy" }
SP.AI = { { "NASA", "United States", 5200, 30 }, { "CNSA", "China", 900, 24 }, { "Roscosmos", "Russia", 1600, 10 }, { "ESA", "Europe", 320, 8 }, { "ISRO", "India", 120, 6 }, { "JAXA", "Japan", 220, 5 }, { "CSA", "Canada", 60, 2 }, { "Orbitron AI", "Private AI consortium", 2400, 26 } }
SP.SLOT, SP.E0 = 600, 1767225600 -- 10-minute slots from 2026-01-01 UTC

local function money(n)
	n = math.floor(n + 0.5)
	local s = tostring(math.abs(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return (n < 0 and "-$" or "$") .. s
end
-- web SP() 14322: the fleet list matches s.sats (padded with old comms satellites, cut back when sats is lower)
function SP.S(s)
	s.space = s.space or { fl = {}, log = {}, seq = 0, inc = 0 }
	local sp = s.space
	sp.fl = type(sp.fl) == "table" and sp.fl or {}
	sp.seq = tonumber(sp.seq) or 0
	local n = tonumber(s.sats) or 0
	n = (n == n and n < math.huge) and math.clamp(math.floor(n), 0, SP.C.cap) or 0
	while #sp.fl < n do
		sp.seq += 1
		table.insert(sp.fl, { id = sp.seq, t = "comms", at = os.time(), old = 1 })
	end
	if #sp.fl > n and n < SP.C.cap then
		for i = #sp.fl, n + 1, -1 do
			sp.fl[i] = nil
		end
	end
	return sp
end
function SP.Hp(x, now)
	return math.clamp(100 - ((now or os.time()) - (x.at or 0)) / 3600 * 100 / SP.C.life, 0, 100)
end
function SP.Cnt(s, t)
	local n = 0
	for _, x in ipairs(SP.S(s).fl) do
		if x.t == t and SP.Hp(x) > 0 then
			n += 1
		end
	end
	return n
end
function SP.Fail(s)
	-- web spFail 14329: −1% with Mars Civilization
	local okR, R = pcall(require, Shared:WaitForChild("Research"))
	local mars = okR and R.Has and R.Has(s, "marsciv")
	return math.max(0, SP.C.fail - SP.C.navCut * math.min(SP.C.navMax, SP.Cnt(s, "nav")) - (mars and SP.C.marsCut or 0))
end
-- +0.5% demand per satellite, capped at +50% (web profit() bonus)
function SP.Demand(s)
	return 1 + math.min(0.5, (s.sats or 0) * 0.005)
end
function SP.Pay()
	return Data.Goods.launches and Data.Goods.launches.price or 5e6
end
-- hours of fleet effects: comms data fees and Earth-observation research
function SP.Acc(s, hours)
	local sp = s.space
	if not sp or hours <= 0 then
		return
	end
	local now, m, rp = os.time(), 0, 0
	for _, x in ipairs(sp.fl) do
		local f = SP.Hp(x, now) / 100
		if x.t == "comms" then
			m += SP.C.comms * f * hours
		elseif x.t == "eo" then
			rp += SP.C.eo * f * hours
		end
	end
	s.cash += m
	sp.inc = (sp.inc or 0) + m
	s.rp = (s.rp or 0) + rp
end
function SP.Launch(s, ci, ty, inv, hasTech, isDev)
	if not hasTech then
		return false, "Research Launch complex first"
	end
	local sp, c = SP.S(s), Data.Cities[ci or 0]
	if not SP.T[ty] then
		ty = "comms"
	end
	if not (c and inv and (inv.launches or 0) >= 1) then
		return false, (c and c.name or "That spaceport") .. " has no orbital launch ready yet"
	end
	local ok = math.random() >= SP.Fail(s)
	if ok or not isDev then
		inv.launches -= 1
	end
	local pay = SP.Pay()
	if ok then
		s.sats = math.min(SP.C.cap, (s.sats or 0) + 1)
		sp.seq += 1
		table.insert(sp.fl, { id = sp.seq, t = ty, at = os.time() })
		if #sp.fl > SP.C.cap then
			table.remove(sp.fl, 1)
		end
		s.cash += pay
	end
	table.insert(sp.log, 1, { t = os.time(), ty = ty, city = ci, ok = ok, pay = ok and pay or 0 })
	while #sp.log > 40 do
		table.remove(sp.log)
	end
	if ok then
		return true, ("🚀 %s satellite in orbit from %s: government paid %s"):format(SP.T[ty][1], c.name, money(pay))
	end
	return false, isDev and "💥 Launch failed (dev account: the rocket is refunded)" or ("💥 Launch failed over %s. The rocket and payload were lost"):format(c.name)
end
-- rep = Replace (web spDeorbit(id, 1) 14347): deorbit and launch the same type from the first spaceport with a launch ready
function SP.Deorbit(s, id, rep, hasTech, isDev)
	local sp = SP.S(s)
	for i, x in ipairs(sp.fl) do
		if x.id == tonumber(id) then
			if rep then
				if not hasTech then
					return false, "Research Launch complex first"
				end
				local port
				for _, p in ipairs(SP.Ports(s)) do
					if p.st.launches >= 1 and not port then
						port = p
					end
				end
				if not port then
					return false, "No spaceport has a launch ready to replace it"
				end
				table.remove(sp.fl, i)
				s.sats = math.max(0, math.min(SP.C.cap, s.sats or 0) - 1)
				return SP.Launch(s, port.c, x.t, s.inv[tostring(port.c)], hasTech, isDev)
			end
			table.remove(sp.fl, i)
			s.sats = math.max(0, (s.sats or 0) - 1)
			return true, ("🛰 %s satellite #%d deorbited"):format(SP.T[x.t][1], x.id)
		end
	end
	return false, "No such satellite"
end
-- world launch registry: deterministic AI launches in 10-minute slots (same seeds on every server)
local function h32(str)
	local h = 2166136261
	for i = 1, #str do
		h = bit32.bxor(h, string.byte(str, i))
		-- web Math.imul(h, 16777619): 16777619 = 256 * 65536 + 403, split so no product passes 2^53
		h = (h * 403 + ((h * 256) % 65536) * 65536) % 4294967296
	end
	return h
end
function SP.AiAt(a, k)
	local h = h32(a[1] .. ":" .. k)
	if h % 100 >= a[4] then
		return nil
	end
	return { a = a[1], c = a[2], t = SP.E0 + k * SP.SLOT + (bit32.rshift(h, 12) % 540), ty = SP.ORDER[bit32.rshift(h, 8) % 4 + 1], ok = bit32.rshift(h, 20) % 100 >= 4 }
end
function SP.AiSats(a, now)
	local k = math.floor(((now or os.time()) - SP.E0) / SP.SLOT)
	return a[3] + math.floor(math.max(0, k) * a[4] / 100 * 0.96)
end
SP.H32 = h32
-- web spFeed(now, dir, n): the n launches nearest to now, dir < 0 = past (t <= now, newest first), dir > 0 = upcoming
-- (t > now, soonest first). Seeded by slot number, so every server and every player sees the same registry.
function SP.Feed(now, n, dir)
	dir = (dir or -1) > 0 and 1 or -1
	local out, k0 = {}, math.floor((now - SP.E0) / SP.SLOT)
	for d = 0, 299 do
		if #out >= n then
			break
		end
		local k = k0 + dir * d
		for _, a in ipairs(SP.AI) do
			local e = SP.AiAt(a, k)
			if e and (if dir > 0 then e.t > now else e.t <= now) then
				table.insert(out, e)
			end
		end
	end
	table.sort(out, function(p, q)
		if dir > 0 then
			return p.t < q.t
		end
		return p.t > q.t
	end)
	while #out > n do
		table.remove(out)
	end
	return out
end
-- web SPAI cadence column: a[4] % of 10-minute slots launch, f1(a[4] * .06) launches per game day (one real hour)
function SP.AiRate(a)
	return a[4] * 0.06
end
-- web spPorts: my spaceport cities with their launch rate (launches per game day = real hour) and depot stock.
-- Web rate = out.launches * effHa * thr * s.k (last cycle's input share). Roblox keeps no s.k, so k is the share of the
-- next production cycle the depot can feed now (the same min(stock / need) Economy.RunDay uses), across all spaceports in the city.
function SP.Ports(s)
	local Economy = require(Shared:WaitForChild("Economy"))
	local Config = require(Shared:WaitForChild("Config"))
	local op = Economy.OpByKey and Economy.OpByKey.spaceport
	if not op or type(s.biz) ~= "table" then
		return {}
	end
	local f = (Config.DaySeconds or 3600) / 3600
	local m, list = {}, {}
	for _, b in ipairs(s.biz) do
		local c = type(b) == "table" and b.op == "spaceport" and tonumber(b.city) or nil
		if c and Data.Cities[c] then
			local p = m[c]
			if not p then
				local inv = type(s.inv) == "table" and s.inv[tostring(c)] or nil
				inv = type(inv) == "table" and inv or {}
				local l = tonumber(inv.launches) or 0
				p = { c = c, n = 0, rate = 0, mul = 0, inv = inv, st = { launches = (l == l and l > 0) and l or 0 } }
				m[c] = p
				table.insert(list, p)
			end
			p.n += 1
			p.mul += Economy.OutMul(b) * Economy.SiteMult(b, s)
		end
	end
	for _, p in ipairs(list) do
		local k = 1
		for g, q in pairs(op.inputs) do
			local need = q * p.mul * f
			if need > 0 then
				local have = tonumber(p.inv[g]) or 0
				k = math.min(k, math.max(0, have == have and have or 0) / need)
			end
		end
		p.k = k
		p.rate = (op.outputs.launches or 0) * p.mul * k
		p.inv = nil
	end
	table.sort(list, function(a, b)
		return a.c < b.c
	end)
	return list
end
-- web spRate: launches per game day (one real hour) across all my spaceports
function SP.Rate(s, P)
	local t = 0
	for _, p in ipairs(P or SP.Ports(s)) do
		t += p.rate
	end
	return t
end
-- web spEta: hours until the next launch is ready; 0 = one is ready now, math.huge = stalled
function SP.Eta(s, P)
	P = P or SP.Ports(s)
	for _, p in ipairs(P) do
		if p.st.launches >= 1 then
			return 0
		end
	end
	local b = math.huge
	for _, p in ipairs(P) do
		if p.rate > 0 then
			b = math.min(b, (1 - (p.st.launches % 1)) / p.rate)
		end
	end
	return b
end
-- web spDur
function SP.Dur(hrs)
	if hrs ~= hrs or hrs == math.huge then
		return "stalled"
	end
	local m = math.floor(hrs * 60 + 0.5)
	return m < 60 and (m .. " min") or (("%d h %d min"):format(m // 60, m % 60))
end
-- web spAgo / spIn
function SP.Ago(t, now)
	local m = math.floor(((now or os.time()) - t) / 60 + 0.5)
	return m < 1 and "just now" or m < 60 and (m .. " min ago") or m < 1440 and ((m // 60) .. " h ago") or ((m // 1440) .. " d ago")
end
function SP.In(t, now)
	local m = math.max(0, math.floor((t - (now or os.time())) / 60 + 0.5))
	return m < 1 and "any moment" or m < 60 and ("in " .. m .. " min") or ("in %d h %d min"):format(m // 60, m % 60)
end
return SP
