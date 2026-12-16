-- Sound for the Roblox client. Every asset is free audio from the Roblox Creator Store, published by Roblox itself,
-- Pro Sound Effects or DistroKid (Roblox's licensed audio partners). Swap an id here to change a sound.
local SoundService = game:GetService("SoundService")
local Players = game:GetService("Players")

local S = {}
S.IDS = {
	click = { 17208396156, 0.35 }, -- Roblox GUI - Select
	cash = { 17208380755, 0.5 }, -- Roblox GUI - Purchase
	ping = { 17208361335, 0.4 }, -- Roblox GUI - Notification High
	err = { 17208353912, 0.45 }, -- Roblox GUI - Negative
	beep = { 17208372272, 0.5 }, -- Roblox GUI - Notification Low (forklift reversing alarm)
	warehouse = { 9112825317, 0.35, true }, -- Machine Room 1 (Pro Sound Effects), loop
	office = { 9125716185, 0.3, true }, -- Office Ambience Interior (Pro Sound Effects), loop
	music = { 103039402222856, 0.22, true }, -- Pure Electronic Ambient Relax (DistroKid), loop
}
S.off = false -- sound effects and room ambience
S.musicOff = false

local folder
local sounds = {}
local function get(name)
	if sounds[name] then
		return sounds[name]
	end
	local d = S.IDS[name]
	if not d then
		return nil
	end
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "MeridiaSfx"
		folder.Parent = SoundService
	end
	local s = Instance.new("Sound")
	s.Name = name
	s.SoundId = "rbxassetid://" .. d[1]
	s.Volume = d[2]
	s.Looped = d[3] == true
	s.Parent = folder
	sounds[name] = s
	return s
end

-- one-shot; vol scales the sound's own volume (0-1)
function S.Play(name, vol)
	if S.off then
		return
	end
	local s = get(name)
	if not s then
		return
	end
	s.Volume = S.IDS[name][2] * (vol or 1)
	if name == "click" or name == "beep" then
		s.TimePosition = 0
	end
	s:Play()
end

local last = 0
function S.Click()
	local t = os.clock()
	if t - last > 0.06 then
		last = t
		S.Play("click")
	end
end

local function loop(name, on)
	local s = get(name)
	if not s then
		return
	end
	if on and not s.IsPlaying then
		s:Play()
	elseif not on and s.IsPlaying then
		s:Stop()
	end
end

-- room: nil on the globe, or the Interior key ("lc", "hq", "pres", "bunker")
function S.Scene(room)
	S.room = room
	loop("warehouse", not S.off and room == "lc")
	loop("office", not S.off and (room == "hq" or room == "pres"))
	loop("music", not S.musicOff and room == nil)
end

function S.Set(off, musicOff)
	S.off, S.musicOff = off == true, musicOff == true
	S.Scene(S.room)
end

-- every button in the player's UI clicks
function S.HookButtons()
	local pg = Players.LocalPlayer:WaitForChild("PlayerGui")
	local function hook(o)
		if o:IsA("GuiButton") then
			o.Activated:Connect(S.Click)
		end
	end
	for _, o in ipairs(pg:GetDescendants()) do
		hook(o)
	end
	pg.DescendantAdded:Connect(hook)
end

return S
