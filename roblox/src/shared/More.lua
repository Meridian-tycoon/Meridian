-- Registry for the smaller web systems ported as self-contained modules (one file each: rules + phone screen).
-- A module exposes: KEY, APP = {key, name, hex, emoji} (optional phone app), Act(s, ctx, a, ...), Tick(s, log, ctx) (every 5 s),
-- and UI(body, kit) on the client. ctx = {dev, now}; kit = {state, act, text, pill, row, section, buttons, money, T, SANS, BOLD, MONO, dev}.
local Shared = script.Parent
local M = { mods = {}, list = {}, wxAt = setmetatable({}, { __mode = "k" }) }
M.NAMES = { "Metals", "Futures", "Props", "LifeX", "IPO", "Brands", "Civil", "Intel", "Deep", "Bazaar", "Staff", "Online", "Personal", "PAuction", "WarFund", "PMarket", "IPOTrade", "Marketing", "AutoLine", "Report", "Commons", "Cabinet", "SpaceNet", "Aurora", "Airfield", "GovMove", "PresDecor", "NpcMkt", "Freight" }
for _, n in ipairs(M.NAMES) do
	local m = require(Shared:WaitForChild(n))
	M.mods[m.KEY] = m
	table.insert(M.list, m)
end
M.DAY = 3600 -- one web game day (DAYMS) in seconds

function M.Act(s, ctx, key, a, ...)
	local m = M.mods[key]
	if not (m and m.Act) then
		return false, "Unknown action"
	end
	return m.Act(s, ctx, a, ...)
end
function M.Tick(s, log, ctx)
	-- web wxNews every 30 s (WorldExtras.WxNews)
	if (ctx.now or 0) - (M.wxAt[s] or 0) >= 30 then
		M.wxAt[s] = ctx.now
		pcall(require(Shared:WaitForChild("WorldExtras")).WxNews, s, log, ctx.now)
	end
	for _, m in ipairs(M.list) do
		if m.Tick then
			m.Tick(s, log, ctx)
		end
		if m.Income and ctx.hours then
			s.cash += m.Income(s) * ctx.hours
		end
	end
end
-- extra net worth (holdings these modules keep outside cash)
function M.Worth(s)
	local t = 0
	for _, m in ipairs(M.list) do
		if m.Worth then
			t += m.Worth(s)
		end
	end
	return t
end
-- phone apps: a module has one APP + UI, or several in APPS = {key = {appdef, ui}}
function M.Apps()
	local out = {}
	for _, m in ipairs(M.list) do
		if m.APP then
			table.insert(out, m.APP)
		end
		for _, a in pairs(m.APPS or {}) do
			table.insert(out, a[1])
		end
	end
	table.sort(out, function(a, b)
		return a[2] < b[2]
	end)
	return out
end
function M.Has(app)
	for _, m in ipairs(M.list) do
		if m.APP and m.APP[1] == app then
			return m.UI
		end
		if m.APPS and m.APPS[app] then
			return m.APPS[app][2]
		end
	end
	return nil
end
function M.Render(app, body, kit)
	local ui = M.Has(app)
	if ui then
		ui(body, kit)
		return true
	end
	return false
end
return M
