-- GlobeFx: cheap client visuals (wave 13). Lazily required from Main.client.lua's Pulse task.spawn block.
-- Web sources: drawStorms (storm rings on the globe) + street rain, lnFly / lnFlyPub (strike flights and
-- interceptions from the shared feed), drawWarMarks (troop marks on countries at war), the "🛡 In bunker" pill
-- (index.html ~8297). Everything is pooled and capped, turned off in low graphics, and runs on ONE throttled
-- Heartbeat that is disconnected by G.Stop(). Markers live under workspace.Planet, so they hide in street view.
local G = {}
G.CAP = { storm = 4, flight = 6, war = 12, rain = 120 }
G.FLY = 4 -- seconds a strike flight takes on screen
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

local conn
function G.Stop()
	if conn then
		conn:Disconnect()
		conn = nil
	end
end

-- ctx = { state = fn, Data, Config, GX (WorldExtras), Deep }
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
	RS:GetAttributeChangedSignal("SFEED"):Connect(feed)
	feed()
	local UGS = UserSettings():GetService("UserGameSettings")
	conn = Run.Heartbeat:Connect(function(dt)
		local low = G.Low(UGS.SavedQualityLevel.Value)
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
		acc += dt
		if acc < slow then
			return
		end
		acc = 0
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
		-- street-view rain under a storm (Main.client sets workspace "StreetCity" in enterStreets / leaveStreets)
		local sc = workspace:GetAttribute("StreetCity")
		local wet = not low and sc and GX.StormAt(Data.Cities[sc], now)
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
	return G
end
return G
