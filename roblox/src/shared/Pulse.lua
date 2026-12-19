-- Shared world pulse across every Roblox server (wave 7): the live strike feed and government announcements.
-- Web: SFCFG / sfFeed / sfPost / sfHist / sfShow / sfTick (Firestore "strikes"), GA / GAHOW / govAnn / gaListen / gaShow (Firestore "govann").
-- Roblox:
--   Game code only queues entries in the player's save (s.sfo strikes, s.gao announcements; built from server state only, never from a
--   client number). The server loop (P.Install) drains each queue into one MemoryStore sorted map per kind ("meridia_sfeed_v1" with a
--   4-day TTL = web SFDAYS, "meridia_govann_v1" with a 3-day TTL = web gaListen's window) and pings the other servers on MessagingService
--   "meridia_pulse" so they show it live. Every 60 s each server reads the newest entries and mirrors them to ReplicatedStorage
--   attributes "SFEED" / "GANN" (JSON). Clients draw the strike banner + feed and the announcement window (P.Client).
--   No money or save of another player changes here: the feed is display only, like the web (sfShow / gaShow).
-- Budget: a player posts at most one strike per SFCFG.gap (20 s, web sfPost) and the drain writes at most P.MAXW entries a round
--   (5 s); every call is pcall'd, a failed write stays queued and is retried with backoff (P.Back); reads are one GetRangeAsync per map
--   a minute. Publish payloads are tiny JSON (< 300 bytes), at most P.MAXW per round.
-- Studio without API access: GetSortedMap fails, the loop only mirrors this server's own entries (stub st in tests).
local P = { KEY = "pulse" }
P.SF = { keep = 15 * 60, show = 10 * 60, gap = 20, fx = 6, max = 30, days = 4 * 86400, list = 60 } -- web SFCFG + SFDAYS (seconds)
P.GA = { days = 3 * 86400, max = 10 }
P.GAHOW = {
	elect = { "🗳", "won the election and now leads" },
	buy = { "💰", "bought the government of" },
	transfer = { "🤝", "took over the government of" },
	office = { "🏛", "joined the government of" },
}
P.QMAX, P.MAXW = 5, 6
P.Back = { 2, 5, 15, 60 }

local function clean(x, n)
	x = tostring(x or ""):gsub("[%c<>&\"]", "")
	return x:sub(1, n or 40)
end
P.clean = clean

-- web sfPost: queue a strike for the shared feed. k weapon key, from country, ci city index, icpt intercepted, as display name, ai AI gov
function P.Strike(s, k, from, ci, icpt, as, ai, now, pd)
	if type(s) ~= "table" or type(k) ~= "string" or type(ci) ~= "number" then
		return false
	end
	now = now or os.time()
	s.sfo = type(s.sfo) == "table" and s.sfo or {}
	-- player strikes keep the web 20 s gap (SF.last); the queue never grows past QMAX (oldest dropped)
	if not ai and (tonumber(s.sfl) or 0) > now - P.SF.gap then
		return false
	end
	if not ai then
		s.sfl = now
	end
	table.insert(s.sfo, { k = clean(k, 12), f = clean(from), c = math.floor(ci), i = icpt and 1 or 0, nm = as and clean(as) or nil, ai = ai and 1 or nil, pd = tonumber(pd), t = now })
	while #s.sfo > P.QMAX do
		table.remove(s.sfo, 1)
	end
	return true
end
-- web govAnn(c, how, role)
function P.Ann(s, c, how, role, now)
	if type(s) ~= "table" or not P.GAHOW[how] or type(c) ~= "string" then
		return false
	end
	s.gao = type(s.gao) == "table" and s.gao or {}
	table.insert(s.gao, { c = clean(c), how = how, role = role and clean(role, 30) or nil, t = now or os.time() })
	while #s.gao > P.QMAX do
		table.remove(s.gao, 1)
	end
	return true
end
-- the stored record of a queued entry: uid / name come from the server's Player, never from the save or the client
function P.Rec(kind, e, uid, name, n)
	local id = ("%d_%d_%d"):format(math.floor(e.t or 0), uid, n or 0)
	if kind == "s" then
		return id, { id = id, u = uid, nm = e.nm or clean(name), k = e.k, f = e.f, c = e.c, i = e.i, ai = e.ai, pd = e.pd, t = e.t }
	end
	return id, { id = id, u = uid, name = clean(name, 20), c = e.c, how = e.how, role = e.role, t = e.t }
end
-- sorted-map key: newest first in an ascending GetRangeAsync (inverted time, then id)
function P.Key(rec)
	return ("%011d_%s"):format(math.max(0, 99999999999 - math.floor(rec.t or 0)), rec.id)
end
-- a stored record is shown only if it is well formed (another server or an old version may have written it)
function P.Valid(kind, r, now)
	if type(r) ~= "table" or type(r.id) ~= "string" or type(r.t) ~= "number" then
		return false
	end
	if kind == "s" then
		return type(r.k) == "string" and type(r.c) == "number" and now - r.t < P.SF.days
	end
	return P.GAHOW[r.how] ~= nil and type(r.c) == "string" and now - r.t < P.GA.days
end
-- merge records into a cache list (dedupe by id, newest first, capped)
function P.Merge(list, recs, cap, kind, now)
	local seen = {}
	local o = {}
	for _, r in ipairs(recs) do
		if P.Valid(kind, r, now) and not seen[r.id] then
			seen[r.id] = true
			table.insert(o, r)
		end
	end
	for _, r in ipairs(list) do
		if P.Valid(kind, r, now) and not seen[r.id] then
			seen[r.id] = true
			table.insert(o, r)
		end
	end
	table.sort(o, function(a, b)
		return a.t > b.t
	end)
	while #o > cap do
		table.remove(o)
	end
	return o
end

-- one drain round for one player. st = { put(kind, key, rec, ttl) -> ok, pub(kind, rec) -> ok }. Returns records written.
-- A failed write stops the round for that queue and sets a backoff (s is not saved for it: the queue just stays).
P.back = {}
function P.Drain(st, s, uid, name, now, budget)
	local out = {}
	budget = budget or P.MAXW
	local b = P.back[uid]
	if b and now < b.till then
		return out
	end
	for _, kind in ipairs({ "s", "g" }) do
		local q = s[kind == "s" and "sfo" or "gao"]
		while type(q) == "table" and #q > 0 and budget > 0 do
			local e = q[1]
			local _, rec = P.Rec(kind, e, uid, name, #out + 1)
			local ok = st.put(kind, P.Key(rec), rec, kind == "s" and P.SF.days or P.GA.days)
			if not ok then
				local n = b and b.n + 1 or 1
				P.back[uid] = { n = n, till = now + P.Back[math.min(n, #P.Back)] }
				return out
			end
			P.back[uid] = nil
			b = nil
			table.remove(q, 1)
			budget -= 1
			pcall(st.pub, kind, rec)
			table.insert(out, rec)
		end
	end
	return out
end

-- Server: wire the loop. deps = { states = {[player] = s}, joinOk(player) -> bool }
function P.Install(deps)
	local RS = game:GetService("ReplicatedStorage")
	local Http = game:GetService("HttpService")
	local Players = game:GetService("Players")
	local maps = {}
	pcall(function()
		local MS = game:GetService("MemoryStoreService")
		maps.s = MS:GetSortedMap("meridia_sfeed_v1")
		maps.g = MS:GetSortedMap("meridia_govann_v1")
	end)
	local cache = { s = {}, g = {} }
	P.cache = cache -- Commons.lua reads it for adUse (pd = the player whose batteries stopped a strike)
	local function mirror()
		pcall(function()
			RS:SetAttribute("SFEED", Http:JSONEncode(cache.s))
			RS:SetAttribute("GANN", Http:JSONEncode(cache.g))
		end)
	end
	local function add(kind, recs)
		cache[kind] = P.Merge(cache[kind], recs, kind == "s" and P.SF.list or P.GA.max, kind, os.time())
	end
	local st = {
		put = function(kind, key, rec, ttl)
			if not maps[kind] then
				return true -- Studio / no API: local only
			end
			return (pcall(function()
				maps[kind]:SetAsync(key, rec, ttl)
			end))
		end,
		pub = function(kind, rec)
			add(kind, { rec })
			mirror()
			pcall(function()
				game:GetService("MessagingService"):PublishAsync("meridia_pulse", Http:JSONEncode({ k = kind, r = rec }))
			end)
		end,
	}
	pcall(function()
		game:GetService("MessagingService"):SubscribeAsync("meridia_pulse", function(m)
			local ok, d = pcall(Http.JSONDecode, Http, m.Data)
			if ok and type(d) == "table" and (d.k == "s" or d.k == "g") and type(d.r) == "table" then
				add(d.k, { d.r })
				mirror()
			end
		end)
	end)
	local function readAll()
		for kind, map in pairs(maps) do
			local ok, items = pcall(function()
				return map:GetRangeAsync(Enum.SortDirection.Ascending, kind == "s" and P.SF.list or P.GA.max)
			end)
			if ok and type(items) == "table" then
				local recs = {}
				for _, it in ipairs(items) do
					table.insert(recs, it.value)
				end
				add(kind, recs)
			end
		end
		mirror()
	end
	task.spawn(function()
		readAll()
		local lastRead = os.clock()
		while true do
			task.wait(5)
			local now = os.time()
			for _, pl in ipairs(Players:GetPlayers()) do
				local s = deps.states[pl]
				if s and (not deps.joinOk or deps.joinOk(pl)) then
					P.Drain(st, s, pl.UserId, pl.Name, now)
				end
			end
			if os.clock() - lastRead >= 60 then
				lastRead = os.clock()
				readAll()
			end
		end
	end)
end

-- web WBN banner names
local WN = { msl = "Missile launch", clu = "Cluster strike", gas = "Chemical attack", emp = "EMP launch", nuke = "Nuclear launch", hbomb = "Thermonuclear launch", icbm = "ICBM launch" }
P.WN = WN
-- Client: banner + log for new strikes (web sfShow), the announcement window (web gaShow). ctx = { toast(text), gaSeen(id) -> remote }
function P.Client(ctx)
	local RS = game:GetService("ReplicatedStorage")
	local Http = game:GetService("HttpService")
	local me = game:GetService("Players").LocalPlayer
	local seen, t0 = {}, os.time()
	local Data = require(script.Parent:WaitForChild("GameData"))
	local function list(a)
		local ok, v = pcall(Http.JSONDecode, Http, RS:GetAttribute(a) or "[]")
		return ok and type(v) == "table" and v or {}
	end
	local function onStrikes()
		local now = os.time()
		for _, r in ipairs(list("SFEED")) do
			if not seen[r.id] then
				seen[r.id] = true
				local c = Data.Cities[r.c]
				local wn = WN[r.k] or r.k
				if c and r.u ~= me.UserId and r.t >= t0 - 60 and now - r.t < P.SF.show then
					local who = r.nm or "A player"
					ctx.toast(r.i == 1 and ("🛡 %s from %s intercepted over %s (%s) · %s"):format(wn, r.f or "?", c.name, c.country or "", who)
						or ("💥 %s from %s hit %s (%s) · %s"):format(wn, r.f or "?", c.name, c.country or "", who))
				end
			end
		end
	end
	-- persisted seen ids (web S.gaSeen): with them, anything from the last GA.days not closed yet is shown, as on the web
	local st = ctx.state and ctx.state()
	local gs = st and type(st.gaSeen) == "table" and st.gaSeen
	for _, id in ipairs(gs or {}) do
		seen[tostring(id)] = true
	end
	local since = gs and (t0 - P.GA.days) or (t0 - 600)
	local function onAnn()
		for _, a in ipairs(list("GANN")) do
			if not seen[a.id] and a.u ~= me.UserId and P.GAHOW[a.how] and (a.t or 0) >= since then
				seen[a.id] = true
				local h = P.GAHOW[a.how]
				ctx.ann(("%s %s %s %s%s"):format(h[1], a.name or "Tycoon", h[2], a.c, a.role and (" as " .. a.role) or ""), a.id)
			end
		end
	end
	-- web gaShow: one window at a time, stays until closed (queued)
	local q, open = {}, false
	local function nextAnn()
		if open or #q == 0 then
			return
		end
		open = true
		local it = table.remove(q, 1)
		local txt = type(it) == "table" and it[1] or it
		local g = Instance.new("ScreenGui")
		g.Name, g.ResetOnSpawn, g.DisplayOrder = "GovAnn", false, 95
		local bg = Instance.new("Frame", g)
		bg.Size, bg.BackgroundColor3, bg.BackgroundTransparency = UDim2.fromScale(1, 1), Color3.new(0, 0, 0), 0.28
		local f = Instance.new("Frame", bg)
		f.AnchorPoint, f.Position, f.Size = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5), UDim2.fromOffset(420, 190)
		f.BackgroundColor3 = Color3.fromHex("111827")
		Instance.new("UICorner", f).CornerRadius = UDim.new(0, 12)
		local l = Instance.new("TextLabel", f)
		l.Size, l.Position, l.BackgroundTransparency = UDim2.new(1, -32, 0, 120), UDim2.fromOffset(16, 12), 1
		l.TextWrapped, l.TextColor3, l.Font, l.TextSize, l.Text = true, Color3.new(1, 1, 1), Enum.Font.GothamBold, 20, "GOVERNMENT ANNOUNCEMENT\n\n" .. txt
		local b = Instance.new("TextButton", f)
		b.Size, b.Position, b.Text, b.Font, b.TextSize = UDim2.fromOffset(120, 36), UDim2.new(0.5, -60, 1, -48), "Close", Enum.Font.GothamBold, 16
		b.BackgroundColor3, b.TextColor3 = Color3.fromHex("facc15"), Color3.new(0, 0, 0)
		Instance.new("UICorner", b)
		b.Activated:Connect(function()
			g:Destroy()
			open = false
			if type(it) == "table" and it[2] and ctx.seen then
				task.spawn(pcall, ctx.seen, it[2])
			end
			nextAnn()
		end)
		g.Parent = me:WaitForChild("PlayerGui")
	end
	ctx.ann = ctx.ann or function(txt, id)
		table.insert(q, { txt, id })
		nextAnn()
	end
	RS:GetAttributeChangedSignal("SFEED"):Connect(onStrikes)
	RS:GetAttributeChangedSignal("GANN"):Connect(onAnn)
	onStrikes()
	onAnn()
end
-- feed rows for a Command Center list (web sfFeedHtml), newest first
function P.Rows(json, now)
	local ok, v = pcall(function()
		return game:GetService("HttpService"):JSONDecode(json or "[]")
	end)
	local o = {}
	for _, r in ipairs(ok and type(v) == "table" and v or {}) do
		if P.Valid("s", r, now) then
			table.insert(o, r)
		end
	end
	return o
end

return P
