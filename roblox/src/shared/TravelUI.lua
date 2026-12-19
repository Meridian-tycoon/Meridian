-- Travel app pieces kept out of Main.client.lua (lazily required): web rideOptions "🚗 Ride" tab and the full LUX list (luxHtml).
local RS = game:GetService("ReplicatedStorage")
local Travel = require(RS:WaitForChild("Shared"):WaitForChild("Travel"))
local U = {}
-- c = { row, text, pill, buttonRow, section, act, money, T, SANS, state }
function U.Rides(body, n, c)
	local s, T = c.state, c.T
	if s.trip then
		return n
	end
	local ci = Travel.Loc(table.clone(s))
	n += 1
	c.section(body, "🚗 Ride · getting around " .. tostring(c.city) .. (s.loc and s.loc.spot and (" · at " .. s.loc.spot) or ""), n)
	for _, sp in ipairs(Travel.Spots(ci)) do
		local km, o = Travel.Rides(s, sp)
		n += 1
		local r = c.row(body, n)
		c.text(r, ("%s · %.1f km away"):format(sp.label, km), 13, T.ink, c.SANS, 1)
		local br = c.buttonRow(r, 2)
		for _, x in ipairs(o) do
			local id, m = sp.id, x.m
			c.pill(br, ("%s · %s · %ds"):format(x.n, x.price > 0 and (x.price < 100 and ("$%.2f"):format(x.price) or c.money(x.price)) or "free", math.max(1, math.floor(x.sec + 0.5))), (s.cash or 0) < x.price and "ghost" or "chip", function()
				c.act("travel", "ride", id, m)
			end)
		end
	end
	return n
end
function U.Lux(body, n, c)
	local s, T = c.state, c.T
	local now, g0 = os.time(), nil
	n += 1
	c.text(body, "Keep an item for yourself to take vacations (restores mood and food), or charter it out for income. Upkeep is paid either way. Sells back for 80%.", 12, T.muted, c.SANS, n)
	for _, x in ipairs(Travel.LUX) do
		if x.g ~= g0 then
			g0 = x.g
			n += 1
			c.text(body, "<b>" .. g0 .. "</b>", 13, T.ink, c.SANS, n)
		end
		n += 1
		local rl = c.row(body, n)
		local kept = table.find(s.luxv or {}, x.k) ~= nil
		local biz = table.find(s.luxb or {}, x.k) ~= nil
		local perk = x.spd and (" · flights free, " .. math.floor((1 - x.spd) * 100 + 0.5) .. "% faster") or x.sea and (" · sail " .. x.sea .. " km/min" .. (x.max and (" up to " .. x.max .. " km") or "")) or x.heli and " · fly across town" or ""
		local k = x.k
		if not (kept or biz) then
			c.text(rl, ("%s · %s · upkeep %s/day · charter nets %s/day%s"):format(x.n, c.money(x.cost), c.money(x.up), c.money(x.gr - x.up), perk), 12, T.ink, c.SANS, 1)
			c.pill(c.buttonRow(rl, 2), "Buy " .. c.money(x.cost), (s.cash or 0) < x.cost and "ghost" or "solid", function() c.act("travel", "luxbuy", k) end)
		else
			local cd = ((s.luxvac or {})[k] or 0) + Travel.LUXVAC - now
			c.text(rl, biz and ("%s · Chartered · earning %s/day after upkeep"):format(x.n, c.money(x.gr - x.up))
				or ("%s · Personal · upkeep %s/day%s%s"):format(x.n, c.money(x.up), perk, cd > 0 and (" · next vacation in " .. math.ceil(cd / 3600) .. " h") or ""), 12, T.good, c.SANS, 1)
			local br = c.buttonRow(rl, 2)
			if not biz then
				c.pill(br, "Vacation", cd > 0 and "ghost" or "solid", function() c.act("travel", "luxvac", k) end)
			end
			c.pill(br, biz and "Keep for me" or "Run as business", "chip", function() c.act("travel", "luxmode", k) end)
			c.pill(br, "Sell " .. c.money(x.cost * 0.8), "ghost", function() c.act("travel", "luxsell", k) end)
		end
	end
	return n
end
return U
