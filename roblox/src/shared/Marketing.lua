-- Marketing campaigns (web comment 2081, mkc, MKT, mcLive, mktMult, mktBase, mktCost, mktBoost, mktDay, mktLaunch, mktDur, mktLeft,
-- mktHtml, index.html 2081-2107) and burnout (web burnout 3011). Paid, timed pushes that multiply business gross inside Retail.Profit.
-- Cost = min x PRICE[size] (flat 1 for global) + boost x days x P x 0.75, where P = the city's (or every city's) profit per game day
-- without campaigns. Fatigue per place (city id, or "all" for global): boost / (1 + f); each launch adds +1, decays 0.25 per game day.
-- One campaign at a time per city, one global at a time. A More.lua module with its own phone app (Marketing).
-- s.mkc = {camps = {{k, city (nil = global), b, ["end"]}}, fat = {[ci or "all"] = f}, dt = last fatigue decay (os.time)}.
-- Roblox: one game day = one real hour (3600 s); profit is per real hour.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local MK = { KEY = "mktc", APP = { "ads", "Marketing", "be185d", "📣" } }
local PRICE = { 0.6, 0.8, 1, 1.35, 1.8 }
local DAY = 3600
MK.DAY = DAY
-- web MKT
MK.T = {
	{ k = "blitz", n = "Billboard blitz", e = "🪧", days = 5 / 24, b = 0.40, min = 1500 },
	{ k = "flyer", n = "Flyers", e = "📄", days = 1, b = 0.12, min = 300 },
	{ k = "radio", n = "Radio spots", e = "📻", days = 2, b = 0.20, min = 2500 },
	{ k = "tv", n = "TV campaign", e = "📺", days = 4, b = 0.30, min = 20000 },
	{ k = "global", n = "Global campaign", e = "🌍", days = 3, b = 0.08, min = 60000, g = true },
}
MK.TK = {}
for _, t in ipairs(MK.T) do
	MK.TK[t.k] = t
end

local function round(x)
	return math.floor(x + 0.5)
end
-- web mkc: campaign state, defaulted for old saves
function MK.S(s)
	local a = type(s.mkc) == "table" and s.mkc or {}
	s.mkc = a
	if type(a.camps) ~= "table" then
		a.camps = {}
	end
	if type(a.fat) ~= "table" then
		a.fat = {}
	end
	return a
end
-- web mcLive: campaigns still running at now (read-only: works on the client's copy too)
function MK.Live(s, now)
	now = now or os.time()
	local out = {}
	local a = type(s) == "table" and type(s.mkc) == "table" and s.mkc.camps
	for _, x in ipairs(type(a) == "table" and a or {}) do
		if type(x) == "table" and (x["end"] or 0) > now then
			table.insert(out, x)
		end
	end
	return out
end
-- web mktMult: sales multiplier for city ci (used by Retail.Profit)
function MK.Mult(s, ci, now)
	local a = type(s) == "table" and type(s.mkc) == "table" and s.mkc.camps
	if type(a) ~= "table" or #a == 0 then
		return 1 -- no campaigns: skip building the MK.Live table (called per shop per Retail.Profit)
	end
	local m = 1
	for _, x in ipairs(MK.Live(s, now)) do
		if x.city == nil or x.city == ci then
			m *= 1 + (tonumber(x.b) or 0)
		end
	end
	return m
end
-- web burnout: a player whose mood need is under 15 sells 10% less
function MK.Burnout(s)
	local n = s and s.need
	return (type(n) == "table" and type(n.m) == "number" and n.m < 15) and 0.9 or 1
end
local function cityProfit(s, ci)
	local HQ = require(Shared:WaitForChild("HQ"))
	local t = 0
	for _, x in ipairs(s.shops or {}) do
		if x.city == ci then
			t += HQ.ShopProfit(s, x)
		end
	end
	return t
end
local function ownCities(s)
	local seen, out = {}, {}
	for _, x in ipairs(s.shops or {}) do
		if Data.Cities[x.city] and not seen[x.city] then
			seen[x.city] = true
			table.insert(out, x.city)
		end
	end
	table.sort(out)
	return out
end
MK.Cities = ownCities
-- web mktBase: profit per game day without campaigns, of city ci (or every city you own in when ci is nil)
function MK.Base(s, ci, now)
	if ci then
		return math.max(0, cityProfit(s, ci) / MK.Mult(s, ci, now))
	end
	local t = 0
	for _, id in ipairs(ownCities(s)) do
		t += math.max(0, cityProfit(s, id) / MK.Mult(s, id, now))
	end
	return t
end
-- web mktCost
function MK.Cost(s, t, ci, now)
	local c = Data.Cities[ci]
	return round(t.min * (t.g and 1 or PRICE[(c and c.size) or 3]) + t.b * t.days * MK.Base(s, (not t.g) and ci or nil, now) * 0.75)
end
local function fkey(t, ci)
	return t.g and "all" or tostring(ci)
end
-- web mktBoost
function MK.Boost(s, t, ci)
	local f = type(s.mkc) == "table" and type(s.mkc.fat) == "table" and s.mkc.fat[fkey(t, ci)] or 0
	return t.b / (1 + (tonumber(f) or 0))
end
-- web mktDur / mktLeft
function MK.Dur(t)
	if t.days < 1 then
		return round(t.days * 24) .. " hours"
	end
	return t.days .. " day" .. (t.days > 1 and "s" or "")
end
function MK.Left(x, now)
	local d = ((x["end"] or 0) - (now or os.time())) / DAY
	return d >= 1 and ("%.1f days"):format(d) or (math.max(1, round(d * 24)) .. "h")
end
-- why a campaign can't run now (nil = it can)
function MK.Busy(s, t, ci, now)
	for _, x in ipairs(MK.Live(s, now)) do
		if t.g and x.city == nil then
			return "A global campaign is already running"
		end
		if not t.g and x.city == ci then
			return "A campaign is already running in " .. Data.Cities[ci].name
		end
	end
	return nil
end
-- web mktDay: fatigue decays 0.25 a game day, finished campaigns are dropped (by age only)
function MK.Day(s, now)
	local a = MK.S(s)
	for k, f in pairs(a.fat) do
		local v = math.max(0, (tonumber(f) or 0) - 0.25)
		a.fat[k] = v > 0 and v or nil
	end
	a.camps = MK.Live(s, now)
end
function MK.Tick(s, log, ctx)
	if type(s.mkc) ~= "table" then
		return
	end
	local now = ctx.now
	local a = MK.S(s)
	a.dt = tonumber(a.dt) or now
	if a.dt > now then
		a.dt = now
	end
	local n = 0
	while now - a.dt >= DAY and n < 48 do
		a.dt += DAY
		n += 1
		MK.Day(s, now)
	end
	if n >= 48 then
		a.dt = now
	end
end

-- web mktLaunch: the server prices and checks everything; the client only sends the tier and the city
function MK.Act(s, ctx, a, k, ci)
	if a ~= "launch" then
		return false, "Unknown action"
	end
	local now = ctx.now or os.time()
	local t = type(k) == "string" and MK.TK[k]
	if not t then
		return false, "Unknown campaign"
	end
	ci = tonumber(ci)
	local c = ci and Data.Cities[ci]
	if not t.g then
		if not c or ci ~= math.floor(ci) then
			return false, "Unknown city"
		end
		local own = false
		for _, x in ipairs(s.shops or {}) do
			own = own or x.city == ci
		end
		if not own then
			return false, "You have no businesses in " .. c.name
		end
	elseif #ownCities(s) == 0 then
		return false, "You have no businesses yet"
	end
	local busy = MK.Busy(s, t, ci, now)
	if busy then
		return false, busy
	end
	local p = MK.Cost(s, t, ci, now)
	if not (p > 0) or (s.cash or 0) < p then
		return false, "Not enough cash"
	end
	local b = MK.Boost(s, t, ci)
	local M = MK.S(s)
	M.dt = M.dt or now
	s.cash -= p
	table.insert(M.camps, { k = t.k, city = (not t.g) and ci or nil, b = b, ["end"] = now + t.days * DAY })
	local key = fkey(t, ci)
	M.fat[key] = (tonumber(M.fat[key]) or 0) + 1
	return true, ("%s %s%s launched: −$%s, +%d%% sales for %s"):format(t.e, t.n, t.g and "" or (" in " .. c.name), tostring(p), round(b * 100), MK.Dur(t))
end

-- phone app (web mktHtml, one city at a time)
local sel = nil
function MK.UI(body, kit)
	local s, T = kit.state, kit.T
	local now = os.time()
	local list = ownCities(s)
	local o = 0
	local function nx()
		o += 1
		return o
	end
	kit.text(body, "Paid ads lift sales of every business in a city. Repeating too soon wears out the audience: each launch halves the next boost there, recovering a quarter a game day.", 12, T.muted, kit.SANS, nx())
	if #list == 0 then
		kit.text(body, "Open a business first: campaigns run in cities where you trade.", 13, T.muted, kit.SANS, nx())
		return
	end
	local here = s.loc and s.loc.city
	local ok = false
	for _, id in ipairs(list) do
		ok = ok or id == sel
	end
	if not ok then
		sel = nil
		for _, id in ipairs(list) do
			if id == here then
				sel = id
			end
		end
		sel = sel or list[1]
	end
	local tr = kit.buttons(body, nx())
	for _, id in ipairs(list) do
		kit.pill(tr, Data.Cities[id].name, id == sel and "chipOn" or "chip", function()
			sel = id
			kit.repaint()
		end)
	end
	local c = Data.Cities[sel]
	local live = MK.Live(s, now)
	local lines = {}
	for _, x in ipairs(live) do
		local t = MK.TK[x.k]
		if t and (x.city == sel or x.city == nil) then
			table.insert(lines, ("%s %s <font color=\"#4ade80\">+%d%%</font> · %s left"):format(t.e, t.n, round((x.b or 0) * 100), MK.Left(x, now)))
		end
	end
	kit.section(body, "Marketing in " .. c.name, nx())
	kit.text(body, #lines > 0 and table.concat(lines, "\n") or "No campaign running here.", 13, T.ink, kit.SANS, nx())
	for _, t in ipairs(MK.T) do
		local busy = MK.Busy(s, t, sel, now) ~= nil
		local p, b = MK.Cost(s, t, sel, now), MK.Boost(s, t, sel)
		local r = kit.row(body, nx())
		kit.text(r, t.e .. " " .. t.n, 14, T.ink, kit.BOLD, 1)
		kit.text(r, ("+%d%% sales %s for %s%s"):format(round(b * 100), t.g and "in all your cities" or "here", MK.Dur(t), b < t.b - 0.001 and (" <font color=\"#f87171\">(audience tired: was +%d%%)</font>"):format(round(t.b * 100)) or ""), 12, T.muted, kit.SANS, 2)
		local running = false
		for _, x in ipairs(live) do
			running = running or (x.k == t.k and (t.g or x.city == sel))
		end
		kit.pill(kit.buttons(r, 3), busy and (running and "Running" or "Wait") or ("Run " .. kit.money(p)), (busy or (s.cash or 0) < p) and "ghost" or "solid", function()
			if not busy then
				kit.act("more", MK.KEY, "launch", t.k, sel)
			end
		end)
	end
end

return MK
