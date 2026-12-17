-- Online features that work across Roblox servers and players (web leaderboard / onPublish, xfSend with XF_MIN / XF_CAP).
-- Leaderboard: the server writes each player's net worth to an OrderedDataStore and mirrors the top 25 to ReplicatedStorage attribute "LB" (JSON).
-- Send money: to a player in the same server, $1 to $500B a transfer (developer $100T), no fee, like the web.
-- Business auctions between players live in Shared/PAuction.lua (phone Biz Auctions).
-- Not ported: the player goods market, fuel market, ore exchange, shared wars and cabinets
-- (a Roblox server holds separate worlds per player; those need a shared world first).
local Shared = script.Parent
local O = { KEY = "online" }
O.MIN, O.CAP, O.DEVCAP = 1, 5e11, 1e14
O.AMT = { 1e5, 1e6, 1e7, 1e8, 1e9, 1e10, 1e11, 5e11 }
local function money(v)
	local a = math.abs(v)
	for _, u in ipairs({ { 1e15, "Q" }, { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }) do
		if a >= u[1] then
			return ("$%.2f%s"):format(a / u[1], u[2])
		end
	end
	return ("$%d"):format(math.floor(a + 0.5))
end
function O.Act(s, ctx, a, x, y)
	if a == "send" then
		local uid, amt = tonumber(x), math.floor(tonumber(y) or 0)
		if not (uid and ctx.peer) then
			return false, "Pick a player"
		end
		if ctx.player and ctx.player.UserId == uid then
			return false, "That is you"
		end
		local cap = ctx.dev and O.DEVCAP or O.CAP
		if amt < O.MIN or amt > cap then
			return false, ("Send %s to %s per transfer"):format(money(O.MIN), money(cap))
		end
		if s.cash < amt then
			return false, "Not enough cash"
		end
		local t, name = ctx.peer(uid)
		if not t then
			return false, "That player is not in this server"
		end
		s.cash -= amt
		t.cash = (t.cash or 0) + amt
		s.xf = type(s.xf) == "table" and s.xf or {}
		table.insert(s.xf, 1, { to = name, v = amt, t = ctx.now })
		while #s.xf > 10 do
			table.remove(s.xf)
		end
		t.xf = type(t.xf) == "table" and t.xf or {}
		table.insert(t.xf, 1, { from = ctx.player and ctx.player.Name or "A player", v = amt, t = ctx.now })
		while #t.xf > 10 do
			table.remove(t.xf)
		end
		return true, ("💸 Sent %s to %s"):format(money(amt), name)
	end
	return false, "Unknown action"
end
local function board()
	local ok, list = pcall(function()
		local js = game:GetService("ReplicatedStorage"):GetAttribute("LB")
		return js and game:GetService("HttpService"):JSONDecode(js) or {}
	end)
	return ok and type(list) == "table" and list or {}
end
local function ranksUI(body, kit)
	local T = kit.T
	local n = 0
	local function txt(t, col, size, font)
		n += 1
		return kit.text(body, t, size or 12, col or T.muted, font or kit.SANS, n)
	end
	txt("🏆 Leaderboard", T.ink, 15, kit.BOLD)
	txt("The 25 richest tycoons on Meridia, by net worth. Updated every few minutes.")
	local me
	pcall(function()
		me = game:GetService("Players").LocalPlayer.UserId
	end)
	local list = board()
	for i, e in ipairs(list) do
		txt(("%d. %s · %s"):format(i, tostring(e.n), kit.money(tonumber(e.v) or 0)), e.u == me and T.accent or T.ink, 13, e.u == me and kit.BOLD or kit.SANS)
	end
	if #list == 0 then
		txt("No rankings yet. They appear a minute after the server starts.")
	end
end
local ui = { to = nil }
local function sendUI(body, kit)
	local s, T = kit.state, kit.T
	local n = 0
	local function txt(t, col, size, font)
		n += 1
		return kit.text(body, t, size or 12, col or T.muted, font or kit.SANS, n)
	end
	txt("💸 Send money", T.ink, 15, kit.BOLD)
	txt(("To a player in this server · %s to %s per transfer · no fee"):format(money(O.MIN), money(kit.dev and O.DEVCAP or O.CAP)))
	local others = {}
	pcall(function()
		local P = game:GetService("Players")
		for _, p in ipairs(P:GetPlayers()) do
			if p ~= P.LocalPlayer then
				table.insert(others, { id = p.UserId, n = p.Name })
			end
		end
	end)
	if #others == 0 then
		txt("Nobody else is in this server right now.")
	end
	for _, p in ipairs(others) do
		n += 1
		local r = kit.row(body, n)
		kit.text(r, p.n, 13, T.ink, kit.BOLD, 1)
		local b = kit.buttons(r, 2)
		if ui.to == p.id then
			for _, v in ipairs(O.AMT) do
				if v <= (s.cash or 0) then
					kit.pill(b, money(v), "chip", function()
						ui.to = nil
						kit.act("more", "online", "send", p.id, v)
					end)
				end
			end
			kit.pill(b, "Cancel", "ghost", function()
				ui.to = nil
				kit.repaint()
			end)
		else
			kit.pill(b, "Send", "solid", function()
				ui.to = p.id
				kit.repaint()
			end)
		end
	end
	if #(s.xf or {}) > 0 then
		kit.section(body, "Recent transfers", n + 1)
		n += 1
		for _, x in ipairs(s.xf) do
			txt(x.to and ("Sent %s to %s"):format(kit.money(x.v), x.to) or ("Received %s from %s"):format(kit.money(x.v), tostring(x.from)), x.to and T.muted or T.good)
		end
	end
end
O.APPS = { ranks = { { "ranks", "Leaderboard", "b45309", "🏆" }, ranksUI }, xfer = { { "xfer", "Send Money", "047857", "💸" }, sendUI } }
return O
