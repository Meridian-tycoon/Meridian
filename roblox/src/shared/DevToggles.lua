-- Dev status switches on the Saves tab (Mark 2026-12-29): dev accounts only (Economy.IsDev).
-- "Wipe and dev start" now gives a clean save with no grants; these switches turn powers on and off.
-- s.devp = government immunity (read all over the shared modules: can't lose office, no arrests,
-- no cooldowns or penalties). The rest live in s.devf and are applied by M.Tick every 5 s.
local Office = require(script.Parent:WaitForChild("Office"))

local M = {}

M.LIST = {
	{ "imm", "🛡 Government immunity", "Can't lose office, no arrests, no cooldowns or penalties" },
	{ "appr", "📈 Always 100% approval", "Approval stays at 100% while you hold office" },
	{ "needs", "❤️ Needs always full", "Health, food and mind stay at 100" },
	{ "cash", "💵 Never run out of cash", "Cash is topped up to $1B whenever it falls below" },
	{ "trip", "✈️ Instant travel", "Every trip arrives right away" },
}

function M.On(s, k)
	if k == "imm" then
		return s.devp == true
	end
	return type(s.devf) == "table" and s.devf[k] == true
end

function M.Tick(s)
	local f = s.devf
	if type(f) ~= "table" then
		return false
	end
	local changed = false
	if f.appr then
		local p = Office.P(s)
		if (p.r or -1) >= 0 and p.appr ~= 100 then
			p.appr, changed = 100, true
		end
	end
	if f.needs and type(s.need) == "table" then
		for _, k in ipairs({ "h", "f", "m" }) do
			if s.need[k] ~= 100 then
				s.need[k], changed = 100, true
			end
		end
	end
	if f.cash and (s.cash or 0) < 1e9 then
		s.cash, changed = 1e9, true
	end
	if f.trip and type(s.trip) == "table" and (s.trip.arr or 0) > os.time() then
		s.trip.arr, changed = os.time(), true
	end
	return changed
end

function M.Install(handlers, ctx)
	function handlers.devtog(player, s, k)
		if not ctx.isDev(player) then
			return false, "Dev only"
		end
		local name
		for _, t in ipairs(M.LIST) do
			if t[1] == k then
				name = t[2]
			end
		end
		if not name then
			return false, "Unknown switch"
		end
		local on = not M.On(s, k)
		if k == "imm" then
			s.devp = on or nil
		else
			s.devf = type(s.devf) == "table" and s.devf or {}
			s.devf[k] = on or nil
		end
		M.Tick(s)
		return true, name .. (on and " ON" or " OFF")
	end
end

-- Saves tab rows (client). ui = { state, act, pill, buttonRow, text, T, SANS }
function M.UI(parent, order, ui)
	ui.text(parent, "Developer switches (tap to turn on or off):", 12, ui.T.muted, ui.SANS, order)
	for _, t in ipairs(M.LIST) do
		local on = M.On(ui.state or {}, t[1])
		local r = ui.buttonRow(parent, order)
		ui.pill(r, (on and "✅ " or "⬜ ") .. t[2], on and "chipOn" or "ghost", function()
			ui.act("devtog", t[1])
		end)
		ui.text(parent, t[3], 11, ui.T.muted, ui.SANS, order)
	end
end

return M
