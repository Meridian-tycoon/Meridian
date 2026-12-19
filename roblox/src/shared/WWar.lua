-- Shared wars across every Roblox server and the World War (wave 9). Web (index.html):
--   wwPubData / wwPublish (the master world, the developer's save, publishes world/wars {list, ruler, gp, tl}), wwMirror / wwGovMirror (every
--   other save mirrors that list: ids +100000, w.gid = master id, keeps its own invasion war and its own troops in w.al/w.at), wjPub /
--   wjoin / wlRemote (players who join a shared war add their troops to that side), WWCFG / wwarCount / wwarDay / wwarStocks / wwStory /
--   wwarBan (the World War: 6+ full wars with 2+ allied starts it, under 1 ends it), tensHtml(null) on the phone Government summary
--   (govSummary), living-war map marks (wlDraw: fronts, captured cities, battles).
-- Roblox:
--   DataStore "meridia_world_v1" key "wars" {list, ruler, gp, ww, t}: written only by the server of the dev account (s.devp, the master
--   save, like web WRM) at most every 120 s when it changed (every 300 s otherwise); read by every server every 120 s. Each player's own
--   server mirrors it into that player's save (s.wars, s.dip.ruler, party / next election of governments the player doesn't run).
--   MemoryStore sorted map "meridia_wjoin_v1": one entry per player who sends troops to a shared war {u, w, s, n, name, c, t} (TTL 3 days,
--   web's 3-day window), written at most once a minute per player when it changed (every 10 min refresh); read every 60 s. The master's
--   living-war battles (War.WlDay through War.WlSide) count those troops, so they move the shared front for everyone.
--   The World War runs per save (s.wwar, web S.wwar) on the mirrored list; the shared market crash and the fuel jump follow the master's
--   World War (doc.ww): Market.WW for Market.WwStep on the lease server, Fleet.WW for the fuel index (attribute "WWAR" on clients).
--   No other player's save is ever changed here. Studio without API access: every save keeps its own wars (solo rules), the World War
--   still runs per save.
local Shared = script.Parent
local function req(n)
	return require(Shared:WaitForChild(n))
end
local Data = req("GameData")

local WW = {}
WW.CFG = { on = 6, ally = 2, off = 1, crash = 0.15, safe = 0.1, fuel = 1.4, fuelMin = 1.3, bounce = 0.08, maxWars = 12 } -- web WWCFG
WW.PUB = { gap = 120, keep = 300, max = 30 }
WW.TL = { day = 3600, n = 6, fresh = 300 } -- one game day = one real hour; news only for tests under 5 min old
WW.WJ = { ttl = 3 * 86400, pub = 60, keep = 600, max = 200, nMax = 1e9 }
WW.KEEP = { "id", "a", "b", "l", "att", "d0", "tr", "t0", "fp", "pu", "bt", "cc", "ev", "al", "at", "inv", "ls" }
WW.list = {} -- wjoin entries {u, w, s, n, name, c, t} (server: read from the map; client: attribute "WJ")

local function clean(x, n)
	x = tostring(x or ""):gsub("[%c<>&\"]", "")
	return x:sub(1, n or 40)
end
local function isC(n)
	return type(n) == "string" and req("War").SCALE[n] ~= nil
end
local function copy(v)
	if type(v) ~= "table" then
		return v
	end
	local o = {}
	for k, x in pairs(v) do
		o[k] = copy(x)
	end
	return o
end
WW.copy = copy
local function day(s)
	local d = type(s.dip) == "table" and tonumber(s.dip.day)
	return d or os.time() // 3600
end

-- ===== Master publish (web wwPubData) =====
function WW.PubData(s, now)
	local list = {}
	for _, w in ipairs(type(s.wars) == "table" and s.wars or {}) do
		if type(w) == "table" and (w.l or 0) > 0 and not w.gid and #list < WW.PUB.max then
			local o = {}
			for _, k in ipairs(WW.KEEP) do
				if w[k] ~= nil then
					o[k] = copy(w[k])
				end
			end
			table.insert(list, o)
		end
	end
	local ruler = {}
	for n, r in pairs(type(s.dip) == "table" and type(s.dip.ruler) == "table" and s.dip.ruler or {}) do
		if isC(n) and isC(r) then
			ruler[n] = r
		end
	end
	local gp = {}
	for n, g in pairs(type(s.gov) == "table" and s.gov or {}) do
		if isC(n) and type(g) == "table" and type(g.party) == "string" then
			gp[n] = { g.party, math.floor(tonumber(g.next) or 0) }
		end
	end
	local w = type(s.wwar) == "table" and s.wwar or nil
	-- web wwPubData tl: the master's AI weapon tests of the last game day (newest 6), so every server shows the same tests
	local tl = {}
	for _, x in ipairs(type(s.wtest) == "table" and type(s.wtest.l) == "table" and s.wtest.l or {}) do
		if type(x) == "table" and x.ai and not x.g and (tonumber(x.t) or 0) > now - WW.TL.day and #tl < WW.TL.n then
			table.insert(tl, { k = x.k, by = x.by, t = x.t, fail = x.fail, txt = x.txt })
		end
	end
	return { list = list, ruler = ruler, gp = gp, ww = w and { d0 = w.d0, n = w.n, peak = w.peak, t0 = w.t0 } or nil, tl = tl, t = now }
end

-- ===== Mirror (web wwMirror + wwGovMirror) =====
function WW.Mirror(s, doc, quiet, log)
	if type(doc) ~= "table" or type(doc.list) ~= "table" then
		return false
	end
	local War = req("War")
	local pc = War.PlayerC(s)
	local old = type(s.wars) == "table" and s.wars or {}
	local byId = {}
	for _, w in ipairs(old) do
		if type(w) == "table" and w.id then
			byId[w.id] = w
		end
	end
	local list = {}
	for _, x in ipairs(doc.list) do
		if type(x) == "table" and isC(x.a) and isC(x.b) and x.a ~= pc and x.b ~= pc and tonumber(x.id) and #list < WW.PUB.max then
			local gid = math.floor(tonumber(x.id))
			local id = 100000 + gid
			local o = byId[id]
			local w = copy(x)
			w.id, w.gid, w.inv = id, gid, nil
			w.l = math.clamp(math.floor(tonumber(w.l) or 1), 1, 4)
			if pc and o and type(o.al) == "table" and o.al[pc] then
				w.al = type(w.al) == "table" and w.al or {}
				w.al[pc] = o.al[pc]
				w.at = type(w.at) == "table" and w.at or {}
				w.at[pc] = War.WlPT(s)
			elseif pc and type(w.al) == "table" and w.al[pc] then
				w.al[pc] = nil
				if type(w.at) == "table" then
					w.at[pc] = nil
				end
			end
			if o and o.pin then
				w.pin = o.pin
			end
			if not quiet and o then
				for cid, sd in pairs(type(w.cc) == "table" and w.cc or {}) do
					local c = Data.Cities[tonumber(cid) or 0]
					if c and (type(o.cc) == "table" and o.cc[cid] or nil) ~= sd and w[sd] then
						table.insert(log, ("⚔ %s captured %s"):format(w[sd], c.name))
					end
				end
			end
			table.insert(list, w)
		end
	end
	local keep = {}
	for _, w in ipairs(old) do
		if type(w) == "table" and not w.gid and (w.inv or (pc and (w.a == pc or w.b == pc))) then
			table.insert(keep, w)
		end
	end
	for _, w in ipairs(list) do
		table.insert(keep, w)
	end
	s.wars = keep
	-- web wwMirror WW.tl: the master's AI weapon tests join this save's test log once (same t and by), news for fresh ones
	if type(doc.tl) == "table" and #doc.tl > 0 then
		local W = type(s.wtest) == "table" and s.wtest or { l = {} }
		W.l = type(W.l) == "table" and W.l or {}
		s.wtest = W
		local A, keep, now, add = req("Army"), req("Intel").WT.keep, os.time(), false
		for _, x in ipairs(doc.tl) do
			local seen = false
			for _, y in ipairs(W.l) do
				seen = seen or (type(x) == "table" and type(y) == "table" and y.t == x.t and y.by == x.by)
			end
			if type(x) == "table" and A.W[x.k] and (tonumber(x.t) or 0) > 0 and isC(x.by) and not seen then
				local t = ("%s %s %s"):format(x.by, x.fail and "failed a" or "tested a", A.W[x.k].n:lower())
				table.insert(W.l, { k = x.k, by = x.by, t = x.t, fail = x.fail and true or nil, txt = type(x.txt) == "string" and x.txt:sub(1, 120) or t, ai = 1, g = 1 })
				add = true
				if not quiet and now - x.t < WW.TL.fresh then
					table.insert(log, (x.fail and "⚠ " or "☢ ") .. t)
				end
			end
		end
		if add then
			table.sort(W.l, function(a, b)
				return (tonumber(a.t) or 0) > (tonumber(b.t) or 0)
			end)
			while #W.l > keep do
				table.remove(W.l)
			end
		end
	end
	-- rulers (conquests) follow the master, except your own country
	if type(doc.ruler) == "table" then
		local d = req("Diplomacy").S(s)
		d.ruler = type(d.ruler) == "table" and d.ruler or {}
		d.rsince = type(d.rsince) == "table" and d.rsince or {}
		for n in pairs(d.ruler) do
			if n ~= pc and not doc.ruler[n] then
				d.ruler[n] = nil
			end
		end
		for n, r in pairs(doc.ruler) do
			if n ~= pc and isC(n) and isC(r) then
				if not d.ruler[n] then
					d.rsince[n] = d.day
				end
				d.ruler[n] = r
			end
		end
	end
	-- governments follow the master (party, next election); a government you run yourself keeps its own laws
	if type(doc.gp) == "table" then
		local Gov = req("Gov")
		local pol = type(s.pol) == "table" and s.pol or {}
		local myC = (tonumber(pol.r) or 0) >= 1 and pol.c or nil -- the country this player governs
		local own = type(pol.own) == "table" and pol.own or {}
		for n, x in pairs(doc.gp) do
			if isC(n) and n ~= myC and own[n] == nil and type(x) == "table" and Gov.PARTIES[x[1]] then
				local g = Gov.G(s, n)
				if (tonumber(x[2]) or 0) > 0 then
					g.next = math.floor(x[2])
				end
				if g.party ~= x[1] and not g.ctrl then
					g.party = x[1]
					g.appr = math.max(g.appr or 0, 55)
					for k, v in pairs(Gov.PARTIES[x[1]].pl) do
						g.laws[k] = v
					end
					if not quiet and Gov.OwnsIn(s, n) then
						table.insert(log, ("Politics: %s now governs %s"):format(Gov.PARTIES[x[1]].n, n))
					end
				end
			end
		end
	end
	-- start, update or end the World War as soon as the shared list changes (web wwMirror tail)
	local c, w = War.WwCount(s), s.wwar
	if (type(w) == "table" and (c.n ~= w.n or c.n < WW.CFG.off)) or (type(w) ~= "table" and c.n >= WW.CFG.on and c.al >= WW.CFG.ally) then
		WW.Day(s, log, quiet)
	end
	return true
end

-- ===== World War (web wwarDay + wwStory) =====
local function wwWars(s)
	local ruler = type(s.dip) == "table" and type(s.dip.ruler) == "table" and s.dip.ruler or {}
	local o = {}
	for _, x in ipairs(type(s.wars) == "table" and s.wars or {}) do
		if type(x) == "table" and (x.l or 0) >= 4 and not ruler[x.a] and not ruler[x.b] then
			table.insert(o, x)
		end
	end
	return o
end
local function story(s, k, c, log, quiet)
	local WF = req("WarFund")
	local w = s.wwar or c.w
	if type(w) ~= "table" then
		return
	end
	if k == 0 then
		w.seen = {}
		for _, x in ipairs(wwWars(s)) do
			table.insert(w.seen, WF.Pair(x.a, x.b))
		end
		table.insert(log, "📰 Talia Okonjo, Busan: Six wars, one map. Every capital I call says the same thing: they did not start it. Tonight the Long Calm is over. — MW")
	elseif k == 1 then
		w.seen = type(w.seen) == "table" and w.seen or {}
		local n = 0
		for _, x in ipairs(wwWars(s)) do
			local p = WF.Pair(x.a, x.b)
			if not table.find(w.seen, p) then
				table.insert(w.seen, p)
				if not quiet and n < 2 then
					n += 1
					local al = {}
					for a in pairs(type(x.al) == "table" and x.al or {}) do
						if #al < 3 then
							table.insert(al, a)
						end
					end
					table.sort(al)
					table.insert(log, ("📰 ⚔ %s and %s join the world war%s"):format(x.a, x.b, #al > 0 and (" (with " .. table.concat(al, ", ") .. ")") or ""))
				end
			end
		end
		local dd = day(s) - (w.d0 or day(s))
		if dd > 0 and dd % 7 == 0 and w.rep ~= dd then
			w.rep = dd
			local cnt, top, tn = {}, nil, 0
			for _, x in ipairs(wwWars(s)) do
				cnt[x.a] = (cnt[x.a] or 0) + 1
				cnt[x.b] = (cnt[x.b] or 0) + 1
			end
			for a, v in pairs(cnt) do
				if top == nil or v > tn or (v == tn and a < top) then
					top, tn = a, v
				end
			end
			table.insert(log, ("📰 Talia Okonjo, Busan: Week %d of the world war: %d fronts open%s. — MW"):format(dd // 7, c.n, top and (", %s fighting on %d"):format(top, tn) or ""))
		end
	else
		local pc = req("War").PlayerC(s)
		local seen = type(w.seen) == "table" and w.seen or {}
		local cnt, top, tn, mine = {}, nil, 0, 0
		for _, p in ipairs(seen) do
			local a, b = WF.Split(p)
			for _, n in ipairs({ a, b }) do
				if n then
					cnt[n] = (cnt[n] or 0) + 1
					if top == nil or cnt[n] > tn or (cnt[n] == tn and n < top) then
						top, tn = n, cnt[n]
					end
				end
			end
			if pc and (a == pc or b == pc) then
				mine += 1
			end
		end
		local you = pc and (mine > 0 and ("%s fought on %d front%s and came through."):format(pc, mine, mine > 1 and "s" or "") or (pc .. " stayed out of it.")) or "You watched it from the boardroom."
		table.insert(log, ("📰 Talia Okonjo, Busan: %d days, %d wars, peak %d at once.%s %s — MW"):format(c.days, #seen, w.peak or #seen, top and (" " .. top .. " fought the most.") or "", you))
		s.wwLast = { days = c.days, wars = #seen, peak = w.peak or 0, top = top or "", you = you }
	end
end
function WW.Day(s, log, quiet)
	local War = req("War")
	local C = WW.CFG
	local c, w = War.WwCount(s), s.wwar
	if type(w) ~= "table" then
		s.wwar = nil
		if c.n >= C.on and c.al >= C.ally then
			s.wwar = { d0 = day(s), n = c.n, peak = c.n, t0 = os.time() }
			table.insert(log, ("🔥 WORLD WAR: %d wars raging at once. Stocks crash %d%%, fuel jumps %d%%"):format(c.n, math.floor(C.crash * 100 + 0.5), math.floor((C.fuel - 1) * 100 + 0.5)))
			s.wwHist = (tonumber(s.wwHist) or 0) + 1
			story(s, 0, c, log, quiet)
			return "start"
		end
		return nil
	end
	w.n = c.n
	w.peak = math.max(tonumber(w.peak) or 0, c.n)
	story(s, 1, c, log, quiet)
	if c.n < C.off then
		local days = day(s) - (tonumber(w.d0) or day(s))
		s.wwar = nil
		table.insert(log, ("🕊 ARMISTICE: the world war ends after %d day%s. Markets recover"):format(days, days == 1 and "" or "s"))
		story(s, 2, { days = days, w = w }, log, quiet)
		return "end"
	end
	return "on"
end
-- web wwarBan text: "🔥 WORLD WAR · n wars raging · day d" (nil when there is none)
function WW.Banner(s)
	local w = type(s.wwar) == "table" and s.wwar
	if not w then
		return nil
	end
	return ("🔥 WORLD WAR · %d wars raging · day %d"):format(w.n or 0, math.max(1, day(s) - (w.d0 or day(s)) + 1))
end

-- ===== wjoin (web wjPub / wlRemote) =====
-- the war this save fights in with its army abroad: {w = shared id, s = side, n = troops}; the master save uses its own ids
function WW.Join(s)
	local pc = req("War").PlayerC(s)
	if not pc then
		return nil
	end
	for _, w in ipairs(type(s.wars) == "table" and s.wars or {}) do
		if type(w) == "table" and type(w.al) == "table" and (w.al[pc] == "a" or w.al[pc] == "b") and (w.gid or s.devp) then
			return { w = w.gid or w.id, s = w.al[pc], n = req("War").WlPT(s), c = pc }
		end
	end
	return nil
end
function WW.Valid(e, now)
	return type(e) == "table" and type(e.u) == "number" and type(e.w) == "number" and e.w == math.floor(e.w) and (e.s == "a" or e.s == "b") and type(e.t) == "number" and now - e.t < WW.WJ.ttl
end
-- War.Remote: troops of other online players on side sd of war w (w.gid, or the master's own war ids on the master save)
function WW.Remote(s, w, sd, me)
	local gid = w.gid or (s.devp and w.id) or nil
	if not gid then
		return 0
	end
	local v = 0
	for _, j in ipairs(WW.list) do
		if j.w == gid and j.s == sd and j.u ~= me then
			v += math.clamp(math.floor(tonumber(j.n) or 0), 0, WW.WJ.nMax)
		end
	end
	return v
end
function WW.Joined(w, sd)
	local o = {}
	local gid = w.gid or w.id
	for _, j in ipairs(WW.list) do
		if j.w == gid and j.s == sd then
			table.insert(o, j)
		end
	end
	return o
end

-- ===== Server =====
function WW.Install(deps)
	local RS = game:GetService("ReplicatedStorage")
	local Http = game:GetService("HttpService")
	local Players = game:GetService("Players")
	local War = req("War")
	local st = {}
	pcall(function()
		st.ds = game:GetService("DataStoreService"):GetDataStore("meridia_world_v1")
	end)
	pcall(function()
		st.wj = game:GetService("MemoryStoreService"):GetSortedMap("meridia_wjoin_v1")
	end)
	local function J(v)
		local ok, r = pcall(Http.JSONEncode, Http, v)
		return ok and r or "null"
	end
	War.Remote = function(s, w, sd)
		return WW.Remote(s, w, sd, deps.uidOf and deps.uidOf(s))
	end
	local docOk = false -- true once "wars" was read (or written) successfully; a failed read keeps the last doc
	local doc, applied, pubAt, pubSig, jAt, jSig = nil, {}, 0, nil, {}, {}
	local back = {}
	local function okNow(k)
		return not back[k] or os.clock() >= back[k]
	end
	local function fail(k, n)
		back[k] = os.clock() + (n or 60)
	end
	local function setWW(ww)
		-- Market.WW: nil = unknown (no good read yet; WwStep does nothing), false = confirmed no war, table = war
		local v = type(ww) == "table" and tonumber(ww.d0) and { d0 = ww.d0, n = ww.n } or false
		req("Market").WW = v
		req("Fleet").WW = v ~= false
		pcall(function()
			RS:SetAttribute("WWAR", J(v))
		end)
	end
	task.spawn(function()
		local tJ, tD = -1e9, -1e9
		while true do
			task.wait(5)
			local now = os.time()
			local minute = os.clock() - tJ >= 60
			if minute then
				tJ = os.clock()
				if st.wj and okNow("wjr") then
					local ok, items = pcall(function()
						return st.wj:GetRangeAsync(Enum.SortDirection.Ascending, WW.WJ.max)
					end)
					if ok then
						local o, pub = {}, {}
						for _, it in ipairs(items or {}) do
							local e = it.value
							if WW.Valid(e, now) then
								local x = { u = e.u, w = e.w, s = e.s, n = math.clamp(math.floor(tonumber(e.n) or 0), 0, WW.WJ.nMax), name = clean(e.name, 20), c = isC(e.c) and e.c or "", t = e.t }
								table.insert(o, x)
								table.insert(pub, x)
							end
						end
						WW.list = o
						pcall(function()
							RS:SetAttribute("WJ", J(pub))
						end)
					else
						fail("wjr")
					end
				end
			end
			local master
			for p, s in pairs(deps.states) do
				if s.devp and deps.dev(p) then
					master = s
				end
			end
			if os.clock() - tD >= WW.PUB.gap then
				tD = os.clock()
				if st.ds and okNow("wr") then
					local ok, d = pcall(function()
						return st.ds:GetAsync("wars")
					end)
					if ok then
						docOk = true
						doc = type(d) == "table" and d or nil
					else
						fail("wr")
					end
				end
				-- master publish (web wwPublish): changed -> at most every 120 s, unchanged -> every 300 s
				if master and st.ds and okNow("ww") then
					local d = WW.PubData(master, now)
					local sig = J({ d.list, d.ruler, d.gp, d.ww })
					if sig ~= pubSig or now - pubAt >= WW.PUB.keep then
						local ok = pcall(function()
							st.ds:SetAsync("wars", d)
						end)
						if ok then
							pubAt, pubSig, doc, docOk = now, sig, d, true
						else
							fail("ww")
						end
					end
				end
			end
			if master then
				setWW(master.wwar)
				req("Market").TENS = req("War").Tension(master) -- web tension() of the master world: sector war drift
			elseif docOk then
				setWW(doc and doc.ww)
				local okT, tv = pcall(req("War").Tension, { wars = type(doc) == "table" and type(doc.list) == "table" and doc.list or {} })
				req("Market").TENS = okT and tv or nil
			end -- else unknown: Market.WW stays as it was (nil before the first good read)
			for p, s in pairs(deps.states) do
				if deps.joinOk == nil or deps.joinOk(p) then
					local okP, err = pcall(function()
						-- mirror the shared list into this save (not the master's)
						if doc and not s.devp and applied[p] ~= doc.t then
							local log = {}
							WW.Mirror(s, doc, applied[p] == nil, log)
							applied[p] = doc.t
							if #log > 0 then
								deps.report(p, s, log)
							end
						end
						-- wjoin (one MemoryStore entry per player)
						if minute and st.wj and okNow("wj" .. p.UserId) then
							local j = WW.Join(s)
							local sig = j and J({ j.w, j.s, j.n, j.c }) or "none"
							if sig ~= jSig[p] or (j and now - (jAt[p] or 0) >= WW.WJ.keep) then
								local ok = pcall(function()
									if j then
										st.wj:SetAsync(tostring(p.UserId), { u = p.UserId, w = j.w, s = j.s, n = j.n, name = clean(p.Name, 20), c = j.c, t = now }, WW.WJ.ttl)
									elseif jSig[p] then
										st.wj:RemoveAsync(tostring(p.UserId))
									end
								end)
								if ok then
									jSig[p], jAt[p] = sig, now
								else
									fail("wj" .. p.UserId)
								end
							end
						end
					end)
					if not okP then
						warn("WWar:", err)
					end
				end
			end
		end
	end)
	Players.PlayerRemoving:Connect(function(p)
		applied[p], jAt[p], jSig[p] = nil, nil, nil
	end)
end

-- ===== Client =====
local function attr(a)
	local ok, v = pcall(function()
		return game:GetService("HttpService"):JSONDecode(game:GetService("ReplicatedStorage"):GetAttribute(a) or "null")
	end)
	return ok and v or nil
end
-- client copies of the shared lists (War.WlSide and the fuel index read them)
function WW.Pull()
	local j = attr("WJ")
	WW.list = type(j) == "table" and j or WW.list
	local w = attr("WWAR")
	req("Fleet").WW = type(w) == "table"
	local me = game:GetService("Players").LocalPlayer
	req("War").Remote = function(s, w2, sd)
		return WW.Remote(s, w2, sd, me and me.UserId)
	end
end
-- web tensHtml(n) (n = nil on the phone Government summary, web govSummary). kit = {state, act, section, row, text, buttons, pill,
-- money, T, SANS, BOLD, dev}. Returns the next layout order.
function WW.TensUI(parent, n, n0, kit)
	local War, WF = req("War"), req("WarFund")
	local state = kit.state
	local ks = War.TensList(state, n, kit.dev)
	if #ks == 0 then
		return n0
	end
	local TS = state.wf.tens
	n0 += 1
	kit.section(parent, "Rising tensions", n0)
	n0 += 1
	local xr = kit.buttons(parent, n0)
	local cur = WF.TensX(state)
	for _, m in ipairs(WF.C.tensx) do
		kit.pill(xr, "×" .. m, cur == m and "solid" or "ghost", function()
			kit.act("more", "wf", "tx", m)
		end)
	end
	for _, k in ipairs(ks) do
		local a, b = WF.Split(k)
		local v = tonumber(TS[k].v) or 0
		local st = WF.Stage(v)
		local hx = string.sub(st[3], 2)
		local c = WF.TensAmt(state, a, b)
		n0 += 1
		local tr = kit.row(parent, n0)
		kit.text(tr, ('%s – %s  <font color="#%s">%s %d/100</font>'):format(a, b, #hx == 3 and (string.gsub(hx, ".", "%0%0")) or hx, string.upper(st[2]), math.floor(v + 0.5)), 14, kit.T.ink, kit.BOLD, 1)
		kit.text(tr, (WF.Allied(state, a, b) and "🛡 Allies: stays at 0 unless players fund it. " or "") .. "Shared with every player. At 100 it turns into a war. Talks lower it; selling arms raises it and pays 60% profit.", 12, kit.T.muted, kit.SANS, 2)
		local br = kit.buttons(tr, 3)
		kit.pill(br, "Fund talks " .. kit.money(c), (state.cash or 0) >= c and "solid" or "ghost", function()
			kit.act("more", "wf", "tens", k, "tpeace")
		end)
		kit.pill(br, "Sell arms " .. kit.money(c), "ghost", function()
			kit.act("more", "wf", "tens", k, "tarms")
		end)
	end
	return n0
end
-- web wlDraw (map marks for living wars): front point between the capitals, captured cities, the city under battle. pos(city|{lat,lon})
-- -> UDim2, mk(class, props, parent). Returns the number of marks.
function WW.MapFx(box, s, pos, mk)
	local War = req("War")
	local COL = { a = Color3.fromHex("4aa3ff"), b = Color3.fromHex("ff7a59") }
	local k = 0
	for _, w in ipairs(type(s.wars) == "table" and s.wars or {}) do
		if type(w) == "table" and (w.l or 0) >= 3 and type(w.tr) == "table" then
			local f = War.GeoLerp(w.a, w.b, (tonumber(w.fp) or 50) / 100)
			if f then
				k += 1
				local d = mk("TextLabel", { BackgroundTransparency = 1, Text = "⚔", TextSize = 12, TextColor3 = COL[w.pu or "a"] or COL.a, AnchorPoint = Vector2.new(0.5, 0.5), Position = pos(f), Size = UDim2.new(0, 14, 0, 14), ZIndex = 3 }, box)
				d.Name = "wlFront"
			end
			for cid, sd in pairs(type(w.cc) == "table" and w.cc or {}) do
				local c = Data.Cities[tonumber(cid) or 0]
				if c and COL[sd] then
					k += 1
					local m = mk("Frame", { BackgroundColor3 = COL[sd], BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5), Position = pos(c), Size = UDim2.new(0, 6, 0, 6), ZIndex = 3 }, box)
					mk("UICorner", { CornerRadius = UDim.new(1, 0) }, m)
				end
			end
			local bt = type(w.bt) == "table" and Data.Cities[tonumber(w.bt.c) or 0]
			if bt then
				k += 1
				local r = mk("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = pos(bt), Size = UDim2.new(0, 12, 0, 12), ZIndex = 3 }, box)
				mk("UICorner", { CornerRadius = UDim.new(1, 0) }, r)
				mk("UIStroke", { Color = Color3.fromHex("fbbf24"), Thickness = 2 }, r)
			end
		end
	end
	local b = WW.Banner(s)
	if b then
		mk("TextLabel", { BackgroundColor3 = Color3.fromHex("7f1d1d"), BorderSizePixel = 0, Text = b, TextSize = 12, Font = Enum.Font.GothamBold, TextColor3 = Color3.new(1, 1, 1), AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 4), Size = UDim2.new(0, 280, 0, 20), ZIndex = 4 }, box)
	end
	return k
end
return WW
