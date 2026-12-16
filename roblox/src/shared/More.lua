-- Registry for the smaller web systems ported as self-contained modules (one file each: rules + phone screen).
-- A module exposes: KEY, APP = {key, name, hex, emoji} (optional phone app), Act(s, ctx, a, ...), Tick(s, log, ctx) (every 5 s),
-- and UI(body, kit) on the client. ctx = {dev, now}; kit = {state, act, text, pill, row, section, buttons, money, T, SANS, BOLD, MONO, dev}.
local Shared = script.Parent
local M = { mods = {}, list = {} }
M.NAMES = { "Metals", "Futures", "Props" }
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
function M.Apps()
	local out = {}
	for _, m in ipairs(M.list) do
		if m.APP then
			table.insert(out, m.APP)
		end
	end
	return out
end
function M.Has(app)
	for _, m in ipairs(M.list) do
		if m.APP and m.APP[1] == app then
			return m
		end
	end
	return nil
end
function M.Render(app, body, kit)
	local m = M.Has(app)
	if m and m.UI then
		m.UI(body, kit)
		return true
	end
	return false
end
return M
