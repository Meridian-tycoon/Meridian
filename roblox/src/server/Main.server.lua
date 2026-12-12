-- Meridia server: saves, production days, build/sell/buy requests, and the globe.
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")

local Shared = RS:WaitForChild("Shared")
local Data = require(Shared:WaitForChild("GameData"))
local Config = require(Shared:WaitForChild("Config"))
local Economy = require(Shared:WaitForChild("Economy"))

-- Remotes ---------------------------------------------------------------------
local Remotes = Instance.new("Folder")
Remotes.Name = "Remotes"
Remotes.Parent = RS
local function remote(class, name)
	local r = Instance.new(class)
	r.Name = name
	r.Parent = Remotes
	return r
end
local StateEvent = remote("RemoteEvent", "State") -- server -> client: full player state
local NoticeEvent = remote("RemoteEvent", "Notice") -- server -> client: toast text
local Action = remote("RemoteFunction", "Action") -- client -> server: build/sell/buy/...

-- Saves -----------------------------------------------------------------------
local store
local okStore = pcall(function()
	store = DataStoreService:GetDataStore(Config.DataStoreName)
end)
if not okStore then
	warn("Meridia: DataStores unavailable (turn on Studio API access in Game Settings > Security). Progress won't save.")
end

local states = {} -- [player] = { cash, stock, biz, day, autoSell }

local function newState()
	return { cash = Config.StartCash, stock = {}, biz = {}, autoSell = {}, nextId = 1, days = 0 }
end

local function load(player)
	local s
	if store then
		local ok, res = pcall(function()
			return store:GetAsync("u" .. player.UserId)
		end)
		if ok and type(res) == "table" then
			s = res
		elseif not ok then
			warn("Meridia: load failed for", player.Name, res)
		end
	end
	s = s or newState()
	s.stock = s.stock or {}
	s.biz = s.biz or {}
	s.autoSell = s.autoSell or {}
	s.nextId = s.nextId or (#s.biz + 1)
	return s
end

local function save(player)
	local s = states[player]
	if not (s and store) then
		return
	end
	local ok, err = pcall(function()
		store:SetAsync("u" .. player.UserId, s)
	end)
	if not ok then
		warn("Meridia: save failed for", player.Name, err)
	end
end

-- Helpers ---------------------------------------------------------------------
local function netWorth(s)
	local w = s.cash
	for good, n in pairs(s.stock) do
		w += Economy.SellPrice(good) * n
	end
	for _, b in ipairs(s.biz) do
		local op = Economy.OpByKey[b.op]
		local city = Data.Cities[b.city]
		if op and city then
			w += Economy.BuildCost(op, city) * 0.5 * (b.level or 1)
		end
	end
	return math.floor(w)
end

local function push(player)
	local s = states[player]
	if not s then
		return
	end
	local ls = player:FindFirstChild("leaderstats")
	if ls then
		ls.Cash.Value = math.floor(s.cash)
		ls["Net worth"].Value = netWorth(s)
	end
	StateEvent:FireClient(player, s, Economy.IsDev(player))
end

local function notice(player, text)
	NoticeEvent:FireClient(player, text)
end

local function sellGood(s, good, qty, city)
	qty = math.min(qty, s.stock[good] or 0)
	if qty <= 0 then
		return 0
	end
	local money = Economy.SellPrice(good, city) * qty
	s.stock[good] -= qty
	if s.stock[good] < 1e-6 then
		s.stock[good] = nil
	end
	s.cash += money
	return money
end

-- Actions from the phone UI ----------------------------------------------------
local handlers = {}

function handlers.build(player, s, opKey, cityIndex)
	local op = Economy.OpByKey[opKey]
	local city = Data.Cities[cityIndex]
	if not (op and city) then
		return false, "Unknown business or city"
	end
	if #s.biz >= Config.MaxBusinessesPerPlayer then
		return false, "You own the maximum number of businesses"
	end
	local cost = Economy.BuildCost(op, city)
	if s.cash < cost then
		return false, "Not enough cash"
	end
	s.cash -= cost
	table.insert(s.biz, { id = s.nextId, op = opKey, city = cityIndex, level = 1 })
	s.nextId += 1
	return true, ("Built %s in %s"):format(op.name, city.name)
end

function handlers.upgrade(player, s, id)
	for _, b in ipairs(s.biz) do
		if b.id == id then
			if (b.level or 1) >= 10 then
				return false, "Already max level"
			end
			local cost = Economy.UpgradeCost(b)
			if s.cash < cost then
				return false, "Not enough cash"
			end
			s.cash -= cost
			b.level = (b.level or 1) + 1
			return true, "Upgraded to level " .. b.level
		end
	end
	return false, "Business not found"
end

function handlers.demolish(player, s, id)
	for i, b in ipairs(s.biz) do
		if b.id == id then
			local refund = math.floor(Economy.BuildCost(Economy.OpByKey[b.op], Data.Cities[b.city]) * 0.3)
			s.cash += refund
			table.remove(s.biz, i)
			return true, "Sold for $" .. refund
		end
	end
	return false, "Business not found"
end

function handlers.sell(player, s, good, qty)
	if type(qty) ~= "number" or qty ~= qty then
		return false, "Bad amount"
	end
	local money = sellGood(s, good, qty)
	if money <= 0 then
		return false, "Nothing to sell"
	end
	return true, ("Sold for $%d"):format(money)
end

function handlers.buy(player, s, good, qty)
	if type(qty) ~= "number" or qty ~= qty or qty <= 0 or qty > 1e6 then
		return false, "Bad amount"
	end
	local g = Data.Goods[good]
	if not g then
		return false, "Unknown good"
	end
	local cost = Economy.BuyPrice(good) * qty
	if s.cash < cost then
		return false, "Not enough cash"
	end
	s.cash -= cost
	s.stock[good] = (s.stock[good] or 0) + qty
	return true, ("Bought %d %s"):format(qty, g.name)
end

function handlers.autosell(player, s, good, on)
	if not Data.Goods[good] then
		return false, "Unknown good"
	end
	s.autoSell[good] = on and true or nil
	return true, on and ("Auto-selling " .. Data.Goods[good].name) or "Auto-sell off"
end

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local function b64decode(data)
	data = data:gsub("[^%w%+/=]", "")
	return (data:gsub(".", function(x)
		if x == "=" then
			return ""
		end
		local r, f = "", (B64:find(x, 1, true) - 1)
		for i = 6, 1, -1 do
			r ..= (f % 2 ^ i - f % 2 ^ (i - 1) > 0 and "1" or "0")
		end
		return r
	end):gsub("%d%d%d?%d?%d?%d?%d?%d?", function(x)
		if #x ~= 8 then
			return ""
		end
		local c = 0
		for i = 1, 8 do
			c += (x:sub(i, i) == "1" and 2 ^ (8 - i) or 0)
		end
		return string.char(c)
	end))
end

local devIds = table.clone(Config.DevUserIds)
for _, name in ipairs(Config.DevUsernames or {}) do
	task.spawn(function()
		local ok, id = pcall(Players.GetUserIdFromNameAsync, Players, name)
		if ok and id then
			table.insert(devIds, id)
			local p = Players:GetPlayerByUserId(id)
			if p then
				push(p)
			end
		else
			warn("Meridia: couldn't find Roblox user", name)
		end
	end)
end

function Economy.IsDev(player)
	return table.find(devIds, player.UserId) ~= nil
end

-- Replaces this save with one copied from the web game. Dev accounts only.
function handlers.import(player, s, code)
	if not Economy.IsDev(player) then
		return false, "Import is for the developer account only"
	end
	if type(code) ~= "string" or code:sub(1, 5) ~= "MRB1:" then
		return false, "That isn't a Meridia save code"
	end
	local ok, w = pcall(function()
		return HttpService:JSONDecode(b64decode(code:sub(6)))
	end)
	if not ok or type(w) ~= "table" then
		return false, "Couldn't read the code"
	end
	local cityByName = {}
	for i, c in ipairs(Data.Cities) do
		cityByName[c.name] = i
	end
	local fresh = newState()
	fresh.cash = tonumber(w.cash) or Config.StartCash
	local skipped = 0
	for _, site in ipairs(w.sites or {}) do
		local ci = cityByName[site.c]
		if ci and Economy.OpByKey[site.o] then
			table.insert(fresh.biz, { id = fresh.nextId, op = site.o, city = ci, level = math.clamp(tonumber(site.l) or 1, 1, 10) })
			fresh.nextId += 1
		else
			skipped += 1
		end
	end
	for good, n in pairs(w.stock or {}) do
		if Data.Goods[good] and tonumber(n) then
			fresh.stock[good] = tonumber(n)
		end
	end
	for k in pairs(s) do
		s[k] = nil
	end
	for k, v in pairs(fresh) do
		s[k] = v
	end
	task.spawn(save, player)
	return true, ("Imported %d businesses%s"):format(#s.biz, skipped > 0 and (" (" .. skipped .. " not on Roblox yet)") or "")
end

Action.OnServerInvoke = function(player, kind, ...)
	local s = states[player]
	local h = handlers[kind]
	if not (s and h) then
		return false, "Not ready"
	end
	local ok, success, msg = pcall(h, player, s, ...)
	if not ok then
		warn("Meridia action error:", success)
		return false, "Something went wrong"
	end
	push(player)
	return success, msg
end

-- Players -----------------------------------------------------------------------
Players.PlayerAdded:Connect(function(player)
	local ls = Instance.new("Folder")
	ls.Name = "leaderstats"
	local cash = Instance.new("IntValue")
	cash.Name = "Cash"
	cash.Parent = ls
	local nw = Instance.new("IntValue")
	nw.Name = "Net worth"
	nw.Parent = ls
	ls.Parent = player
	states[player] = load(player)
	push(player)
end)

Players.PlayerRemoving:Connect(function(player)
	save(player)
	states[player] = nil
end)

game:BindToClose(function()
	for _, p in ipairs(Players:GetPlayers()) do
		save(p)
	end
end)

-- Production days -------------------------------------------------------------------
task.spawn(function()
	local sinceSave = 0
	workspace:SetAttribute("DayStart", workspace:GetServerTimeNow())
	while true do
		task.wait(Config.DaySeconds)
		workspace:SetAttribute("DayStart", workspace:GetServerTimeNow())
		sinceSave += 1
		for player, s in pairs(states) do
			local upkeep, earned = 0, 0
			for _, b in ipairs(s.biz) do
				local _, up = Economy.RunDay(b, s.stock)
				upkeep += up
			end
			for good in pairs(s.autoSell) do
				earned += sellGood(s, good, s.stock[good] or 0)
			end
			s.cash -= upkeep
			s.days = (s.days or 0) + 1
			push(player)
			if #s.biz > 0 then
				notice(player, ("Day %d: upkeep -$%d%s"):format(s.days, upkeep, earned > 0 and (", auto-sold +$" .. math.floor(earned)) or ""))
			end
			if sinceSave >= 3 then
				task.spawn(save, player)
			end
		end
		if sinceSave >= 3 then
			sinceSave = 0
		end
	end
end)

-- Globe --------------------------------------------------------------------------------
local function latLonToVector(lat, lon, r)
	local la, lo = math.rad(lat), math.rad(lon)
	-- x towards lon 0, y up, z towards lon -90 so the map reads correctly from the front
	return Vector3.new(r * math.cos(la) * math.sin(lo), r * math.sin(la), r * math.cos(la) * math.cos(lo))
end

local function buildGlobe()
	local R = Config.GlobeRadius
	local C = Config.GlobeCenter
	local terrain = workspace.Terrain
	-- Smooth terrain is far rounder than a Ball part: an ocean ball with
	-- continents painted on from the web game's Earth map (WorldMap).
	-- Dark night-side planet like the web game's globe: navy ocean, dark land,
	-- glowing cities, a soft atmosphere and a starry sky.
	terrain:SetMaterialColor(Enum.Material.Asphalt, Color3.fromRGB(14, 22, 30))
	terrain:SetMaterialColor(Enum.Material.Slate, Color3.fromRGB(34, 44, 44))
	terrain:SetMaterialColor(Enum.Material.Ground, Color3.fromRGB(40, 48, 46))
	terrain:SetMaterialColor(Enum.Material.Snow, Color3.fromRGB(70, 82, 86))
	terrain:FillBall(C, R, Enum.Material.Asphalt)

	local Lighting = game:GetService("Lighting")
	Lighting.ClockTime = 0
	Lighting.Brightness = 1
	Lighting.Ambient = Color3.fromRGB(120, 130, 140)
	Lighting.OutdoorAmbient = Color3.fromRGB(130, 140, 150)
	Lighting.EnvironmentDiffuseScale = 0
	Lighting.EnvironmentSpecularScale = 0
	Lighting.GlobalShadows = false
	Lighting.FogEnd = 1e6
	for _, o in ipairs(Lighting:GetChildren()) do
		if o:IsA("Atmosphere") or o:IsA("Clouds") then
			o:Destroy()
		end
	end
	local sky = Lighting:FindFirstChildOfClass("Sky") or Instance.new("Sky", Lighting)
	sky.StarCount = 5000
	sky.CelestialBodiesShown = false
	local bloom = Lighting:FindFirstChildOfClass("BloomEffect") or Instance.new("BloomEffect", Lighting)
	bloom.Intensity = 1.2
	bloom.Size = 36
	bloom.Threshold = 0.9

	local folder = Instance.new("Folder")
	folder.Name = "Planet"
	local cities = Instance.new("Folder")
	cities.Name = "Cities"
	cities.Parent = folder
	local scale = R / 60
	for i, c in ipairs(Data.Cities) do
		local p = Instance.new("Part")
		p.Name = tostring(i)
		p.Shape = Enum.PartType.Ball
		p.Size = Vector3.one * (0.5 + c.size * 0.18) * scale
		p.Position = C + latLonToVector(c.lat, c.lon, R + 1.2)
		p.Anchored = true
		p.CanCollide = false
		p.CastShadow = false
		p.Material = Enum.Material.Neon
		p.Color = Color3.fromRGB(255, 236, 190)
		local glow = Instance.new("PointLight")
		glow.Color = Color3.fromRGB(255, 214, 150)
		glow.Range = (4 + c.size * 2.5) * scale
		glow.Brightness = 2
		glow.Shadows = false
		glow.Parent = p
		p:SetAttribute("CityIndex", i)
		p:SetAttribute("CityName", c.name)
		p.Parent = cities
	end
	local halo = Instance.new("Part")
	halo.Name = "Atmosphere"
	halo.Shape = Enum.PartType.Ball
	halo.Size = Vector3.one * (R * 2 + R * 0.08)
	halo.Position = C
	halo.Anchored = true
	halo.CanCollide = false
	halo.CanQuery = false
	halo.CastShadow = false
	halo.Material = Enum.Material.ForceField
	halo.Color = Color3.fromRGB(110, 190, 200)
	halo.Transparency = 0
	local hm = Instance.new("SpecialMesh")
	hm.MeshType = Enum.MeshType.Sphere
	hm.Parent = halo
	halo.Parent = folder
	folder.Parent = workspace
	task.spawn(function()
		local WorldMap = require(Shared:WaitForChild("WorldMap"))
		local cell = math.rad(1) * R -- studs per degree at the surface
		local n = 0
		for row, line in ipairs(WorldMap) do
			local lat = 90.5 - row
			local col = 0
			local stepLon = math.clamp(math.floor(1 / math.max(math.cos(math.rad(lat)), 0.05)), 1, 12)
			for kind, len in line:gmatch("([#%.i])(%d+)") do
				len = tonumber(len)
				if kind ~= "." then
					local mat = kind == "i" and Enum.Material.Snow or (math.abs(lat) > 58 and Enum.Material.Ground or Enum.Material.Slate)
					for k = 0, len - 1, stepLon do
						local lon = -179.5 + col + k
						-- Paint the surface voxels only (no raised land), so the planet
						-- stays a smooth ball with flat continents like the web globe.
						local pos = C + latLonToVector(lat, lon, R - 2)
						local h = math.max(4, cell * 0.6 * math.max(1, stepLon * math.cos(math.rad(lat))))
						local region = Region3.new(pos - Vector3.one * h, pos + Vector3.one * h):ExpandToGrid(4)
						terrain:ReplaceMaterial(region, 4, Enum.Material.Asphalt, mat)
						n += 1
						if n % 400 == 0 then
							task.wait()
						end
					end
				end
				col += len
			end
		end
	end)
end
buildGlobe()

-- A floor to stand on in front of the planet.
if not workspace:FindFirstChild("Baseplate") then
	local base = Instance.new("Part")
	base.Name = "Baseplate"
	base.Size = Vector3.new(400, 2, 400)
	base.Position = Vector3.new(0, -1, 0)
	base.Anchored = true
	base.Material = Enum.Material.Concrete
	base.Color = Color3.fromRGB(70, 74, 82)
	base.Parent = workspace
end
