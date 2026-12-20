-- 🏰 Base pin on the globe (web mbaSync 15764: a "🏰 Base" marker at s.mbase.lat/lon; clicking it runs mbaView).
-- PR 4 of 4 (roblox-plan/military-units.md). Client only and view only: it reads s.mbase, never writes the save and sends
-- nothing to the server. Drawn like the oil-rig markers in Main.client (a BillboardGui on a tiny invisible anchor Part in
-- the Planet, so it turns with the globe, the far side hides it and nothing runs per frame). It is rebuilt only when the
-- base's lat/lon change (BP.Sig, the web's mbaMkSig), from the client's State handler.
-- A tap on the pin (BP.Tap, called from the globe's InputEnded before pickCity) flies the camera there (focusCity) and
-- offers "🗺 Visit base", which goes through the same path and guards as the Visit base button in GovApps W.mba
-- (BaseView.Can: not on a trip, not inside another room; then the client's enterRoom("base", ...) -> BaseView.Enter).
-- Not ported: the web flies the street-view camera down to the base (mbaView); here the globe turns to it and you walk in.
local BP = {}

BP.TEXT = "🏰 Base" -- web label; 🏰 is already used in Roblox TextLabels (GovApps W.mba, Office) and renders there
BP.LIFT = 1 -- studs above the globe surface, like the oil-rig markers (Main.client: R + 1)
BP.W, BP.H = 66, 22 -- pill size in px (web: bold 12px, padding 2px 6px, 2px gold border)
BP.SLOP = 8 -- px round the pill that still count as a tap on it
BP.OFFER = 8 -- seconds the "Visit base" offer stays up
BP.FAR = 6 -- MaxDistance = 6 globe radii: the pin shows from any globe zoom (at most 5 radii out) but never from the
-- Interior rooms, the base itself or the street districts, which all sit thousands of studs from the globe

-- Direction from the globe centre for a web lat/lon: the server's latLonToVector (Main.server.lua) with r = 1, the
-- conversion that places the city parts (and the client's rig and traffic markers). test_basepin.luau checks that this
-- agrees with the server function read from Main.server.lua itself.
function BP.Dir(lat, lon)
	local la, lo = math.rad(lat), math.rad(lon)
	return Vector3.new(math.cos(la) * math.sin(lo), math.sin(la), math.cos(la) * math.cos(lo))
end

-- Where the anchor sits (studs, world): C + Dir * (R + LIFT).
function BP.Pos(m, C, R)
	return C + BP.Dir(m.lat, m.lon) * (R + BP.LIFT)
end

-- Rebuild key, like the web's mbaMkSig: "lat,lon", or "" with no (sited) base.
function BP.Sig(s)
	local m = type(s) == "table" and s.mbase
	if type(m) ~= "table" then
		return ""
	end
	local la, lo = tonumber(m.lat), tonumber(m.lon)
	if not la or not lo or la ~= la or lo ~= lo or math.abs(la) > 90 or math.abs(lo) > 180 then
		return "" -- NaN, inf and out-of-range coordinates draw no pin
	end
	return la .. "," .. lo
end

-- Pure: does a press at pos hit the pill? v = the anchor's screen point, on = it is in front of the camera. The pill
-- stands on the anchor (web anchor "bottom"): centred on v.X, from v.Y - H up to v.Y, plus SLOP on every side.
function BP.Hit(v, on, pos)
	if not on or not v or not pos then
		return false
	end
	return pos.X >= v.X - BP.W / 2 - BP.SLOP and pos.X <= v.X + BP.W / 2 + BP.SLOP and pos.Y >= v.Y - BP.H - BP.SLOP and pos.Y <= v.Y + BP.SLOP
end

local BVmod = nil
local function BV()
	BVmod = BVmod or require(script.Parent:WaitForChild("BaseView"))
	return BVmod
end
-- Inside a room or the base (Interior.Active): the globe is hidden, so the pin can't be tapped. Tests replace this.
BP.Active = function()
	local ok, I = pcall(function()
		return require(script.Parent:WaitForChild("Interior"))
	end)
	return ok and type(I) == "table" and I.Active ~= nil and I.Active() == true
end

-- Can "Visit base" go ahead? The same guards as the Visit base button in W.mba (BaseView.Can: a base, not on a trip,
-- not inside another room). Returns true, or false and the reason.
function BP.Route(s)
	return BV().Can(s)
end

-- st.deps (from BP.Init): planet, gui, fly(m), visit(m), toast(msg), T (theme), C, R (globe centre and radius)
local st = { deps = nil, s = nil, sig = "", part = nil, bb = nil, offer = nil, tok = 0 }

function BP.Shown()
	return st.bb ~= nil
end
function BP.Anchor()
	return st.part
end
function BP.Offer()
	return st.offer
end

local function new(cls, props, parent)
	local o = Instance.new(cls)
	for k, v in pairs(props) do
		o[k] = v
	end
	o.Parent = parent
	return o
end
local function hex(h)
	return Color3.fromHex(h)
end

local function hideOffer()
	st.tok += 1
	if st.offer then
		st.offer.f.Visible = false
	end
end

BP.Close = hideOffer -- the client closes the offer when street view opens

-- New state (the client's State handler; before BP.Init it is only kept). Rebuilds the pin only when BP.Sig changes;
-- with no base the pin and the offer go away. Returns true if the pin was rebuilt or removed.
function BP.Sync(s)
	st.s = s
	local d = st.deps
	if not d then
		return false
	end
	local sig = BP.Sig(s)
	if sig == st.sig then
		return false
	end
	st.sig = sig
	if st.bb then
		st.bb:Destroy()
		st.bb = nil
	end
	if st.part then
		st.part:Destroy()
		st.part = nil
	end
	if sig == "" then
		hideOffer()
		return true
	end
	st.part = new("Part", {
		Name = "BasePin", Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false,
		Transparency = 1, Size = Vector3.new(0.2, 0.2, 0.2), CFrame = CFrame.new(BP.Pos(s.mbase, d.C, d.R)),
	}, d.planet)
	st.bb = new("BillboardGui", {
		Name = "BasePin", Size = UDim2.fromOffset(BP.W, BP.H), SizeOffset = Vector2.new(0, 0.5), LightInfluence = 0,
		AlwaysOnTop = false, ResetOnSpawn = false, MaxDistance = d.R * BP.FAR, Adornee = st.part,
	}, d.gui)
	local l = new("TextLabel", {
		BackgroundColor3 = hex("4d5d3a"), TextColor3 = Color3.new(1, 1, 1), Font = Enum.Font.GothamBold, TextSize = 12,
		Text = BP.TEXT, Size = UDim2.fromScale(1, 1),
	}, st.bb)
	new("UICorner", { CornerRadius = UDim.new(0, 8) }, l)
	new("UIStroke", { Color = hex("facc15"), Thickness = 2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, l)
	return true
end

-- The offer bar under the top bar: base name, "🗺 Visit base" (or why you can't) and ✕. Built once, then reused.
local function offerUI()
	if st.offer then
		return st.offer
	end
	local d = st.deps
	local T = d.T or {}
	local f = new("Frame", {
		Name = "BasePinOffer", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, (d.inset or 10) + 108), Size = UDim2.new(1, -24, 0, 92),
		BackgroundColor3 = T.panel or hex("141f21"), BackgroundTransparency = 0.05, ZIndex = 20, Visible = false,
	}, d.gui)
	new("UISizeConstraint", { MaxSize = Vector2.new(340, 92) }, f) -- fits a 390 px phone with 12 px either side
	new("UICorner", { CornerRadius = UDim.new(0, 14) }, f)
	new("UIStroke", { Color = hex("facc15"), Thickness = 1.5 }, f)
	local title = new("TextLabel", {
		BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextSize = 15, TextColor3 = T.ink or hex("e8efe9"),
		TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, Position = UDim2.fromOffset(14, 10),
		Size = UDim2.new(1, -56, 0, 20), ZIndex = 21,
	}, f)
	local why = new("TextLabel", {
		BackgroundTransparency = 1, Font = Enum.Font.GothamMedium, TextSize = 12, TextColor3 = T.muted or hex("94a3a0"), TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left, Position = UDim2.fromOffset(14, 38), Size = UDim2.new(1, -28, 0, 40), ZIndex = 21,
	}, f)
	local go = new("TextButton", {
		BackgroundColor3 = hex("1d4ed8"), TextColor3 = Color3.new(1, 1, 1), Font = Enum.Font.GothamBold, TextSize = 14,
		Text = "🗺 Visit base", Position = UDim2.fromOffset(14, 40), Size = UDim2.new(1, -28, 0, 40), AutoButtonColor = true, ZIndex = 21,
	}, f)
	new("UICorner", { CornerRadius = UDim.new(0, 20) }, go)
	local x = new("TextButton", {
		BackgroundTransparency = 1, TextColor3 = T.muted or hex("94a3a0"), Font = Enum.Font.GothamBold, TextSize = 16, Text = "✕",
		AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -8, 0, 6), Size = UDim2.fromOffset(32, 28), ZIndex = 21,
	}, f)
	go.Activated:Connect(function()
		BP.Visit()
	end)
	x.Activated:Connect(hideOffer)
	st.offer = { f = f, title = title, why = why, go = go, x = x }
	return st.offer
end

-- "🗺 Visit base" pressed: the offer closes; the same guards as W.mba, then the client's room path (enterRoom).
-- Returns true if the visit was started.
function BP.Visit()
	hideOffer()
	local s, d = st.s, st.deps
	local ok, why = BP.Route(s)
	if not ok then
		if d and d.toast and why then
			pcall(d.toast, why)
		end
		return false
	end
	if d and d.visit then
		d.visit(s.mbase)
		return true
	end
	return false
end

-- Tapped: turn the globe to the base and offer the visit (or say why not) for BP.OFFER seconds.
function BP.Open()
	local s, d = st.s, st.deps
	if not d or BP.Sig(s) == "" then
		return false
	end
	if d.fly then
		pcall(d.fly, s.mbase)
	end
	local o = offerUI()
	local ok, why = BP.Route(s)
	o.title.Text = ("🏰 %s military base"):format(tostring(s.mbase.cty or ""))
	o.go.Visible = ok == true
	o.why.Visible = not ok
	o.why.Text = ok and "" or tostring(why or "")
	o.f.Visible = true
	st.tok += 1
	local tok = st.tok
	task.delay(BP.OFFER, function()
		if st.tok == tok and st.offer then
			st.offer.f.Visible = false
		end
	end)
	return true
end

-- The globe's tap handler (Main.client InputEnded, before pickCity): true if the press hit the pin (then the city
-- under it is not opened). Same near-side test and screen space as pickCity; nothing in street view or inside a room.
function BP.Tap(pos, street, cam)
	local d = st.deps
	if not (d and st.part and st.bb) or street or BP.Active() then
		return false
	end
	cam = cam or workspace.CurrentCamera
	local p = st.part.Position
	local camPos = cam.CFrame.Position
	if (p - d.C):Dot(camPos - p) <= 0 then
		return false
	end
	local v, on = cam:WorldToScreenPoint(p)
	if not BP.Hit(v, on, pos) then
		return false
	end
	BP.Open()
	return true
end

-- Called once by the client after the globe is set up. deps: planet (folder for the anchor), gui (ScreenGui), fly(m),
-- visit(m), toast(msg), T (theme); C and R default to Config.GlobeCenter / GlobeRadius.
function BP.Init(deps)
	if deps.C == nil or deps.R == nil then
		local Config = require(script.Parent:WaitForChild("Config"))
		deps.C = deps.C or Config.GlobeCenter
		deps.R = deps.R or Config.GlobeRadius
	end
	st.deps = deps
	st.sig = ""
	return BP.Sync(st.s)
end

return BP
