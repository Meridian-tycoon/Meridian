-- Stub tests for Shared/StockTabs.lua (web mktApp tab row: Stocks / Crypto / Futures / Players / My IPO / Portfolio / Exchange).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_stocktabs.luau -a "$(cat roblox/src/shared/StockTabs.lua)"
local src = ...
assert(type(src) == "string", "pass StockTabs.lua")
local pass, fail = 0, 0
local function check(n, c)
	if c then pass += 1 else fail += 1 print("FAIL " .. n) end
end
local rendered
local More = { Has = function(k) return k ~= "missing" end, Render = function(k, _, kit) rendered = { k, kit.noPort } end }
local f = loadstring(src, "StockTabs")
setfenv(f, setmetatable({ script = { Parent = { WaitForChild = function(_, n) return n end } }, require = function(n) return n == "More" and More or {} end }, { __index = getfenv() }))
local ST = f()
check("seven tabs like web", #ST.TABS == 7 and ST.TABS[4][2] == "👥 Players" and ST.TABS[7][1] == "x")
local pills, opened = {}, nil
local kit = { buttons = function() return {} end, pill = function(_, label, _, fn) pills[label] = fn end, repaint = function() end, open = function(k) opened = k end }
check("stocks tab draws in place", ST.Other({}, kit) == false)
local btc, aapl = { s = "BTC", t = "c" }, { s = "AAA", t = "s" }
check("stocks lists stocks only", ST.Show(aapl, {}) and not ST.Show(btc, {}))
pills["🪙 Crypto"]()
check("crypto lists coins only", ST.Show(btc, {}) and not ST.Show(aapl, {}))
pills["💼 Portfolio"]()
local s = { mkt = { hold = { BTC = { q = 2, avg = 1 } } } }
check("portfolio lists holdings only", ST.Show(btc, s) and not ST.Show(aapl, s))
pills["👥 Players"]()
check("players draws Player Stocks without the portfolio block", ST.Other({}, kit) == true and rendered[1] == "pstk" and rendered[2] == true)
pills["🚀 My IPO"]()
check("my ipo draws Go Public", ST.Other({}, kit) == true and rendered[1] == "ipo" and rendered[2] == false)
pills["⏳ Futures"]()
check("futures draws Futures", ST.Other({}, kit) == true and rendered[1] == "fut")
pills["🏦 Exchange"]()
check("exchange opens the Exchange app, tab kept", opened == "exch" and ST.tab == "f")
print(("stocktabs: %d passed, %d failed"):format(pass, fail))
if fail > 0 then error("test_stocktabs failed") end
