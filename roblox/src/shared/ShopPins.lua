-- Other players' shop pins in a city district (web pinsPub 10640 / obPins 10641: each player's placed shops "<city>:<kind>:<lat>:<lon>"
-- go out with their directory profile and every other player sees them on the city map).
-- Roblox: one MemoryStore sorted map "meridia_pins_v1", key "u<UserId>" = {n = name, p = {"<ci>:<k>:<lat>:<lon>", ...}} (TTL 3 days).
-- A server writes a player's entry only when it changed, at most once every PUB seconds (and refreshes it every KEEP seconds), so it
-- stays far under 1 write a minute per player and uses no DataStore at all. Every server reads the newest MAX entries every READ
-- seconds and replicates them, merged with the players on this server (works without MemoryStore too), as JSON in the StringValue
-- ReplicatedStorage.ShopPins; Shared/ShopPos.lua draws them (blue) in the district you walk. Pins are validated on read like obPins
-- (known city and business, finite, within 0.5° of the city), so a bad entry can't place anything far away.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))

local PN = { TTL = 3 * 86400, PUB = 120, KEEP = 1800, READ = 120, MAX = 200, PER = 300 }

-- web pinsPub: my placed shops (s.spos) as strings, at most 300
function PN.Pins(s)
	local out = {}
	local sp = type(s.spos) == "table" and s.spos or {}
	for _, x in ipairs(s.shops or {}) do
		local p = sp[tostring(x.id)]
		local c = Data.Cities[x.city]
		if c and type(p) == "table" and tonumber(p.lat) and tonumber(p.lon) and p.lat == p.lat and p.lon == p.lon then
			table.insert(out, ("%d:%s:%.5f:%.5f"):format(x.city, tostring(x.k), p.lat, p.lon))
			if #out >= PN.PER then
				break
			end
		end
	end
	table.sort(out)
	return out
end
-- web obPins(p, c): one player's pins in city ci, validated
function PN.Parse(list, ci, bizOk)
	local out = {}
	local c = Data.Cities[ci]
	if not c or type(list) ~= "table" then
		return out
	end
	for _, str in ipairs(list) do
		if type(str) == "string" then
			local id, k, la, lo = str:match("^(%d+):([%w_]+):(%-?[%d%.]+):(%-?[%d%.]+)$")
			local lat, lon = tonumber(la), tonumber(lo)
			if tonumber(id) == ci and lat and lon and (not bizOk or bizOk(k)) and math.abs(lat - c.lat) <= 0.5 and math.abs(lon - c.lon) <= 0.5 then
				table.insert(out, { k = k, lat = lat, lon = lon })
			end
		end
	end
	return out
end

-- server: publish and mirror (called once from Main.server.lua with the player -> save table)
function PN.Roblox(states)
	local Players = game:GetService("Players")
	local Http = game:GetService("HttpService")
	local RS = game:GetService("ReplicatedStorage")
	local val = RS:FindFirstChild("ShopPins") or Instance.new("StringValue")
	val.Name = "ShopPins"
	val.Value = val.Value ~= "" and val.Value or "{}"
	val.Parent = RS
	local ok, map = pcall(function()
		return game:GetService("MemoryStoreService"):GetSortedMap("meridia_pins_v1")
	end)
	if not ok then
		map = nil
	end
	local sent = {} -- [uid] = {sig, at}
	local remote = {}
	task.spawn(function()
		local readAt = -math.huge
		while true do
			local t = os.clock()
			for player, s in pairs(states) do
				local uid = player.UserId
				local pins = PN.Pins(s)
				local sig = table.concat(pins, ",")
				local last = sent[uid]
				if map and (not last or (last.sig ~= sig and t - last.at >= PN.PUB) or t - last.at >= PN.KEEP) then
					sent[uid] = { sig = sig, at = t }
					pcall(function()
						if #pins == 0 then
							map:RemoveAsync("u" .. uid)
						else
							map:SetAsync("u" .. uid, { n = player.Name, p = pins }, PN.TTL)
						end
					end)
				end
			end
			if map and t - readAt >= PN.READ and next(states) then
				readAt = t
				pcall(function()
					local got = map:GetRangeAsync(Enum.SortDirection.Ascending, PN.MAX)
					local r = {}
					for _, e in ipairs(got) do
						local uid = tonumber(tostring(e.key):match("^u(%d+)$"))
						if uid and type(e.value) == "table" and type(e.value.p) == "table" then
							r[tostring(uid)] = { n = tostring(e.value.n or "Player"):sub(1, 30), p = e.value.p }
						end
					end
					remote = r
				end)
			end
			-- merge: this server's players first (always fresh), then the shared map
			local all = {}
			for k, v in pairs(remote) do
				all[k] = v
			end
			for player, s in pairs(states) do
				local pins = PN.Pins(s)
				all[tostring(player.UserId)] = #pins > 0 and { n = player.Name, p = pins } or nil
			end
			local js = Http:JSONEncode(all)
			if js ~= val.Value then
				val.Value = js
			end
			for uid in pairs(sent) do
				if not Players:GetPlayerByUserId(uid) then
					sent[uid] = nil
				end
			end
			task.wait(10)
		end
	end)
end

return PN
