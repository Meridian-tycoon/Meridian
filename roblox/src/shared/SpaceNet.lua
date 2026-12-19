-- Shared space world across every Roblox server (wave 10). Web systems (index.html):
--   Moon PvP: colonies/{p}_{s} docs shared by all players, colWhy/colArrive assault rules (stronger than the defence takes the site with
--   its level and upgrades; repelled halves the defender's garrison), cmission public flight records and colAlerts / colAlertChk
--   (the defender's "Incoming assault" warning), colNews (a base fell / was founded).
--   Shared Mars base list: marsb/{uid} {uid, name, c, b} (mbPub / mbListen): everyone sees the other players' Mars bases.
-- Stores (all pcall'd, throttled, backoff 5/15/60/300 s; Studio without API access: the solo Moon rules in Shared/Colony.lua stay):
--   DataStore "meridia_space_v1" key "moon" = {s = {["<site>"] = {c, u, n, lv, def, g = {armored, drones}, up, d, hv, hm, m, t}},
--     as = {{id, c, u, n, site, eta, atk}}}: the Moon registry. Read every 60 s per server (mirrored to attribute MOONR / MOONA); each
--     player's server makes at most ONE UpdateAsync a minute on it, and only when it has something to do: settle its own founding /
--     assault landings (m.res), publish its own sites' defence/level/garrison, post its assault flights for the defender's warning.
--     The transform only ever changes an entry that is the writer's own, a free site it claims, or the entry it attacks.
--   MemoryStore sorted map "meridia_marsb_v1" key "<UserId>" = {u, n, c, k = {kind = count}, nb, at} (TTL 30 days), written when the
--     base changes (at most every 2 min) or once a day, read every 120 s (200 entries) and mirrored to attribute MARSB.
-- Save safety: no other player's save is ever written. A defender's server applies what the registry says about its own sites:
--   a site now held by someone else is removed from its save; a repelled assault (hv counter above x.hv) halves its garrison once.
--   An assault or founding is applied exactly once: the registry entry records the mission id (m / hm), so a retried transform after
--   a lost answer sees its own earlier write and reports the same outcome instead of attacking twice.
local Shared = script.Parent
local function req(n)
	return require(Shared:WaitForChild(n))
end
local N = { BACK = { 5, 15, 60, 300 }, PUB = 600, ASKEEP = 3600, ASMAX = 30, MBGAP = 120, MBDAY = 86400, MBTTL = 30 * 86400 }
local function whole(v)
	v = tonumber(v)
	if not v or v ~= v or v == math.huge or v == -math.huge then
		return 0
	end
	return math.floor(v)
end
local function clean(x, n)
	return (tostring(x or ""):gsub("[%c<>&\"]", "")):sub(1, n or 40)
end

-- ===== Moon registry (pure, stub-tested) =====
function N.Norm(old)
	local d = type(old) == "table" and old or {}
	d.s = type(d.s) == "table" and d.s or {}
	d.as = type(d.as) == "table" and d.as or {}
	return d
end
-- defence as the registry shows it: full strength, halved when the colony has run out of supplies (web colDef)
function N.Def(x, now)
	local CO = req("Colony")
	return math.floor(CO.DefFull(x) * (CO.Sup(x, now) > 0 and 1 or 0.5) + 0.5)
end
local function entryOf(x, uid, name, now, dev)
	local up = {}
	for k, v in pairs(x.up or {}) do
		up[k] = whole(v)
	end
	return { c = clean(x.c), u = uid, n = clean(name, 20), lv = whole(x.lv), def = N.Def(x, now), g = { armored = whole(x.gar.armored), drones = whole(x.gar.drones) }, up = up, d = dev and 1 or nil, hv = whole(x.hv), t = now }
end
N.entryOf = entryOf
-- settle one landed founding / assault mission m (of player uid) against the registry doc d (mutated). Returns res.
function N.Settle(d, m, uid, name, now, dev)
	local CO = req("Colony")
	local k = tostring(m.site)
	local e = d.s[k]
	if type(e) == "table" and e.u == uid and e.m == m.id then
		return { k = "ok", lv = e.lv, up = e.up, was = e.was, d = e.wd } -- my own earlier write (lost answer)
	end
	if type(e) == "table" and e.hm == uid .. ":" .. tostring(m.id) then
		return { k = "lost", by = e.c, d = e.hd, pvp = true } -- my earlier repelled assault (lost answer): don't hit twice
	end
	if m.t == "found" then
		if type(e) == "table" then
			return { k = "held", by = e.c }
		end
		local c = CO.AiAt(m.site)
		if c and m.eta >= c.at then
			return { k = "held", by = c.a }
		end
		local x = { c = m.c, lv = 1, gar = { armored = 0, drones = 0 }, up = {}, sup = CO.C.sup0, supAt = now }
		local ne = entryOf(x, uid, name, now, dev)
		ne.m = m.id
		d.s[k] = ne
		return { k = "ok", lv = 1 }
	end
	-- assault
	if type(e) ~= "table" then
		local c = CO.AiAt(m.site)
		if not c or now < c.at then
			return { k = "empty" }
		end
		local lv = math.min(CO.C.ai.lvMax, 1 + (now - c.at) // (CO.C.ai.lvDays * 3600))
		local def = CO.C.ai.defLv * lv + CO.C.ai.def0
		if m.atk > def then
			local x = { c = m.c, lv = lv, gar = { armored = m.u == "armored" and m.n or 0, drones = m.u == "drones" and m.n or 0 }, up = {}, sup = CO.C.sup0, supAt = now }
			local ne = entryOf(x, uid, name, now, dev)
			ne.m, ne.was, ne.wd = m.id, c.a, def
			d.s[k] = ne
			return { k = "ok", lv = lv, was = c.a, d = def }
		end
		return { k = "lost", by = c.a, d = def }
	end
	if e.u == uid then
		return { k = "ok", lv = e.lv, up = e.up, was = e.c, d = 0 }
	end
	if e.d then
		return { k = "lost", by = e.c, d = whole(e.def) }
	end
	local def = whole(e.def)
	if m.atk > def then
		local x = { c = m.c, lv = math.max(1, whole(e.lv)), gar = { armored = m.u == "armored" and m.n or 0, drones = m.u == "drones" and m.n or 0 }, up = e.up or {}, sup = CO.C.sup0, supAt = now }
		local ne = entryOf(x, uid, name, now, dev)
		ne.m, ne.was, ne.wd = m.id, e.c, def
		d.s[k] = ne
		return { k = "ok", lv = ne.lv, up = ne.up, was = e.c, d = def }
	end
	-- repelled: the defender's garrison is halved (its own server applies it to its save from hv)
	local g = type(e.g) == "table" and e.g or {}
	e.g = { armored = math.floor(whole(g.armored) / 2), drones = math.floor(whole(g.drones) / 2) }
	e.hv, e.hm, e.hd = whole(e.hv) + 1, uid .. ":" .. tostring(m.id), def
	return { k = "lost", by = e.c, d = def, pvp = true }
end
-- the defender's side: apply what the registry says about my own colonies. Returns true if s changed.
function N.Apply(s, R, uid, now, log)
	local CO = req("Colony")
	local c0 = type(s.col) == "table" and s.col or nil
	if not c0 or type(R) ~= "table" then
		return false
	end
	local ch = false
	for i = #c0.list, 1, -1 do
		local x = c0.list[i]
		local e = R[tostring(x.s)]
		local site = CO.SITES[x.s] and CO.SITES[x.s][1] or "?"
		if type(e) == "table" and e.u ~= uid then
			table.remove(c0.list, i)
			ch = true
			table.insert(log, ("⚔ Your Moon base at %s fell to %s"):format(site, tostring(e.c)))
		elseif type(e) == "table" and whole(e.hv) > whole(x.hv) then
			x.gar.armored, x.gar.drones = math.floor(x.gar.armored / 2), math.floor(x.gar.drones / 2)
			x.hv = whole(e.hv)
			ch = true
			table.insert(log, ("💥 An assault on your Moon base at %s was repelled. Your garrison was halved"):format(site))
		end
	end
	return ch
end
-- one player's transform on the doc: settle due missions, publish my sites, post my assault flights. Returns outcomes {[m.id] = res}.
function N.Pass(d, s, uid, name, now, dev)
	local CO = req("Colony")
	local c0 = type(s.col) == "table" and s.col or { ms = {}, list = {} }
	local out = {}
	for _, m in ipairs(c0.ms or {}) do
		if not m.ret and (m.t == "found" or m.t == "assault") and m.res == nil and m.eta <= now then
			out[m.id] = N.Settle(d, m, uid, name, now, dev)
		end
	end
	for _, x in ipairs(c0.list or {}) do
		local k = tostring(x.s)
		local e = d.s[k]
		-- (a repelled assault my server has not applied yet: leave the halved entry until N.Apply has halved my garrison)
		if e == nil or (type(e) == "table" and e.u == uid and whole(e.hv) <= whole(x.hv)) then
			local ne = entryOf(x, uid, name, now, dev)
			if type(e) == "table" then
				ne.m, ne.hm, ne.was, ne.wd, ne.hd = e.m, e.hm, e.was, e.wd, e.hd
				ne.hv = math.max(whole(e.hv), whole(x.hv))
			end
			d.s[k] = ne
		end
	end
	-- public assault flights (web cmission) and pruning
	for i = #d.as, 1, -1 do
		local a = d.as[i]
		if type(a) ~= "table" or whole(a.eta) < now - N.ASKEEP then
			table.remove(d.as, i)
		end
	end
	for _, m in ipairs(c0.ms or {}) do
		if not m.ret and m.t == "assault" and not m.pub and m.eta > now then
			local have = false
			for _, a in ipairs(d.as) do
				if a.id == uid .. ":" .. tostring(m.id) then
					have = true
				end
			end
			if not have then
				table.insert(d.as, { id = uid .. ":" .. tostring(m.id), c = clean(m.c), u = uid, n = clean(name, 20), site = m.site, eta = m.eta, atk = whole(m.atk) })
			end
		end
	end
	while #d.as > N.ASMAX do
		table.remove(d.as, 1)
	end
	return out
end
-- what my server would write (nil = nothing to do): due missions, unpublished assaults, or my sites differ from the cached doc
function N.Sig(s, uid, now)
	local c0 = type(s.col) == "table" and s.col or nil
	if not c0 then
		return ""
	end
	local t = {}
	for _, x in ipairs(c0.list or {}) do
		table.insert(t, ("%d:%d:%d:%d:%d"):format(x.s, whole(x.lv), N.Def(x, now), whole(x.gar.armored), whole(x.gar.drones)))
	end
	table.sort(t)
	return table.concat(t, ",")
end
function N.Due(s, now)
	local c0 = type(s.col) == "table" and s.col or nil
	for _, m in ipairs(c0 and c0.ms or {}) do
		if not m.ret and ((m.t == "found" or m.t == "assault") and m.res == nil and m.eta <= now or m.t == "assault" and not m.pub and m.eta > now) then
			return true
		end
	end
	return false
end
-- defender warnings (web colAlerts / colAlertChk): new flights at my sites, once per flight (s.col.aseen)
function N.Alerts(s, R, as, uid, now, log)
	local CO = req("Colony")
	local c0 = type(s.col) == "table" and s.col or nil
	if not c0 or type(as) ~= "table" then
		return
	end
	c0.aseen = type(c0.aseen) == "table" and c0.aseen or {}
	for _, a in ipairs(as) do
		local e = type(a) == "table" and R and R[tostring(a.site)]
		if e and e.u == uid and a.u ~= uid and whole(a.eta) > now - 60 and not table.find(c0.aseen, a.id) then
			table.insert(c0.aseen, 1, a.id)
			while #c0.aseen > 60 do
				table.remove(c0.aseen)
			end
			local site = CO.SITES[whole(a.site)]
			table.insert(log, ("🚨 %s launched an assault on your Moon base at %s (strength %d): lands in %d min"):format(clean(a.c), site and site[1] or "?", whole(a.atk), math.max(0, math.ceil((whole(a.eta) - now) / 60))))
		end
	end
end

-- ===== Mars list (pure) =====
function N.MarsRec(s, uid, name)
	local m = s.mb
	if type(m) ~= "table" or type(m.b) ~= "table" or (#m.b == 0 and not m.crew) then
		return nil
	end
	local k = {}
	for _, b in ipairs(m.b) do
		if type(b) == "table" and type(b.k) == "string" then
			k[b.k] = (k[b.k] or 0) + 1
		end
	end
	local g = s.pol and (s.pol.r or -1) >= 1 and s.pol.c or nil
	return { u = uid, n = clean(name, 20), c = g and clean(g) or ("🏢 " .. clean(name, 30)), k = k, nb = #m.b }
end
function N.MarsSig(r)
	if not r then
		return ""
	end
	local t = {}
	for k, v in pairs(r.k) do
		table.insert(t, k .. v)
	end
	table.sort(t)
	return r.c .. "|" .. table.concat(t, ",")
end

-- ===== server =====
function N.Install(deps)
	local RS = game:GetService("ReplicatedStorage")
	local Http = game:GetService("HttpService")
	local Players = game:GetService("Players")
	local CO = req("Colony")
	local st = {}
	pcall(function()
		st.ds = game:GetService("DataStoreService"):GetDataStore("meridia_space_v1")
	end)
	pcall(function()
		st.mb = game:GetService("MemoryStoreService"):GetSortedMap("meridia_marsb_v1")
	end)
	local back = {}
	local function okNow(k)
		return not back[k] or os.clock() >= back[k].till
	end
	local function fail(k)
		local n = back[k] and back[k].n + 1 or 1
		back[k] = { n = n, till = os.clock() + N.BACK[math.min(n, #N.BACK)] }
	end
	local function good(k)
		back[k] = nil
	end
	local function set(a, v)
		pcall(function()
			RS:SetAttribute(a, Http:JSONEncode(v))
		end)
	end
	CO.UidOf = function(s)
		return deps.uidOf and deps.uidOf(s) or nil
	end
	local doc
	local function mirror(d)
		doc = d
		CO.Reg = d.s
		CO.Live = true
		set("MOONR", d.s)
		set("MOONA", d.as)
	end
	local function read()
		if not st.ds or not okNow("moon") then
			return
		end
		local ok, v = pcall(function()
			local o = Instance.new("DataStoreGetOptions")
			o.UseCache = false
			return st.ds:GetAsync("moon", o)
		end)
		if not ok then
			return fail("moon")
		end
		good("moon")
		mirror(N.Norm(v))
	end
	local sigAt, sig = {}, {}
	local function perPlayer(p, s, now)
		if not doc or type(s.col) ~= "table" then
			return
		end
		local uid = p.UserId
		local log = {}
		local changed = N.Apply(s, doc.s, uid, now, log)
		N.Alerts(s, doc.s, doc.as, uid, now, log)
		local sg = N.Sig(s, uid, now)
		local due = N.Due(s, now)
		local stale = sg ~= sig[uid] or os.clock() - (sigAt[uid] or -1e9) >= N.PUB
		if (due or stale) and okNow("w" .. uid) and os.clock() - (sigAt[uid] or -1e9) >= 60 then
			local out, nd
			local ok = pcall(function()
				st.ds:UpdateAsync("moon", function(old)
					nd = N.Norm(old)
					out = N.Pass(nd, s, uid, p.Name, os.time(), deps.dev(p))
					return nd
				end)
			end)
			sigAt[uid] = os.clock()
			if ok and nd then
				good("w" .. uid)
				sig[uid] = sg
				mirror(nd)
				if deps.states[p] == s then
					for _, m in ipairs(s.col.ms or {}) do
						if out[m.id] then
							m.res = out[m.id]
							changed = true
						end
						if not m.ret and m.t == "assault" and m.eta > now then
							m.pub = true
						end
					end
				end
			else
				fail("w" .. uid) -- lost answer: the next pass re-runs the transform, which recognises its own earlier write
			end
		end
		if #log > 0 or changed then
			deps.report(p, s, log)
		end
	end
	-- Mars list
	local mbAt, mbSig = {}, {}
	local function marsPlayer(p, s)
		if not st.mb then
			return
		end
		local r = N.MarsRec(s, p.UserId, p.Name)
		if not r then
			return
		end
		local sg = N.MarsSig(r)
		local uid = p.UserId
		local since = os.clock() - (mbAt[uid] or -1e9)
		if (sg ~= mbSig[uid] and since >= N.MBGAP) or since >= N.MBDAY then
			r.at = os.time()
			local ok = pcall(function()
				st.mb:SetAsync(tostring(uid), r, N.MBTTL)
			end)
			mbAt[uid] = os.clock()
			if ok then
				mbSig[uid] = sg
			end
		end
	end
	local function readMars()
		if not st.mb or not okNow("mb") then
			return
		end
		local ok, items = pcall(function()
			return st.mb:GetRangeAsync(Enum.SortDirection.Ascending, 200)
		end)
		if not ok then
			return fail("mb")
		end
		good("mb")
		local list = {}
		for _, it in ipairs(items or {}) do
			local v = it.value
			if type(v) == "table" and whole(v.u) > 0 and type(v.k) == "table" then
				local k = {}
				for kk, n in pairs(v.k) do
					if req("Mars").K[kk] then
						k[kk] = whole(n)
					end
				end
				table.insert(list, { u = whole(v.u), n = clean(v.n, 20), c = clean(v.c), k = k, nb = whole(v.nb), at = whole(v.at) })
			end
		end
		table.sort(list, function(a, b)
			return a.nb > b.nb
		end)
		set("MARSB", list)
	end
	Players.PlayerRemoving:Connect(function(p)
		sigAt[p.UserId], sig[p.UserId], mbAt[p.UserId], mbSig[p.UserId] = nil, nil, nil, nil
	end)
	task.spawn(function()
		local tM = -1e9
		while true do
			pcall(read)
			if os.clock() - tM >= 120 then
				tM = os.clock()
				pcall(readMars)
			end
			local now = os.time()
			for _, p in ipairs(Players:GetPlayers()) do
				local s = deps.states[p]
				if s and (deps.joinOk == nil or deps.joinOk(p)) then
					local ok, err = pcall(perPlayer, p, s, now)
					if not ok then
						warn("SpaceNet:", err)
					end
					pcall(marsPlayer, p, s)
				end
			end
			task.wait(60)
		end
	end)
end

-- ===== phone app: Space Net (other players' Moon bases, incoming assaults, other Mars bases) =====
N.KEY = "spn"
N.APP = { "spacenet", "Space Net", "1e3a8a", "🛰" }
function N.Act()
	return false, "Unknown action"
end
local function attr(a)
	local ok, v = pcall(function()
		return game:GetService("HttpService"):JSONDecode(game:GetService("ReplicatedStorage"):GetAttribute(a) or "null")
	end)
	return ok and v or nil
end
function N.UI(body, kit)
	local CO = req("Colony")
	local T = kit.T
	local n = 0
	local function txt(t, col, size, font)
		n += 1
		return kit.text(body, t, size or 12, col or T.muted, font or kit.SANS, n)
	end
	local me = game:GetService("Players").LocalPlayer
	txt("🛰 Space Net", T.ink, 15, kit.BOLD)
	local R = attr("MOONR")
	if type(R) ~= "table" then
		txt("The shared space world is offline in this server (Studio or no DataStore access). Your own colonies still run.")
		return
	end
	n += 1
	kit.section(body, "🌙 Moon bases (every server)", n)
	for i, site in ipairs(CO.SITES) do
		local e = R[tostring(i)]
		if type(e) == "table" then
			local mine = me and e.u == me.UserId
			txt(("%s · %s%s · level %d · defence %d"):format(site[1], mine and "You" or clean(e.c), mine and "" or (" (" .. clean(e.n, 20) .. ")"), whole(e.lv), whole(e.def)), mine and T.good or T.ink)
		else
			local ai = CO.AiAt(i)
			txt(("%s · %s"):format(site[1], (ai and os.time() >= ai.at) and ("held by " .. ai.a) or "free"))
		end
	end
	local as = attr("MOONA")
	local now = os.time()
	local any = false
	for _, a in ipairs(type(as) == "table" and as or {}) do
		local e = type(a) == "table" and R[tostring(a.site)]
		if e and me and e.u == me.UserId and a.u ~= me.UserId and whole(a.eta) > now then
			if not any then
				n += 1
				kit.section(body, "🚨 Incoming assaults", n)
				any = true
			end
			local site = CO.SITES[whole(a.site)]
			txt(("%s → %s · strength %d · lands in %d min"):format(clean(a.c), site and site[1] or "?", whole(a.atk), math.max(0, math.ceil((whole(a.eta) - now) / 60))), T.bad)
		end
	end
	txt("Assaults on another player's base need a war with its country (Army / Diplomacy). An assault stronger than the defence takes the base with its level and upgrades; a repelled one halves the defenders' garrison.")
	n += 1
	kit.section(body, "🔴 Mars bases (every server)", n)
	local mb = attr("MARSB")
	if type(mb) ~= "table" or #mb == 0 then
		txt("No player bases on Mars yet.")
	end
	local Mars = req("Mars")
	for i, r in ipairs(type(mb) == "table" and mb or {}) do
		if i > 40 then
			break
		end
		local parts = {}
		for _, k in ipairs(Mars.ORDER) do
			if r.k and whole(r.k[k]) > 0 then
				table.insert(parts, Mars.K[k][2] .. whole(r.k[k]))
			end
		end
		txt(("%s · %s · %d buildings %s"):format(clean(r.c), me and r.u == me.UserId and "You" or clean(r.n, 20), whole(r.nb), table.concat(parts, " ")), me and r.u == me.UserId and T.good or T.ink)
	end
end
return N
