-- Grand opening ceremony (Roblox-only feature, approved by Mark 2026-12; no web counterpart).
-- A player who opens a NEW shop (buyshop / rentshop stamp x.ot = os.time()) may, within GO.WINDOW seconds, host one 2-minute
-- ribbon-cutting at its street building. Other players on this server who walk up and use the "Join the ceremony" prompt each
-- add GO.PER to that shop's gross, capped at GO.CAP, for GO.LAST seconds after the ceremony (one web game day = one real hour,
-- the Retail.Profit cycle). No cash is ever paid. Host and every counted visitor get a cosmetic badge kept in the save (s.bdg).
-- Rules (server): shop yours, opened within the window, never had a ceremony (x.go), you stand within GO.HOST_R studs of it, one
-- ceremony at a time per host; visitors: not the host, within GO.VISIT_R studs (server checks the character), counted once.
-- A shop that changes owner (PAuction: the winner gets a fresh shop record) never carries ot/go/gb/ge, so no new ceremony.
-- Host check uses where the shop's building is drawn (SP.Get, custom pin included): the 3D shop model sits at the pin.
-- No DataStore writes of its own: fields ride on the normal autosave. Works inside one server only (visitors must be here).
local GO = {}
GO.DUR = 120 -- ceremony length (s)
GO.WINDOW = 24 * 3600 -- can be hosted up to 24 h after opening
GO.PER, GO.CAP = 0.02, 0.10 -- +2% sales per visitor, max +10% (5 visitors)
GO.LAST = 3600 -- boost lasts one web game day (one real hour of Retail.Profit)
GO.HOST_R, GO.VISIT_R = 60, 40 -- studs from the building
GO.BADGES = { host = "🎀 Ribbon Cutter", guest = "🎊 Opening Guest" }

-- why shop x can't host a ceremony now ("" = it can)
function GO.Why(x, now, busy)
	if type(x) ~= "table" then
		return "Unknown shop"
	end
	if x.go then
		return "This shop already had its grand opening"
	end
	if type(x.ot) ~= "number" or now - x.ot > GO.WINDOW or now < x.ot then
		return "Grand openings are only for shops opened in the last 24 hours"
	end
	if busy then
		return "You are already hosting a ceremony"
	end
	return ""
end
-- one hosted ceremony per player per 24 h (s.gol = when they last hosted); stops sell/rebuy loops farming boosts and badges
function GO.Cool(s, now)
	if type(s.gol) == "number" and now - s.gol < GO.WINDOW and now >= s.gol then
		return "You can host one grand opening every 24 hours"
	end
	return ""
end
function GO.Boost(n)
	return math.min(GO.CAP, math.max(0, math.floor(tonumber(n) or 0)) * GO.PER)
end
-- sales multiplier for shop x (used by Retail.Profit)
function GO.Mult(x, now)
	if type(x.gb) == "number" and type(x.ge) == "number" and (now or os.time()) < x.ge then
		return 1 + math.min(GO.CAP, math.max(0, x.gb))
	end
	return 1
end
function GO.Give(s, k)
	s.bdg = type(s.bdg) == "table" and s.bdg or {}
	s.bdg[k] = (tonumber(s.bdg[k]) or 0) + 1
end
function GO.Tags(s)
	local out = {}
	for _, k in ipairs({ "host", "guest" }) do
		local n = type(s.bdg) == "table" and tonumber(s.bdg[k])
		if n and n > 0 then
			table.insert(out, GO.BADGES[k] .. (n > 1 and (" ×" .. n) or ""))
		end
	end
	return table.concat(out, "  ")
end
-- finish: boost the shop (only if anyone came) and hand out badges; returns the boost
function GO.Finish(s, x, visitors, now)
	local b = GO.Boost(#visitors)
	if x and b > 0 then
		x.gb, x.ge = b, now + GO.LAST
	end
	if s then
		GO.Give(s, "host")
	end
	for _, v in ipairs(visitors) do
		GO.Give(v, "guest")
	end
	return b
end

-- server ------------------------------------------------------------------------------------------------------------------
local function shopPos(s, x)
	local Shared = script.Parent
	local SP = require(Shared:WaitForChild("ShopPos"))
	local c = require(Shared:WaitForChild("GameData")).Cities[x.city]
	local la, lo = SP.Get(s, x)
	if not (c and la) then
		return nil
	end
	local dx, dz = SP.XZ(c, la, lo)
	local o = require(Shared:WaitForChild("CityWorld")).Origin(x.city)
	return Vector3.new(o.X + dx, 0, o.Z + dz)
end
local function dist(player, pos)
	local ch = player.Character
	local h = ch and ch:FindFirstChild("HumanoidRootPart")
	return h and (Vector3.new(h.Position.X, 0, h.Position.Z) - pos).Magnitude or math.huge
end
local function tag(player, s)
	local t = GO.Tags(s)
	player:SetAttribute("Badges", t ~= "" and t or nil)
	local ch = player.Character
	local head = ch and ch:FindFirstChild("Head")
	if not head then
		return
	end
	local bb = head:FindFirstChild("GOTag")
	if t == "" then
		return bb and bb:Destroy()
	end
	if not bb then
		bb = Instance.new("BillboardGui")
		bb.Name = "GOTag"
		bb.Size = UDim2.fromOffset(220, 20)
		bb.StudsOffset = Vector3.new(0, 2.6, 0)
		bb.MaxDistance = 80
		bb.LightInfluence = 0
		local l = Instance.new("TextLabel")
		l.Name = "L"
		l.BackgroundTransparency = 1
		l.Size = UDim2.fromScale(1, 1)
		l.Font = Enum.Font.GothamBold
		l.TextSize = 13
		l.TextColor3 = Color3.fromRGB(253, 224, 71)
		l.TextStrokeTransparency = 0.4
		l.Parent = bb
		bb.Parent = head
	end
	bb.L.Text = t
end

-- ctx: states, notice(player, text), push(player)
function GO.Close() end -- replaced by GO.Install
function GO.Install(handlers, ctx)
	local Players = game:GetService("Players")
	local live = {} -- [host player] = ceremony
	-- server shutdown: x.go / s.gol are already set, so cut every live ribbon now (boost + badges for guests so far). Main.server's
	-- save-on-close calls GO.Close() first, before it saves; this hook is only the fallback.
	function GO.Close()
		local all = {}
		for _, cer in pairs(live) do
			table.insert(all, cer)
		end
		for _, cer in ipairs(all) do
			pcall(cer.done)
		end
	end
	game:BindToClose(GO.Close)
	local function noticeAll(t)
		for _, p in ipairs(Players:GetPlayers()) do
			ctx.notice(p, t)
		end
	end
	local function findShop(s, id)
		for _, x in ipairs(s and s.shops or {}) do
			if x.id == id then
				return x
			end
		end
	end
	Players.PlayerAdded:Connect(function(p)
		p.CharacterAdded:Connect(function()
			task.wait(1)
			local s = ctx.states[p]
			if s then
				tag(p, s)
			end
		end)
	end)
	task.spawn(function() -- players already here and saves that load after the character spawns
		while true do
			task.wait(15)
			for p, s in pairs(ctx.states) do
				if p.Parent and p.Character and p.Character:FindFirstChild("Head") and not p.Character.Head:FindFirstChild("GOTag") and GO.Tags(s) ~= "" then
					tag(p, s)
				end
			end
		end
	end)
	function handlers.gohost(player, s, id)
		local x = findShop(s, tonumber(id))
		local now = os.time()
		local why = x and GO.Why(x, now, live[player]) or "Unknown shop"
		if why == "" then
			why = GO.Cool(s, now)
		end
		if why ~= "" then
			return false, why
		end
		local pos = shopPos(s, x)
		if not pos or dist(player, pos) > GO.HOST_R then
			return false, "Stand at the shop's building in its city to cut the ribbon"
		end
		local b = require(script.Parent:WaitForChild("Retail")).ByKey[x.k]
		local cname = require(script.Parent:WaitForChild("GameData")).Cities[x.city].name
		local label = (x.cn or (b and b.name) or "shop") .. " in " .. cname
		x.go = 1 -- one ceremony per shop, even if nobody comes
		s.gol = now -- one ceremony per player per 24 h
		local cer = { id = x.id, pos = pos, seen = {}, list = {} }
		live[player] = cer
		local f = Instance.new("Folder")
		f.Name = "GrandOpening_" .. player.UserId
		local function post(dx)
			local p = Instance.new("Part")
			p.Anchored, p.CanCollide = true, false
			p.Size = Vector3.new(0.6, 5, 0.6)
			p.Color = Color3.fromRGB(212, 175, 55)
			p.Material = Enum.Material.Metal
			p.Position = pos + Vector3.new(dx, 2.5, -14)
			p.Parent = f
		end
		post(-7)
		post(7)
		local r = Instance.new("Part")
		r.Name = "Ribbon"
		r.Anchored, r.CanCollide = true, false
		r.Size = Vector3.new(14, 0.6, 0.15)
		r.Color = Color3.fromRGB(220, 38, 38)
		r.Material = Enum.Material.Neon
		r.Position = pos + Vector3.new(0, 4, -14)
		r.Parent = f
		local bb = Instance.new("BillboardGui")
		bb.Size = UDim2.fromOffset(260, 30)
		bb.StudsOffset = Vector3.new(0, 3, 0)
		bb.MaxDistance = 300
		bb.LightInfluence = 0
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = 1
		l.Size = UDim2.fromScale(1, 1)
		l.Font = Enum.Font.GothamBold
		l.TextSize = 15
		l.TextColor3 = Color3.new(1, 1, 1)
		l.TextStrokeTransparency = 0.3
		l.Text = "🎀 Grand opening · " .. player.Name
		l.Parent = bb
		bb.Parent = r
		local pp = Instance.new("ProximityPrompt")
		pp.ActionText = "Join the ceremony"
		pp.ObjectText = label
		pp.MaxActivationDistance = 15
		pp.RequiresLineOfSight = false
		pp.Parent = r
		pp.Triggered:Connect(function(v)
			local vs = ctx.states[v]
			if v == player then
				return ctx.notice(v, "You are the host: wait for guests to join")
			end
			if not vs or cer.seen[v.UserId] or live[player] ~= cer then
				return
			end
			if dist(v, pos) > GO.VISIT_R then
				return ctx.notice(v, "Get closer to the ribbon to join")
			end
			cer.seen[v.UserId] = true
			table.insert(cer.list, v)
			ctx.notice(v, "🎊 You joined the grand opening of " .. label)
			if player.Parent then
				ctx.notice(player, ("🎊 %s joined your grand opening (%d)"):format(v.Name, #cer.list))
			end
		end)
		f.Parent = workspace
		noticeAll(("🎀 %s is cutting the ribbon at their new %s! Come by in the next 2 minutes"):format(player.Name, label))
		cer.done = function() -- the 2-minute timer, or GO.Close when the server shuts down (pays guests so far)
			if cer.over then
				return
			end
			cer.over = true
			f:Destroy()
			if live[player] == cer then
				live[player] = nil
			end
			local hs = player.Parent and ctx.states[player]
			local vss = {}
			for _, v in ipairs(cer.list) do
				local vs = v.Parent and ctx.states[v]
				if vs then
					table.insert(vss, vs)
				end
			end
			local bst = GO.Finish(hs, hs and findShop(hs, cer.id), vss, os.time())
			if hs then
				ctx.notice(player, bst > 0 and ("✂️ Ribbon cut! %d guest%s: +%d%% sales at your %s for the next hour"):format(#vss, #vss == 1 and "" or "s", math.floor(bst * 100 + 0.5), label) or "✂️ Ribbon cut! No guests came this time")
				tag(player, hs)
				ctx.push(player)
			end
			for _, v in ipairs(cer.list) do
				if v.Parent and ctx.states[v] then
					tag(v, ctx.states[v])
					ctx.push(v)
				end
			end
		end
		task.delay(GO.DUR, cer.done)
		return true, "🎀 Ceremony started: guests have 2 minutes to join"
	end
end

-- client: shop row button (Main.client shopRows), lazily required
function GO.Pill(br, x, state, act, pill)
	local now = os.time()
	if GO.Mult(x, now) > 1 then
		pill(br, ("🎊 Opening boost +%d%%"):format(math.floor(x.gb * 100 + 0.5)), "chip", function() end)
	elseif GO.Why(x, now, false) == "" then
		pill(br, "🎀 Grand opening", "chip", function()
			act("gohost", x.id)
		end)
	end
end

return GO
