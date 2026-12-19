-- Anonymous war funding, solo world (web WFCFG, wf, wfPair, wfStage, wfPt, wfActive, wfAtWar, wfSay, wfApply, wfBreak, wfHour,
-- WFHOT/wfHot, wfAI, wfCR, wfOff, wfFeudHit, wfFeud, wfFeudPair, wfBack, wfPush, wfOffer, wfLocalHour, wfSend, tensCost, TENSX,
-- tensAmt, tensAct, wfAllied, the tension part of allyPeace). Page: GovApps MXP.wf (web parts/war-funding.js wfDash).
-- Registered in Shared/More.lua: Tick runs every 5 s and steps the web's daily wfHour + wfLocalHour once per game day (one real hour).
-- s.wf = {tot = {[warId] = {a, b}} $ received, q = {[warId] = {a, b}} unspent war budget, g = {[warId] = {a, b}} troops bought,
--         tens = {["A|B"] = {v, f = {country = $}, hr, hv, t, pf}}, feed = {{t, x}}, mine = {{t, k, to, vs, amt, st}},
--         off = {{id, fr, ty, k, w, s, to, vs, amt, exp}} backer offers, cr = {{a, b, end}} company feuds (b = -1 is you), t = last day step}
-- s.tensX = 1|5|25|100 (click size on the tension buttons).
-- This server is the authority (web wfAuth() with no shared world). Not ported: the online shared board (world/wfund, the wfund queue,
-- wfPublish/wfListen), player-to-player backer offers (wfoffer/WPO), player alliances (PAG), the story layer (stOffer, stNeedle,
-- stOfferDone, feud-ending news). War budgets buy reinforcement troops for living wars (w.tr/w.t0 from War.WlInit): each troop is paid
-- from the budget (C.troop), at most p*relDay/24 a day and p*maxBoost in all per side (d.g); budgets are never refunded.
local Shared = script.Parent
local function req(n)
	return require(Shared:WaitForChild(n))
end
local Data = req("GameData")

local WF = { KEY = "wf" }
local C = Data.WarFund
WF.C = C
WF.DAY = 3600 -- one web game day (DAYMS) in seconds

local function money(v)
	local a = math.abs(v)
	for _, u in ipairs({ { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }) do
		if a >= u[1] then
			return ("%s$%.2f%s"):format(v < 0 and "-" or "", a / u[1], u[2])
		end
	end
	return ("%s$%d"):format(v < 0 and "-" or "", math.floor(a + 0.5))
end
WF.Money = money
local function round(x)
	return math.floor(x + 0.5)
end
local function pick(t)
	return t[math.random(#t)]
end
local function War()
	return req("War")
end

-- countries, sizes (ctyScale) and capitals come from War.lua so both modules agree
local function isC(n)
	return type(n) == "string" and War().SCALE[n] ~= nil
end
WF.IsC = isC

function WF.S(s)
	local d = type(s.wf) == "table" and s.wf or {}
	s.wf = d
	for _, k in ipairs({ "tot", "q", "g", "tens" }) do
		if type(d[k]) ~= "table" then
			d[k] = {}
		end
	end
	for _, k in ipairs({ "feed", "mine", "off", "cr" }) do
		if type(d[k]) ~= "table" then
			d[k] = {}
		end
	end
	return d
end
function WF.Pair(a, b)
	if a > b then
		a, b = b, a
	end
	return a .. "|" .. b
end
function WF.Split(k)
	return string.match(k, "^(.-)|(.+)$")
end
function WF.Stage(v)
	local st = C.stages[1]
	for _, x in ipairs(C.stages) do
		if v >= x[1] then
			st = x
		end
	end
	return st
end
function WF.Pt(a, b)
	local S = War().SCALE
	return C.ptBase * math.sqrt(math.max(1, (S[a] or 0) + (S[b] or 0)))
end
function WF.Active(s)
	local o = {}
	for _, w in ipairs(s.wars or {}) do
		if w and (w.l or 0) >= 3 and w.a and w.b then
			table.insert(o, w)
		end
	end
	return o
end
function WF.AtWar(s, a, b)
	for _, w in ipairs(s.wars or {}) do
		if (w.l or 0) >= 3 and ((w.a == a and w.b == b) or (w.a == b and w.b == a)) then
			return true
		end
	end
	return false
end
local function findActive(s, id)
	for _, w in ipairs(WF.Active(s)) do
		if w.id == id then
			return w
		end
	end
end
-- web dipPlayerC / allySet / wfAllied (player alliances PAG are online only)
local function pc(s)
	local p = s.pol
	return p and (p.r or -1) >= 1 and p.c or nil
end
local function allySet(s)
	local o, c = {}, pc(s)
	if not c then
		return o
	end
	local pr = type(s.pres) == "table" and s.pres or {}
	for n in pairs(type(pr.ally) == "table" and pr.ally or {}) do
		if n ~= c then
			o[n] = true
		end
	end
	return o
end
WF.AllySet = allySet
function WF.Allied(s, a, b)
	if not a or not b or a == b then
		return false
	end
	if WF.PAG and WF.PAG[WF.Pair(a, b)] then
		return true -- web PAG: allied player governments (Shared/Commons.lua, from the shared player directory)
	end
	local c = pc(s)
	if c and (a == c or b == c) then
		return allySet(s)[a == c and b or a] == true
	end
	return false
end

function WF.Say(s, x)
	local d = WF.S(s)
	table.insert(d.feed, 1, { t = os.time(), x = string.sub(tostring(x), 1, 140) })
	while #d.feed > C.feed do
		table.remove(d.feed)
	end
end
local function logGov(log, quiet, m)
	if log and not quiet then
		table.insert(log, "Politics: " .. m)
	end
end

-- web wfApply: one anonymous donation. o = {k = "w", w = warId, s = "a"|"b", amt} | {k = "e"|"p", to, vs, amt}
function WF.Apply(s, o, quiet, ai, log)
	local d = WF.S(s)
	local amt = round(tonumber(o.amt) or 0)
	if not (amt >= C.min) then
		return false
	end
	if o.k == "w" then
		local w = findActive(s, tonumber(o.w))
		if not w or (o.s ~= "a" and o.s ~= "b") then
			return false
		end
		local id = tostring(w.id)
		d.tot[id] = d.tot[id] or { a = 0, b = 0 }
		d.q[id] = d.q[id] or { a = 0, b = 0 }
		d.tot[id][o.s] += amt
		d.q[id][o.s] += amt
		WF.Say(s, ("Anonymous donor sent %s to %s"):format(money(amt), w[o.s]))
		return true
	end
	if o.k == "p" then
		if not (isC(o.to) and isC(o.vs)) or o.to == o.vs then
			return false
		end
		local k = WF.Pair(o.to, o.vs)
		local T = d.tens[k]
		if not T then
			return false
		end
		local pt = WF.Pt(o.to, o.vs)
		local cut = ai and math.min(C.step, amt / pt) or amt / pt -- players: no cap
		T.v = math.max(0, (tonumber(T.v) or 0) - cut)
		T.t = os.time()
		WF.Say(s, ("Peace talks funded between %s and %s: tension down %d"):format(o.to, o.vs, round(cut)))
		if T.v <= 0 then
			d.tens[k] = nil
		end
		return true
	end
	if o.k == "e" then
		local a, b = o.to, o.vs
		if not isC(a) or not isC(b) or a == b or WF.AtWar(s, a, b) or (ai and WF.Allied(s, a, b)) then
			return false
		end
		local k = WF.Pair(a, b)
		local T = d.tens[k] or { v = 0, f = {} }
		d.tens[k] = T
		T.f = type(T.f) == "table" and T.f or {}
		local hr = os.time() // WF.DAY
		if T.hr ~= hr then
			T.hr = hr
			T.hv = 0
		end
		local was = WF.Stage(T.v)[2]
		local pt = WF.Pt(a, b)
		local add = ai and math.max(0, math.min(C.step, amt * C.esc / pt, C.hrCap - (T.hv or 0))) or amt * C.esc / pt
		T.v = math.min(100, T.v + add)
		T.hv = (T.hv or 0) + add
		T.f[a] = (T.f[a] or 0) + amt
		T.t = os.time()
		if not ai then
			T.pf = 1
		end
		WF.Say(s, ("Anonymous donor sent %s to %s against %s"):format(money(amt), a, b))
		local now = WF.Stage(T.v)[2]
		if now ~= was then
			WF.Say(s, ("Tensions rising between %s and %s: %s"):format(a, b, now))
		end
		if T.v >= 100 then
			WF.Break(s, a, b, quiet, log)
		end
		return true
	end
	return false
end

-- web wfBreak: a maxed meter starts a war; the better-funded side is the attacker and both funds become war budgets
function WF.Break(s, a, b, quiet, log)
	local d = WF.S(s)
	local k = WF.Pair(a, b)
	local T = d.tens[k]
	if not T then
		return
	end
	local f = T.f or {}
	local fav = (f[a] or 0) >= (f[b] or 0) and a or b
	local oth = fav == a and b or a
	s.wars = s.wars or {}
	local w
	for _, x in ipairs(s.wars) do
		if (x.a == a and x.b == b) or (x.a == b and x.b == a) then
			w = x
		end
	end
	if not w then
		s.wid = (s.wid or 0) + 1
		w = { id = s.wid, a = fav, b = oth, l = 4, att = fav }
		table.insert(s.wars, w)
	else
		w.l = 4
		w.att = fav
		w.tr = nil -- web wfBreak: delete w.tr (a war that broke out again starts its troops afresh)
	end
	w.pin = math.max(w.pin or 0, os.time() + WF.DAY) -- web: pinned until the next day (War.Hour skips de-escalation)
	local sd = w.a == fav and "a" or "b"
	local od = sd == "a" and "b" or "a"
	-- web: wlInit(w) (fresh living-war troops), then the better-funded side gets the push and a head start on the front
	local okI = pcall(function()
		War().WlInit(s, w)
	end)
	if okI and type(w.tr) == "table" and type(w.t0) == "table" then
		w.pu = sd
		w.fp = math.max(0, math.min(100, (w.fp or 50) + (sd == "a" and 1 or -1) * C.headFp))
	end
	local id = tostring(w.id)
	local q = d.q[id] or { a = 0, b = 0 }
	local t = d.tot[id] or { a = 0, b = 0 }
	d.q[id], d.tot[id] = q, t
	q[sd] += f[fav] or 0
	t[sd] += f[fav] or 0
	q[od] += f[oth] or 0
	t[od] += f[oth] or 0
	local ok, Gov = pcall(req, "Gov")
	if ok and Gov and Gov.G then
		for _, n in ipairs({ a, b }) do
			local g = Gov.G(s, n)
			g.appr = math.min(90, (g.appr or 50) + 10)
		end
	end
	d.tens[k] = nil
	WF.Say(s, ("War breaks out between %s and %s!"):format(fav, oth))
	logGov(log, quiet, ("War breaks out between %s and %s after a surge of anonymous funding"):format(fav, oth))
end

-- tension part of web allyPeace: meters between you and an ally that no player funded are dropped
local function allyCalm(s)
	local c = pc(s)
	if not c then
		return
	end
	local d = WF.S(s)
	for n in pairs(allySet(s)) do
		local k = WF.Pair(c, n)
		if d.tens[k] and (d.tens[k].v or 0) > 0 and not d.tens[k].pf then
			d.tens[k] = nil
		end
	end
end

-- web wfHot: real-world hotspots keep their meters at least at their floor
function WF.Hot(s)
	local d = WF.S(s)
	local c, al = pc(s), allySet(s)
	for _, h in ipairs(C.hot) do
		local a, b, fl = h[1], h[2], h[3]
		if not ((a == c and al[b]) or (b == c and al[a])) and not WF.Allied(s, a, b) and isC(a) and isC(b) and not WF.AtWar(s, a, b) then
			local k = WF.Pair(a, b)
			local T = d.tens[k] or { v = 0, f = {} }
			d.tens[k] = T
			if type(T.f) ~= "table" then
				T.f = {}
			end
			if (tonumber(T.v) or 0) < fl then
				T.v = fl
				T.t = os.time()
			end
		end
	end
end

-- web wfAI: an AI company donates a sliver of its net worth
function WF.AI(s, quiet, log)
	local A = C.ai
	if math.random() > A.p or type(s.rivals) ~= "table" or #s.rivals == 0 then
		return nil
	end
	local i = math.random(#s.rivals)
	local r = s.rivals[i]
	if not r or not ((r.nw or 0) > 0) then
		return nil
	end
	local amt = round(r.nw * (A.min + math.random() * (A.max - A.min)) / 1e5) * 1e5
	if amt < C.min then
		return nil
	end
	local act, d = WF.Active(s), WF.S(s)
	local o, fp
	if #act > 0 and math.random() < A.war then
		local w = pick(act)
		o = { k = "w", w = w.id, s = math.random() < 0.5 and "a" or "b", amt = amt }
	else
		local a, b
		local ks = {}
		for k in pairs(d.tens) do
			table.insert(ks, k)
		end
		table.sort(ks)
		local lo = {}
		for _, w in ipairs(s.wars or {}) do
			if (w.l or 0) > 0 and w.l < 3 then
				table.insert(lo, w)
			end
		end
		fp = WF.FeudPair(s, i)
		if fp and math.random() < 0.7 then
			a, b = fp[1], fp[2]
		elseif #ks > 0 and math.random() < 0.7 then
			a, b = WF.Split(pick(ks))
		elseif #lo > 0 and math.random() < 0.6 then
			local w = pick(lo)
			a, b = w.a, w.b
		else
			local W = War()
			a = pick(W.COUNTRIES)
			local near = {}
			for _, x in ipairs(W.COUNTRIES) do
				if x ~= a and W.Km(W.CAP[a], W.CAP[x]) < 5000 and not WF.AtWar(s, a, x) then
					table.insert(near, x)
				end
			end
			if #near == 0 then
				return nil
			end
			b = pick(near)
		end
		if not fp and math.random() < 0.5 then
			a, b = b, a
		end
		o = { k = (not fp and d.tens[WF.Pair(a, b)] and math.random() < A.peace) and "p" or "e", to = a, vs = b, amt = amt }
	end
	if not WF.Apply(s, o, quiet, true, log) then
		return nil
	end
	if fp and o.k == "e" and o.to == fp[1] and o.vs == fp[2] and type(s.story) == "table" and type(s.story.rv) == "table" then -- web stNeedle
		s.story.rv.nd = type(s.story.rv.nd) == "table" and s.story.rv.nd or {}
		s.story.rv.nd[tostring(i)] = s.days or 0
	end
	local seed = round(((req("Retail").RIVALS[i] or {}).cap or 0) * 1e9) -- web rivalSeed
	if not (req("Retail").Shared or {})[s] then -- web wfApply: no local cut while the world rivals are mirrored
		r.nw = math.max(seed * 0.35, r.nw - amt)
	end
	return o
end

-- web wfHour (daily on the authority world): budgets buy reinforcements, meters cool, AI donates
function WF.Hour(s, quiet, log)
	local d = WF.S(s)
	allyCalm(s)
	for _, w in ipairs(WF.Active(s)) do
		local id = tostring(w.id)
		local q = d.q[id]
		if q and type(w.tr) == "table" and type(w.t0) == "table" then
			local g = d.g[id] or { a = 0, b = 0 }
			d.g[id] = g
			for _, sd in ipairs({ "a", "b" }) do
				local p = w.t0[sd] or 0
				local n = math.floor(math.min((q[sd] or 0) / C.troop, p * C.relDay / 24, math.max(0, p * C.maxBoost - g[sd])))
				if n >= 1 then
					w.tr[sd] += n
					g[sd] += n
					q[sd] -= n * C.troop
				end
			end
		end
	end
	local live = {}
	for _, w in ipairs(s.wars or {}) do
		if (w.l or 0) > 0 then
			live[tostring(w.id)] = true
		end
	end
	for _, k in ipairs({ "tot", "q", "g" }) do
		for id in pairs(d[k]) do
			if not live[tostring(id)] then
				d[k][id] = nil
			end
		end
	end
	for k, T in pairs(d.tens) do
		T.v = math.max(0, (tonumber(T.v) or 0) - C.cool)
		local a, b = WF.Split(k)
		if T.v <= 0 or (not T.pf and WF.Allied(s, a, b)) then
			d.tens[k] = nil
		end
	end
	local ks = {}
	for k in pairs(d.tens) do
		table.insert(ks, k)
	end
	table.sort(ks, function(x, y)
		return d.tens[x].v > d.tens[y].v
	end)
	for i = C.pairs + 1, #ks do
		d.tens[ks[i]] = nil
	end
	WF.Hot(s)
	WF.AI(s, quiet, log)
	allyCalm(s)
end

-- Company feuds and backer offers (web wfCR, wfOff, wfFeudHit, wfFeud, wfFeudPair, wfBack). Feud ends and offer expiry are os.time().
local function rivalN(i)
	local R = req("Retail").RIVALS[i]
	return R and R.n
end
function WF.CR(s)
	local d = WF.S(s)
	local now, keep = os.time(), {}
	for _, x in ipairs(d.cr) do
		if type(x) == "table" and rivalN(x.a) and (x.b == -1 or rivalN(x.b)) and (x["end"] or 0) > now then
			table.insert(keep, x)
		end
	end
	d.cr = keep
	return keep
end
function WF.Off(s)
	local d = WF.S(s)
	local p, now, keep = s.pol, os.time(), {}
	if p and (p.r or -1) >= 1 and p.c then
		for _, x in ipairs(d.off) do
			if type(x) == "table" and (x.exp or 0) > now and x.to == p.c then
				table.insert(keep, x)
			end
		end
	end
	d.off = keep
	return keep
end
-- profit multiplier in a city (web wfFeudHit, used by compMult -> Retail.CompMult): a company feuding with you earns you less where it operates
function WF.FeudHit(s, ci)
	local d = type(s.wf) == "table" and s.wf
	if not d or type(d.cr) ~= "table" or #d.cr == 0 then
		return 1
	end
	local ok, Intel = pcall(req, "Intel")
	if ok and Intel and Intel.Shield and Intel.Shield(s) then
		return 1
	end
	local ok2, Civil = pcall(req, "Civil")
	local now, m = os.time(), 1
	for _, x in ipairs(d.cr) do
		local r = s.rivals and s.rivals[x.a]
		if x.b == -1 and (x["end"] or 0) > now and r and not (ok2 and Civil.Inj and Civil.Inj(s, "co:" .. (rivalN(x.a) or ""))) and table.find(r.cities or {}, ci) then
			m *= C.cr.hit
		end
	end
	return m
end
local function hq(i)
	local st = req("Retail").RIVAL_START[i]
	local c = st and Data.Cities[st[1] + 1]
	return c and c.country
end
local function me(s)
	local c = Data.Cities[(s.home and s.home.city) or 1] or Data.Cities[1]
	return c.country
end
function WF.FeudPair(s, i)
	local x
	for _, y in ipairs(WF.CR(s)) do
		if y.a == i or y.b == i then
			x = y
			break
		end
	end
	if not x then
		return nil
	end
	local e = x.a == i and x.b or x.a
	local a, b = hq(i), e == -1 and me(s) or hq(e)
	return (a and b and a ~= b and not WF.AtWar(s, a, b)) and { a, b } or nil
end
function WF.Feud(s, quiet, log)
	local K = C.cr
	local cr = WF.CR(s)
	if #cr >= K.max or math.random() > K.p then
		return nil
	end
	local R = req("Retail").RIVALS
	local a = math.random(#R)
	local mine = #(s.shops or {}) > 0
	local ok, Civil = pcall(req, "Civil")
	local function inj(i)
		return ok and Civil.Inj and Civil.Inj(s, "co:" .. R[i].n)
	end
	local b
	local youDup = false
	for _, x in ipairs(cr) do
		if x.a == a and x.b == -1 then
			youDup = true
		end
	end
	if mine and math.random() < K.you and not youDup and not inj(a) then
		b = -1
	else
		local o = {}
		for j = 1, #R do
			local dup = false
			for _, x in ipairs(cr) do
				if (x.a == a and x.b == j) or (x.a == j and x.b == a) then
					dup = true
				end
			end
			if j ~= a and not dup then
				table.insert(o, j)
			end
		end
		if #o == 0 then
			return nil
		end
		b = pick(o)
	end
	local x = { a = a, b = b, ["end"] = os.time() + (K.days[1] + math.random(0, K.days[2] - K.days[1])) * WF.DAY }
	table.insert(cr, x)
	local m = b == -1 and ("%s declared a corporate rivalry against your company"):format(R[a].n) or ("%s started a corporate rivalry with %s"):format(R[a].n, R[b].n)
	WF.Say(s, m)
	if log and not quiet then
		table.insert(log, m)
	end
	if b == -1 and ok and Civil.Claim then -- web crtFeud
		local sh = 0
		for _, ci in ipairs((s.rivals and s.rivals[a] or {}).cities or {}) do
			for _, sp in ipairs(s.shops or {}) do
				if sp.city == ci then
					sh += 1
					break
				end
			end
		end
		pcall(Civil.Claim, s, { k = "feud", who = "co", n = R[a].n, amt = 25000 * (1 + sh), ev = 0.4, txt = ("%s is running a smear and price-war campaign against you"):format(R[a].n) })
	end
	return x
end
function WF.Back(s, quiet, log)
	local p = s.pol
	local off = WF.Off(s)
	local B = C.back
	if not (p and (p.r or -1) >= 1 and p.c) or #off >= B.max or math.random() > B.p then
		return nil
	end
	local c = p.c
	local W = War()
	local co = math.random() < 0.6
	local fr, ty, vs
	local war = {}
	for _, w in ipairs(WF.Active(s)) do
		if w.a == c or w.b == c then
			table.insert(war, w)
		end
	end
	if co then
		local R = req("Retail").RIVALS
		local i = math.random(#R)
		local r = s.rivals and s.rivals[i]
		if not r or not ((r.nw or 0) > 0) then
			return nil
		end
		fr, ty = R[i].n, "co"
		local fp = WF.FeudPair(s, i)
		if fp and fp[1] ~= c and fp[2] ~= c and not WF.AtWar(s, c, fp[2]) and not WF.Allied(s, c, fp[2]) then
			vs = fp[2]
		end
	else
		local o = {}
		for _, x in ipairs(W.COUNTRIES) do
			if x ~= c then
				table.insert(o, x)
			end
		end
		fr, ty = "Government of " .. pick(o), "gov"
	end
	local o
	if #war > 0 and math.random() < 0.5 then
		local w = pick(war)
		local sd = w.a == c and "a" or "b"
		o = { k = "w", w = w.id, s = sd, to = c, vs = w[sd == "a" and "b" or "a"] }
	else
		if not vs then
			local near = {}
			for _, x in ipairs(W.COUNTRIES) do
				if x ~= c and ("Government of " .. x) ~= fr and W.CAP[c] and W.Km(W.CAP[c], W.CAP[x]) < 5000 and not WF.AtWar(s, c, x) and not WF.Allied(s, c, x) then
					table.insert(near, x)
				end
			end
			if #near == 0 then
				return nil
			end
			vs = pick(near)
		end
		o = { k = "e", to = c, vs = vs }
	end
	local amt = math.min(B.hi, round(B.lo * (B.hi / B.lo) ^ (math.random() ^ 2) / 1e6) * 1e6)
	local d = WF.S(s)
	d.oid = (d.oid or 0) + 1
	o.id, o.fr, o.ty, o.amt, o.exp = tostring(d.oid), fr, ty, amt, os.time() + B.exp * WF.DAY
	table.insert(off, o)
	if log and not quiet then -- web stOffer: Mr Gray brings the offer as a phone message (story journal + log)
		local ok = pcall(function()
			require(script.Parent:WaitForChild("Bazaar")).StOffer(s, o, log)
		end)
		if not ok then
			table.insert(log, ("Politics: %s offers %s %s"):format(fr, money(amt), o.k == "w" and ("to fight on against " .. o.vs) or ("to raise tension with " .. o.vs)))
		end
	end
	return o
end
-- web wfLocalHour (the story step is not ported)
function WF.LocalHour(s, quiet, log)
	pcall(WF.Feud, s, quiet, log)
	pcall(WF.Back, s, quiet, log)
	if not quiet then -- web stRvHour B3/B4 echoes of taken offers
		pcall(function()
			require(script.Parent:WaitForChild("Bazaar")).StEcho(s, log, function(a, b)
				return WF.AtWar(s, a, b)
			end)
		end)
	end
end

-- web tensCost / tensAmt / TENSX
function WF.TensCost(a, b)
	return math.max(C.min, round(WF.Pt(a, b) * 6))
end
function WF.TensX(s)
	return table.find(C.tensx, s.tensX) and s.tensX or 1
end
function WF.TensAmt(s, a, b)
	return WF.TensCost(a, b) * WF.TensX(s)
end

-- every 5 s from More.Tick: one web day step per real hour (at most 24 caught up, quietly)
function WF.Tick(s, log, ctx)
	local d = WF.S(s)
	local now = ctx and ctx.now or os.time()
	if not d.t then
		d.t = now
		WF.Hot(s) -- a fresh save shows today's hotspots straight away
		return
	end
	local n = 0
	while now - d.t >= WF.DAY and n < 24 do
		d.t += WF.DAY
		n += 1
		local quiet = now - d.t >= WF.DAY
		local ok, e = pcall(WF.Hour, s, quiet, log)
		if not ok then
			warn("wf", e)
		end
		WF.LocalHour(s, quiet, log)
	end
	if now - d.t >= WF.DAY then
		d.t = now
	end
end

local function lawRisk(s)
	local ok, AT = pcall(req, "Antitrust")
	return ok and AT.LawRisk and AT.LawRisk(s) or 1
end
local function record(d, o, amt)
	table.insert(d.mine, 1, { t = os.time(), k = o.k, to = o.to, vs = o.vs, amt = amt, st = "delivered" })
	while #d.mine > C.mine do
		table.remove(d.mine)
	end
end

-- Player actions (server). ctx = {dev, now}. Every argument is checked here (the client can send anything).
--   "send", "w", warId, "a"|"b", amt  /  "send", "e", country, rivalCountry, amt   (web wfSend)
--   "tens", "A|B", "tpeace"|"tarms"                                              (web tensAct)
--   "tx", 1|5|25|100                                                              (S.tensX)
--   "offer", id, yes                                                               (web wfOffer)
function WF.Act(s, ctx, a, x, y, z, v)
	local d = WF.S(s)
	local dev = ctx and ctx.dev
	if a == "send" then
		local amt = math.floor(tonumber(v) or 0)
		if amt ~= amt or amt >= math.huge then
			amt = 0
		end
		if not (amt >= C.min) then
			return false, "Minimum donation is " .. money(C.min)
		end
		if (s.cash or 0) < amt then
			return false, "Not enough cash"
		end
		local o
		if x == "w" then
			local w = findActive(s, tonumber(y))
			if not w then
				return false, "Pick an active war"
			end
			local sd = z == "b" and "b" or "a"
			o = { k = "w", w = w.id, s = sd, amt = amt, to = w[sd], vs = w[sd == "a" and "b" or "a"] }
		elseif x == "e" then
			if not isC(y) or not isC(z) or y == z then
				return false, "Pick two different countries"
			end
			if WF.AtWar(s, y, z) then
				return false, ("%s and %s are already at war: fund the war instead"):format(y, z)
			end
			o = { k = "e", to = y, vs = z, amt = amt }
		else
			return false, "Unknown action"
		end
		-- web wpoTarget / wpoSend: funding for a country another player governs becomes a backer offer in their inbox (Commons.lua)
		if WF.Wpo then
			local okW, r1, r2 = pcall(WF.Wpo, s, o, amt, ctx and ctx.now or os.time())
			if okW and r1 ~= nil then
				if r1 then
					table.insert(d.mine, 1, { t = os.time(), k = o.k, to = o.to, vs = o.vs, amt = amt, st = "offered" })
					while #d.mine > C.mine do
						table.remove(d.mine)
					end
				end
				return r1, r2
			end
		end
		local log = {}
		if not WF.Apply(s, o, false, false, log) then
			return false, "That target is no longer available"
		end
		s.cash -= amt
		record(d, o, amt)
		if WF.Push and o.to and o.vs then
			WF.Push(s, o, os.time()) -- web wfPush: the shared war-funding board (Commons.lua)
		end
		return true, ("Sent %s anonymously to %s"):format(money(amt), o.to)
	elseif a == "tens" then
		if type(x) ~= "string" then
			return false, "Unknown action"
		end
		local p1, p2 = WF.Split(x)
		if not isC(p1) or not isC(p2) or WF.Pair(p1, p2) ~= x then
			return false, "Unknown action"
		end
		local T = d.tens[x]
		if not T then
			return false, "That tension has cooled down"
		end
		local c = WF.TensAmt(s, p1, p2)
		if (s.cash or 0) < c then
			return false, "Need " .. money(c)
		end
		s.cash -= c
		if y == "tarms" then
			local f = T.f or {}
			local to = (f[p1] or 0) >= (f[p2] or 0) and p1 or p2
			local vs = to == p1 and p2 or p1
			if not dev and math.random() < 0.12 * lawRisk(s) then
				local fn = c * 3
				s.cash -= fn
				return false, "Caught! Fined " .. money(fn)
			end
			if not WF.Apply(s, { k = "e", to = to, vs = vs, amt = c }) then
				-- a leftover meter for a pair now at war (or otherwise refused): no arms sold, the cost back (Roblox only: web pays anyway)
				s.cash += c
				if WF.AtWar(s, to, vs) then
					return false, ("%s and %s are already at war: no arms deal"):format(to, vs)
				elseif round(c) < C.min then
					return false, "Minimum arms deal is " .. money(C.min)
				end
				return false, ("No arms deal between %s and %s"):format(to, vs)
			end
			s.cash += round(c * 1.6)
			return true, ("Arms sold: +%s profit · tension up"):format(money(round(c * 0.6)))
		end
		WF.Apply(s, { k = "p", to = p1, vs = p2, amt = c })
		return true, "Talks funded: tension goes down"
	elseif a == "tx" then
		local m = tonumber(x)
		s.tensX = table.find(C.tensx, m) and m or 1
		return true, nil
	elseif a == "offer" then
		local off = WF.Off(s)
		local i
		for j, o in ipairs(off) do
			if o.id == tostring(x) then
				i = j
			end
		end
		if not i then
			return false, "That offer has expired"
		end
		local o = table.remove(off, i)
		local function story(yes) -- web stOfferDone
			local lg = {}
			pcall(function()
				require(script.Parent:WaitForChild("Bazaar")).StOfferDone(s, o, yes, lg)
			end)
			return #lg > 0 and (" · " .. table.concat(lg, " · ")) or ""
		end
		if y ~= true then
			return true, ("Declined %s's money"):format(o.fr) .. story(false)
		end
		if o.k == "w" and not findActive(s, o.w) then
			return false, "That war is over"
		end
		if o.k == "e" and WF.AtWar(s, o.to, o.vs) then
			return false, ("%s is already at war with %s"):format(o.to, o.vs)
		end
		s.cash = (s.cash or 0) + o.amt
		s.earned = (s.earned or 0) + o.amt -- money in, like any other income
		WF.Apply(s, o)
		if WF.Push and o.to and o.vs then
			WF.Push(s, o, os.time())
		end
		return true, ("%s received from %s"):format(money(o.amt), o.fr) .. story(true)
	end
	return false, "Unknown action"
end
return WF
