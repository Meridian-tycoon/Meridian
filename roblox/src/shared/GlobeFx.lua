-- GlobeFx: cheap client visuals (wave 13). Lazily required from Main.client.lua's Pulse task.spawn block.
-- Web sources: drawStorms (storm rings on the globe) + street rain, lnFly / lnFlyPub (strike flights and
-- interceptions from the shared feed), drawWarMarks (troop marks on countries at war), the "🛡 In bunker" pill
-- (index.html ~8297). Wave 14: troop marches (troopFly / wlMarch), oil-rig tanker shuttles (rigShip), launch trails (spLaunch) and the
-- landmark night look (landmark(.., night)). Wave 15: strike scorch marks and ICBM fallout zones (G.Scorches), street snow (G.WxKind), rig helicopter shuttles (G.RigHub/G.Shuttle). Everything is pooled and capped, turned off in low graphics, and runs on ONE throttled
-- Heartbeat that is disconnected by G.Stop(). Markers live under workspace.Planet, so they hide in street view.
local G = {}
G.CAP = { storm = 4, flight = 6, war = 12, rain = 120, troop = 15, tanker = 8, trail = 3, scorch = 8, heli = 4, icpt = 4 }
-- wave 15: strike scorch radius (web WPNCFG r, px at zoom 1) and its size on the globe (degrees per px, approximate)
G.SCR = { r = { msl = 6, clu = 14, gas = 12, nuke = 22, hbomb = 30, emp = 40, icbm = 34 }, deg = 0.12 }
G.MARCH = 3 -- seconds a troop march (web troopFly / wlMarch) takes
G.TRAIL = 5 -- seconds a launch trail (web space launch animation) climbs
G.FLY = 4 -- seconds a strike flight takes on screen
G.ICPT = 3.2 -- seconds an interception ring shows (web WPNCFG.animMs 3200)
G.LIFT = 1.2 -- arc height over the globe (studs per unit of arc)

-- low graphics (Roblox quality 1-3, not Automatic) turns all of this off, like web "low gfx"
function G.Low(q)
	q = tonumber(q) or 0
	return q >= 1 and q <= 3
end
function G.Unit(lat, lon)
	local la, lo = math.rad(lat), math.rad(lon)
	return Vector3.new(math.cos(la) * math.sin(lo), math.sin(la), math.cos(la) * math.cos(lo))
end
-- point on a raised great-circle arc from unit a to unit b at t (0..1), radius R
function G.Arc(a, b, t, R)
	local w = math.acos(math.clamp(a:Dot(b), -1, 1))
	local d = a
	if w > 1e-4 then
		d = (a * math.sin((1 - t) * w) + b * math.sin(t * w)) / math.sin(w)
	end
	return d.Unit * (R + R * 0.08 * G.LIFT * w * math.sin(math.pi * t))
end
-- biggest city of a country (strike origin point), cached
local cpos = {}
function G.CountryCity(Data, country)
	if cpos[country] ~= nil then
		return cpos[country] or nil
	end
	local best
	for _, c in ipairs(Data.Cities) do
		if c.country == country and (not best or (c.size or 0) > (best.size or 0)) then
			best = c
		end
	end
	cpos[country] = best or false
	return best
end
-- feed rows → new flights to show (not seen, recent, capped); intercepted rows stop at 80% with a burst
function G.NewFlights(rows, seen, now, live, cap)
	local out = {}
	for _, r in ipairs(rows or {}) do
		local id = r.id or (tostring(r.t) .. tostring(r.c))
		if not seen[id] then
			seen[id] = true
			if (tonumber(r.t) or 0) > now - 30 and live + #out < (cap or G.CAP.flight) then
				table.insert(out, { c = r.c, f = r.f, icpt = r.i == 1, n = math.clamp(tonumber(r.n) or 1, 1, 3) })
			end
		end
	end
	return out
end
-- countries to mark: level 3+ wars (clashes / war), highest level wins, capped
function G.WarMarks(wars, cap)
	local m, n = {}, 0
	for _, w in ipairs(wars or {}) do
		local l = tonumber(w.l) or 0
		if l >= 3 then
			for _, c in ipairs({ w.a, w.b }) do
				if type(c) == "string" and (not m[c] or m[c] < l) then
					if not m[c] then
						if n >= (cap or G.CAP.war) then
							break
						end
						n += 1
					end
					m[c] = l
				end
			end
		end
	end
	return m
end
-- web bunker pill text (index.html ~8297), nil when not inside
function G.BunkPill(s, adOn)
	local b = type(s) == "table" and type(s.bunk) == "table" and s.bunk
	if not (b and b.inb and (tonumber(b.lv) or 0) > 0) then
		return nil
	end
	return ("🛡 In bunker · L%d%s"):format(b.lv, adOn and " · air defense on" or "")
end

-- wave 14 -----------------------------------------------------------------------------------------------
-- troop links (web troopFly / wlMarch callers): garrisons abroad (agSend / agHome) and your army joining a war side (warJoin, agDefend)
function G.TroopLinks(s)
	local out = {}
	local p = type(s) == "table" and type(s.pol) == "table" and s.pol or {}
	local pc = p.c
	if type(pc) ~= "string" then
		return out
	end
	local m = type(p.mil) == "table" and p.mil or {}
	for n, v in pairs(type(m.agar) == "table" and m.agar or {}) do
		if (tonumber(v) or 0) > 0 and type(n) == "string" then
			out[pc .. ">" .. n] = true
		end
	end
	for _, w in ipairs(type(s.wars) == "table" and s.wars or {}) do
		local sd = type(w) == "table" and type(w.al) == "table" and w.al[pc]
		if sd and type(w[sd]) == "string" and w.a ~= pc and w.b ~= pc then
			out[pc .. ">" .. w[sd]] = true
		end
	end
	return out
end
-- new links march out, dropped links march home (web agHome troopFly(n, pc))
function G.MarchDiff(prev, now)
	local out = {}
	for k in pairs(now) do
		if not prev[k] then
			local a, b = k:match("^(.-)>(.+)$")
			table.insert(out, { a, b })
		end
	end
	for k in pairs(prev) do
		if not now[k] then
			local a, b = k:match("^(.-)>(.+)$")
			table.insert(out, { b, a })
		end
	end
	table.sort(out, function(x, y)
		return x[1] .. x[2] < y[1] .. y[2]
	end)
	return out
end
-- living-war fronts (web wlDraw march arrows): the pushing side's capital toward the city being fought over
function G.Fronts(s, cap)
	local out = {}
	for _, w in ipairs(type(s) == "table" and type(s.wars) == "table" and s.wars or {}) do
		if #out >= (cap or 4) then
			break
		end
		if type(w) == "table" and (tonumber(w.l) or 0) >= 3 and type(w.bt) == "table" and tonumber(w.bt.c) then
			local sd = w.bt.s == "b" and "b" or "a"
			if type(w[sd]) == "string" then
				table.insert(out, { from = w[sd], c = tonumber(w.bt.c) })
			end
		end
	end
	return out
end
-- tankers at sea (web rigShip: out to the depot city by r.sh, back empty until t.back): {rig, to, t (0..1), back}
function G.Tankers(s, now, memo, cap)
	local out = {}
	memo = memo or {}
	for _, r in ipairs(type(s) == "table" and type(s.rigs) == "table" and s.rigs or {}) do
		if type(r) == "table" and tonumber(r.lat) and tonumber(r.lon) then
			for _, sh in ipairs(type(r.sh) == "table" and r.sh or {}) do
				if type(sh) == "table" and sh.tk then
					memo[tostring(r.id) .. "/" .. tostring(sh.tk)] = { to = sh.to, t = sh.t, arr = sh.arr }
				end
			end
			for _, t in ipairs(type(r.tk) == "table" and r.tk or {}) do
				local m = type(t) == "table" and memo[tostring(r.id) .. "/" .. tostring(t.id)]
				local back = type(t) == "table" and tonumber(t.back) or 0
				if m and back > now and #out < (cap or G.CAP.tanker) then
					local t0, arr = tonumber(m.t) or now, tonumber(m.arr) or now
					if now < arr then
						table.insert(out, { r = r, to = m.to, k = math.clamp((now - t0) / math.max(1, arr - t0), 0, 1) })
					else
						table.insert(out, { r = r, to = m.to, k = 1 - math.clamp((now - arr) / math.max(1, back - arr), 0, 1), back = true })
					end
				end
			end
		end
	end
	return out
end
-- your launches since you joined (s.space.log newest first, web spLaunch draws the rocket from the spaceport)
function G.NewLaunches(s, since, seen, cap)
	local out = {}
	local lg = type(s) == "table" and type(s.space) == "table" and type(s.space.log) == "table" and s.space.log or {}
	for _, x in ipairs(lg) do
		local id = tostring(x.t) .. "/" .. tostring(x.city)
		if type(x) == "table" and (tonumber(x.t) or 0) > since and not seen[id] and #out < (cap or G.CAP.trail) then
			seen[id] = true
			table.insert(out, { city = tonumber(x.city), ok = x.ok and true or false })
		end
	end
	return out
end
-- wave 15: interception rings (web drawStrikes m.icpt: a blue ring growing over the city for animMs with "🛡 INTERCEPTED").
-- Army.Intercept writes s.pol.mil.icpt {city, t}; rows younger than `since` seconds ago and not seen yet are new. {ci}
function G.NewIcpt(s, now, seen, cap, since)
	local out = {}
	local m = type(s) == "table" and type(s.pol) == "table" and type(s.pol.mil) == "table" and s.pol.mil
	for _, x in ipairs(m and type(m.icpt) == "table" and m.icpt or {}) do
		local ci, t = type(x) == "table" and tonumber(x.city), type(x) == "table" and tonumber(x.t)
		local id = tostring(ci) .. "/" .. tostring(t) .. "/" .. tostring(x.n or "")
		if ci and t and now - t <= (since or 30) and t <= now + 5 and not seen[id] and #out < (cap or G.CAP.icpt) then
			seen[id] = true
			table.insert(out, { ci = ci })
		end
	end
	return out
end
-- wave 15: the God's Scythe orbit view (web scyLayer / scyWhere / scyPos / scyCtr): the dev's Scythe circles the globe once every
-- SCY.per seconds (lon sweeps -180..180, lat 51.6 x sin), or hovers over the parked country's size-weighted centre. Your own Scythe
-- (dev save s.scy) or the one in the player directory (PDIR rows sy = in orbit until, pk/pt = parked). Returns {lat, lon} or nil.
G.SCY = { per = 180, lat = 51.6, alt = 1.25 }
local ctrC = {}
function G.Ctr(Data, n)
	if ctrC[n] then
		return ctrC[n]
	end
	local w, x, y = 0, 0, 0
	for _, c in ipairs(Data.Cities) do
		if c.country == n then
			local k = math.max(1, tonumber(c.size) or 1)
			w, x, y = w + k, x + c.lon * k, y + c.lat * k
		end
	end
	if w == 0 then
		return nil
	end
	ctrC[n] = { lat = y / w, lon = x / w }
	return ctrC[n]
end
function G.ScyPos(t)
	local ph = (t % G.SCY.per) / G.SCY.per
	return { lon = ph * 360 - 180, lat = G.SCY.lat * math.sin(ph * 2 * math.pi) }
end
function G.ScyAt(Data, s, pdir, t)
	local z = type(s) == "table" and type(s.scy) == "table" and s.scy
	local on, pk = false, nil
	if z and z.on == true and (tonumber(z.till) or 0) > t then
		on, pk = true, type(z.pk) == "string" and z.pk or nil
	else
		for _, e in ipairs(type(pdir) == "table" and pdir or {}) do
			if type(e) == "table" and (tonumber(e.sy) or 0) > t then
				on = true
				pk = type(e.pk) == "string" and (tonumber(e.pt) or 0) > t and e.pk or nil
				break
			end
		end
	end
	if not on then
		return nil
	end
	local c = pk and G.Ctr(Data, pk)
	return c or G.ScyPos(t), c ~= nil
end
-- landmark night look (web landmark(n, x, z, night)): darker day colours, warm ring lights on the CN Tower and Space Needle decks
G.NIGHT = { ["6e5b49"] = "4a3d30", c3c6ca = "7d8186", ["9aa0a6"] = "555a5f", eef0f2 = "8a8e92", cdb677 = "6a6350", ["9fb4c7"] = "56606b" }
G.RING = { cn = { y = 342.6 / 555, r = 15.2 / 555, h = 3.2 / 555 }, needle = { y = 148.5 / 184, r = 21.7 / 184, h = 2 / 184 } }
function G.IsNight(h) -- web nightNow: 19:00 to 06:00 local time
	h = tonumber(h) or 12
	return h >= 19 or h < 6
end
function G.NightHex(hex)
	return G.NIGHT[string.lower(tostring(hex))]
end

local conn, sfeedConn
-- wave 15: lingering strike scorches (web drawStrikes: dark core, fading over the strike's days) and ICBM fallout zones (web unhOn:
-- "UNINHABITABLE" under the ICBM scorch; here every s.unh city still under fallout). {ci, deg, fade (0..1), unh}
function G.Scorches(s, now, cap)
	local out, seen = {}, {}
	cap = cap or G.CAP.scorch
	local m = type(s) == "table" and type(s.pol) == "table" and type(s.pol.mil) == "table" and s.pol.mil
	for _, x in ipairs(m and type(m.strikes) == "table" and m.strikes or {}) do
		local ci, t, till = type(x) == "table" and tonumber(x.city), type(x) == "table" and tonumber(x.t), type(x) == "table" and tonumber(x.till)
		local r = type(x) == "table" and G.SCR.r[x.k]
		if ci and t and till and r and now < till and till > t and #out < cap then
			local key = tostring(ci)
			local unh = x.k == "icbm" and type(s.unh) == "table" and (tonumber(s.unh[key]) or 0) > now or nil
			table.insert(out, { ci = ci, deg = r * G.SCR.deg, fade = math.clamp((till - now) / (till - t), 0, 1), unh = unh })
			seen[key] = true
		end
	end
	for key, u in pairs(type(s) == "table" and type(s.unh) == "table" and s.unh or {}) do
		if not seen[key] and (tonumber(u) or 0) > now and tonumber(key) and #out < cap then
			table.insert(out, { ci = tonumber(key), deg = G.SCR.r.icbm * G.SCR.deg, fade = 1, unh = true })
		end
	end
	return out
end
-- wave 15: rig helicopter shuttles (web drawRigs: 🚁 to the nearest habitable city and back every RIGCFG.heliS = 40 s, offset by r.id x 3)
G.RIG = { heliS = 40 }
function G.RigHub(Data, r, s, now)
	local best, bd = nil, math.huge
	local la, lo = math.rad(tonumber(r.lat) or 0), math.rad(tonumber(r.lon) or 0)
	for i, c in ipairs(Data.Cities) do
		if not (type(s) == "table" and type(s.unh) == "table" and (tonumber(s.unh[tostring(i)]) or 0) > now) then
			local cb, ca = math.rad(c.lat), math.rad(c.lon)
			local d = math.acos(math.clamp(math.sin(la) * math.sin(cb) + math.cos(la) * math.cos(cb) * math.cos(ca - lo), -1, 1))
			if d < bd then
				best, bd = i, d
			end
		end
	end
	return best
end
-- 0 at the rig, 1 at the hub, back again (web sh(sec, off))
function G.Shuttle(sec, off, t)
	local u = ((t + off) % sec) / sec
	return u < 0.5 and u * 2 or 2 - u * 2
end
-- inverse of G.Unit: a unit vector from the globe centre to lat, lon in degrees (the Planet does not rotate; the camera does)
function G.LatLon(u)
	return math.deg(math.asin(math.clamp(u.Y, -1, 1))), math.deg(math.atan2(u.X, u.Z))
end
-- one-shot globe pick (web map click modes _rigPick / mbaMap): the next click or tap on workspace.Planet calls cb(lat, lon);
-- Escape or a second call cancels. Returns a cancel function.
local pickConn
function G.Pick(Config, cb)
	if pickConn then
		pickConn:Disconnect()
		pickConn = nil
	end
	local UIS = game:GetService("UserInputService")
	pickConn = UIS.InputBegan:Connect(function(io, gp)
		if io.KeyCode == Enum.KeyCode.Escape then
			pickConn:Disconnect()
			pickConn = nil
			return
		end
		if gp or not (io.UserInputType == Enum.UserInputType.MouseButton1 or io.UserInputType == Enum.UserInputType.Touch) then
			return
		end
		local cam, planet = workspace.CurrentCamera, workspace:FindFirstChild("Planet")
		if not (cam and planet) then
			return
		end
		local ray = cam:ViewportPointToRay(io.Position.X, io.Position.Y)
		local rp = RaycastParams.new()
		rp.FilterType, rp.FilterDescendantsInstances = Enum.RaycastFilterType.Include, { planet }
		local hit = workspace:Raycast(ray.Origin, ray.Direction * 5000, rp)
		if hit then
			pickConn:Disconnect()
			pickConn = nil
			cb(G.LatLon((hit.Position - Config.GlobeCenter).Unit))
		end
	end)
	return function()
		if pickConn then
			pickConn:Disconnect()
			pickConn = nil
		end
	end
end
-- web street weather (3682): a storm over a city above 48° latitude snows, elsewhere it rains
function G.WxKind(lat)
	return math.abs(tonumber(lat) or 0) > 48 and "snow" or "rain"
end
function G.Stop()
	if conn then
		conn:Disconnect()
		conn = nil
	end
	if sfeedConn then
		sfeedConn:Disconnect()
		sfeedConn = nil
	end
end

-- ctx = { state = fn, Data, Config, GX (WorldExtras), Deep }
-- web tripPos (Travel): where your trip is now, {a = from lat/lon, b = to lat/lon, u = 0..1}; nil when not travelling
function G.TripPos(Data, s, now)
	local t = type(s) == "table" and s.trip
	if type(t) ~= "table" then
		return nil
	end
	local fc, tc = Data.Cities[tonumber(t.from) or 0], Data.Cities[tonumber(t.to) or 0]
	if not (fc and tc) then
		return nil
	end
	local dep, arr = tonumber(t.dep) or now, tonumber(t.arr) or now
	local u = arr > dep and math.clamp((now - dep) / (arr - dep), 0, 1) or 1
	if t.lcl then
		return { a = { tonumber(t.flat) or fc.lat, tonumber(t.flon) or fc.lon }, b = { tonumber(t.lat) or tc.lat, tonumber(t.lon) or tc.lon }, u = u, lcl = true }
	end
	return { a = { fc.lat, fc.lon }, b = { tc.lat, tc.lon }, u = u }
end
function G.Client(ctx)
	G.Stop()
	local RS = game:GetService("ReplicatedStorage")
	local Http = game:GetService("HttpService")
	local Run = game:GetService("RunService")
	local me = game:GetService("Players").LocalPlayer
	local Data, Config, GX = ctx.Data, ctx.Config, ctx.GX
	local C, R = Config.GlobeCenter, Config.GlobeRadius
	local planet = workspace:WaitForChild("Planet")
	local root = Instance.new("Folder")
	root.Name, root.Parent = "GlobeFx", planet
	local function part(col, size, shape)
		local p = Instance.new("Part")
		p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
		p.Material, p.Color, p.Size, p.Shape = Enum.Material.Neon, col, size, shape or Enum.PartType.Ball
		p.Transparency = 1
		p.Parent = root
		return p
	end
	-- pools
	local storms, flights, wars = {}, {}, {}
	for i = 1, G.CAP.storm do
		storms[i] = part(Color3.fromRGB(120, 170, 230), Vector3.new(1, 0.2, 1), Enum.PartType.Cylinder)
	end
	for i = 1, G.CAP.flight do
		flights[i] = { p = part(Color3.fromRGB(255, 120, 60), Vector3.new(0.9, 0.9, 0.9)), b = part(Color3.fromRGB(255, 210, 90), Vector3.new(1, 1, 1)) }
	end
	for i = 1, G.CAP.war do
		wars[i] = part(Color3.fromRGB(216, 74, 74), Vector3.new(1.4, 1.4, 1.4))
	end
	local troops, tankers, trails, scorch, helis, hubs = {}, {}, {}, {}, {}, {}
	for i = 1, G.CAP.heli do
		helis[i] = part(Color3.fromRGB(250, 204, 21), Vector3.new(0.35, 0.35, 0.35))
	end
	for i = 1, G.CAP.scorch do
		scorch[i] = part(Color3.fromRGB(40, 16, 8), Vector3.new(0.1, 1, 1), Enum.PartType.Cylinder)
		scorch[i].Material = Enum.Material.SmoothPlastic
	end
	for i = 1, G.CAP.troop do
		troops[i] = part(Color3.fromRGB(74, 222, 128), Vector3.new(0.5, 0.5, 0.5))
	end
	for i = 1, G.CAP.tanker do
		tankers[i] = part(Color3.fromRGB(30, 41, 59), Vector3.new(0.7, 0.35, 0.35), Enum.PartType.Block)
		tankers[i].Material = Enum.Material.SmoothPlastic
	end
	for i = 1, G.CAP.trail do
		local tr = { p = part(Color3.fromRGB(255, 255, 255), Vector3.new(0.6, 0.6, 0.6)), d = {} }
		for j = 1, 5 do
			tr.d[j] = part(Color3.fromRGB(255, 170, 60), Vector3.new(0.4, 0.4, 0.4))
		end
		trails[i] = tr
	end
	-- the God's Scythe (wave 15 orbit view): a dark body with a spinning cyan ring, hidden until G.ScyAt says it is up
	local tripM = part(Color3.fromRGB(110, 231, 200), Vector3.new(1.1, 1.1, 1.1)) -- web trip marker (tripPos), one pooled part
	tripM.Material = Enum.Material.SmoothPlastic -- solid mint, no bloom glow (Mark 12-20: 0.7 invisible, 2.2 neon too big and glowy)
	local tripL = Instance.new("BillboardGui")
	tripL.Size, tripL.StudsOffset, tripL.AlwaysOnTop, tripL.LightInfluence, tripL.Enabled = UDim2.fromOffset(84, 22), Vector3.new(0, 1.6, 0), true, 0, false
	tripL.Adornee, tripL.Parent = tripM, tripM
	do
		local l = Instance.new("TextLabel")
		l.Size, l.BackgroundColor3, l.TextColor3, l.Font, l.TextSize, l.Text = UDim2.fromScale(1, 1), Color3.fromRGB(15, 118, 110), Color3.new(1, 1, 1), Enum.Font.GothamBold, 12, "✈ You"
		l.Parent = tripL
		local cr = Instance.new("UICorner")
		cr.CornerRadius, cr.Parent = UDim.new(1, 0), l
	end
	local scyM = { b = part(Color3.fromRGB(30, 41, 59), Vector3.new(0.9, 0.5, 0.5), Enum.PartType.Block), r = part(Color3.fromRGB(103, 232, 249), Vector3.new(0.08, 1.6, 1.6), Enum.PartType.Cylinder), at = nil }
	scyM.b.Material = Enum.Material.Metal
	-- interception rings (wave 15): pooled flat blue rings with a pooled "🛡 INTERCEPTED" label
	local ix = { pool = {}, seen = {} }
	for i = 1, G.CAP.icpt do
		local rp = part(Color3.fromRGB(56, 189, 248), Vector3.new(0.1, 1, 1), Enum.PartType.Cylinder)
		local bb = Instance.new("BillboardGui")
		bb.Size, bb.AlwaysOnTop, bb.StudsOffsetWorldSpace, bb.Enabled = UDim2.fromOffset(120, 18), true, Vector3.new(0, 0, 0), false
		local tl = Instance.new("TextLabel")
		tl.Size, tl.BackgroundTransparency, tl.Text, tl.TextColor3, tl.Font, tl.TextScaled = UDim2.fromScale(1, 1), 1, "🛡 INTERCEPTED", Color3.fromRGB(56, 189, 248), Enum.Font.GothamBold, true
		tl.Parent, bb.Adornee, bb.Parent = bb, rp, rp
		ix.pool[i] = { p = rp, bb = bb, tl = tl }
	end
	local marches, links, joinT, lseen, tmemo, frontT = {}, nil, os.time(), {}, {}, 0
	local function march(a, b, n, col)
		local fa, fb = G.CountryCity(Data, a), type(b) == "number" and Data.Cities[b] or G.CountryCity(Data, b)
		if not (fa and fb) then
			return
		end
		for k = 1, n do
			for _, d in ipairs(troops) do
				if d:GetAttribute("busy") ~= true then
					d:SetAttribute("busy", true)
					d.Color = col
					table.insert(marches, { p = d, a = G.Unit(fa.lat, fa.lon), b = G.Unit(fb.lat, fb.lon), t0 = os.clock() + k * 0.18 })
					break
				end
			end
		end
	end
	local lmDone, lmKey, lmScan = setmetatable({}, { __mode = "k" }), nil, 0
	local function lmNight(on, sc)
		-- landmarks are direct children of workspace.Streets["City"..i] (MapTiles.Landmarks); never scan the whole workspace
		local sf = workspace:FindFirstChild("Streets")
		local cm = sf and sc and sf:FindFirstChild("City" .. tostring(sc))
		for _, m in ipairs(cm and cm:GetChildren() or {}) do
			if m:IsA("Model") and m.Name:sub(1, 9) == "Landmark_" and lmDone[m] ~= on then
				lmDone[m] = on
				local kind = m.Name:sub(10)
				for _, q in ipairs(m:GetDescendants()) do
					if q:IsA("BasePart") and q.Material ~= Enum.Material.Neon then
						local day = q:GetAttribute("dayHex") or q.Color:ToHex()
						q:SetAttribute("dayHex", day)
						local nh = G.NightHex(day)
						q.Color = Color3.fromHex(on and nh or day)
					end
				end
				local ring = m:FindFirstChild("NightRing")
				local R = G.RING[kind]
				if R and on and not ring then
					local cf, sz = m:GetBoundingBox()
					local H = sz.Y
					ring = Instance.new("Part")
					ring.Name, ring.Anchored, ring.CanCollide, ring.CanQuery, ring.CanTouch, ring.CastShadow = "NightRing", true, false, false, false, false
					ring.Shape, ring.Material, ring.Color = Enum.PartType.Cylinder, Enum.Material.Neon, Color3.fromHex("ffd98a")
					ring.Size = Vector3.new(math.max(0.2, R.h * H), 2 * R.r * H, 2 * R.r * H)
					ring.CFrame = CFrame.new(cf.Position.X, cf.Position.Y - H / 2 + R.y * H, cf.Position.Z) * CFrame.Angles(0, 0, math.rad(90))
					ring.Parent = m
				elseif ring and not on then
					ring:Destroy()
				end
			end
		end
	end
	-- rain: one emitter on a part above the camera, only in street view under a storm
	local rainP = Instance.new("Part")
	rainP.Anchored, rainP.CanCollide, rainP.CanQuery, rainP.CanTouch, rainP.Transparency = true, false, false, false, 1
	rainP.Size = Vector3.new(160, 1, 160)
	local rain = Instance.new("ParticleEmitter")
	rain.Texture, rain.Rate, rain.Lifetime, rain.Speed = "rbxasset://textures/particles/sparkles_main.dds", 0, NumberRange.new(1.2), NumberRange.new(90)
	rain.EmissionDirection, rain.Size, rain.Color = Enum.NormalId.Bottom, NumberSequence.new(0.25), ColorSequence.new(Color3.fromRGB(170, 200, 235))
	rain.LightEmission, rain.Enabled = 0.2, false
	rain.Parent = rainP
	rainP.Parent = workspace
	local pill = Instance.new("TextLabel")
	pill.Size, pill.Position, pill.AnchorPoint = UDim2.fromOffset(260, 30), UDim2.new(0.5, 0, 0, 96), Vector2.new(0.5, 0)
	pill.BackgroundColor3, pill.TextColor3, pill.Font, pill.TextSize = Color3.fromHex("14532d"), Color3.fromHex("bbf7d0"), Enum.Font.GothamBold, 14
	pill.Visible = false
	Instance.new("UICorner", pill).CornerRadius = UDim.new(1, 0)
	local sg = Instance.new("ScreenGui")
	sg.Name, sg.ResetOnSpawn, sg.DisplayOrder = "GlobeFxGui", false, 20
	pill.Parent = sg
	sg.Parent = me:WaitForChild("PlayerGui")

	local live, seen, acc, slow = {}, {}, 0, 1
	local first = true
	local function feed()
		local ok, v = pcall(Http.JSONDecode, Http, RS:GetAttribute("SFEED") or "[]")
		local add = G.NewFlights(ok and type(v) == "table" and v or {}, seen, os.time(), #live, G.CAP.flight)
		if first then -- rows already there on join are history, not new launches
			first, add = false, {}
		end
		for _, f in ipairs(add) do
			local tc = Data.Cities[tonumber(f.c) or 0]
			local fc = G.CountryCity(Data, f.f)
			if tc and fc then
				for _, slot in ipairs(flights) do
					if not slot.busy then
						slot.busy, slot.a, slot.b, slot.t0, slot.icpt = true, G.Unit(fc.lat, fc.lon), G.Unit(tc.lat, tc.lon), os.clock(), f.icpt
						table.insert(live, slot)
						break
					end
				end
			end
		end
	end
	sfeedConn = RS:GetAttributeChangedSignal("SFEED"):Connect(feed)
	feed()
	local UGS = UserSettings():GetService("UserGameSettings")
	local warned = {}
	local function warnOnce(tag, e)
		local k = tag .. tostring(e)
		if not warned[k] then
			warned[k] = true
			warn("GlobeFx " .. tag .. " error:", e)
		end
	end
	conn = Run.Heartbeat:Connect(function(dt)
		local low = G.Low(UGS.SavedQualityLevel.Value)
		local okF, eF = pcall(function()
			-- flights (every frame while any is live)
			for i = #live, 1, -1 do
				local f = live[i]
				local t = (os.clock() - f.t0) / G.FLY
				local stop = f.icpt and 0.8 or 1
				if low or t >= stop + 0.25 then
					f.p.Transparency, f.b.Transparency, f.busy = 1, 1, false
					table.remove(live, i)
				elseif t >= stop then -- burst: interception (yellow puff mid-air) or impact
					local k = (t - stop) / 0.25
					f.p.Transparency = 1
					f.b.Position = C + G.Arc(f.a, f.b, stop, R)
					f.b.Size = Vector3.one * (1 + 5 * k)
					f.b.Color = f.icpt and Color3.fromRGB(255, 230, 120) or Color3.fromRGB(255, 90, 40)
					f.b.Transparency = 0.2 + 0.8 * k
				else
					f.p.Position, f.p.Transparency = C + G.Arc(f.a, f.b, t, R), 0
				end
			end
			-- troop marches (web troopFly): dots along a low arc, staggered
			for i = #marches, 1, -1 do
				local mm = marches[i]
				local t = (os.clock() - mm.t0) / G.MARCH
				if low or t >= 1 then
					mm.p.Transparency = 1
					mm.p:SetAttribute("busy", false)
					table.remove(marches, i)
				elseif t >= 0 then
					mm.p.Position, mm.p.Transparency = C + G.Arc(mm.a, mm.b, t, R) * (1 - 0.03 * math.sin(math.pi * t)), 0.1
				end
			end
			-- God's Scythe: placed every frame from the last G.ScyAt answer (orbit moves smoothly with the clock)
			if scyM.on and not low then
				local now2 = workspace:GetServerTimeNow()
				local q = scyM.pk or G.ScyPos(now2)
				local u = G.Unit(q.lat, q.lon)
				local P = C + u * (R * G.SCY.alt)
				scyM.b.CFrame = CFrame.lookAt(P, P + u) * CFrame.Angles(0, 0, now2 % (2 * math.pi))
				scyM.r.CFrame = CFrame.lookAt(P, P + u) * CFrame.Angles(0, math.rad(90), 0) * CFrame.Angles(now2 * 2 % (2 * math.pi), 0, 0)
				scyM.b.Transparency, scyM.r.Transparency = 0, 0.2
			elseif scyM.b.Transparency < 1 then
				scyM.b.Transparency, scyM.r.Transparency = 1, 1
			end
			-- interception rings: grow from 0.3R to 1.7R and fade over G.ICPT (web drawStrikes m.icpt)
			for _, r in ipairs(ix.pool) do
				if r.busy then
					local k = (os.clock() - r.t0) / G.ICPT
					if low or k >= 1 then
						r.busy, r.p.Transparency, r.bb.Enabled = false, 1, false
					else
						local d = R * 0.06 * (0.3 + 1.4 * k)
						r.p.Size = Vector3.new(0.1, d, d)
						r.p.CFrame = CFrame.lookAt(C + r.u * (R + 0.8), C + r.u * (R + 3)) * CFrame.Angles(0, math.rad(90), 0)
						r.p.Transparency = 0.3 + 0.7 * k
						r.bb.Enabled, r.tl.TextTransparency = true, k
					end
				end
			end
			-- launch trails: rocket climbing from the spaceport with a fading exhaust trail
			for _, tr in ipairs(trails) do
				if tr.busy then
					local t = (os.clock() - tr.t0) / G.TRAIL
					if low or t >= 1 then
						tr.busy, tr.p.Transparency = false, 1
						for _, d in ipairs(tr.d) do
							d.Transparency = 1
						end
					else
						local function at(k)
							k = math.max(0, k)
							return C + tr.u * (R + R * 0.35 * k * k) + tr.side * (R * 0.12 * k * k)
						end
						tr.p.Position, tr.p.Transparency = at(t), 0
						tr.p.Color = (not tr.ok and t > 0.6) and Color3.fromRGB(255, 80, 40) or Color3.fromRGB(255, 255, 255)
						for j, d in ipairs(tr.d) do
							d.Position, d.Transparency = at(t - j * 0.05), 0.3 + j * 0.13
						end
					end
				end
			end
		end)
		if not okF then
			warnOnce("frame", eF)
		end
		acc += dt
		if acc < slow then
			return
		end
		acc = 0
		local okS, eS = pcall(function()
			local s = ctx.state() or {}
			local now = os.time()
			-- storms on the globe (web drawStorms): flat rings at each active storm's drifting centre
			local list = low and {} or GX.Storms(now)
			for i, p in ipairs(storms) do
				local x = list[i]
				if x then
					local lon, lat = GX.StormCenter(x, now)
					local u = G.Unit(lat, lon)
					local d = x.rad / 57.3 * R * 2
					p.Size = Vector3.new(0.2, d, d)
					p.CFrame = CFrame.lookAt(C + u * (R + 0.3), C + u * (R + 2)) * CFrame.Angles(0, math.rad(90), 0) * CFrame.Angles(now % 360 * x.spin, 0, 0)
					p.Transparency = 0.7
				else
					p.Transparency = 1
				end
			end
			-- strike scorches and ICBM fallout zones (wave 15): dark discs fading over the strike's days, a yellow-green zone under fallout
			local scl = low and {} or G.Scorches(s, now, G.CAP.scorch)
			for i, p in ipairs(scorch) do
				local x = scl[i]
				local c = x and Data.Cities[x.ci]
				if c then
					local u = G.Unit(c.lat, c.lon)
					local d = x.deg / 57.3 * R * 2
					p.Size = Vector3.new(0.1, d, d)
					p.CFrame = CFrame.lookAt(C + u * (R + 0.12), C + u * (R + 2)) * CFrame.Angles(0, math.rad(90), 0)
					p.Color = x.unh and Color3.fromRGB(163, 190, 40) or Color3.fromRGB(40, 16, 8)
					p.Transparency = x.unh and 0.45 or (0.75 - 0.5 * x.fade)
				else
					p.Transparency = 1
				end
			end
			-- war marks (web drawWarMarks): a pulsing dot on the biggest city of each country at clashes / war
			local wm, i = low and {} or G.WarMarks(s.wars, G.CAP.war), 0
			for c, l in pairs(wm) do
				local cc = G.CountryCity(Data, c)
				if cc then
					i += 1
					local p = wars[i]
					p.Position = C + G.Unit(cc.lat, cc.lon) * (R + 0.6)
					p.Color = l >= 4 and Color3.fromRGB(155, 17, 17) or Color3.fromRGB(216, 74, 74)
					p.Transparency = 0.25 + 0.35 * (now % 2)
				end
			end
			for j = i + 1, #wars do
				wars[j].Transparency = 1
			end
			-- garrisons and war alliances: a march out on a new link, home on a dropped one (first look is history)
			local now2 = G.TroopLinks(s)
			if links and not low then
				for _, d in ipairs(G.MarchDiff(links, now2)) do
					march(d[1], d[2], 5, Color3.fromRGB(74, 222, 128))
				end
			end
			links = now2
			-- living-war fronts: every 8 s a short column from the pushing side toward the battle city
			if not low and now - frontT >= 8 then
				frontT = now
				for _, f in ipairs(G.Fronts(s, 3)) do
					march(f.from, f.c, 3, Color3.fromRGB(216, 74, 74))
				end
			end
			-- tanker shuttles between your oil rigs and the depot cities they ship to
			local tk = low and {} or G.Tankers(s, now, tmemo, G.CAP.tanker)
			for i2, p in ipairs(tankers) do
				local x = tk[i2]
				local tc = x and Data.Cities[tonumber(x.to) or 0]
				if tc then
					local a, b = G.Unit(x.r.lat, x.r.lon), G.Unit(tc.lat, tc.lon)
					local pos = C + G.Arc(a, b, x.k, R).Unit * (R + 0.15)
					local nxt = C + G.Arc(a, b, math.clamp(x.k + (x.back and -0.01 or 0.01), 0, 1), R).Unit * (R + 0.15)
					p.CFrame = CFrame.lookAt(pos, pos + (nxt - pos).Unit)
					p.Transparency = 0
				else
					p.Transparency = 1
				end
			end
			do -- your trip on the globe (web tripPos): a mint dot moving along the arc between the two cities
				local tp = G.TripPos(Data, s, os.time())
				if tp then
					local a, b = G.Unit(tp.a[1], tp.a[2]), G.Unit(tp.b[1], tp.b[2])
					tripM.Position = C + G.Arc(a, b, tp.u, R).Unit * (R + 1.2)
					tripM.Transparency, tripL.Enabled = 0, true
				else
					tripM.Transparency, tripL.Enabled = 1, false
				end
			end
			-- helicopter shuttles from each rig to its nearest habitable city (hub cached per rig for 60 s)
			local hi = 0
			for _, r in ipairs(not low and type(s.rigs) == "table" and s.rigs or {}) do
				if type(r) == "table" and tonumber(r.lat) and tonumber(r.lon) and hi < G.CAP.heli then
					local hk = tostring(r.id) .. "@" .. tostring(r.lat) .. "," .. tostring(r.lon)
					local hb = hubs[hk]
					if not hb or now - hb.t >= 60 then
						hb = { c = G.RigHub(Data, r, s, now), t = now }
						hubs[hk] = hb
					end
					local hc = hb.c and Data.Cities[hb.c]
					if hc then
						hi += 1
						local a, b = G.Unit(r.lat, r.lon), G.Unit(hc.lat, hc.lon)
						helis[hi].CFrame = CFrame.new(C + G.Arc(a, b, G.Shuttle(G.RIG.heliS, (tonumber(r.id) or 0) * 3, os.clock()), R).Unit * (R + 0.35))
						helis[hi].Transparency = 0
					end
				end
			end
			for i3 = hi + 1, G.CAP.heli do
				helis[i3].Transparency = 1
			end
			-- launch trails for your launches since you joined
			if not low then
				for _, l in ipairs(G.NewLaunches(s, joinT, lseen, G.CAP.trail)) do
					local c = Data.Cities[l.city or 0]
					for _, tr in ipairs(trails) do
						if c and not tr.busy then
							local u = G.Unit(c.lat, c.lon)
							tr.busy, tr.t0, tr.u, tr.ok = true, os.clock(), u, l.ok
							local e = Vector3.new(0, 1, 0)
							tr.side = (math.abs(u:Dot(e)) > 0.95 and Vector3.new(1, 0, 0) or e:Cross(u).Unit)
							break
						end
					end
				end
			end
			-- God's Scythe orbit view: your own (dev) or the directory's, parked = hover over that country
			do
				local okP, pd = pcall(function()
					return require(script.Parent:WaitForChild("Commons")).Attr("PDIR")
				end)
				local t2 = workspace:GetServerTimeNow()
				local at, parked = nil, false
				if not low then
					at, parked = G.ScyAt(Data, s, okP and pd or nil, t2)
				end
				scyM.on = at ~= nil
				scyM.pk = parked and at or nil
			end
			-- interception rings for your own interceptions (Army.Intercept writes s.pol.mil.icpt)
			for _, x in ipairs(low and {} or G.NewIcpt(s, now, ix.seen, G.CAP.icpt, 30)) do
				local c = Data.Cities[x.ci]
				for _, r in ipairs(ix.pool) do
					if c and not r.busy then
						r.busy, r.t0, r.u = true, os.clock(), G.Unit(c.lat, c.lon)
						r.bb.StudsOffsetWorldSpace = r.u * 2.5
						break
					end
				end
			end
			-- landmark night look in street view (web landmark night colours and deck lights)
			local sc0 = workspace:GetAttribute("StreetCity")
			local nOn = (sc0 ~= nil and not low and G.IsNight(tonumber(os.date("%H")))) and true or false
			local key = tostring(sc0) .. tostring(nOn)
			if key ~= lmKey or (nOn and now - lmScan >= 15) then -- rescan when it changes, and every 15 s at night for tiles still loading
				lmKey, lmScan = key, now
				pcall(lmNight, nOn, sc0)
			end
			-- street-view rain under a storm (Main.client sets workspace "StreetCity" in enterStreets / leaveStreets)
			local sc = workspace:GetAttribute("StreetCity")
			local wet = not low and sc and GX.StormAt(Data.Cities[sc], now)
			local wk = wet and G.WxKind(Data.Cities[sc].lat) or nil
			if wk and wk ~= rain:GetAttribute("K") then -- web setWx: snow above 48° latitude (slow white flakes), rain elsewhere
				rain:SetAttribute("K", wk)
				local sn = wk == "snow"
				rain.Speed = NumberRange.new(sn and 12 or 90)
				rain.Lifetime = NumberRange.new(sn and 6 or 1.2)
				rain.Size = NumberSequence.new(sn and 0.45 or 0.25)
				rain.Color = ColorSequence.new(sn and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(170, 200, 235))
				rain.SpreadAngle = sn and Vector2.new(25, 25) or Vector2.new(0, 0)
			end
			rain.Enabled = wet and true or false
			rain.Rate = wet and G.CAP.rain or 0
			if wet then
				local cam = workspace.CurrentCamera
				rainP.CFrame = CFrame.new(cam.CFrame.Position + Vector3.new(0, 60, 0))
			end
			-- 🛡 In bunker pill
			local okD, ad = pcall(function()
				return ctx.Deep and ctx.Deep.BunkAD and ctx.Deep.BunkAD(s)
			end)
			local txt = G.BunkPill(s, okD and ad)
			pill.Visible = txt ~= nil
			pill.Text = txt or ""
		end)
		if not okS then
			warnOnce("tick", eS)
		end
	end)
	return G
end
return G
