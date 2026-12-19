-- Government transport, live part (wave 18): the ICBM / nuke evacuation alert with a city picker (web evAlert / evAlertClose /
-- evStart), other players' Ground One motorcades and Air One evacuations shared across servers (web g1Pub / g1Listen /
-- g1DrawOthers, evPub / evListen / drawEvac), and route lines on the globe (web evDraw1's dashed route, tripPos).
-- Registered in Shared/More.lua (KEY "gmv"): Tick (every 5 s) lands enemy strikes in flight (Army.IncTick, web polTick 7813) and
-- marks the alert for the city you are in (s.a1.al: once the alert is up there is no automatic evacuation, as on the web: you press
-- Evacuate or go to the bunker). Act "go" = web evStart (Travel.EvStart validates tier, cooldown, presence and the city list).
-- Sharing (GM.Install, server): one MemoryStore sorted map "meridia_govmove_v1", key = the player's UserId, written only when the
-- record changes and at most once per GM.GAP seconds per player (≤ 6 writes a minute; no DataStore writes at all), TTL = until
-- the trip lands. Every GM.READ seconds the server reads the map and mirrors live records to ReplicatedStorage "GMOVE" (JSON).
-- uid and name come from the server's Player, never from the save or the client. Display only: nobody's save or money changes.
-- Client (GM.Client): the alert window and pooled globe markers / dashed routes, all inside one throttled, pcall'd Heartbeat,
-- turned off in low graphics (Roblox quality 1-3). Also draws the anonymous war funding tension lines (web drawTens).
local Shared = script.Parent
local function req(n)
	return require(Shared:WaitForChild(n))
end
local Data = req("GameData")

local GM = { KEY = "gmv" }
GM.GAP = 10 -- seconds between two writes of one player's record
GM.READ = 10 -- seconds between two reads of the shared map
GM.MAX = 40 -- records mirrored to clients
GM.CAP = { car = 8, esc = 6, route = 4, dash = 14, tens = 8 }

local function clean(x, n)
	x = tostring(x or ""):gsub("[%c<>&\"]", "")
	return x:sub(1, n or 20)
end
-- web evId
function GM.Id(x)
	return tostring(x.city) .. ":" .. tostring(x.t)
end
-- web evTick alert part: the strike in flight at the city you are in that Air One / the bunker can answer (T.EV.k: ICBM, nuke)
function GM.Alert(s, now)
	local m = type(s.pol) == "table" and type(s.pol.mil) == "table" and s.pol.mil
	if not m or type(m.inc) ~= "table" or s.trip ~= nil or type(s.loc) ~= "table" then
		return nil
	end
	local T = req("Travel")
	for _, x in ipairs(m.inc) do
		if type(x) == "table" and T.EV.k[x.k] and (tonumber(x.at) or 0) > now and tonumber(x.city) == s.loc.city then
			return x
		end
	end
	return nil
end
function GM.Tick(s, log, ctx)
	local now = ctx.now or os.time()
	pcall(function()
		req("Army").IncTick(s, log, now, ctx.dev)
	end)
	local x = GM.Alert(s, now)
	if x then
		local a = req("Travel").GovSt(s).a1
		a.al = { city = tonumber(x.city), till = (tonumber(x.at) or now) + 60, id = GM.Id(x) }
	end
end
function GM.Act(s, ctx, a, id, to)
	local now = ctx.now or os.time()
	if a == "go" then
		local x = GM.Alert(s, now)
		if not x or GM.Id(x) ~= tostring(id) then
			return false, "That strike is no longer incoming"
		end
		return req("Travel").EvStart(s, x, tonumber(to), now)
	end
	return false, "Unknown action"
end

-- ===== sharing =====
-- web evPub / g1Pub: the live record of this player (nil = nothing to show)
function GM.Rec(s, now)
	local a = type(s.a1) == "table" and s.a1
	local f = a and type(a.fl) == "table" and a.fl
	local T = req("Travel")
	if f and not f.lost and Data.Cities[tonumber(f.city) or 0] and Data.Cities[tonumber(f.to) or 0] then
		local arr = tonumber(f.arr) or (tonumber(f.clr) or now) + T.EV.flyS[2]
		if arr > now then
			return { k = "a1", f = f.city, t = f.to, o = math.floor(tonumber(f.off) or now), c = math.floor(tonumber(f.clr) or now), a = math.floor(arr), j = math.clamp(math.floor(tonumber(f.j) or 0), 0, 6) }
		end
	end
	local t = type(s.trip) == "table" and s.trip
	if t and t.mode == "g1" and Data.Cities[tonumber(t.from) or 0] and Data.Cities[tonumber(t.to) or 0] and (tonumber(t.arr) or 0) > now then
		return { k = "g1", f = t.from, t = t.to, o = math.floor(tonumber(t.dep) or now), a = math.floor(t.arr), j = math.clamp(math.floor(tonumber(t.esc) or 0), 0, 12) }
	end
	return nil
end
function GM.Key(r)
	return r and table.concat({ r.k, r.f, r.t, r.o, r.j }, ":") or ""
end
function GM.Valid(r, now)
	return type(r) == "table" and (r.k == "a1" or r.k == "g1") and Data.Cities[tonumber(r.f) or 0] ~= nil and Data.Cities[tonumber(r.t) or 0] ~= nil
		and type(r.a) == "number" and type(r.o) == "number" and r.a > now and r.a > r.o
end
-- one write round for one player: returns "set" / "del" / nil (nothing to do or too soon). st = {[uid] = {k, w}}
function GM.Step(st, uid, rec, now)
	local e = st[uid] or { k = "", w = -math.huge }
	st[uid] = e
	local k = GM.Key(rec)
	if k == e.k or now - e.w < GM.GAP then
		return nil
	end
	e.k, e.w = k, now
	return rec and "set" or "del"
end
-- where a shared record is now: unit progress u (0 before departure / boarding)
function GM.U(r, now)
	return math.clamp((now - r.o) / math.max(1, r.a - r.o), 0, 1)
end

function GM.Install(deps)
	local RS = game:GetService("ReplicatedStorage")
	local Http = game:GetService("HttpService")
	local Players = game:GetService("Players")
	local map
	pcall(function()
		map = game:GetService("MemoryStoreService"):GetSortedMap("meridia_govmove_v1")
	end)
	local st, mine, remote = {}, {}, {}
	local function mirror(now)
		local o = {}
		for uid, r in pairs(remote) do
			if not mine[uid] and GM.Valid(r, now) then
				table.insert(o, r)
			end
		end
		for _, r in pairs(mine) do
			if GM.Valid(r, now) then
				table.insert(o, r)
			end
		end
		table.sort(o, function(a, b)
			return a.o > b.o
		end)
		while #o > GM.MAX do
			table.remove(o)
		end
		pcall(function()
			RS:SetAttribute("GMOVE", Http:JSONEncode(o))
		end)
	end
	Players.PlayerRemoving:Connect(function(pl)
		mine[pl.UserId] = nil
		st[pl.UserId] = nil
		if map then
			task.spawn(pcall, function()
				map:RemoveAsync(tostring(pl.UserId))
			end)
		end
	end)
	task.spawn(function()
		local lastRead = -math.huge
		while true do
			task.wait(5)
			local now = os.time()
			for _, pl in ipairs(Players:GetPlayers()) do
				local s = deps.states[pl]
				if s and (not deps.joinOk or deps.joinOk(pl)) then
					local ok, rec = pcall(GM.Rec, s, now)
					rec = ok and rec or nil
					local what = GM.Step(st, pl.UserId, rec, now)
					if what == "set" then
						rec.u, rec.n = pl.UserId, clean(pl.Name, 20)
						mine[pl.UserId] = rec
						if map then
							pcall(function()
								map:SetAsync(tostring(pl.UserId), rec, math.clamp(rec.a - now + 30, 30, 86400))
							end)
						end
					elseif what == "del" then
						mine[pl.UserId] = nil
						if map then
							pcall(function()
								map:RemoveAsync(tostring(pl.UserId))
							end)
						end
					end
				end
			end
			if map and os.clock() - lastRead >= GM.READ then
				lastRead = os.clock()
				local ok, items = pcall(function()
					return map:GetRangeAsync(Enum.SortDirection.Ascending, 100)
				end)
				if ok and type(items) == "table" then
					remote = {}
					for _, it in ipairs(items) do
						local r = it.value
						if type(r) == "table" and tonumber(r.u) then
							remote[tonumber(r.u)] = r
						end
					end
				end
			end
			mirror(now)
		end
	end)
end

-- ===== client =====
-- web drawTens: tension pairs to draw (v > 0, no war between them yet), strongest first, capped
function GM.TensLines(s, cap)
	local o = {}
	local T = type(s.wf) == "table" and type(s.wf.tens) == "table" and s.wf.tens or {}
	local ws = type(s.wars) == "table" and s.wars or {}
	for k, x in pairs(T) do
		local v = type(x) == "table" and tonumber(x.v) or 0
		local a, b = tostring(k):match("^(.-)|(.+)$")
		if v > 0 and a then
			local war = false
			for _, w in ipairs(ws) do
				if type(w) == "table" and (tonumber(w.l) or 0) > 0 and ((w.a == a and w.b == b) or (w.a == b and w.b == a)) then
					war = true
				end
			end
			if not war then
				table.insert(o, { a = a, b = b, v = v })
			end
		end
	end
	table.sort(o, function(x, y)
		return x.v > y.v
	end)
	while #o > (cap or GM.CAP.tens) do
		table.remove(o)
	end
	return o
end

function GM.Client(ctx)
	local RS = game:GetService("ReplicatedStorage")
	local Http = game:GetService("HttpService")
	local Run = game:GetService("RunService")
	local me = game:GetService("Players").LocalPlayer
	local UGS = UserSettings():GetService("UserGameSettings")
	local GX = req("GlobeFx")
	local T = req("Travel")
	local Config = ctx.Config
	local C, R = Config.GlobeCenter, Config.GlobeRadius
	local planet = workspace:WaitForChild("Planet")
	local root = Instance.new("Folder")
	root.Name, root.Parent = "GovMoveFx", planet
	local function part(col, size, shape)
		local p = Instance.new("Part")
		p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
		p.Material, p.Color, p.Size, p.Shape = Enum.Material.Neon, col, size, shape or Enum.PartType.Ball
		p.Transparency, p.Parent = 1, root
		return p
	end
	local function tag(p, col)
		local bb = Instance.new("BillboardGui")
		bb.Size, bb.AlwaysOnTop, bb.StudsOffset, bb.Enabled = UDim2.fromOffset(170, 16), true, Vector3.new(0, 1.4, 0), false
		local tl = Instance.new("TextLabel")
		tl.Size, tl.BackgroundTransparency, tl.TextColor3, tl.Font, tl.TextScaled = UDim2.fromScale(1, 1), 1, col, Enum.Font.GothamBold, true
		tl.TextStrokeTransparency = 0.4
		tl.Parent, bb.Adornee, bb.Parent = bb, p, p
		return bb, tl
	end
	-- pools: vehicles (others' motorcades / Air One) with escorts, dashed routes, tension lines
	local cars = {}
	for i = 1, GM.CAP.car do
		local p = part(Color3.fromRGB(251, 191, 36), Vector3.new(0.7, 0.7, 0.7))
		local bb, tl = tag(p, Color3.fromRGB(251, 191, 36))
		local e = {}
		for j = 1, GM.CAP.esc do
			e[j] = part(Color3.fromRGB(148, 163, 184), Vector3.new(0.25, 0.25, 0.25))
		end
		cars[i] = { p = p, bb = bb, tl = tl, e = e }
	end
	local routes = {}
	for i = 1, GM.CAP.route do
		local d = {}
		for j = 1, GM.CAP.dash do
			d[j] = part(Color3.fromRGB(96, 165, 250), Vector3.new(0.12, 0.12, 0.5), Enum.PartType.Block)
		end
		routes[i] = d
	end
	local tens = {}
	for i = 1, GM.CAP.tens do
		local d = {}
		for j = 1, GM.CAP.dash do
			d[j] = part(Color3.fromRGB(184, 150, 28), Vector3.new(0.1, 0.1, 0.45), Enum.PartType.Block)
		end
		local mid = part(Color3.new(1, 1, 1), Vector3.new(0.05, 0.05, 0.05))
		local bb, tl = tag(mid, Color3.new(1, 1, 1))
		tens[i] = { d = d, mid = mid, bb = bb, tl = tl }
	end
	local function hideAll()
		for _, c in ipairs(cars) do
			c.p.Transparency, c.bb.Enabled = 1, false
			for _, e in ipairs(c.e) do
				e.Transparency = 1
			end
		end
		for _, d in ipairs(routes) do
			for _, x in ipairs(d) do
				x.Transparency = 1
			end
		end
		for _, t in ipairs(tens) do
			t.bb.Enabled = false
			for _, x in ipairs(t.d) do
				x.Transparency = 1
			end
		end
	end
	local function unit(ci)
		local c = Data.Cities[ci]
		return GX.Unit(c.lat, c.lon)
	end
	local function onGlobe(u, h)
		return C + u.Unit * (R + h)
	end
	-- a dashed great-circle line from unit a to unit b (from u0 to 1), dashes from pool d
	local function dash(d, a, b, u0, col, alpha)
		local n = #d
		for j = 1, n do
			local t0 = u0 + (1 - u0) * (j - 1) / n
			local t1 = u0 + (1 - u0) * (j - 0.45) / n
			local p0, p1 = onGlobe(GX.Arc(a, b, t0, 1), 0.25), onGlobe(GX.Arc(a, b, t1, 1), 0.25)
			local x = d[j]
			x.Color = col
			x.Size = Vector3.new(0.12, 0.12, math.max(0.05, (p1 - p0).Magnitude))
			x.CFrame = CFrame.lookAt((p0 + p1) / 2, p1)
			x.Transparency = alpha or 0.3
		end
	end
	local function hex(h)
		local ok, c = pcall(Color3.fromHex, h)
		return ok and c or Color3.new(1, 1, 1)
	end
	local list, lastList = {}, 0
	local function readList(now)
		local ok, v = pcall(Http.JSONDecode, Http, RS:GetAttribute("GMOVE") or "[]")
		list = {}
		for _, r in ipairs(ok and type(v) == "table" and v or {}) do
			if r.u ~= me.UserId and GM.Valid(r, now) then
				table.insert(list, r)
			end
		end
	end
	-- alert window (web evAlert): built on demand, one at a time
	local al = { gui = nil, id = nil, pick = 1, done = {} }
	local function closeAlert()
		if al.gui then
			al.gui:Destroy()
		end
		al.gui, al.id = nil, nil
	end
	local function btn(p, txt, col, fn)
		local b = Instance.new("TextButton")
		b.Size, b.Text, b.Font, b.TextSize, b.TextColor3, b.BackgroundColor3 = UDim2.new(0.5, -4, 0, 34), txt, Enum.Font.GothamBold, 14, Color3.new(1, 1, 1), hex(col)
		Instance.new("UICorner", b).CornerRadius = UDim.new(0, 8)
		b.Activated:Connect(fn)
		b.Parent = p
		return b
	end
	local function lbl(p, txt, size, col, h)
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency, l.TextWrapped, l.RichText, l.TextXAlignment = 1, true, true, Enum.TextXAlignment.Left
		l.Size, l.Font, l.TextSize, l.TextColor3, l.Text = UDim2.new(1, 0, 0, h or 18), Enum.Font.Gotham, size, col, txt
		l.AutomaticSize = Enum.AutomaticSize.Y
		l.Parent = p
		return l
	end
	local function showAlert(s, x, now)
		local id = GM.Id(x)
		if al.id == id and al.gui then
			local t = al.gui:FindFirstChild("Secs", true)
			if t then
				t.Text = ("Impact in <b>%ds</b>."):format(math.max(0, math.ceil(x.at - now)))
			end
			return
		end
		closeAlert()
		if al.done[id] then
			return
		end
		al.id, al.pick = id, 1
		local c = Data.Cities[tonumber(x.city)]
		local Tr = T.EvTier(s)
		local a = type(s.a1) == "table" and s.a1 or {}
		local cd = (tonumber(a.cd) or 0) > now
		local b = type(s.bunk) == "table" and s.bunk or {}
		local surv = 0
		pcall(function()
			local D = req("Deep")
			surv = b.inb and b.city == x.city and ((D.BUNK.surv[tonumber(b.lv) or 0] or {})[x.k] or 0) or 0
		end)
		local g = Instance.new("ScreenGui")
		g.Name, g.ResetOnSpawn, g.DisplayOrder = "EvAlert", false, 96
		local f = Instance.new("Frame", g)
		f.AnchorPoint, f.Position, f.Size = Vector2.new(0.5, 0), UDim2.new(0.5, 0, 0, 70), UDim2.fromOffset(380, 0)
		f.AutomaticSize, f.BackgroundColor3 = Enum.AutomaticSize.Y, hex("1f0a0a")
		Instance.new("UICorner", f).CornerRadius = UDim.new(0, 12)
		local sk = Instance.new("UIStroke", f)
		sk.Color, sk.Thickness = hex("dc2626"), 2
		local pd = Instance.new("UIPadding", f)
		pd.PaddingLeft, pd.PaddingRight, pd.PaddingTop, pd.PaddingBottom = UDim.new(0, 14), UDim.new(0, 14), UDim.new(0, 12), UDim.new(0, 12)
		local ll = Instance.new("UIListLayout", f)
		ll.Padding, ll.SortOrder = UDim.new(0, 6), Enum.SortOrder.LayoutOrder
		local W = req("Army").W[x.k] or { n = "Strike" }
		lbl(f, x.k == "icbm" and "<b>☠ ICBM INCOMING</b>" or ("<b>☠ %s INCOMING</b>"):format(string.upper(W.n)), 15, hex("f87171"))
		lbl(f, ("<b>%s</b> launched %s at <b>%s</b>, where you are."):format(clean(x.n, 30), x.k == "icbm" and "an ICBM" or ("a " .. string.lower(W.n)), c and c.name or "?"), 13, Color3.new(1, 1, 1))
		lbl(f, ("Impact in <b>%ds</b>."):format(math.max(0, math.ceil(x.at - now))), 13, Color3.new(1, 1, 1)).Name = "Secs"
		local row = Instance.new("Frame", f)
		row.BackgroundTransparency, row.Size, row.LayoutOrder = 1, UDim2.new(1, 0, 0, 34), 50
		local rl = Instance.new("UIListLayout", row)
		rl.FillDirection, rl.Padding = Enum.FillDirection.Horizontal, UDim.new(0, 8)
		if surv >= 1 then
			lbl(f, "🛡 You're inside your Level 4 bunker: you are safe where you are.", 12, hex("bbf7d0"))
			btn(row, "OK", "374151", function()
				al.done[id] = true
				closeAlert()
			end)
		else
			local safe = T.EvSafeN(s, tonumber(x.city), now, 6)
			if Tr and not cd and #safe > 0 then
				local tt = Tr.prep + T.EV.clr
				lbl(f, ("Air One: aboard and clear of the blast zone in %ds%s · %d escort jets"):format(tt, now + tt <= x.at and "" or " · <b>not enough time, reduced survival</b>", Tr.jets), 12, hex("fecaca"))
				local pk = Instance.new("Frame", f)
				pk.BackgroundTransparency, pk.Size, pk.LayoutOrder = 1, UDim2.new(1, 0, 0, 28), 40
				local pl = Instance.new("UIListLayout", pk)
				pl.FillDirection, pl.Padding = Enum.FillDirection.Horizontal, UDim.new(0, 6)
				local name = Instance.new("TextLabel", pk)
				name.Size, name.BackgroundTransparency, name.Font, name.TextSize, name.TextColor3, name.LayoutOrder = UDim2.new(1, -76, 1, 0), 1, Enum.Font.GothamBold, 13, Color3.new(1, 1, 1), 2
				local function paint()
					local ci = safe[al.pick]
					name.Text = ("Fly to %s (%d km)"):format(Data.Cities[ci].name, math.floor(T.Km(tonumber(x.city), ci) + 0.5))
				end
				for _, t in ipairs({ { "◀", -1, 1 }, { "▶", 1, 3 } }) do
					local b = Instance.new("TextButton", pk)
					b.Size, b.Text, b.Font, b.TextSize, b.LayoutOrder = UDim2.fromOffset(32, 28), t[1], Enum.Font.GothamBold, 14, t[3]
					b.BackgroundColor3, b.TextColor3 = hex("374151"), Color3.new(1, 1, 1)
					Instance.new("UICorner", b)
					b.Activated:Connect(function()
						al.pick = (al.pick - 1 + t[2]) % #safe + 1
						paint()
					end)
				end
				paint()
				btn(row, "✈ Evacuate on Air One", "1d4ed8", function()
					al.done[id] = true
					local _, msg = ctx.act("go", id, safe[al.pick])
					if msg then
						ctx.toast(msg)
					end
					closeAlert()
				end)
			elseif Tr and cd then
				lbl(f, ("Air One is on cooldown for %dh."):format(math.ceil((a.cd - now) / 3600)), 12, hex("fecaca"))
			end
			btn(row, "🛡 Go to the bunker", "7c2d12", function()
				if (tonumber(b.lv) or 0) >= 1 and b.city == x.city then
					al.done[id] = true
					ctx.bunk()
					closeAlert()
				else
					ctx.toast((tonumber(b.lv) or 0) >= 1 and ("Your bunker is in %s, not here"):format((Data.Cities[tonumber(b.city) or 0] or {}).name or "?") or "You don't have a bunker")
				end
			end)
		end
		g.Parent = me:WaitForChild("PlayerGui")
		al.gui = g
	end
	local acc, warned = 0, false
	return Run.Heartbeat:Connect(function(dt)
		acc += dt
		if acc < 0.1 then
			return
		end
		acc = 0
		local ok, e = pcall(function()
			local s = ctx.state()
			if type(s) ~= "table" then
				return
			end
			local now = os.time()
			-- alert (always on, also in low graphics)
			local x = GM.Alert(s, now)
			if x and not (type(s.a1) == "table" and type(s.a1.fl) == "table") then
				showAlert(s, x, now)
			elseif al.gui then
				closeAlert()
			end
			if GX.Low(UGS.SavedQualityLevel.Value) then
				hideAll()
				return
			end
			if os.clock() - lastList >= 1 then
				lastList = os.clock()
				readList(now)
			end
			-- others' motorcades and Air One flights (web g1DrawOthers, drawEvac)
			local ri = 1
			for i, c in ipairs(cars) do
				local r = list[i]
				if r then
					local a, b = unit(r.f), unit(r.t)
					local u = r.k == "a1" and now < r.o and 0 or GM.U(r, now)
					local pos = onGlobe(GX.Arc(a, b, u, 1), r.k == "a1" and 0.9 or 0.45)
					local col = r.k == "a1" and Color3.fromRGB(251, 191, 36) or Color3.fromRGB(251, 191, 36)
					c.p.Position, c.p.Transparency, c.p.Color = pos, 0, col
					c.p.Shape = r.k == "a1" and Enum.PartType.Ball or Enum.PartType.Block
					c.bb.Enabled = true
					c.tl.Text = (r.k == "a1" and "✈ AIR ONE · " or "🚙 GROUND ONE · ") .. clean(r.n, 20) .. (r.k == "a1" and now < r.o and " · boarding" or "")
					for j, ep in ipairs(c.e) do
						if j <= math.min(GM.CAP.esc, tonumber(r.j) or 0) and not (r.k == "a1" and now < r.o) then
							local an = j * math.pi / 2 + math.floor((j - 1) / 4) * 0.6 + os.clock() * 0.5
							local side = (pos - C).Unit:Cross(Vector3.yAxis)
							side = side.Magnitude > 1e-3 and side.Unit or Vector3.xAxis
							local up = side:Cross((pos - C).Unit).Unit
							ep.Position = pos + (side * math.cos(an) + up * math.sin(an)) * (0.6 + math.floor((j - 1) / 4) * 0.3)
							ep.Transparency = 0.1
						else
							ep.Transparency = 1
						end
					end
					if r.k == "a1" and now >= r.o and ri <= GM.CAP.route - 1 then -- web evDraw1: dashed route once airborne
						dash(routes[ri + 1], a, b, 0, Color3.fromRGB(251, 191, 36), 0.4)
						ri += 1
					end
				else
					c.p.Transparency, c.bb.Enabled = 1, false
					for _, ep in ipairs(c.e) do
						ep.Transparency = 1
					end
				end
			end
			for i = ri + 1, GM.CAP.route do
				for _, d in ipairs(routes[i]) do
					d.Transparency = 1
				end
			end
			-- your own route (web tripPos / evDraw1): the rest of the way, dashed; Air One blue, motorcade green, others mint
			local tp = GX.TripPos(Data, s, now)
			if tp and not tp.lcl then
				local t = s.trip
				local col = t.a1 and Color3.fromRGB(96, 165, 250) or t.mode == "g1" and Color3.fromRGB(52, 211, 153) or Color3.fromRGB(110, 231, 200)
				dash(routes[1], GX.Unit(tp.a[1], tp.a[2]), GX.Unit(tp.b[1], tp.b[2]), tp.u, col, 0.25)
			else
				local f = type(s.a1) == "table" and type(s.a1.fl) == "table" and s.a1.fl
				if f and not f.up and Data.Cities[f.city] and Data.Cities[f.to] then
					dash(routes[1], unit(f.city), unit(f.to), 0, Color3.fromRGB(96, 165, 250), 0.5)
				else
					for _, d in ipairs(routes[1]) do
						d.Transparency = 1
					end
				end
			end
			-- web drawTens: faint dashed line between the two capitals, stage colour, "⚠ Stage v" at the middle
			local L = GM.TensLines(s, GM.CAP.tens)
			local WF = req("WarFund")
			for i, t in ipairs(tens) do
				local q = L[i]
				local A = q and GX.CountryCity(Data, q.a)
				local B = q and GX.CountryCity(Data, q.b)
				if A and B then
					local st = WF.Stage(q.v)
					local col = hex(tostring(st[3]):gsub("#", ""))
					local ua, ub = GX.Unit(A.lat, A.lon), GX.Unit(B.lat, B.lon)
					dash(t.d, ua, ub, 0, col, 0.55 - math.min(1, q.v / 100) * 0.4)
					t.mid.Position = onGlobe(GX.Arc(ua, ub, 0.5, 1), 0.6)
					t.bb.Enabled, t.tl.Text, t.tl.TextColor3 = true, ("⚠ %s %d"):format(st[2], math.floor(q.v + 0.5)), col
				else
					t.bb.Enabled = false
					for _, d in ipairs(t.d) do
						d.Transparency = 1
					end
				end
			end
		end)
		if not ok and not warned then
			warned = true
			warn("GovMove client error:", e)
		end
	end)
end

return GM
