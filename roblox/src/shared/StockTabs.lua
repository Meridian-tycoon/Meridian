-- Stocks phone app tab layout (web mktApp 6742: the ph-seg row 📈 Stocks / 🪙 Crypto / ⏳ Futures / 👥 Players / 🚀 My IPO /
-- 💼 Portfolio / 🏦 Exchange, mkTab). Client-only and lazily required from the Stocks branch of Main.client.lua.
-- Stocks / Crypto / Portfolio filter the existing asset list (Portfolio = only holdings, then the Player companies block, web
-- ipoPortHtml); Futures, Players and My IPO draw the Futures, Player Stocks and Go Public apps' UIs inside the Stocks app
-- (Players without the portfolio block, as web ipoListHtml); Exchange opens the Exchange app (web exApp in the same tab).
-- The stand-alone Futures / Player Stocks / Go Public / Exchange apps stay on the home screen as shortcuts.
local Shared = script.Parent
local ST = { tab = "s" }
ST.TABS = { { "s", "📈 Stocks" }, { "c", "🪙 Crypto" }, { "f", "⏳ Futures" }, { "y", "👥 Players" }, { "i", "🚀 My IPO" }, { "p", "💼 Portfolio" }, { "x", "🏦 Exchange" } }
ST.APP = { f = "fut", y = "pstk", i = "ipo" }

-- draws the tab row; true when the tab was drawn here (another app's UI), false for Stocks / Crypto / Portfolio
function ST.Other(body, kit)
	local r = kit.buttons(body, -100)
	for _, t in ipairs(ST.TABS) do
		kit.pill(r, t[2], ST.tab == t[1] and "chipOn" or "chip", function()
			if t[1] == "x" then
				if kit.open then
					kit.open("exch")
				end
				return
			end
			ST.tab = t[1]
			kit.repaint()
		end)
	end
	local key = ST.APP[ST.tab]
	if not key then
		return false
	end
	local More = require(Shared:WaitForChild("More"))
	if not More.Has(key) then
		ST.tab = "s"
		return false
	end
	kit.noPort = ST.tab == "y"
	More.Render(key, body, kit)
	return true
end

-- which assets the current tab lists (web mkTab s: stocks, c: coins, p: what you hold)
function ST.Show(a, s)
	if ST.tab == "c" then
		return a.t == "c"
	elseif ST.tab == "p" then
		local h = ((s and s.mkt and s.mkt.hold) or {})[a.s]
		return h ~= nil and (h.q or 0) > 0
	end
	return a.t ~= "c"
end

-- after the list: Portfolio tab adds the player companies block (web ipoPortHtml)
function ST.After(body, kit, n)
	if ST.tab == "p" then
		require(Shared:WaitForChild("IPOTrade")).PortUI(body, kit, n)
	end
end

return ST
