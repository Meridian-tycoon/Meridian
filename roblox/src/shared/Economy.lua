-- Pure economy rules shared by server and client.
local RS = game:GetService("ReplicatedStorage")
local Shared = RS:WaitForChild("Shared")
local Data = require(Shared:WaitForChild("GameData"))
local Config = require(Shared:WaitForChild("Config"))

local Economy = {}
Economy.OpByKey = {}
for _, op in ipairs(Data.Ops) do
	Economy.OpByKey[op.key] = op
end

-- Bigger cities pay a bit more for goods and cost more to run in (same idea as the web game).
local SIZE_PRICE = { 0.85, 0.92, 1.0, 1.08, 1.18 }

function Economy.City(index)
	return Data.Cities[index]
end

function Economy.HasDeposit(city, good)
	for _, d in ipairs(city.deposits) do
		if d == good then
			return true
		end
	end
	return false
end

-- Output multiplier for an operation in a city.
function Economy.OutputRate(op, city)
	if op.deposit and not Economy.HasDeposit(city, op.deposit) then
		return Config.NoDepositOutput
	end
	return 1
end

function Economy.BuildCost(op, city)
	return math.floor(op.cost * SIZE_PRICE[city.size or 3])
end

-- Web siteEst: upkeep is o.up per hectare, the same in every city.
function Economy.Upkeep(op, city)
	return op.upkeep
end

-- web wevGoodF (world events, Bazaar.GoodF): 1.3 / 1.4 on the running event's goods; the factor comes from the shared week, so every
-- server agrees. Loaded lazily (Bazaar needs Retail, which needs this module's callers).
local Baz
function Economy.EvGoodF(good)
	if not Baz then -- only a successful load is kept (a failed one, e.g. mid-load, is tried again next call)
		local ok, m = pcall(function()
			return require(Shared:WaitForChild("Bazaar"))
		end)
		Baz = ok and type(m) == "table" and m or nil
	end
	local f = Baz and Baz.GoodF and Baz.GoodF(good) or 1
	return (type(f) == "number" and f >= 1 and f <= 1.5) and f or 1
end
function Economy.SellPrice(good, city, s)
	local g = Data.Goods[good]
	if not g then
		return 0
	end
	return g.price * Config.SellSpread * Economy.CityF(good, city, s)
end
-- Web cityF0: raw goods sell for 0.75 where the city has the deposit, crops 0.85 in small cities and 1.1 in big ones,
-- other raw 1.2; mid goods 1; finished goods 0.8 + 0.1 × city size. Times the world-event factor (web cityF = cityF0 × wevGoodF).
-- s (optional, the player's save): web pmF, player NPC-market sales set the city price (Shared/NpcMkt.lua, s.mpx)
function Economy.CityF(good, city, s)
	local g = Data.Goods[good]
	if not g or g.gov then
		return 1
	end
	local f = Economy.CityF0(good, city) * Economy.EvGoodF(good)
	return s and f * Economy.PmF(s, city, good, f) or f
end
-- web pmF(c, g, f): the last player sale price in that city over the normal price, 0.5x-2x (1 with no sale)
local cidx
function Economy.PmF(s, city, good, f)
	local mp = type(s) == "table" and s.mpx
	if type(mp) ~= "table" or not city then
		return 1
	end
	if not cidx then
		cidx = {}
		for i, c in ipairs(Data.Cities) do
			cidx[c] = i
		end
	end
	local ci = type(city) == "number" and city or cidx[city]
	local m = ci and mp[tostring(ci) .. ":" .. good]
	local g = Data.Goods[good]
	if type(m) ~= "table" or not tonumber(m.p) or not g or not (f > 0) then
		return 1
	end
	return math.clamp(m.p / (g.price * f), 0.5, 2)
end
function Economy.CityF0(good, city)
	local g = Data.Goods[good]
	if not g or g.gov then
		return 1
	end
	local size = (city and city.size) or 3
	if g.tier == "raw" then
		if city and Economy.HasDeposit(city, good) then
			return 0.75
		end
		if good == "wheat" or good == "corn" or good == "cattle" then
			return size <= 2 and 0.85 or 1.1
		end
		return 1.2
	end
	if g.tier == "mid" then
		return 1
	end
	return 0.8 + 0.1 * size
end

-- web buyGood: G[g][1] x cityF(c,g) x depth avg x 1.15. city (table or index) gives the city factor, so a raw good never
-- costs less to buy than it sells for in the same city (no buy-then-sell loop). Without a city only the event factor applies.
function Economy.BuyPrice(good, city, s)
	local g = Data.Goods[good]
	if not g then
		return math.huge
	end
	if type(city) == "number" then
		city = Data.Cities[city]
	end
	if g.gov then
		return g.price * Config.BuyMarkup
	end
	-- web cityFb: buy prices leave out the player-sale factor pmF (s is ignored), so pumping a city price with
	-- cheap player listings can't make buying there cheaper (pmF price-pump loop)
	return g.price * Config.BuyMarkup * (city and Economy.CityF(good, city) or Economy.EvGoodF(good))
end

-- Runs one production day for one business against a stock table. Returns produced, upkeep.
-- Land (LAND, ZONE, haPrice, plotPrice, effHa, thr, supCost). A business on a plot (b.size set)
-- scales by hectares like the web game's sites; one built without a plot counts as 1 ha.
Economy.PRICE = { 0.6, 0.8, 1, 1.35, 1.8 }
Economy.LAND = { s = { "Small plot", 2 }, m = { "Field", 10 }, l = { "Estate", 40 } }
Economy.SIZES = { "s", "m", "l" }
Economy.ZONE = {
	farm = { n = "Farmland", cats = { Farm = true, Ranch = true }, pm = 1, d = "Crops and livestock. Cheapest land; best in small towns." },
	mine = { n = "Mining claim", cats = { Mine = true }, pm = 1.6, d = "Only where the ground has deposits. Pick which deposit when you build." },
	ind = { n = "Industrial lot", cats = { Factory = true }, pm = 2.2, d = "Zoned for mills, plants and factories." },
}
Economy.ZONES = { "farm", "mine", "ind" }
Economy.SITE_MAXLV = 4 -- web EQ: 4 equipment levels (the slv button shows while slv < 4)
-- web CITYCAP (index.html:639): built sites per player per city by kind (oil wells their own kind); the dev account is exempt (capDev)
Economy.SITECAP = { Mine = 300, Ranch = 300, Farm = 300, oil = 300, Factory = 700 }
Economy.CAPN = { Mine = "mines", Ranch = "ranches", Farm = "farms", oil = "oil wells", Factory = "factories" }
local function capK(op)
	return op.key == "oilwell" and "oil" or op.cat
end
-- web siteCapLeft / siteCapMsg: nil when another op of this kind may be built in city ci, else the reason
function Economy.SiteCapWhy(s, ci, op)
	local k = capK(op)
	if s.devp or not Economy.SITECAP[k] then
		return nil
	end
	local n = 0
	for _, b in ipairs(s.biz or {}) do
		local o = b.size and b.city == ci and Economy.OpByKey[b.op]
		if o and capK(o) == k then
			n += 1
		end
	end
	if n >= Economy.SITECAP[k] then
		return ("Max %d %s per city in %s"):format(Economy.SITECAP[k], Economy.CAPN[k], Data.Cities[ci].name)
	end
	return nil
end
-- web unhOn: a site in an uninhabitable city stops, earns nothing and pays no upkeep (runIndustry, siteEst, indUpkeep)
function Economy.Unh(s, ci)
	return s ~= nil and require(Shared:WaitForChild("Civil")).Unh(s, ci)
end
function Economy.HaPrice(c)
	local p = Economy.PRICE[c.size or 3]
	return math.floor(900 * p * p + 0.5)
end
function Economy.PlotPrice(c, z, k)
	return math.floor(Economy.HaPrice(c) * Economy.ZONE[z].pm * Economy.LAND[k][2] + 0.5)
end
function Economy.ZoneOf(op)
	for _, z in ipairs(Economy.ZONES) do
		if Economy.ZONE[z].cats[op.cat] then
			return z
		end
	end
end
function Economy.Ha(b)
	return b.size and Economy.LAND[b.size][2] or 1
end
-- Unregistered land only works 2 ha (effHa).
function Economy.EffHa(b)
	local ha = Economy.Ha(b)
	return b.size and not b.reg and math.min(2, ha) or ha
end
function Economy.OutMul(b)
	local lv = b.level or 1
	if b.size then
		return Economy.EffHa(b) * (1 + 0.3 * (lv - 1))
	end
	return lv
end
function Economy.UpMul(b)
	local lv = b.level or 1
	if b.size then
		return Economy.Ha(b) * (1 + 0.15 * (lv - 1))
	end
	return lv
end
-- Crews (web crewF, index.html:3999): a paused site makes nothing; a site with no crew works at 40% only while you are in its
-- city (present: S.loc, not on a trip) and pays 20% upkeep.
function Economy.CrewF(b, s)
	if b.paused then
		return 0
	end
	if not b.nocrew then
		return 1
	end
	return (s and not s.trip and require(Shared:WaitForChild("Travel")).Loc(s) == b.city) and 0.4 or 0
end
-- Output factor from crews and industry events (drought, strike...).
function Economy.SiteMult(b, s)
	local op = Economy.OpByKey[b.op]
	if not (s and op) then
		return 1
	end
	return Economy.CrewF(b, s) * require(Shared:WaitForChild("World")).IevMult(s, b.city, op.cat) * require(Shared:WaitForChild("Bazaar")).OutMult(s, op.cat)
end

-- Renting land: 1/60 of the plot price per hour (RENT); rented land has no resale value.
Economy.RENT = 1 / 60
function Economy.LandRent(s)
	local r = 0
	for _, list in ipairs({ s.plots or {}, s.biz or {} }) do
		for _, p in ipairs(list) do
			if p.lease and p.size then
				r += Economy.PlotPrice(Data.Cities[p.city], p.zone or "farm", p.size) * Economy.RENT
			end
		end
	end
	return r + require(script.Parent:WaitForChild("Retail")).RentTotal(s) -- web rentTotal: rented shops too
end

-- What the business (and its plot) is worth at cost.
function Economy.Value(b)
	local op, c = Economy.OpByKey[b.op], Data.Cities[b.city]
	if not (op and c) then
		return 0
	end
	if b.size then
		return (b.lease and 0 or Economy.PlotPrice(c, b.zone or Economy.ZoneOf(op) or "farm", b.size)) + op.cost * Economy.Ha(b) * (b.level or 1)
	end
	return Economy.BuildCost(op, c) * (b.level or 1)
end

-- Nuclear licence gate (web runIndustry and the site build action): the Uranium mine (gate "uranium") and every
-- plant that burns uranium need the World Council nuclear licence (web nlcNeed / nlcOk; Intel.NlcNeed).
function Economy.NeedsNlc(op)
	return op ~= nil and (op.gate == "uranium" or (op.inputs ~= nil and op.inputs.uranium ~= nil))
end
-- nil when the op may run or be built, else the reason (Intel.NlcNeed text). dev = the dev account (web devGod).
function Economy.NlcWhy(op, s, dev)
	if not (s and Economy.NeedsNlc(op)) then
		return nil
	end
	return require(Shared:WaitForChild("Intel")).NlcNeed(s, dev)
end
Economy.NLC_WHY = "Needs a nuclear licence" -- web runIndustry why-text

-- mult scales output (HQ network and staff bonus). dev (optional) = the dev account, which needs no nuclear licence.
function Economy.RunDay(biz, stock, mult, room, s, dev)
	local op = Economy.OpByKey[biz.op]
	local city = Data.Cities[biz.city]
	if not op or not city then
		return {}, 0
	end
	local level = biz.level or 1
	local f0 = Config.DaySeconds / 3600
	local upkeep = Economy.Upkeep(op, city) * Economy.UpMul(biz) * (biz.nocrew and 0.2 or 1) * f0 * (s and require(Shared:WaitForChild("Council")).Up(s, biz.op) or 1)
	-- web runIndustry / indUpkeep: uninhabitable city -> k = 0, why "Uninhabitable", no upkeep
	if Economy.Unh(s, biz.city) then
		biz.why = "Uninhabitable"
		return {}, 0
	end
	-- web runIndustry: no licence -> k = 0, why "Needs a nuclear licence"; nothing used or made, upkeep still due
	if Economy.NlcWhy(op, s, dev) then
		-- web 1661: the uranium mine itself shows "Permit revoked" (uranPermit = nlcOk), plants that burn uranium the licence text
		biz.why = op.gate == "uranium" and "Permit revoked" or Economy.NLC_WHY
		return {}, upkeep
	end
	-- web runIndustry: crewF 0 (paused, or no crew while you're away) -> k = 0: nothing used or made, upkeep still due
	if s and Economy.CrewF(biz, s) == 0 then
		biz.why = biz.paused and "Paused" or "No crew"
		return {}, upkeep
	end
	biz.why = nil
	-- One production cycle is Config.DaySeconds; the web pays its rates per real hour, so scale each cycle down.
	local f = Config.DaySeconds / 3600
	-- how much of the recipe we can afford with the inputs on hand
	local share = 1
	for good, qty in pairs(op.inputs) do
		local need = qty * Economy.OutMul(biz) * f
		if need > 0 then
			share = math.min(share, (stock[good] or 0) / need)
		end
	end
	for good, qty in pairs(op.inputs) do
		stock[good] = (stock[good] or 0) - qty * Economy.OutMul(biz) * f * share
	end
	local made = {}
	local rate = Economy.OutputRate(op, city) * share * Economy.OutMul(biz) * (mult or 1) * f
	-- web runIndustry: a factory (not a power plant or lab) burns 2 power per worked ha-hour from the depot for +25% output
	if op.cat == "Factory" and not op.outputs.power and not ((op.rp or 0) > 0) then
		local need = 2 * Economy.OutMul(biz) * f * share * Economy.CrewF(biz, s or {})
		if need > 0 and (stock.power or 0) >= need then
			stock.power -= need
			rate *= 1.25
			biz.pw = true
		else
			biz.pw = nil
		end
	end
	-- fertilizer in the depot: crop farms +20%, using 0.5 per hectare (web, Mark 2026-11-15)
	if op.cat == "Farm" then
		local need = 0.5 * Economy.EffHa(biz) * f
		if (stock.fert or 0) >= need then
			stock.fert -= need
			rate *= 1.2
			biz.fz = true
		else
			biz.fz = nil
		end
	end
	-- warehouse full: output shrinks to the free tonnes (web: why = "Warehouse full")
	if room then
		local Tpu = (Data.Tpu or {})
		local outT = 0
		for good, qty in pairs(op.outputs) do
			outT += qty * rate * (Tpu[good] or 1)
		end
		if outT > room then
			rate *= math.max(0, room / outT)
		end
	end
	for good, qty in pairs(op.outputs) do
		local n = qty * rate
		stock[good] = (stock[good] or 0) + n
		made[good] = n
	end
	return made, upkeep
end

-- Profit of one business per real hour (web siteEst) (sales minus inputs and upkeep).
-- s (optional) applies HQ network and staff bonus.
function Economy.Profit(b, s)
	local op, c = Economy.OpByKey[b.op], Data.Cities[b.city]
	if not (op and c) then
		return 0
	end
	if Economy.Unh(s, b.city) then
		return 0 -- web siteEst: 0 in an uninhabitable city
	end
	local up = Economy.Upkeep(op, c) * Economy.UpMul(b) * (b.nocrew and 0.2 or 1) * (s and require(Shared:WaitForChild("Council")).Up(s, b.op) or 1)
	if s and (Economy.NlcWhy(op, s) or b.paused) then
		return -up -- stopped (no licence / paused): only the upkeep, no positive estimate
	end
	local lv = b.level or 1
	local m = 1
	if s then
		m = require(Shared:WaitForChild("HQ")).Mult(s, b.city) * Economy.SiteMult(b, s) * require(Shared:WaitForChild("Research")).Out(s, op)
	end
	local v = 0
	for g, n in pairs(op.outputs) do
		v += Economy.SellPrice(g, c) * n * Economy.OutputRate(op, c) * Economy.OutMul(b) * m
	end
	for g, n in pairs(op.inputs) do
		v -= Economy.SellPrice(g, c) * n * Economy.OutMul(b)
	end
	return v - Economy.Upkeep(op, c) * Economy.UpMul(b) * (b.nocrew and 0.2 or 1) * (s and require(Shared:WaitForChild("Council")).Up(s, b.op) or 1)
end

function Economy.UpgradeCost(biz)
	local op = Economy.OpByKey[biz.op]
	local city = Data.Cities[biz.city]
	if biz.size then
		-- supCost: build × ha × 0.6 × level, 30% off the last step (3 -> 4)
		local lv = biz.level or 1
		return math.floor(op.cost * Economy.Ha(biz) * 0.6 * lv * (lv == 3 and 0.7 or 1) + 0.5)
	end
	return math.floor(Economy.BuildCost(op, city) * 0.6 * (biz.level or 1))
end

return Economy
