-- Night look of the city streets (Mark 2026-12-22 "nice lighting!"): thin haze, stronger window glow, warmer contrast and a
-- soft far blur. Roblox only and view only. The planet and every walk-in room keep their own light: the look is on only while
-- the street view is open (workspace "StreetCity", set by enterStreets / leaveStreets) with the free street camera
-- (Interior.Enter and BaseView.Enter switch the camera to Custom, their Exit switches it back to Scriptable).
local SL = {}

SL.BLOOM = { Intensity = 1.6, Size = 30, Threshold = 0.6 }
SL.LIGHT = { GlobalShadows = true, EnvironmentDiffuseScale = 1, EnvironmentSpecularScale = 1 }

-- Pure: should the look be on?
function SL.Want(city, scriptable)
	return city ~= nil and scriptable == true
end

-- Set props on obj and return the values it had the first time (known = the result of an earlier Swap): after the supermarket
-- or the HQ, Interior.Exit puts the street's bloom back first, so reading the values again would lose the planet's own.
function SL.Swap(obj, props, known)
	local old = known or {}
	for k, v in pairs(props) do
		if known == nil then
			old[k] = obj[k]
		end
		obj[k] = v
	end
	return old
end

-- Put old values back, but only where our value is still there: Interior sets its own bloom before the camera changes.
function SL.Restore(obj, ours, old)
	for k, v in pairs(ours) do
		if type(v) ~= "number" and obj[k] == v or type(v) == "number" and math.abs(obj[k] - v) < 1e-3 then
			obj[k] = old[k]
		end
	end
end

local on -- { fx = {instances}, bloom = effect } while the look is on
local lightWas, bloomWas -- the planet's own values, read once

function SL.Set(want)
	if want == (on ~= nil) then
		return
	end
	local L = game:GetService("Lighting")
	if not want then
		local c = on
		on = nil
		for _, o in ipairs(c.fx) do
			o:Destroy()
		end
		SL.Restore(L, SL.LIGHT, lightWas)
		if c.bloom and c.bloom.Parent then
			SL.Restore(c.bloom, SL.BLOOM, bloomWas)
		end
		return
	end
	local function fx(class, props)
		local o = Instance.new(class)
		o.Name = "StreetLook"
		for k, v in pairs(props) do
			o[k] = v
		end
		o.Parent = L
		return o
	end
	local bloom = L:FindFirstChildOfClass("BloomEffect")
	lightWas = SL.Swap(L, SL.LIGHT, lightWas)
	if bloom then
		bloomWas = SL.Swap(bloom, SL.BLOOM, bloomWas)
	end
	on = {
		bloom = bloom,
		fx = {
			fx("Atmosphere", { Density = 0.18, Offset = 0.1, Haze = 0.6, Glare = 0, Color = Color3.fromRGB(40, 45, 70), Decay = Color3.fromRGB(90, 60, 110) }),
			fx("ColorCorrectionEffect", { Contrast = 0.2, Saturation = 0.25, TintColor = Color3.fromRGB(255, 245, 235) }),
			fx("DepthOfFieldEffect", { FarIntensity = 0.25, FocusDistance = 120, InFocusRadius = 150, NearIntensity = 0 }),
		},
	}
end

-- Client, once.
function SL.Start()
	local function upd()
		local cam = workspace.CurrentCamera
		SL.Set(SL.Want(workspace:GetAttribute("StreetCity"), cam ~= nil and cam.CameraType == Enum.CameraType.Scriptable))
	end
	workspace:GetAttributeChangedSignal("StreetCity"):Connect(upd)
	local con
	local function hook()
		if con then
			con:Disconnect()
		end
		con = workspace.CurrentCamera and workspace.CurrentCamera:GetPropertyChangedSignal("CameraType"):Connect(upd)
		upd()
	end
	workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(hook)
	hook()
end

return SL
