-- Shared space world across every Roblox server (wave 10). Web systems (index.html):
--   Moon PvP: colonies/{p}_{s} docs shared by all players, colWhy/colArrive assault rules (stronger than the defence takes the site with
--   its level and upgrades; repelled halves the defender's garrison), cmission public flight records and colAlerts / colAlertChk
--   (the defender's "Incoming assault" warning), colNews (a base fell / was founded).
--   Shared Mars base list: marsb/{uid} {uid, name, c, b} (mbPub / mbListen): everyone sees the other players' Mars bases.
-- Stores (all pcall'd, throttled, backoff 5/15/60/300 s; Studio without API access: the solo Moon rules in Shared/Colony.lua stay):
--   DataStore "meridia_space_v1", the Moon registry sharded per site: key "moon_<site>" = {e = {c, u, n, lv, def, g = {armored, drones},
--     up, d, hv, hm, hms, m, t}, as = {{id, c, u, n, site, eta, atk}}} and the index "moon_idx" = {v = 1, s = {"<site>", ...}} (written
--     only when a site gets its first shard). The legacy single key "moon" is read once (no index yet) and split into empty shards.
--     Read every 60 s per server (index + listed shards, <= 13 GetAsync; mirrored to attributes MOONR / MOONA); each player's server
--     writes at most once a minute, one UpdateAsync per touched shard (max N.SITEW), only when it has something to do: settle its own
--     founding / assault landings (m.res), publish its own sites' defence/level/garrison, post its assault flights for the warning.
--     The transform only ever changes an entry that is the writer's own, a free site it claims, or the entry it attacks.
--   MemoryStore sorted map "meridia_marsb_v1" key "<UserId>" = {u, n, c, k = {kind = count}, nb, at} (TTL 30 days), written when the
--     base changes (at most every 2 min) or once a day, read every 120 s (200 entries); counts mirrored to attribute MARSB, a capped positions copy to MARSP (N.MarsPack).
-- Save safety: no other player's save is ever written. A defender's server applies what the registry says about its own sites:
--   a site now held by someone else is removed from its save; a repelled assault (hv counter above x.hv) halves its garrison once.
--   An assault or founding is applied exactly once: the registry entry records the mission id (m / hm), so a retried transform after
--   a lost answer sees its own earlier write and reports the same outcome instead of attacking twice.
local Shared = script.Parent
local function req(n)
	return require(Shared:WaitForChild(n))
end
local N = { BACK = { 5, 15, 60, 300 }, PUB = 600, ASKEEP = 3600, ASMAX = 30, HMMAX = 20, SITEW = 4, MBGAP = 120, MBPOS = 60, MBCLI = 1500, MBDAY = 86400, MBTTL = 30 * 86400 }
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
	local hid = uid .. ":" .. tostring(m.id)
	if type(e) == "table" and (e.hm == hid or (type(e.hms) == "table" and table.find(e.hms, hid))) then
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
	-- re-check at landing (web colWhy at launch + colArrive): the holder must still be a country my government was at war with
	-- when the force launched (m.wl, server-computed in CO.Send), never my own country, never a dev account (colImm).
	-- Otherwise the landing fails like a claimed site: no fight, the ship heads home (web rules: no refund of the force).
	if e.d then
		return { k = "held", by = e.c, why = "dev" }
	end
	if e.c == m.c then
		return { k = "held", by = e.c, why = "own" }
	end
	if type(m.wl) == "table" and not table.find(m.wl, e.c) then
		return { k = "held", by = e.c, why = "peace" }
	end
	local def = whole(e.def)
	if m.atk > def then
		local x = { c = m.c, lv = math.max(1, whole(e.lv)), gar = { armored = m.u == "armored" and m.n or 0, drones = m.u == "drones" and m.n or 0 }, up = e.up or {}, sup = CO.C.sup0, supAt = now }
		local ne = entryOf(x, uid, name, now, dev)
		ne.m, ne.was, ne.wd, ne.hms = m.id, e.c, def, e.hms
		d.s[k] = ne
		return { k = "ok", lv = ne.lv, up = ne.up, was = e.c, d = def }
	end
	-- repelled: the defender's garrison is halved (its own server applies it to its save from hv)
	local g = type(e.g) == "table" and e.g or {}
	e.g = { armored = math.floor(whole(g.armored) / 2), drones = math.floor(whole(g.drones) / 2) }
	e.hv, e.hm, e.hd = whole(e.hv) + 1, hid, def
	-- every repelled assault is remembered by mission id (capped), so a late retry of any of them never hits twice
	e.hms = type(e.hms) == "table" and e.hms or {}
	table.insert(e.hms, hid)
	while #e.hms > N.HMMAX do
		table.remove(e.hms, 1)
	end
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
-- only = site key: touch only that site (one shard of the sharded registry); nil = every site.
function N.Pass(d, s, uid, name, now, dev, only)
	local c0 = type(s.col) == "table" and s.col or { ms = {}, list = {} }
	local out = {}
	local function mine(site)
		return only == nil or tostring(site) == only
	end
	for _, m in ipairs(c0.ms or {}) do
		if mine(m.site) and not m.ret and (m.t == "found" or m.t == "assault") and m.res == nil and m.eta <= now then
			out[m.id] = N.Settle(d, m, uid, name, now, dev)
		end
	end
	for _, x in ipairs(c0.list or {}) do
		local k = tostring(x.s)
		local e = d.s[k]
		if not mine(x.s) then
			e = false
		end
		-- (a repelled assault my server has not applied yet: leave the halved entry until N.Apply has halved my garrison)
		if e == nil or (type(e) == "table" and e.u == uid and whole(e.hv) <= whole(x.hv)) then
			local ne = entryOf(x, uid, name, now, dev)
			if type(e) == "table" then
				ne.m, ne.hm, ne.hms, ne.was, ne.wd, ne.hd = e.m, e.hm, e.hms, e.was, e.wd, e.hd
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
		if mine(m.site) and not m.ret and m.t == "assault" and not m.pub and m.eta > now then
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
-- per-site signature of my own colony x (what its registry entry shows)
function N.SiteSig(x, now)
	return ("%d:%d:%d:%d"):format(whole(x.lv), N.Def(x, now), whole(x.gar.armored), whole(x.gar.drones))
end
-- the shards my server must write for this player: sites of due landings and unpublished assault flights, and my own sites whose
-- entry changed since the last write (last[k]) or all of them when force (the PUB refresh). Returns a sorted list of site keys.
function N.Todo(s, now, last, force)
	local c0 = type(s.col) == "table" and s.col or nil
	local set, out = {}, {}
	for _, m in ipairs(c0 and c0.ms or {}) do
		if not m.ret and ((m.t == "found" or m.t == "assault") and m.res == nil and m.eta <= now or m.t == "assault" and not m.pub and m.eta > now) then
			set[tostring(m.site)] = true
		end
	end
	for _, x in ipairs(c0 and c0.list or {}) do
		local k = tostring(x.s)
		if force or not last or last[k] ~= N.SiteSig(x, now) then
			set[k] = true
		end
	end
	for k in pairs(set) do
		table.insert(out, k)
	end
	table.sort(out, function(a, b)
		return (tonumber(a) or 0) < (tonumber(b) or 0)
	end)
	return out
end
-- one shard "moon_<k>" = {e = entry or nil, as = {flights at site k}} <-> the whole-doc view N.Pass / N.Apply / N.Alerts use
function N.ShardPass(old, k, s, uid, name, now, dev)
	local sh = type(old) == "table" and old or {}
	local d = { s = { [k] = type(sh.e) == "table" and sh.e or nil }, as = type(sh.as) == "table" and sh.as or {} }
	local out = N.Pass(d, s, uid, name, now, dev, k)
	return { e = d.s[k], as = d.as }, out
end
-- merge one shard into the cached whole doc
function N.Merge(doc, k, sh)
	doc.s[k] = type(sh) == "table" and type(sh.e) == "table" and sh.e or nil
	for i = #doc.as, 1, -1 do
		if type(doc.as[i]) ~= "table" or tostring(doc.as[i].site) == k then
			table.remove(doc.as, i)
		end
	end
	for _, a in ipairs(type(sh) == "table" and type(sh.as) == "table" and sh.as or {}) do
		table.insert(doc.as, a)
	end
end
-- split the legacy single "moon" doc into shards (migration, read once)
function N.Split(old)
	local d = N.Norm(old)
	local sh = {}
	for k, e in pairs(d.s) do
		if type(e) == "table" then
			sh[tostring(k)] = { e = e, as = {} }
		end
	end
	for _, a in ipairs(d.as) do
		if type(a) == "table" then
			local k = tostring(a.site)
			sh[k] = sh[k] or { as = {} }
			table.insert(sh[k].as, a)
		end
	end
	return sh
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
	local k, p = {}, {}
	for _, b in ipairs(m.b) do
		if type(b) == "table" and type(b.k) == "string" then
			k[b.k] = (k[b.k] or 0) + 1
			-- web mbPub b: ["k|lng|lat"] so other players see each building on the Mars globe (capped at N.MBPOS)
			if #p < N.MBPOS and tonumber(b.lng) and tonumber(b.lat) then
				table.insert(p, ("%s|%.2f|%.2f"):format(b.k, b.lng, b.lat))
			end
		end
	end
	local g = s.pol and (s.pol.r or -1) >= 1 and s.pol.c or nil
	return { u = uid, n = clean(name, 20), c = g and clean(g) or ("🏢 " .. clean(name, 30)), k = k, nb = #m.b, p = p }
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
	return r.c .. "|" .. table.concat(t, ",") .. "|" .. #(r.p or {})
end

-- shared record positions (untrusted: other servers wrote them): {k, lng, lat} with a known kind, finite, in range
function N.MarsPos(p)
	local out = {}
	local Mars = req("Mars")
	for _, q in ipairs(type(p) == "table" and p or {}) do
		if #out >= N.MBPOS then
			break
		end
		if type(q) == "string" then
			local k, a, b = q:match("^(%a+)|(-?[%d%.]+)|(-?[%d%.]+)$")
			a, b = tonumber(a), tonumber(b)
			if k and (Mars.K[k] or k == "ics") and a and b and math.abs(a) <= 180 and math.abs(b) <= 90 then
				table.insert(out, { k = k, lng = a, lat = b })
			end
		end
	end
	return out
end

-- clients get a compact capped copy of the positions (attribute MARSP), the full list stays on the server for Mars.Others.
-- One line per base "u<TAB>c<TAB>n<TAB>k|lng|lat;k|lng|lat", at most N.MBCLI positions in all, shared fairly between bases
-- (each gets an equal quota first, leftovers go to the biggest bases). Your own buildings come from your own save.
function N.MarsPack(list, cap)
	cap = cap or N.MBCLI
	local n = #list
	local q = n > 0 and math.max(1, cap // n) or 0
	local take, used = {}, 0
	for i, r in ipairs(list) do
		take[i] = math.min(#(r.p or {}), q, cap - used)
		used += take[i]
	end
	for i, r in ipairs(list) do
		local more = math.min(#(r.p or {}) - take[i], cap - used)
		if more > 0 then
			take[i] += more
			used += more
		end
	end
	local out = {}
	local function z(x)
		return (tostring(x or ""):gsub("[%c;|]", ""))
	end
	for i, r in ipairs(list) do
		if take[i] > 0 then
			local ps = {}
			for j = 1, take[i] do
				local q2 = r.p[j]
				table.insert(ps, q2.k .. "|" .. q2.lng .. "|" .. q2.lat)
			end
			table.insert(out, whole(r.u) .. "\t" .. z(r.c) .. "\t" .. z(r.n) .. "\t" .. table.concat(ps, ";"))
		end
	end
	return table.concat(out, "\n")
end
function N.MarsUnpack(str)
	local out = {}
	for line in tostring(str or ""):gmatch("[^\n]+") do
		local u, c, n, ps = line:match("^(%d+)\t([^\t]*)\t([^\t]*)\t(.*)$")
		if u then
			local p = {}
			for q in ps:gmatch("[^;]+") do
				table.insert(p, q)
			end
			table.insert(out, { u = tonumber(u), c = c, n = n, p = N.MarsPos(p) })
		end
	end
	return out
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
	-- the shared registry is expected: founding / assault landings wait for its first read (CO.Live), no grant paid before it
	CO.Net = st.ds ~= nil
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
	-- registry reads: the index "moon_idx" = {v = 1, s = {"<site>", ...}} (sites that have ever had a shard), then those shards.
	-- At most 1 + #SITES (13) GetAsync a minute per server, well inside 60 + 10 x players.
	local reads, idxSeen = 0, nil
	local function get(key)
		local o = Instance.new("DataStoreGetOptions")
		o.UseCache = false
		return st.ds:GetAsync(key, o)
	end
	local function addIdx(keys)
		pcall(function()
			st.ds:UpdateAsync("moon_idx", function(old)
				local ix = type(old) == "table" and old or { v = 1 }
				ix.s = type(ix.s) == "table" and ix.s or {}
				local ch = false
				for _, k in ipairs(keys) do
					if not table.find(ix.s, k) then
						table.insert(ix.s, k)
						ch = true
					end
				end
				if not ch and type(old) == "table" then
					return nil -- nothing new: no write
				end
				return ix
			end)
		end)
	end
	-- one-time migration of the legacy single "moon" key: split it into shards (only into empty shards), then write the index
	local function migrate()
		local old = get("moon")
		local sh = N.Split(old)
		local keys = {}
		for k, v in pairs(sh) do
			st.ds:UpdateAsync("moon_" .. k, function(cur)
				if cur ~= nil then
					return nil -- already sharded (another server migrated, or new writes): keep it
				end
				return v
			end)
			table.insert(keys, k)
		end
		addIdx(keys)
		return keys
	end
	local function read()
		if not st.ds or not okNow("moon") then
			return
		end
		local ok, v = pcall(function()
			local ix = get("moon_idx")
			local keys = type(ix) == "table" and type(ix.s) == "table" and ix.s or nil
			if keys == nil then
				keys = migrate()
			end
			local d = N.Norm(nil)
			for _, k in ipairs(keys) do
				k = tostring(k)
				if tonumber(k) and CO.SITES[tonumber(k)] then
					N.Merge(d, k, get("moon_" .. k))
				end
			end
			idxSeen = {}
			for _, k in ipairs(keys) do
				idxSeen[tostring(k)] = true
			end
			return d
		end)
		if not ok then
			reads += 1
			if not CO.Live and reads >= 3 then
				CO.Net = false -- no registry reachable (Studio without API access): the solo Moon rules stay
			end
			return fail("moon")
		end
		reads = 0
		good("moon")
		mirror(v)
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
		sig[uid] = sig[uid] or {}
		local force = os.clock() - (sigAt[uid] or -1e9) >= N.PUB
		local todo = N.Todo(s, now, sig[uid], force)
		if #todo > 0 and okNow("w" .. uid) and os.clock() - (sigAt[uid] or -1e9) >= 60 then
			-- one UpdateAsync per touched site shard ("moon_<site>"): each key is written by its holder and that site's attackers only,
			-- far below the per-key write limit. At most N.SITEW shards per player per minute; the rest wait for the next pass.
			sigAt[uid] = os.clock()
			local newIdx = {}
			for i, k in ipairs(todo) do
				if i > N.SITEW then
					sigAt[uid] = os.clock() - 60 + 1 -- more to do: no extra wait beyond the next minute
					break
				end
				local out, nsh
				local ok = pcall(function()
					st.ds:UpdateAsync("moon_" .. k, function(old)
						nsh, out = N.ShardPass(old, k, s, uid, p.Name, os.time(), deps.dev(p))
						return nsh
					end)
				end)
				if ok and nsh then
					good("w" .. uid)
					N.Merge(doc, k, nsh)
					mirror(doc)
					if nsh.e and idxSeen and not idxSeen[k] then
						table.insert(newIdx, k)
						idxSeen[k] = true
					end
					for _, x in ipairs(s.col.list or {}) do
						if tostring(x.s) == k then
							sig[uid][k] = N.SiteSig(x, now)
						end
					end
					if deps.states[p] == s then
						for _, m in ipairs(s.col.ms or {}) do
							if out[m.id] then
								m.res = out[m.id]
								changed = true
							end
							if tostring(m.site) == k and not m.ret and m.t == "assault" and m.eta > now then
								m.pub = true
							end
						end
					end
				else
					fail("w" .. uid) -- lost answer: the next pass re-runs the transform, which recognises its own earlier write
					break
				end
			end
			if #newIdx > 0 then
				addIdx(newIdx) -- rare: only the first time a site ever gets a shard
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
	local mbList = {}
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
				table.insert(list, { u = whole(v.u), n = clean(v.n, 20), c = clean(v.c), k = k, nb = whole(v.nb), at = whole(v.at), p = N.MarsPos(v.p) })
			end
		end
		table.sort(list, function(a, b)
			return a.nb > b.nb
		end)
		-- clients: counts only (phone list) plus the capped positions string; the full positions stay here (Mars.Others)
		local lite = {}
		for _, r in ipairs(list) do
			table.insert(lite, { u = r.u, n = r.n, c = r.c, k = r.k, nb = r.nb, at = r.at })
		end
		set("MARSB", lite)
		pcall(function()
			RS:SetAttribute("MARSP", N.MarsPack(list))
		end)
		mbList = list
	end
	-- web mbSpot checks other players' buildings: the server checks a build spot against this server's last read
	req("Mars").Others = function(s)
		local me = CO.UidOf and CO.UidOf(s)
		local out = {}
		for _, r in ipairs(mbList) do
			if r.u ~= me then
				for _, q in ipairs(r.p or {}) do
					table.insert(out, q)
				end
			end
		end
		return out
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
