-- Stub tests for Shared/Freight.lua (web freight exchange: lxPlan / lxExec / lxShArrive / lxVeh / lxDeliver / lxFinish / lxRunOrd / lxDay;
-- the hired-carrier fee goes to that rival like web lxExec 11708, and comes back off it when the carrier loses the load).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_lx.luau -a "$(cat roblox/src/shared/Freight.lua)"
local src = ...
assert(type(src) == "string", "pass Freight.lua")
local Data = require("../src/shared/GameData")
local pass, fail = 0, 0
local function check(n, c, x)
	if c then pass += 1 else fail += 1 print("FAIL " .. n .. (x ~= nil and (" :: " .. tostring(x)) or "")) end
end
local NOW = 1.8e9
local rnd = 0.5
local Fleet = { FXSLOTS = 100 }
Fleet.ByKey = { truck = { name = "Truck", cap = 20, cls = "truck" } }
function Fleet.Inv(s, ci) s.inv = s.inv or {} local k = tostring(ci) s.inv[k] = s.inv[k] or {} return s.inv[k] end
function Fleet.HasWh(s, ci) return (s.wh or {})[tostring(ci)] ~= nil end
function Fleet.EnsureWh(s, ci) s.wh = s.wh or {} s.wh[tostring(ci)] = s.wh[tostring(ci)] or 0 Fleet.Inv(s, ci) end
function Fleet.Cap(s, ci) return Fleet.HasWh(s, ci) and 400 or 0 end
function Fleet.Stored(s, ci) local t = 0 for _, n in pairs(Fleet.Inv(s, ci)) do t += n end return t end
function Fleet.Tpu() return 1 end
function Fleet.Km() return 1000 end
function Fleet.CanGo() return true end
function Fleet.Idle(v) return v.city ~= nil and not v.arr and not v.job and not v.cargo and not v.route end
function Fleet.CapU() return 20 end
function Fleet.LegSec() return 600 end
function Fleet.Fuel() return 10 end
function Fleet.SlotCap() return 100 end
function Fleet.WhCost() return 3000 end
function Fleet.EmbWhy() return "" end
function Fleet.Depart(s, v, to, g, q)
	if s.cash < 10 then return false end
	s.cash -= 10
	local inv = Fleet.Inv(s, v.city)
	if g then
		local n = math.min(20, inv[g] or 0, q or math.huge)
		inv[g] -= n
		v.cargo = { g = g, q = n }
	end
	v.from, v.dest, v.city, v.dep, v.arr = v.city, to, nil, NOW, NOW + 600
	return true
end
local Retail = { RIVALS = { { n = "Carrier A", cap = 100 }, { n = "Carrier B", cap = 400 } }, SUP = { cart = { u = "servings", c = 1 } }, ByKey = { cart = { name = "Street cart" } } }
function Retail.Rivals(s) s.rivals = s.rivals or { { nw = 100e9 }, { nw = 400e9 } } return s.rivals end
function Retail.RivalSeed(i) return Retail.RIVALS[i].cap * 1e9 end
function Retail.Rvk(i) return 2 end
function Retail.RivalFee(s, i, fee) local r = Retail.Rivals(s)[i] r.nw = math.min(1e14, r.nw + fee * Retail.Rvk(i)) end
function Retail.UnitCost() return 1 end
local sold = 0
local Mods = {
	GameData = Data, Fleet = Fleet, Retail = Retail,
	Logistics = { Quote = function(s, i, from, to, q, g) return { price = 500 * i, sec = 900, rel = 0.95, sea = false } end },
	AutoLine = { Block = function() return "" end },
	HQ = { Has = function() return true end },
	Sites = { GovWhy = function() return nil end, SellGood = function(s, g, q, ci) local inv = Fleet.Inv(s, ci) inv[g] -= q if inv[g] < 1e-6 then inv[g] = nil end local v = q * 7 s.cash += v sold += v return v, q end },
	NpcMkt = { Px = function() return 5 end, money = function(v) return "$" .. math.floor(v) end },
	Civil = { Unh = function() return false end },
	Deliv = { Back = function(v) if not v.arr then return false end v.from, v.dest = v.dest, v.from v.job = nil if v.cargo then v.cargo.rc = 1 end return true end },
}
local f = loadstring(src, "Freight")
local env = setmetatable({ script = { Parent = { WaitForChild = function(_, n) return n end } }, require = function(n) return Mods[n] end, os = { time = function() return NOW end }, math = setmetatable({ random = function() return rnd end }, { __index = math }) }, { __index = getfenv() })
setfenv(f, env)
local FX = f()
local g = "steel"
local s = { cash = 10000, wh = { ["1"] = 0, ["2"] = 0 }, inv = { ["1"] = { steel = 100 }, ["2"] = {} }, fleet = {}, shops = {} }
-- hire: fee to the rival
local nw0 = Retail.Rivals(s)[2].nw
local ok, m = FX.Act(s, {}, "send", "g", g, 1, 2, 50, "wh", "hire:2")
check("hired shipment starts", ok, m)
check("fee paid", s.cash == 9000, s.cash)
check("fee goes to that rival (nw += fee x rvk)", Retail.Rivals(s)[2].nw == nw0 + 2000)
check("goods leave the warehouse", s.inv["1"].steel == 50)
check("refuses NaN quantity", not FX.Act(s, {}, "send", "g", g, 1, 2, 0 / 0, "wh", "hire:2"))
check("refuses bad kind", not FX.Act(s, {}, "send", "g", g, 1, 2, 5, "x", "hire:2"))
check("refuses unknown carrier", not FX.Act(s, {}, "send", "g", g, 1, 2, 5, "wh", "hire:9"))
NOW += 1000
local log = {}
FX.Tick0(s, NOW, log)
check("delivered into the warehouse", s.inv["2"].steel == 50 and #s.lx.sh == 0, log[1])
check("history recorded", #s.lx.hist == 1 and s.lx.hist[1].mode == "hire")
-- lost load: refund, rival nw back, goods back
rnd = 0.99
FX.Act(s, {}, "send", "g", g, 1, 2, 10, "wh", "hire:1")
local nwA = Retail.Rivals(s)[1].nw
local c0 = s.cash
NOW += 1000
FX.Tick0(s, NOW, {})
check("lost: fee refunded", s.cash == c0 + 500)
check("lost: rival nw taken back", Retail.Rivals(s)[1].nw == nwA - 1000)
check("lost: goods back at source", s.inv["1"].steel == 50)
rnd = 0.5
-- sell on arrival
FX.Act(s, {}, "send", "g", g, 1, 2, 10, "mkt", "hire:1")
NOW += 1000
sold = 0
FX.Tick0(s, NOW, {})
check("mkt: sold on arrival", sold == 70 and s.inv["2"].steel == 50)
-- error mid-payout: shipment dropped, never paid twice / refunded
do
	local Sites = Mods.Sites
	local real = Sites.SellGood
	FX.Act(s, {}, "send", "g", g, 1, 2, 10, "mkt", "hire:1")
	local sh = s.lx.sh[#s.lx.sh]
	Sites.SellGood = function(s0, g0, q, ci) local v = q * 7 s0.cash += v error("boom after payout") end
	warn = function() end -- silence the drop warning
	local cA, srcA = s.cash, s.inv["1"].steel
	NOW += 1000
	FX.Tick0(s, NOW, {})
	Sites.SellGood = real
	check("error: paid once only", s.cash == cA + 70, s.cash - cA)
	check("error: no lost-refund of goods", s.inv["1"].steel == srcA)
	check("error: shipment dropped", #s.lx.sh == 0 and sh.proc)
	local cB = s.cash
	FX.ShArrive(s, sh, {})
	check("error: re-arrive does nothing", s.cash == cB)
end
-- new warehouse
local okN = FX.Act(s, {}, "send", "g", g, 1, 3, 10, "new", "hire:1")
check("new: opens a warehouse (paid)", okN and Fleet.HasWh(s, 3))
check("new refused where one exists", not FX.Act(s, {}, "send", "g", g, 1, 2, 10, "new", "hire:1"))
NOW += 1000
FX.Tick0(s, NOW, {})
-- room check
s.inv["1"].steel = 1000
check("room check (400 t warehouse)", not FX.Act(s, {}, "send", "g", g, 1, 2, 500, "wh", "hire:1"))
s.inv["1"].steel = 25
-- own fleet job
s.fleet = { { id = 1, type = "truck", city = 1 } }
local okJ, mJ = FX.Act(s, {}, "send", "g", g, 1, 2, 25, "wh", "own:all")
check("own job starts", okJ, mJ)
local j = s.lx.jobs[1]
check("first load on the road", s.fleet[1].arr and s.fleet[1].cargo.q == 20 and j.left == 5, j and j.left)
check("vehicle marked on the job", s.fleet[1].job == j.id and s.fleet[1].cargo.lxj == j.id)
-- arrival (what Fleet.Run does)
local v = s.fleet[1]
local function arrive()
	local d = v.dest
	if v.cargo then FX.OnLx(s, v, d, {}) end
	v.city, v.dest, v.cargo, v.arr = d, nil, nil, nil
end
arrive()
check("load delivered", j.got == 20)
FX.Tick0(s, NOW, {})
check("drives back empty", v.arr and v.dest == 1 and not v.cargo)
arrive()
FX.Tick0(s, NOW, {})
check("second load", v.cargo and v.cargo.q == 5 and j.left == 0)
arrive()
FX.Tick0(s, NOW, {})
check("job finished and recorded", #s.lx.jobs == 0 and s.lx.hist[1].mode == "own" and s.lx.hist[1].q == 25 and v.job == nil)
-- cancel returns the rest
s.inv["1"].steel = 40
v.city = 1
FX.Act(s, {}, "send", "g", g, 1, 2, 40, "wh", "own:all")
local jid = s.lx.jobs[1].id
local before = s.inv["1"].steel or 0
FX.Act(s, {}, "jcancel", jid)
check("cancel: waiting goods back, load recalled", #s.lx.jobs == 0 and (s.inv["1"].steel or 0) == before + 20 and v.cargo.rc == 1)
arrive()
-- standing order: refill warehouse 2 up to target
s.inv["1"].steel = (s.inv["1"].steel or 0) + 100
local okO = FX.Act(s, {}, "onew", g, "wh", 2, "all", "hire")
check("order added", okO and #s.lx.ord == 1)
local o = s.lx.ord[1]
FX.Act(s, {}, "oset", o.id, "tgt", (s.inv["2"].steel or 0) + 30)
local n0 = #s.lx.sh
FX.Day(s)
check("order sent up to target", #s.lx.sh == n0 + 1 and s.lx.sh[#s.lx.sh].q == 30, o.why)
FX.Day(s)
check("incoming counts: no double send", #s.lx.sh == n0 + 1, o.why)
-- business stock by hire only
s.shops = { { id = 1, k = "cart", city = 1, stock = 100 }, { id = 2, k = "cart", city = 2, stock = 0 } }
check("stock can't go by own fleet", not FX.Act(s, {}, "send", "s", "cart", 1, 2, 50, "wh", "own:all"))
local okS = FX.Act(s, {}, "send", "s", "cart", 1, 2, 50, "wh", "hire:1")
check("stock shipment", okS and s.shops[1].stock == 50)
NOW += 1000
FX.Tick0(s, NOW, {})
check("stock delivered to the branch", s.shops[2].stock == 50)
-- old save / load sanitise
local s2 = { lx = { jobs = { { id = 3, from = 1, to = 999, g = g, left = 7 } }, sh = { "bad" }, ord = {} } }
FX.Load(s2)
check("load: bad job goods returned", #s2.lx.jobs == 0 and s2.inv["1"].steel == 7 and #s2.lx.sh == 0)
check("worth counts goods in transit", FX.Worth({ lx = { jobs = { { g = g, left = 10 } }, sh = {} } }) > 0)
-- Overview / History display data (web lxSnap, lxLevels, lxOverview, lxHistTab route table)
local s3 = { cash = 0, wh = { ["1"] = 0, ["2"] = 0 }, inv = { ["1"] = { [g] = 380 }, ["2"] = { [g] = 20 } }, fleet = {}, lx = { jobs = {}, sh = {}, ord = {}, hist = {}, rt = {} } }
for d = 1, 33 do FX.Snap(s3, d) end
check("snap keeps last 30", #s3.lx.sth == 30 and s3.lx.sth[1].d == 4 and s3.lx.sth[30].d == 33)
FX.Snap(s3, 33)
check("snap same day replaces", #s3.lx.sth == 30 and s3.lx.sth[30].u == 400 and s3.lx.sth[30].c == 800 and s3.lx.sth[30].v == 2000)
local ws, pts = FX.Levels(s3)
check("levels fullest first", #ws == 2 and ws[1].p == 95 and ws[2].p == 5 and #pts == 30)
check("level colours", FX.Lvl(95) == "dc2626" and FX.Lvl(75) == "d97706" and FX.Lvl(5) == "94a3b8" and FX.Lvl(50) == "16a34a")
local ov = FX.Overview(s3)
check("overview totals", ov.used == 400 and ov.cap == 800 and ov.whn == 2 and ov.val == 2000 and #ov.items == 1 and ov.cities[1].ci == "1")
s3.lx.rt = { a = { g = g, from = 1, to = 2, n = 1, q = 1, cost = 10, val = 100, base = 50 }, b = { g = g, from = 2, to = 1, n = 1, q = 1, cost = 90, val = 50, base = 50 } }
local rts = FX.Routes(s3)
check("routes sorted by net", #rts == 2 and rts[1].net == 40 and rts[2].net == -90)
print(("lx: %d passed, %d failed"):format(pass, fail))
if fail > 0 then error("test_lx failed") end
