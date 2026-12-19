-- Stub tests for wave 6: weekly empire report (web wrDay/wrHtml 12368-12392, Report.lua), Death Iron Dome on ctx.dev only and
-- D.KEEP keeping the player-market/auction records, GameOver showing the server's refusal.
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_wave6.luau -a "$(cat roblox/src/shared/Report.lua)" "$(cat roblox/src/shared/Death.lua)" "$(cat roblox/src/shared/GameOver.lua)"
local repSrc, deathSrc, goSrc = ...
assert(type(repSrc) == "string" and #repSrc > 1000 and type(deathSrc) == "string" and type(goSrc) == "string", "pass sources (see header)")
local Data = require("../src/shared/GameData")
local pass, fail = 0, 0
local function check(name, cond, extra)
	if cond then pass += 1 else fail += 1; print("FAIL " .. name .. (extra ~= nil and (" :: " .. tostring(extra)) or "")) end
end
local staffHas = {}
local Mods = {
	GameData = Data,
	Economy = { OpByKey = { farm = { name = "Farm" } }, Profit = function(b) return b.p end },
	HQ = { ShopProfit = function(_, x) return x.p end },
	Retail = { ByKey = { cafe = { name = "Cafe" } } },
	Staff = {
		BY = { mkt = { "mkt", "📣", "Marketing", 3000 }, hr = { "hr", "🧑‍💼", "HR", 2500 }, cfo = { "cfo", "💼", "Finance (CFO)", 6000 } },
		OFD = { { "mkt" }, { "hr" }, { "cfo" } },
		Has = function(_, k) return staffHas[k] == true end,
		P = function() return 1 end,
		CampOn = function() return false end,
		Pay = function(_, k) return staffHas[k] and ({ mkt = 2550, hr = 2500, cfo = 5100 })[k] or 0 end,
	},
	Deep = { Bunk = function() return { lv = 0 } end, BUNK = { surv = {}, loss = { icbm = 0.5 } } },
	Travel = { Evac = function() return false end },
	Army = { W = { icbm = { n = "ICBM", i = "🚀" } } },
}
local Shared = { WaitForChild = function(_, n) return n end }
local env = setmetatable({ script = { Parent = Shared } }, { __index = getfenv(1) })
env.require = function(n) local m = Mods[n]; assert(m ~= nil, "unstubbed " .. tostring(n)); return m end
local function load(src, name)
	local f, err = loadstring(src, "=" .. name); assert(f, err); setfenv(f, env); Mods[name] = f(); return Mods[name]
end
local R = load(repSrc, "Report")
local D = load(deathSrc, "Death")

-- 1. segments: sites by operation name, shops by shop name
local s = { biz = { { op = "farm", p = 100 }, { op = "farm", p = 50 } }, shops = { { k = "cafe", p = 30 } }, day = 3 }
local g = R.Seg(s)
check("seg farm", g.Farm == 150, g.Farm)
check("seg cafe", g.Cafe == 30)
-- 2. managers: marketing extra profit and HR saving (web ofGain)
staffHas = { mkt = true, hr = true, cfo = true }
local m = R.Mgr(s, g)
check("mkt gain = b - b/1.06", math.abs(m.mkt - (180 - 180 / 1.06)) < 1e-6, m.mkt)
check("hr gain = pays/.85*.15", math.abs(m.hr - (2550 + 5100) / 0.85 * 0.15) < 1e-6, m.hr)
staffHas = {}
-- 3. seven days -> report
local log = {}
s.mkt = { hold = { ABC = { q = 10 } } }
s.ob = { ptot = 100 }
for i = 1, 6 do
	check("no report day " .. i, R.Day(s, 1000, { ABC = 5 }, log, 1, { Farm = 100, Cafe = 10 }, {}) == nil)
end
s.ob.ptot = 400
local r = R.Day(s, 1500, { ABC = 8 }, log, 1, { Farm = 100, Cafe = 10 }, { mkt = 7 })
check("report written", r ~= nil and s.wr.last == r and s.wr.c == nil)
check("week 1", r.wk == 1 and s.wr.h[1].wk == 1)
check("tot 770", r.tot == 770, r and r.tot)
check("seg sorted", r.seg[1].k == "Farm" and r.seg[1].v == 700)
check("bank delta", r.bank == 300, r.bank)
check("stock move best", r.best and r.best.t == "ABC shares" and r.best.v == 30)
check("nw", r.nw0 == 1000 and r.nw1 == 1500)
check("log line", log[1] and log[1]:find("Week 1 report: net worth up $500", 1, true) ~= nil, log[1])
check("mgr name", r.mgr[1].k == "Marketing" and r.mgr[1].v == 7)
-- 4. week 2: moves vs last week, gone segment
for i = 1, 7 do
	r = R.Day(s, 1200, {}, nil, 2, { Farm = 50 }, {})
end
check("week 2", r.wk == 2 and #s.wr.h == 2)
check("worst = Farm -350 (Cafe gone -70 also listed)", r.worst and r.worst.t == "Farm" and r.worst.v == -350, r.worst and r.worst.t)
check("best none (all down)", r.best == nil)
local L = R.Lines(s)
check("lines head", L[1][1]:find("Week 2 report", 1, true) ~= nil)
check("lines past weeks", L[#L][1]:find("week 1", 1, true) ~= nil)
check("lines empty save", R.Lines({})[1][1]:find("first report", 1, true) ~= nil)
-- 5. history capped at 12
for i = 1, 7 * 12 do R.Day(s, 1, {}, nil, 3, {}, {}) end
check("history 12", #s.wr.h == 12)
-- 6. tick: first sight only stamps, then one report day per new game day
local t = {}
R.Tick(t, {}, { now = 3600 * 10, nw = 5 })
check("tick first sight", t.wr.dd == 10 and t.wr.c == nil)
R.Tick(t, {}, { now = 3600 * 10 + 5, nw = 5 })
check("tick same day", t.wr.c == nil)
R.Tick(t, {}, { now = 3600 * 13, nw = 5 })
check("tick new day (missed days count once)", t.wr.c and t.wr.c.days == 1 and t.wr.dd == 13)
-- 7. Death: Iron Dome only for the server-verified dev, never a saved s.devp
local ci = 1
local p = { cash = 1000, need = { h = 80 }, loc = { city = ci }, devp = true }
local hr = D.Hit(p, "icbm", ci, "X", false, false, {}, function() return 1 end, 1)
check("saved devp gets no dome", hr.dome == nil and p.dead ~= nil)
local p2 = { cash = 1000, need = { h = 80 }, loc = { city = ci } }
check("ctx.dev gets dome", D.Hit(p2, "icbm", ci, "X", false, true, {}).dome == 1)
-- 8. KEEP
local keep = {}
for _, k in ipairs(D.KEEP) do keep[k] = true end
check("KEEP pmk/pauc/xf", keep.pmk and keep.pauc and keep.xf and keep.exch)
p.pmk, p.pauc, p.biz = { done = { a = 1 } }, { mine = {} }, { 1 }
D.NewGame(p, { cash = 5 }, 1)
check("new game keeps pmk/pauc", p.pmk and p.pmk.done.a == 1 and p.pauc ~= nil and p.biz == nil and p.cash == 5)
-- 9. GameOver shows the server's refusal
check("gameover refusal label", goSrc:find("why.Text = ok == false", 1, true) ~= nil and goSrc:find('ask("death", "new", "RESTART")', 1, true) ~= nil)
print(("wave6: %d passed, %d failed"):format(pass, fail))
if fail > 0 then error("tests failed") end
