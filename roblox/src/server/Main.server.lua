-- Meridia server: saves, production days, build/sell/buy requests, and the globe.
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")

local Shared = RS:WaitForChild("Shared")
local Data = require(Shared:WaitForChild("GameData"))
local Config = require(Shared:WaitForChild("Config"))
local Economy = require(Shared:WaitForChild("Economy"))
local Life = require(Shared:WaitForChild("Life"))
local CityWorld = require(Shared:WaitForChild("CityWorld"))
local Bank = require(Shared:WaitForChild("Bank"))
local HQ = require(Shared:WaitForChild("HQ"))
local Retail = require(Shared:WaitForChild("Retail"))
local World = require(Shared:WaitForChild("World"))
local Companies = require(Shared:WaitForChild("Companies"))
local Fleet = require(Shared:WaitForChild("Fleet"))
local Research = require(Shared:WaitForChild("Research"))
local Logistics = require(Shared:WaitForChild("Logistics"))
local LC = require(Shared:WaitForChild("LogiCenter"))
local Supermarket = require(Shared:WaitForChild("Supermarket"))
local RealEstate = require(Shared:WaitForChild("RealEstate"))
local WX = require(Shared:WaitForChild("WorldExtras"))
local Gov = require(Shared:WaitForChild("Gov"))
local Council = require(Shared:WaitForChild("Council"))
local Exchange = require(Shared:WaitForChild("Exchange"))
local War = require(Shared:WaitForChild("War"))
local Office = require(Shared:WaitForChild("Office"))
local Pres = require(Shared:WaitForChild("Pres"))
local Airline = require(Shared:WaitForChild("Airline"))
local OB = require(Shared:WaitForChild("OBank"))
local UG = require(Shared:WaitForChild("Underground"))
local Space = require(Shared:WaitForChild("Space"))
local Colony = require(Shared:WaitForChild("Colony"))
local Mars = require(Shared:WaitForChild("Mars"))
local Rigs = require(Shared:WaitForChild("Rigs"))
local Galaxy = require(Shared:WaitForChild("Galaxy"))
local Army = require(Shared:WaitForChild("Army"))
local Travel = require(Shared:WaitForChild("Travel"))
local More = require(Shared:WaitForChild("More"))
local Antitrust = require(Shared:WaitForChild("Antitrust"))
Fleet.OnDeliver = LC.Take
local Market = require(Shared:WaitForChild("Market"))
-- Market prices (ReplicatedStorage.Market: one NumberValue per ticker, attribute Open). One market for all servers: MKT.sm
-- (Shared/SharedMarket.lua). noFill: no made-up candle history (back-filled only on its local fallback).
local MKT = { px = {}, hist = {}, noFill = true }
MKT.sm = require(Shared:WaitForChild("SharedMarket")).Roblox(MKT)
local MarketFolder = Instance.new("Folder")
MarketFolder.Name = "Market"
for _, a in ipairs(Market.ASSETS) do
	MKT.px[a.s] = a.p0
	local v = Instance.new("NumberValue")
	v.Name = a.s
	v.Value = a.p0
	v:SetAttribute("Open", a.p0)
	v.Parent = MarketFolder
end
-- Daily candles (Market.Hist / DTick / DClose, web mkdHist 6767-6770), shared like the prices; attributes Days (closed days) and
-- Day (today's open / high / low, every tick) feed the Stocks app chart.
Market.DayStep(MKT, os.time())
Market.Hist(MKT)
local function mktCandles(all)
	for _, a in ipairs(Market.ASSETS) do
		local v = MarketFolder:FindFirstChild(a.s)
		if v then
			if all then
				v:SetAttribute("Days", Market.Enc(MKT.dk[a.s]))
				v:SetAttribute("Open", MKT.open[a.s])
			end
			local t = MKT.dd[a.s]
			v:SetAttribute("Day", Market.Enc({ { o = t.o, h = t.h, l = t.l, c = MKT.px[a.s] } }))
		end
	end
end
mktCandles(true)
MarketFolder:SetAttribute("Rally", 0)
MarketFolder.Parent = game:GetService("ReplicatedStorage")

-- Remotes ---------------------------------------------------------------------
local Remotes = Instance.new("Folder")
Remotes.Name = "Remotes"
Remotes.Parent = RS
local function remote(class, name)
	local r = Instance.new(class)
	r.Name = name
	r.Parent = Remotes
	return r
end
local StateEvent = remote("RemoteEvent", "State") -- server -> client: full player state
local NoticeEvent = remote("RemoteEvent", "Notice") -- server -> client: toast text
local Action = remote("RemoteFunction", "Action") -- client -> server: build/sell/buy/...

-- Saves -----------------------------------------------------------------------
local store
local okStore = pcall(function()
	store = DataStoreService:GetDataStore(Config.DataStoreName)
end)
if not okStore then
	warn("Meridia: DataStores unavailable (turn on Studio API access in Game Settings > Security). Progress won't save.")
end
local SL = require(Shared:WaitForChild("SaveLock")).Roblox() -- one server per save (Shared/SaveLock.lua)

-- One stock exchange per server (web world/nyse): owner's user id in the DataStore, mirrored to ReplicatedStorage.NyseOwner.
-- known = this server has read (or atomically written) world_nyse at least once; until then it never claims or takes the exchange
-- from anyone on its local view. Every write is an atomic UpdateAsync (web exClaim), never a plain SetAsync.
-- wv = write counter (bumped before and after every world_nyse write: a GetAsync that straddles one is dropped, its value may predate
-- the write); sq = start sequence (bumped when each read / write starts); rn = the start sequence of the newest fresh view kept
-- (a write done, or a UseCache = false read kept: cached reads never count); ls[uid] = when this server first saw uid lose the
-- exchange and sq then (the Lost path in the tick needs a fresh view STARTED after that, >= 5 s later: reads already in flight or
-- cache hits don't confirm). ls is cleared when the player joins and leaves.
local NYSE = { owner = nil, known = store == nil, XS = require(Shared:WaitForChild("ExStock")), wv = 0, sq = 0, rn = 0, ls = {} }
local function nyseShow(uid)
	if NYSE.owner ~= uid then
		NYSE.owner = uid
		RS:SetAttribute("NyseOwner", uid or 0)
	end
end
-- a world_nyse value as read or written: owner (number) or an open sale offer (web exOffer: world/nyse to / toName / price),
-- mirrored to ReplicatedStorage.NyseOffer (JSON {u, to, tn, p, id, nm, on} or "")
function NYSE.set(v)
	local o, of = NYSE.XS.NyseOf(v)
	NYSE.offer = of
	pcall(function()
		RS:SetAttribute("NyseOffer", of and HttpService:JSONEncode({ u = of.u, to = of.to, tn = of.tn, p = of.p, id = of.id, nm = of.nm, on = of.on }) or "")
	end)
	nyseShow(o > 0 and o or nil)
end
-- one atomic UpdateAsync on world_nyse (fn(old) -> new value or nil = no write); the local view follows what was written or seen
function NYSE.ny(fn)
	if not store then
		return false
	end
	local seen
	NYSE.wv += 1
	NYSE.sq += 1
	local my = NYSE.sq
	local ok = pcall(function()
		store:UpdateAsync("world_nyse", function(old)
			local v = fn(old)
			if v == nil then
				seen = old
			else
				seen = v
			end
			return v
		end)
	end)
	NYSE.wv += 1
	if ok then
		NYSE.known = true
		NYSE.rn = NYSE.XS.NyseSeen(NYSE.rn, my, true)
		NYSE.set(seen)
	end
	return ok
end
-- read world_nyse (startup and every minute); a 0 / missing owner clears the local one. Returns true if the read worked.
-- fresh = UseCache false (DataStoreGetOptions): the LostCheck confirmation; only fresh reads move rn (a cached read may be old).
function NYSE.read(fresh)
	if not store then
		return false
	end
	local wv = NYSE.wv
	NYSE.sq += 1
	local my = NYSE.sq
	local ok, v = pcall(function()
		if fresh then
			local o = Instance.new("DataStoreGetOptions")
			o.UseCache = false
			return (store:GetAsync("world_nyse", o))
		end
		return (store:GetAsync("world_nyse"))
	end)
	if not ok or NYSE.wv ~= wv then
		return false -- failed, or a write (claim / release / offer / accept) ran meanwhile: its answer is newer than this read
	end
	NYSE.known = true
	NYSE.rn = NYSE.XS.NyseSeen(NYSE.rn, my, fresh)
	NYSE.set(v)
	return true
end
-- claim world_nyse for uid in one atomic write, only while no one owns it or uid already does.
-- Returns "ok", "other" (another player owns it; the local owner follows the store) or "err" (DataStore not reachable).
function NYSE.claim(uid)
	if not store then
		if NYSE.owner and NYSE.owner ~= uid then
			return "other"
		end
		nyseShow(uid)
		return "ok"
	end
	local other
	NYSE.wv += 1
	NYSE.sq += 1
	local my = NYSE.sq
	local ok = pcall(function()
		store:UpdateAsync("world_nyse", function(old)
			local v, o = NYSE.XS.NyseClaim(old, uid)
			other = o
			return v
		end)
	end)
	NYSE.wv += 1
	if not ok then
		return "err"
	end
	NYSE.known = true
	NYSE.rn = NYSE.XS.NyseSeen(NYSE.rn, my, true)
	nyseShow(other or uid)
	return other and "other" or "ok"
end
-- give a claim back (only if uid still holds it)
function NYSE.release(uid)
	if store then
		NYSE.wv += 1
		pcall(function()
			store:UpdateAsync("world_nyse", function(old)
				return NYSE.XS.NyseRelease(old, uid)
			end)
		end)
		NYSE.wv += 1
	end
	if NYSE.owner == uid then
		nyseShow(nil)
	end
end
if store then
	task.spawn(NYSE.read)
end
local function exAct()
	local px, open = {}, {}
	for _, v in ipairs(MarketFolder:GetChildren()) do
		px[v.Name] = v.Value
		open[v.Name] = v:GetAttribute("Open") or v.Value
	end
	return Exchange.Act(Market.ASSETS, px, open)
end

local states = {} -- [player] = { cash, stock, biz, day, autoSell }

local function newState()
	return { cash = Config.StartCash, stock = {}, biz = {}, autoSell = {}, nextId = 1, days = 0, need = { h = 100, f = 100, m = 100 }, exp = 0 }
end

local function load(player)
	local s
	if store then
		local ok, res = pcall(function()
			return store:GetAsync("u" .. player.UserId)
		end)
		if ok and type(res) == "table" then
			s = res
		elseif not ok then
			warn("Meridia: load failed for", player.Name, res)
		end
	end
	s = s or newState()
	s.stock = s.stock or {}
	s.biz = s.biz or {}
	s.autoSell = s.autoSell or {}
	s.nextId = s.nextId or (#s.biz + 1)
	s.need = s.need or { h = 100, f = 100, m = 100 }
	s.exp = s.exp or 0
	s.log = s.log or {}
	-- Stock is kept per city depot now (S.inv); move old global stock into one city.
	if next(s.stock) and not s.inv then
		local ci = (s.home and s.home.city) or (s.biz[1] and s.biz[1].city) or 1
		local inv = Fleet.Inv(s, ci)
		for g, n in pairs(s.stock) do
			inv[g] = (inv[g] or 0) + n
		end
	end
	s.stock = {}
	s.inv = s.inv or {}
	s.auto = s.auto or {}
	if next(s.autoSell) then
		for ci in pairs(s.inv) do
			s.auto[ci] = s.auto[ci] or {}
			for g in pairs(s.autoSell) do
				s.auto[ci][g] = true
			end
		end
		s.autoSell = {}
	end
	-- older saves: cities that already hold stock keep a free depot
	if not s.wh then
		s.wh = {}
		for ci, inv in pairs(s.inv) do
			if next(inv) then
				Fleet.EnsureWh(s, ci)
			end
		end
	end
	s.fleet = s.fleet or {}
	Fleet.Mig(s) -- web fupMig: old fleet-wide upgrade levels move onto each vehicle once
	-- drop anything no longer on Roblox (alcohol and drug items were removed 2026-12-16)
	do
		local keep = {}
		for _, x in ipairs(s.shops or {}) do
			if Retail.ByKey[x.k] then
				table.insert(keep, x)
			end
		end
		s.shops = keep
		keep = {}
		for _, b in ipairs(s.biz) do
			if Economy.OpByKey[b.op] then
				table.insert(keep, b)
			end
		end
		s.biz = keep
		for _, inv in pairs(s.inv) do
			for g in pairs(inv) do
				if not Data.Goods[g] then
					inv[g] = nil
				end
			end
		end
		for _, a in pairs(s.auto) do
			for g in pairs(a) do
				if not Data.Goods[g] then
					a[g] = nil
				end
			end
		end
	end
	return s
end

local function save(player)
	local s = states[player]
	if not (s and store) then
		return
	end
	if not SL.Held(player.UserId) then
		warn("Meridia: save lock not held, not saving", player.Name)
		return false
	end
	s.offT = os.time() -- offline catch-up stamp (Shared/Offline.lua)
	local ok, err = pcall(function()
		store:SetAsync("u" .. player.UserId, s)
	end)
	if not ok then
		warn("Meridia: save failed for", player.Name, err)
	end
	return ok
end

-- Helpers ---------------------------------------------------------------------
local function netWorth(s)
	local w = s.cash
	for ci, inv in pairs(s.inv or {}) do
		for good, n in pairs(inv) do
			w += Economy.SellPrice(good, Data.Cities[tonumber(ci)]) * n
		end
	end
	w += Fleet.Value(s) + LC.Value(s) + RealEstate.Assets(s) + Rigs.Assets(s)
	w += More.Worth(s)
	w += Market.HoldVal(s, MKT.px)
	for _, b in ipairs(s.biz) do
		local op = Economy.OpByKey[b.op]
		local city = Data.Cities[b.city]
		if op and city then
			w += Economy.Value(b) * 0.5
		end
	end
	w += Companies.Total(s)
	for _, x in ipairs(s.shops or {}) do
		w += Retail.Value(Retail.ByKey[x.k], Data.Cities[x.city], x.level or 1) * (x.cm or 1)
	end
	for _, pl in ipairs(s.plots or {}) do
		w += pl.lease and 0 or Economy.PlotPrice(Data.Cities[pl.city], pl.zone, pl.size) * 0.75
	end
	for id in pairs(s.hq or {}) do
		local c = Data.Cities[tonumber(id)]
		if c then
			w += HQ.Cost(c) * 0.6
		end
	end
	return math.floor(w)
end

local function push(player, light)
	local s = states[player]
	if not s then
		return
	end
	local ls = player:FindFirstChild("leaderstats")
	if ls then
		ls.Cash.Value = math.floor(s.cash)
		ls["Net worth"].Value = netWorth(s)
	end
	StateEvent:FireClient(player, s, Economy.IsDev(player), light)
end

local function notice(player, text)
	NoticeEvent:FireClient(player, text)
end

local function sellGood(s, good, qty, ci)
	if Data.Goods[good] and Data.Goods[good].gov then
		return 0 -- government-only goods (orbital launches) can't be sold on any market
	end
	local inv = Fleet.Inv(s, ci)
	qty = math.min(qty, inv[good] or 0)
	if qty <= 0 then
		return 0
	end
	local money = Economy.SellPrice(good, Data.Cities[ci]) * qty
	inv[good] -= qty
	if inv[good] < 1e-6 then
		inv[good] = nil
	end
	s.cash += money
	More.mods.baz.Sale(s, good, money)
	return money
end

-- Actions from the phone UI ----------------------------------------------------
local handlers = {}

function handlers.build(player, s, opKey, cityIndex)
	local op = Economy.OpByKey[opKey]
	local city = Data.Cities[cityIndex]
	if not (op and city) then
		return false, "Unknown business or city"
	end
	-- web bizBlock: no new businesses in an uninhabitable city or one that is being rebuilt (Civil.Block), as for shops and brands
	do
		local why = require(Shared:WaitForChild("Civil")).Block(s, cityIndex)
		if why ~= "" then
			return false, why
		end
	end
	if #s.biz >= Config.MaxBusinessesPerPlayer then
		return false, "You own the maximum number of businesses"
	end
	do -- web site build: uranium needs the World Council nuclear licence (nlcNeed)
		local why = Economy.NlcWhy(op, s, Economy.IsDev(player))
		if why then
			return false, why
		end
	end
	local cost = Economy.BuildCost(op, city)
	if s.cash < cost then
		return false, "Not enough cash"
	end
	s.cash -= cost
	table.insert(s.biz, { id = s.nextId, op = opKey, city = cityIndex, level = 1 })
	s.nextId += 1
	return true, ("Built %s in %s"):format(op.name, city.name)
end

-- Retail (buy, upgrade, sell shops; like data-buy / data-up / data-sell on the web Business tab).
function handlers.buyshop(player, s, key, ci)
	do
		local why = tonumber(ci) and Data.Cities[tonumber(ci)] and Travel.Here(s, tonumber(ci))
		if why then
			return false, why
		end
	end
	local b, c = Retail.ByKey[key], Data.Cities[ci]
	if not (b and c) then
		return false, "Unknown business"
	end
	s.shops = s.shops or {}
	local why = Retail.Block(b, c, ci, s)
	if why ~= "" then
		return false, why
	end
	local p = Retail.Cost(b, c)
	if s.cash < p then
		return false, "Not enough cash"
	end
	s.cash -= p
	table.insert(s.shops, { id = s.nextId, k = key, city = ci, level = 1 })
	s.nextId += 1
	return true, ("Opened %s in %s"):format(b.name, c.name)
end
-- sound settings: m = sound effects off, mu = music off
function handlers.snd(player, s, k)
	if k ~= "m" and k ~= "mu" then
		return false
	end
	s.snd = s.snd or {}
	s.snd[k] = not s.snd[k] or nil
	return true
end
-- getting-started guide finished or skipped
function handlers.tut(player, s)
	s.tut = 1
	return true
end
function handlers.upshop(player, s, id)
	for _, x in ipairs(s.shops or {}) do
		if x.id == id then
			local b, c = Retail.ByKey[x.k], Data.Cities[x.city]
			if x.level >= Retail.MAXLV then
				return false, "Already max level"
			end
			local p = math.floor(Retail.UpCost(b, c, x.level) * (x.cm or 1) + 0.5)
			if s.cash < p then
				return false, "Not enough cash"
			end
			s.cash -= p
			x.level += 1
			More.mods.baz.Spend(s, p)
			return true, ("%s upgraded to level %d"):format(b.name, x.level)
		end
	end
	return false, "Business not found"
end
function handlers.sellshop(player, s, id)
	for i, x in ipairs(s.shops or {}) do
		if x.id == id then
			local v = math.floor(Retail.Value(Retail.ByKey[x.k], Data.Cities[x.city], x.level) * (x.cm or 1) + 0.5)
			s.cash += v
			table.remove(s.shops, i)
			return true, ("Sold %s for $%d"):format(Retail.ByKey[x.k].name, v)
		end
	end
	return false, "Business not found"
end

-- Staff, supplies, rivals, renting land.
local function shopById(s, id)
	for _, x in ipairs(s.shops or {}) do
		if x.id == id then
			return x
		end
	end
	return nil
end
function handlers.staff(player, s, id)
	local x = shopById(s, id)
	if not x then
		return false, "Business not found"
	end
	x.nostaff = not x.nostaff or nil
	return true, x.nostaff and "Staff let go. It only opens (up to 60%) while you live in this city." or "Staff hired. Wages start now."
end
function handlers.restock(player, s, id, hours)
	local x = shopById(s, id)
	if not (x and Retail.SUP[x.k]) then
		return false, "Nothing to stock"
	end
	local c = Data.Cities[x.city]
	local q = math.ceil(Retail.UseRate(x, c) * math.clamp(tonumber(hours) or 12, 1, 72))
	local cost = q * Retail.UnitCost(x, c)
	if s.cash < cost then
		return false, "Not enough cash"
	end
	s.cash -= cost
	x.stock = (x.stock or 0) + q
	return true, ("Bought %d %s for $%d"):format(q, Retail.SUP[x.k].u, math.floor(cost))
end
function handlers.autostock(player, s, id)
	local x = shopById(s, id)
	if not x then
		return false, "Business not found"
	end
	x.auto = not x.auto or nil
	return true, x.auto and "Auto-restock on (+10% fee)" or "Auto-restock off"
end
function handlers.buyout(player, s, ci, idx)
	local c = Data.Cities[ci]
	local r = Retail.Rivals(s)[tonumber(idx)]
	if not (c and r) then
		return false, "Unknown rival"
	end
	local at
	for i, x in ipairs(r.cities) do
		if x == ci then
			at = i
		end
	end
	if not at then
		return false, "They're not in this city"
	end
	local k = Retail.BuyoutCost(c, s)
	if s.cash < k then
		return false, "Not enough cash"
	end
	s.cash -= k
	table.remove(r.cities, at)
	return true, ("Bought out %s in %s"):format(Retail.RIVALS[tonumber(idx)].n, c.name)
end
function handlers.leaseland(player, s, cityIndex, zone, size)
	local c = Data.Cities[cityIndex]
	if not (c and Economy.ZONE[zone] and Economy.LAND[size]) then
		return false, "Unknown plot"
	end
	-- web bizBlock: land path too (uninhabitable or being rebuilt city)
	do
		local why = require(Shared:WaitForChild("Civil")).Block(s, cityIndex)
		if why ~= "" then
			return false, why
		end
	end
	s.plots = s.plots or {}
	if #s.plots + #s.biz >= Config.MaxBusinessesPerPlayer then
		return false, "You own the maximum number of sites"
	end
	table.insert(s.plots, { id = s.nextId, city = cityIndex, zone = zone, size = size, lease = true })
	Fleet.EnsureWh(s, cityIndex)
	s.nextId += 1
	return true, ("Renting %d ha of %s in %s"):format(Economy.LAND[size][2], string.lower(Economy.ZONE[zone].n), c.name)
end
function handlers.ownland(player, s, id)
	for _, list in ipairs({ s.plots or {}, s.biz }) do
		for _, p in ipairs(list) do
			if p.id == id and p.lease then
				local price = Economy.PlotPrice(Data.Cities[p.city], p.zone or "farm", p.size)
				if s.cash < price then
					return false, "Not enough cash"
				end
				s.cash -= price
				p.lease = nil
				return true, "Land bought. No more rent."
			end
		end
	end
	return false, "Not rented land"
end

-- Stocks and coins (trade()).
function handlers.trade(player, s, sym, amt)
	local a = Market.ByS[sym]
	amt = tonumber(amt)
	if not a or not amt or amt ~= amt then
		return false, "Unknown asset"
	end
	s.mkt = s.mkt or { hold = {}, realized = 0 }
	local m = s.mkt
	local p = MKT.px[sym] and MKT.px[sym] * (MKT.cf or 1)
	local h = m.hold[sym] or { q = 0, avg = 0 }
	local dev = Economy.IsDev(player)
	-- Exchange stock (Shared/ExStock.lua): web prodBlock (only the exchange owner or the dev buys on the game market), fee() 1% public /
	-- 0.4% through an exchange, exOnTrade (the fee goes to the exchange owner)
	local XS = require(Shared:WaitForChild("ExStock"))
	XS.S(s)
	local fee = XS.Fee(s, NYSE.owner, player.UserId)
	local function onTrade(v)
		XS.OnTrade(s, { uid = player.UserId, name = player.Name, owner = NYSE.owner, now = os.time(), id = function()
			return player.UserId .. "-" .. HttpService:GenerateGUID(false)
		end }, v)
	end
	if amt > 0 then -- amt = dollars to spend
		local blk = XS.PubBlock(s, NYSE.owner, player.UserId, dev, sym)
		if blk then
			return false, blk
		end
		if XS.Via(s, NYSE.owner, player.UserId) ~= "" then
			return false, "Public market buying is off while you trade on an exchange. Buy from the exchange's stock"
		end
		local room, why = Market.Room(s, sym, MKT.px, dev)
		local v = math.min(amt, room)
		if not dev and v > Market.CAP then
			v = Market.CAP
		end
		if v <= 0 then
			return false, why or "Can't buy more"
		end
		local q = v / p
		if a.t ~= "c" then
			q = math.floor(q)
		end
		if q <= 0 then
			return false, "Not enough for one share"
		end
		local cost = p * q * (1 + fee)
		if s.cash < cost then
			return false, "Not enough cash"
		end
		s.cash -= cost
		onTrade(p * q)
		h.avg = (h.avg * h.q + p * q) / (h.q + q)
		h.q += q
		m.hold[sym] = h
		local d = os.date("!%j")
		if not m.bd or m.bd.d ~= d then
			m.bd = { d = d, s = {} }
		end
		m.bd.s[sym] = (m.bd.s[sym] or 0) + p * q
		return true, ("Bought %s %s"):format(a.t == "c" and ("%.4f"):format(q) or tostring(q), sym)
	end
	local q = h.q -- sell all
	if q <= 0 then
		return false, "You don't hold " .. sym
	end
	local v = p * q * (1 - fee)
	s.cash += v
	onTrade(p * q)
	m.realized = (m.realized or 0) + (p - h.avg) * q
	m.hold[sym] = nil
	return true, ("Sold %s for $%d"):format(sym, math.floor(v))
end

-- Vehicles (buy, send, routes, sell).
local function vehById(s, id)
	for i, v in ipairs(s.fleet) do
		if v.id == id then
			return v, i
		end
	end
	return nil
end
function handlers.buyveh(player, s, key, ci, n)
	local V, c = Fleet.ByKey[key], Data.Cities[ci]
	n = math.clamp(math.floor(tonumber(n) or 1), 1, 100)
	if not (V and c) then
		return false, "Unknown vehicle"
	end
	if V.cls == "ship" and (c.size or 3) < 3 then
		return false, "Ships need a size 3+ port city"
	end
	if s.cash < V.cost * n then
		return false, "Not enough cash"
	end
	s.cash -= V.cost * n
	for _ = 1, n do
		table.insert(s.fleet, { id = s.nextId, type = key, city = ci, paid = V.cost })
		s.nextId += 1
	end
	return true, ("%d× %s ready in %s"):format(n, V.name, c.name)
end
function handlers.sendveh(player, s, id, to, g)
	local v = vehById(s, tonumber(id))
	if not v or not Data.Cities[to] then
		return false, "Vehicle not found"
	end
	if g ~= nil and not Data.Goods[g] then
		g = nil
	end
	return Fleet.Depart(s, v, to, g)
end
function handlers.route(player, s, id, to, g, back)
	local v = vehById(s, tonumber(id))
	if not v or not v.city or not Data.Cities[to] or not Data.Goods[g] or not Fleet.CanGo(v, v.city, to) then
		return false, "Can't set that route"
	end
	v.route = { from = v.city, to = to, g = g, back = Data.Goods[back] and back or nil }
	return true, ("Route: %s %s → %s"):format(Data.Goods[g].name, Data.Cities[v.city].name, Data.Cities[to].name)
end
function handlers.stoproute(player, s, id)
	local v = vehById(s, tonumber(id))
	if not v then
		return false, "Vehicle not found"
	end
	v.route = nil
	return true, "Route stopped"
end
-- web vSellOk / vSellP (index.html 11798): only a parked, empty, idle vehicle; price worked out here, never taken from the client
function handlers.sellveh(player, s, id)
	return Fleet.Sell(s, id)
end
-- web fxService / vsvcall (index.html 11816, 12099-12100): the fee comes from the saved condition, never from the client
function handlers.vsvc(player, s, id)
	return Fleet.Service(s, id)
end
function handlers.vsvcall(player, s)
	return Fleet.ServiceAll(s)
end
-- web fupBuy / fupMax (index.html 1543-1548): per-vehicle Engine tuning / Reinforced chassis
function handlers.vup(player, s, id, k)
	if k ~= "spd" and k ~= "cap" then
		return false, "Unknown upgrade"
	end
	return Fleet.UpBuy(s, id, k)
end
function handlers.vupmax(player, s, id, k)
	if k ~= "spd" and k ~= "cap" then
		return false, "Unknown upgrade"
	end
	return Fleet.UpMax(s, id, k)
end

-- Companies (coNew / coWithdraw / coMove / coClose / rename).
local TextService = game:GetService("TextService")
local function filterName(player, n)
	local ok, res = pcall(function()
		return TextService:FilterStringAsync(n, player.UserId):GetNonChatStringForBroadcastAsync()
	end)
	return ok and res or nil
end
function handlers.conew(player, s, name)
	local c = Companies.State(s)
	local n = Companies.Clean(name)
	if #n < 2 then
		return false, "Give the company a name (2+ letters)"
	end
	n = filterName(player, n)
	if not n or n:find("#") then
		return false, "That name isn't allowed"
	end
	for _, x in ipairs(c.l) do
		if x.n:lower() == n:lower() then
			return false, "You already have a company with that name"
		end
	end
	if #c.l >= Companies.CFG.max then
		return false, ("You can run up to %d companies"):format(Companies.CFG.max)
	end
	local fee = Economy.IsDev(player) and 0 or Companies.CFG.fee
	if s.cash < fee then
		return false, ("Registering a company costs $%d"):format(fee)
	end
	s.cash -= fee
	local id = "c" .. c.nx
	c.nx += 1
	table.insert(c.l, { id = id, n = n, bal = 0, rev = 0, pr = 0, wd = 0 })
	return true, ("🏢 %s registered"):format(n)
end
function handlers.cowd(player, s, id, amt)
	local x = Companies.Get(s, id)
	if not x then
		return false, "No such company"
	end
	amt = math.min(math.max(0, math.floor(tonumber(amt) or x.bal)), math.floor(x.bal))
	if amt <= 0 then
		return false, "Nothing to withdraw"
	end
	x.bal -= amt
	x.wd += amt
	s.cash += amt
	return true, ("💸 $%d withdrawn from %s"):format(amt, x.n)
end
function handlers.comove(player, s, shopId, id)
	local c = Companies.State(s)
	if not Companies.Get(s, id) then
		return false, "No such company"
	end
	c.b[tostring(shopId)] = id ~= c.l[1].id and id or nil
	return true, "Moved to " .. Companies.Get(s, id).n
end
function handlers.coclose(player, s, id)
	local c = Companies.State(s)
	local x = Companies.Get(s, id)
	if not x or x == c.l[1] then
		return false, "Can't close the main company"
	end
	s.cash += math.max(0, x.bal)
	for k, v in pairs(c.b) do
		if v == id then
			c.b[k] = nil
		end
	end
	for i, y in ipairs(c.l) do
		if y == x then
			table.remove(c.l, i)
		end
	end
	return true, ("%s closed: businesses moved to %s, balance paid to you"):format(x.n, c.l[1].n)
end

-- Menus, city managers, crews, tax evasion.
function handlers.menu(player, s, id, menuId)
	for _, x in ipairs(s.shops or {}) do
		if x.id == id then
			local m
			for _, o in ipairs(Retail.MENUS[x.k] or {}) do
				if o.id == menuId then
					m = o
				end
			end
			if not m or Retail.MenuOf(x).id == menuId then
				return false, "No change"
			end
			local b, c = Retail.ByKey[x.k], Data.Cities[x.city]
			local fee = math.floor(Retail.Cost(b, c) * Retail.MENU_SW + 0.5)
			if s.cash < fee then
				return false, ("Switching menus costs $%d"):format(fee)
			end
			s.cash -= fee
			x.menu = menuId
			return true, ("%s now serves %s ($%d refit)"):format(b.name, m.n, fee)
		end
	end
	return false, "Business not found"
end
function handlers.hiremgr(player, s, ci)
	local c = Data.Cities[ci]
	if not c then
		return false, "Unknown city"
	end
	s.mgr = s.mgr or {}
	if s.mgr[tostring(ci)] then
		return false, "Already hired"
	end
	local p = Retail.MgrCost(c, HQ.Perk(s, c))
	if s.cash < p then
		return false, "Not enough cash"
	end
	s.cash -= p
	s.mgr[tostring(ci)] = true
	return true, "Manager hired in " .. c.name
end
function handlers.firemgr(player, s, ci)
	if not (s.mgr or {})[tostring(ci)] then
		return false, "No manager here"
	end
	s.mgr[tostring(ci)] = nil
	return true, "Manager fired. No refund."
end
function handlers.crew(player, s, id)
	local b
	for _, x in ipairs(s.biz) do
		if x.id == tonumber(id) then
			b = x
		end
	end
	if not b then
		return false, "Site not found"
	end
	b.nocrew = not b.nocrew or nil
	return true, b.nocrew and "Crew let go. The site only works (40%) while you live in this city." or "Crew hired. Full output."
end
function handlers.hqhide(player, s, lv)
	lv = tonumber(lv)
	if not lv or lv < 0 or lv > 3 then
		return false, "Bad level"
	end
	local t = HQ.Ev(s)
	if os.time() < t.lock and lv > 0 then
		return false, "Evasion is locked after an audit"
	end
	t.hide = math.floor(lv)
	return true, ("Hiding %d%% of income"):format(HQ.EVADE.lv[t.hide + 1] * 100)
end

-- Land (buy a zoned plot, then build an operation on it).
function handlers.buyplot(player, s, cityIndex, zone, size)
	do
		local why = tonumber(cityIndex) and Data.Cities[tonumber(cityIndex)] and Travel.Here(s, tonumber(cityIndex))
		if why then
			return false, why
		end
	end
	if tonumber(cityIndex) and Data.Cities[tonumber(cityIndex)] then
		local why = require(Shared:WaitForChild("Civil")).Block(s, tonumber(cityIndex))
		if why ~= "" then
			return false, why
		end
	end
	local c = Data.Cities[cityIndex]
	if not (c and Economy.ZONE[zone] and Economy.LAND[size]) then
		return false, "Unknown plot"
	end
	s.plots = s.plots or {}
	if #s.plots + #s.biz >= Config.MaxBusinessesPerPlayer then
		return false, "You own the maximum number of sites"
	end
	local p = Economy.PlotPrice(c, zone, size)
	if s.cash < p then
		return false, "Not enough cash"
	end
	s.cash -= p
	table.insert(s.plots, { id = s.nextId, city = cityIndex, zone = zone, size = size })
	Fleet.EnsureWh(s, cityIndex)
	s.nextId += 1
	return true, ("Bought %s (%s, %d ha) in %s"):format(Economy.ZONE[zone].n, Economy.LAND[size][1], Economy.LAND[size][2], c.name)
end
function handlers.buildsite(player, s, plotId, opKey)
	local op = Economy.OpByKey[opKey]
	for i, pl in ipairs(s.plots or {}) do
		if pl.id == plotId then
			local c = Data.Cities[pl.city]
			do
				local why = require(Shared:WaitForChild("Civil")).Block(s, pl.city)
				if why ~= "" then
					return false, why
				end
			end
			if not (op and Economy.ZONE[pl.zone].cats[op.cat]) then
				return false, "That can't be built on this land"
			end
			if op.tech and not Research.Has(s, op.tech) then
				local t = Research.ByKey[op.tech]
				return false, "Needs research: " .. (t and t.name or op.tech)
			end
			if pl.zone == "mine" and op.deposit and not Economy.HasDeposit(c, op.deposit) then
				return false, "No " .. op.deposit .. " deposit here"
			end
			do -- web site build: uranium needs the World Council nuclear licence (nlcNeed)
				local why = Economy.NlcWhy(op, s, Economy.IsDev(player))
				if why then
					return false, why
				end
			end
			local cost = math.floor(op.cost * Economy.LAND[pl.size][2] + 0.5)
			if s.cash < cost then
				return false, "Not enough cash"
			end
			s.cash -= cost
			table.remove(s.plots, i)
			table.insert(s.biz, { id = pl.id, op = opKey, city = pl.city, level = 1, size = pl.size, zone = pl.zone, reg = pl.reg, lease = pl.lease })
			return true, ("Built %s on your %s in %s"):format(op.name, string.lower(Economy.LAND[pl.size][1]), c.name)
		end
	end
	return false, "Plot not found"
end
function handlers.sellplot(player, s, plotId)
	for i, pl in ipairs(s.plots or {}) do
		if pl.id == plotId then
			local v = pl.lease and 0 or math.floor(Economy.PlotPrice(Data.Cities[pl.city], pl.zone, pl.size) * 0.75)
			s.cash += v
			table.remove(s.plots, i)
			return true, "Land sold for $" .. v
		end
	end
	return false, "Plot not found"
end

function handlers.upgrade(player, s, id)
	for _, b in ipairs(s.biz) do
		if b.id == id then
			if (b.level or 1) >= (b.size and Economy.SITE_MAXLV or 10) then
				return false, "Already max level"
			end
			local cost = Economy.UpgradeCost(b)
			if s.cash < cost then
				return false, "Not enough cash"
			end
			s.cash -= cost
			b.level = (b.level or 1) + 1
			return true, "Upgraded to level " .. b.level
		end
	end
	return false, "Business not found"
end

function handlers.demolish(player, s, id)
	for i, b in ipairs(s.biz) do
		if b.id == id then
			local refund = math.floor(Economy.Value(b) * 0.3)
			s.cash += refund
			table.remove(s.biz, i)
			return true, "Sold for $" .. refund
		end
	end
	return false, "Business not found"
end

function handlers.sell(player, s, good, qty, ci)
	if type(qty) ~= "number" or qty ~= qty or not Data.Cities[ci] then
		return false, "Bad amount"
	end
	local money = sellGood(s, good, qty, ci)
	if money <= 0 then
		return false, "Nothing to sell"
	end
	return true, ("Sold for $%d"):format(money)
end

function handlers.mktdev(player, s, kind)
	if not Economy.IsDev(player) then
		return false, "Dev only"
	end
	if kind == "crash" then
		MKT.crash = os.clock()
		for _, st in pairs(states) do
			logLine(st, "Markets: a crash wipes out most of the value of stocks and crypto")
		end
		return true, "Dev: market crash started (recovers over 10 min)"
	elseif kind == "end" then
		MKT.crash = nil
		return true, "Dev: crash ended"
	end
	return false, "Unknown"
end
function handlers.sky(player, s, a, x, y)
	return RealEstate.Act(s, a, x, y)
end
function handlers.sm(player, s, ci, a, x, y)
	if not Data.Cities[ci] then
		return false, "Pick a city"
	end
	return Supermarket.Act(s, ci, a, x, y)
end
function handlers.lcbuy(player, s, ci)
	if not Data.Cities[ci] or LC.Get(s, ci) then
		return false, "Already open"
	end
	local p = LC.Cost(ci)
	if s.cash < p then
		return false, "Not enough cash"
	end
	s.cash -= p
	s.lc = s.lc or {}
	s.lc[tostring(ci)] = { lv = 1, inv = {}, rx = true, upg = {} }
	Fleet.EnsureWh(s, ci, true)
	return true, "Logistics center open in " .. Data.Cities[ci].name
end
function handlers.lcup(player, s, ci)
	local L = LC.Get(s, ci)
	if not L then
		return false, "No logistics center here"
	end
	local p = LC.UpCost(ci, L.lv)
	if s.cash < p then
		return false, "Not enough cash"
	end
	s.cash -= p
	L.lv += 1
	return true, ("Expanded to level %d"):format(L.lv)
end
function handlers.lcupg(player, s, ci, k)
	local L, u = LC.Get(s, ci), LC.UPGK[k]
	if not (L and u) then
		return false, "Unknown upgrade"
	end
	local t = L.upg[k] or 0
	if t >= u.max then
		return false, "Fully upgraded"
	end
	local p = LC.UpgCost(ci, k, t)
	if s.cash < p then
		return false, "Not enough cash"
	end
	s.cash -= p
	L.upg[k] = t + 1
	return true, "Installed " .. string.lower(u.n)
end
-- manager's office furniture (web ofAct): buy, put, sell, rot, mov, pick, sellp
function handlers.lcoffice(player, s, ci, act, k, x, z)
	local L = LC.Get(s, ci)
	if not L then
		return false, "No logistics center here"
	end
	return require(Shared:WaitForChild("OfficeShop")).Act(s, L, act, k, x, z)
end
function handlers.lcflag(player, s, ci, f)
	local L = LC.Get(s, ci)
	if not L or (f ~= "rx" and f ~= "ax") then
		return false, "No logistics center here"
	end
	if f == "rx" then
		L.rx = L.rx == false
	else
		L.ax = not L.ax or nil
	end
	return true, "Updated"
end
-- dir "in": depot -> center (all), "out": center -> depot (as much as fits), "sell": sell a share f (web: 25% or all) from the center
function handlers.lcmove(player, s, ci, g, dir, f)
	local L = LC.Get(s, ci)
	if not L or not Data.Goods[g] then
		return false, "No logistics center here"
	end
	local inv = Fleet.Inv(s, ci)
	if dir == "in" then
		local q = math.min(inv[g] or 0, math.floor(LC.Room(s, ci) / Fleet.Tpu(g)))
		if not (q >= 1) then
			return false, "The logistics center is full"
		end
		inv[g] -= q
		if inv[g] < 1e-6 then
			inv[g] = nil
		end
		L.inv[g] = (L.inv[g] or 0) + q
		return true, ("Moved %d into the logistics center"):format(q)
	elseif dir == "out" then
		local q = math.min(L.inv[g] or 0, math.floor(Fleet.Room(s, ci) / Fleet.Tpu(g)))
		if not (q >= 1) then
			return false, "The depot is full"
		end
		LC.Sub(L, g, q)
		inv[g] = (inv[g] or 0) + q
		return true, ("Moved %d to the depot"):format(q)
	elseif dir == "sell" then
		-- web lcSell (data-f .25 / 1): the server picks the share and the price; goods out and cash in happen together in LC.Sell
		if f ~= nil and f ~= 0.25 and f ~= 1 then
			return false, "Bad amount"
		end
		local v, msg = LC.Sell(s, ci, g, (L.inv[g] or 0) * (f or 1))
		if v > 0 then
			More.mods.baz.Sale(s, g, v)
		end
		return v > 0, msg
	end
	return false, "Bad move"
end
function handlers.hire(player, s, i, from, to, g, q)
	if type(q) ~= "number" or q ~= q or not Data.Cities[from] or not Data.Cities[to] or not Data.Goods[g] then
		return false, "Bad order"
	end
	return Logistics.Hire(s, i, from, to, g, q)
end
function handlers.hubup(player, s, ci, k)
	return Logistics.HubUp(s, ci, k)
end
function handlers.logiup(player, s, k)
	return Logistics.Upgrade(s, k)
end
function handlers.contract(player, s, id)
	return Logistics.Accept(s, id)
end
function handlers.air(player, s, a, x, y)
	return Airline.Act(s, a, x, y)
end
-- web TPOL / data-txp: a hub's auto-dispatch policy (Logistics.SetPol checks the hub, Dispatch software and the policy name)
function handlers.hubpol(player, s, ci, p)
	return Logistics.SetPol(s, ci, p)
end
function handlers.logiauto(player, s)
	local l = Logistics.LG(s)
	l.auto = l.auto == false
	return true, l.auto and "Auto-dispatch on" or "Auto-dispatch off"
end
function handlers.space(player, s, a, x, y)
	if a == "launch" then
		local ci = tonumber(x)
		return Space.Launch(s, ci, y, ci and Fleet.Inv(s, ci), Research.Has(s, "spaceport"), Economy.IsDev(player))
	elseif a == "deorbit" then
		return Space.Deorbit(s, x)
	end
	return false, "Unknown action"
end
function handlers.dip(player, s, a, id, side)
	return require(Shared:WaitForChild("Diplomacy")).Act(s, a, id, side)
end
function handlers.travel(player, s, a, x, m)
	if a == "go" then
		return Travel.Go(s, tonumber(x), m, UG.Jailed(s), function(n)
			return War.Lvl(s, n)
		end)
	end
	if a == "buy" or a == "sell" then
		return Travel.Car(s, a, x)
	end
	return Travel.GovAct(s, a, x)
end
function handlers.army(player, s, a, x, y, city)
	return Army.Act(s, a, x, y, tonumber(city), Research.Has(s, "rocketry"), Economy.IsDev(player))
end
function handlers.mars(player, s, a, x, from)
	local ci = tonumber(from)
	return Mars.Act(s, a, x, ci and Fleet.Inv(s, ci), Research.Has(s, "marsciv") or Economy.IsDev(player), s.pol ~= nil and (s.pol.r or -1) >= 0, ci)
end
function handlers.rig(player, s, a, x, y)
	return Rigs.Act(s, a, x, y, Economy.IsDev(player))
end
function handlers.colony(player, s, a, i, t, from, u, b)
	if a == "send" then
		local ci = tonumber(from)
		return Colony.Send(s, tonumber(i), t, ci, ci and Fleet.Inv(s, ci), Research.Has(s, "lunar"), u, b)
	elseif a == "ast" then
		local ci = tonumber(from)
		return Colony.AstLaunch(s, i, ci, ci and Fleet.Inv(s, ci), Research.Has(s, "spaceport"), Economy.IsDev(player))
	elseif a == "sell" then
		local ci = tonumber(from)
		return Colony.SellOre(s, ci and Fleet.Inv(s, ci), i)
	end
	return false, "Unknown action"
end
function handlers.ug(player, s, a, x)
	return UG.Act(s, a, x, Economy.IsDev(player))
end
function handlers.ob(player, s, a, x, y)
	local home = s.home and Data.Cities[s.home.city]
	return OB.Act(s, a, x, y, netWorth(s), home and home.name)
end
function handlers.office(player, s, a, x)
	return Office.Act(s, a, x, netWorth(s), Economy.IsDev(player))
end
function handlers.pres(player, s, a, k, v)
	return Pres.Act(s, a, k, v, Economy.IsDev(player))
end
function handlers.war(player, s, a, id, side)
	return War.Act(s, a, id, side, Economy.IsDev(player))
end
function handlers.gov(player, s, a, n, x, y)
	return Gov.Act(s, a, n, x, y, Economy.IsDev(player))
end
function handlers.more(player, s, key, a, ...)
	return More.Act(s, { dev = Economy.IsDev(player), now = os.time(), player = player, nw = netWorth(s), inc = Bank.IncomeHr(s), exTrade = function(v)
		-- web futOpen / futClose exOnTrade: futures through the exchange pay its owner 0.4% (EXFEE) of the contract value, paid by the
		-- game on top of the trader's 0.1% futures fee (Mark chose the web rate 2026-12-18; ExStock.OnTrade)
		NYSE.XS.OnTrade(s, { uid = player.UserId, name = player.Name, owner = NYSE.owner, now = os.time(), id = function()
			return player.UserId .. "-" .. HttpService:GenerateGUID(false)
		end }, v, NYSE.XS.EXFEE, 1)
	end, peer = function(uid)
		for p, st in pairs(states) do
			if p.UserId == uid then
				return st, p.Name
			end
		end
		return nil
	end }, key, a, ...)
end
function handlers.gx(player, s, a, x, y)
	return WX.Act(s, a, x, y)
end
function handlers.research(player, s, k)
	return Research.Buy(s, k)
end
function handlers.whbuy(player, s, ci)
	local c = Data.Cities[ci]
	if not c or Fleet.HasWh(s, ci) then
		return false, "Already open"
	end
	local p = Fleet.WhCost(ci)
	if s.cash < p then
		return false, "Not enough cash"
	end
	s.cash -= p
	Fleet.EnsureWh(s, ci, true)
	return true, "Depot open in " .. c.name
end
function handlers.whup(player, s, ci)
	if not Fleet.HasWh(s, ci) then
		return false, "No depot here"
	end
	local p = Fleet.WhUp(s, ci)
	if s.cash < p then
		return false, "Not enough cash"
	end
	s.cash -= p
	s.wh[tostring(ci)] += 1
	return true, "Depot expanded"
end
function handlers.whsell(player, s, ci)
	if not Fleet.HasWh(s, ci) then
		return false, "No depot here"
	end
	if Fleet.Stored(s, ci) >= 0.05 then
		return false, "Sell or ship the goods first"
	end
	local k = tostring(ci)
	for _, v in ipairs(s.fleet or {}) do
		if v.route and (v.route.from == ci or v.route.to == ci) then
			return false, "Stop routes through this city first"
		end
	end
	local v = Fleet.WhSell(s, ci)
	s.cash += v
	s.wh[k] = nil
	if s.whFree then
		s.whFree[k] = nil
	end
	s.inv[k] = nil
	return true, ("Depot sold for $%d"):format(v)
end

function handlers.buy(player, s, good, qty, ci)
	if type(qty) ~= "number" or qty ~= qty or qty <= 0 or qty > 1e6 then
		return false, "Bad amount"
	end
	local g = Data.Goods[good]
	if not g then
		return false, "Unknown good"
	end
	if g.gov then
		return false, "Only governments buy orbital launches"
	end
	local cost = Economy.BuyPrice(good) * qty
	if s.cash < cost then
		return false, "Not enough cash"
	end
	if not Data.Cities[ci] then
		return false, "Pick a city"
	end
	if qty > 10 and not HQ.Has(s, Data.Cities[ci]) then
		return false, "Bulk buying needs an HQ here"
	end
	if not Fleet.HasWh(s, ci) then
		return false, "Buy a depot in this city first"
	end
	if qty * Fleet.Tpu(good) > Fleet.Room(s, ci) + 1e-9 then
		return false, ("Not enough depot space: %d t free"):format(math.floor(Fleet.Room(s, ci)))
	end
	s.cash -= cost
	More.mods.baz.Bought(s, good, cost)
	local inv = Fleet.Inv(s, ci)
	inv[good] = (inv[good] or 0) + qty
	return true, ("Bought %d %s"):format(qty, g.name)
end

function handlers.autosell(player, s, good, on, ci)
	if not Data.Goods[good] then
		return false, "Unknown good"
	end
	local c = Data.Cities[ci]
	if not c then
		return false, "Pick a city"
	end
	if on and not HQ.Has(s, c) then
		return false, "Auto-sell needs an HQ in this country"
	end
	s.auto = s.auto or {}
	local k = tostring(ci)
	s.auto[k] = s.auto[k] or {}
	s.auto[k][good] = on and true or nil
	return true, on and ("Auto-selling " .. Data.Goods[good].name) or "Auto-sell off"
end

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local function b64decode(data)
	data = data:gsub("[^%w%+/=]", "")
	return (data:gsub(".", function(x)
		if x == "=" then
			return ""
		end
		local r, f = "", (B64:find(x, 1, true) - 1)
		for i = 6, 1, -1 do
			r ..= (f % 2 ^ i - f % 2 ^ (i - 1) > 0 and "1" or "0")
		end
		return r
	end):gsub("%d%d%d?%d?%d?%d?%d?%d?", function(x)
		if #x ~= 8 then
			return ""
		end
		local c = 0
		for i = 1, 8 do
			c += (x:sub(i, i) == "1" and 2 ^ (8 - i) or 0)
		end
		return string.char(c)
	end))
end

-- Dev ids: Config.DevUserIds, the place owner (a user-owned place: game.CreatorId) only when Config.PlaceOwnerIsDev is true (off by
-- default), and Config.DevUsernames looked up here. A failed lookup is retried forever, 5 s doubling up to one try every 5 min (a
-- name that never resolves costs one web call per 5 min per server, nothing more); until every name is found Economy.DevPending()
-- is true and Send Money sweeps keep entries above Online.CAP in the inbox (a dev's grant or Send) instead of dropping them unpaid.
local devIds = {}
do
	pcall(function()
		devIds = require(Shared:WaitForChild("Online")).DevIds(Config, game.CreatorType == Enum.CreatorType.User, game.CreatorId)
	end)
	if #devIds == 0 then
		devIds = table.clone(Config.DevUserIds or {})
	end
	local left = #(Config.DevUsernames or {})
	function Economy.DevPending()
		return left > 0
	end
	for _, name in ipairs(Config.DevUsernames or {}) do
		task.spawn(function()
			local wait = 5
			while true do
				local ok, id = pcall(Players.GetUserIdFromNameAsync, Players, name)
				if ok and tonumber(id) then
					if not table.find(devIds, id) then
						table.insert(devIds, id)
					end
					left -= 1
					local p = Players:GetPlayerByUserId(id)
					if p then
						push(p)
					end
					return
				end
				warn("Meridia: couldn't find Roblox user", name, "- retrying in", wait, "s")
				task.wait(wait)
				wait = math.min(wait * 2, 300)
			end
		end)
	end
end

function Economy.IsDev(player)
	return table.find(devIds, player.UserId) ~= nil
end

-- Replaces this save with one copied from the web game. Dev accounts only.
-- Life: homes, jobs and shop items ----------------------------------------------
local function logLine(s, msg)
	s.log = s.log or {}
	table.insert(s.log, 1, msg)
	while #s.log > 3 do
		table.remove(s.log)
	end
end

function handlers.rent(player, s, homeKey, cityIndex)
	do
		local why = tonumber(cityIndex) and Data.Cities[tonumber(cityIndex)] and Travel.Here(s, tonumber(cityIndex))
		if why then
			return false, why
		end
	end
	local H, c = Life.HomeByKey[homeKey], Data.Cities[cityIndex]
	if not (H and c) then
		return false, "Unknown home"
	end
	if s.job and s.job.city ~= cityIndex then
		s.job = nil
		logLine(s, "Moved away and left your job.")
	end
	s.home = { k = homeKey, city = cityIndex, own = false }
	return true, ("Renting a %s in %s"):format(H.name:lower(), c.name)
end

function handlers.buyhome(player, s, homeKey, cityIndex)
	do
		local why = tonumber(cityIndex) and Data.Cities[tonumber(cityIndex)] and Travel.Here(s, tonumber(cityIndex))
		if why then
			return false, why
		end
	end
	local H, c = Life.HomeByKey[homeKey], Data.Cities[cityIndex]
	if not (H and c) or H.buy <= 0 then
		return false, "This home can't be bought"
	end
	local p = Life.Buy(H, c)
	if s.cash < p then
		return false, "Need " .. p
	end
	s.cash -= p
	if s.job and s.job.city ~= cityIndex then
		s.job = nil
	end
	s.home = { k = homeKey, city = cityIndex, own = true, paid = p }
	return true, ("Bought a %s in %s"):format(H.name:lower(), c.name)
end

function handlers.apply(player, s, jobKey, cityIndex)
	local j, c = Life.JobByKey[jobKey], Data.Cities[cityIndex]
	if not (j and c) then
		return false, "Unknown job"
	end
	if not (s.home and s.home.city == cityIndex) then
		return false, "Live here to apply"
	end
	if s.app then
		return false, "You already have an application out"
	end
	if (s.exp or 0) < j.exp then
		return false, ("Needs %d h experience"):format(j.exp)
	end
	if #Life.Missing(j, s) > 0 then
		return false, "You need more education for this job"
	end
	s.app = { k = jobKey, city = cityIndex, t = os.time() + 60 }
	return true, "Application sent. Reply in about a minute."
end

function handlers.quit(player, s)
	if not s.job then
		return false, "No job"
	end
	s.job = nil
	return true, "You quit your job"
end

function handlers.enroll(player, s, eduKey, cityIndex)
	local e, c = Life.EduByKey[eduKey], Data.Cities[cityIndex]
	if not (e and e.cost and c) then
		return false, "Unknown course"
	end
	local why = Life.EduBlock(e, s, c)
	if why then
		return false, why
	end
	local p = Life.EduCost(e, c)
	if s.cash < p then
		return false, "Not enough cash"
	end
	s.cash -= p
	s.edu = s.edu or {}
	s.edu[e.key] = os.time()
	return true, ("You earned your %s!"):format(e.name)
end

-- HQ (renderHQ actions: open, regbiz, regall, link/unlink, bonus).
local function bizById(s, id)
	for _, b in ipairs(s.biz) do
		if b.id == id then
			return b
		end
	end
	for _, b in ipairs(s.shops or {}) do
		if b.id == id then
			return b
		end
	end
	return nil
end
function handlers.hqopen(player, s, ci)
	local c = Data.Cities[ci]
	if not c then
		return false, "Unknown city"
	end
	HQ.State(s)
	local hc = HQ.City(s, c.country)
	if hc then
		return false, ("Your HQ in %s already covers %s"):format(hc.name, c.country)
	end
	local p = HQ.Cost(c)
	if s.cash < p then
		return false, "Not enough cash"
	end
	s.cash -= p
	s.hq[tostring(ci)] = true
	return true, ("HQ open in %s: covers all of %s"):format(c.name, c.country)
end
function handlers.hqreg(player, s, id)
	local b = bizById(s, tonumber(id))
	if not b or b.reg then
		return false, "Nothing to register"
	end
	if not HQ.Has(s, Data.Cities[b.city]) then
		return false, "Open an HQ in this country first"
	end
	local f = HQ.RegFee(s, b)
	if s.cash < f then
		return false, "Not enough cash"
	end
	s.cash -= f
	b.reg = true
	return true, "Registered"
end
function handlers.hqregall(player, s, ci)
	local c = Data.Cities[ci]
	if not (c and HQ.Has(s, c)) then
		return false, "Open an HQ first"
	end
	local n, sk = 0, 0
	for _, b in ipairs(HQ.Unreg(s, c.country)) do
		local f = HQ.RegFee(s, b)
		if s.cash >= f then
			s.cash -= f
			b.reg = true
			n += 1
		else
			sk += 1
		end
	end
	return n > 0, n > 0 and (("%d registered"):format(n) .. (sk > 0 and (" · " .. sk .. " skipped (not enough cash)") or "")) or "Not enough cash"
end
function handlers.hqlink(player, s, a, b, on)
	HQ.State(s)
	if type(a) ~= "string" or type(b) ~= "string" or a == b or not HQ.City(s, a) or not HQ.City(s, b) then
		return false, "Need HQs in both countries"
	end
	local k = HQ.LK(a, b)
	if on then
		if s.hqlink[k] then
			return false, "Already linked"
		end
		local p = HQ.LinkCost(s, a, b)
		if s.cash < p then
			return false, "Not enough cash"
		end
		s.cash -= p
		s.hqlink[k] = true
		return true, ("%s HQ ↔ %s HQ connected"):format(a, b)
	end
	s.hqlink[k] = nil
	return true, ("%s ↔ %s link closed"):format(a, b)
end
function handlers.hqbonus(player, s, ci)
	if not Data.Cities[ci] then
		return false, "Unknown city"
	end
	HQ.State(s)
	local k = tostring(ci)
	s.bonus[k] = not s.bonus[k] or nil
	return true, s.bonus[k] and "Staff paid 25% above market: sales +8%" or "Staff bonus off"
end

-- Bank (bankHtml / applyLoan / applyCard / repayLoan / payCard).
function handlers.loan(player, s, typ, amt)
	return Bank.ApplyLoan(s, typ, tonumber(amt), Economy.IsDev(player))
end
function handlers.loanterm(player, s, typ, t)
	if not Bank.LOANT[typ] or not (t == 1 or t == 2 or t == 3) then
		return false, "Bad term"
	end
	local b = Bank.State(s)
	b.terms = b.terms or {}
	b.terms[typ] = t
	return true, nil
end
function handlers.card(player, s)
	return Bank.ApplyCard(s)
end
function handlers.paycard(player, s, all)
	return Bank.PayCard(s, all == true)
end
function handlers.advance(player, s)
	return Bank.Advance(s)
end
function handlers.repay(player, s, id)
	return Bank.Repay(s, tonumber(id))
end

function handlers.item(player, s, itemKey, cityIndex)
	local it, c = Life.ItemByKey[itemKey], Data.Cities[cityIndex]
	if not (it and c) then
		return false, "Unknown item"
	end
	local p = Life.ItemPrice(it, c)
	if s.cash < p then
		return false, "Not enough cash"
	end
	s.cash -= p
	for _, k in ipairs({ "h", "f", "m" }) do
		s.need[k] = math.clamp(s.need[k] + (it[k] or 0), 0, 100)
	end
	return true, it.name
end

-- Every 5 seconds: wages, rent, needs, job replies (real-time hours like the web game).
task.spawn(function()
	local last = os.clock()
	while true do
		task.wait(5)
		local now = os.clock()
		local hours = (now - last) / 3600
		last = now
		for player, s in pairs(states) do
			local changed = false
			if s.air and #(s.air.pl or {}) > 0 and Airline.Tick(s, Economy.IsDev(player)) ~= 0 then
				changed = true
			end
			for _, line in ipairs(Logistics.Run(s)) do
				logLine(s, line)
				notice(player, line)
				changed = true
			end
			do
				local obLog = {}
				OB.Tick(s, obLog)
				More.Tick(s, obLog, { dev = Economy.IsDev(player), now = os.time(), player = player, hours = hours, nw = netWorth(s), inc = Bank.IncomeHr(s) })
				UG.Tick(s, obLog)
				for _, line in ipairs(obLog) do
					logLine(s, line)
					notice(player, line)
					changed = true
				end
			end
			for _, line in ipairs(Fleet.Run(s)) do
				logLine(s, line)
				notice(player, line)
				changed = true
			end
			Retail.Rivals(s)
			Retail.Step(s, hours)
			s.cash += (Life.Income(s) - Economy.LandRent(s) + RealEstate.Income(s)) * hours
			Space.Acc(s, hours)
			do
				local tl = {}
				Travel.Tick(s, tl)
				for _, line in ipairs(tl) do
					logLine(s, line)
					notice(player, line)
				end
			end
			do
				local cl = {}
				Colony.Tick(s, cl, function(ci)
					return Fleet.Inv(s, ci)
				end)
				Mars.Tick(s, cl)
				Rigs.Tick(s, cl)
				Rigs.Contracts(s, cl, Economy.IsDev(player))
				Galaxy.Tick(s)
				-- lost it? Only when two views of world_nyse >= 5 s apart both name someone else; the second must be a fresh (uncached)
				-- read or a write STARTED after the first sighting (NYSE.sq then), never a read already in flight or a cache hit
				local lostNow = false
				if Exchange.Own(s) and NYSE.owner and NYSE.owner ~= player.UserId then
					local l = NYSE.ls[player.UserId]
					local r = NYSE.XS.LostCheck(l, os.clock(), NYSE.rn, not store)
					if r == "first" then
						NYSE.ls[player.UserId] = { t = os.clock(), rn = NYSE.sq }
						task.spawn(NYSE.read, true)
					elseif r == "lost" then
						lostNow = true
						NYSE.ls[player.UserId] = nil
					elseif r == "retry" then
						l.re = true
						task.spawn(NYSE.read, true) -- the first re-read failed or was dropped: try once more (then the minute refresh)
					end
				else
					NYSE.ls[player.UserId] = nil
				end
				if Exchange.Own(s) and not (NYSE.owner and NYSE.owner ~= player.UserId and not lostNow) then
					if lostNow then
						-- lost it: the exchange account (cap) and the account pool (s.expool, ExStock.Lost) come back once
						local back = math.max(0, s.exch.cap or 0)
						s.cash += back
						back += NYSE.XS.Lost(s, os.time())
						table.insert(cl, ("🏛 %s now belongs to another player%s"):format(s.exch.name, back > 0 and (": %s from its accounts returned to you"):format(NYSE.XS.money(back)) or ""))
						s.exch = nil
					else
						Exchange.Tick(s, hours, exAct())
						-- unowned in the store's last answer: claim it atomically (never on a server that hasn't read world_nyse yet)
						if not NYSE.owner and NYSE.known and not NYSE.claiming and os.clock() - (NYSE.claimAt or -math.huge) >= 30 then
							NYSE.claiming, NYSE.claimAt = true, os.clock()
							task.spawn(function()
								NYSE.claim(player.UserId)
								NYSE.claiming = nil
							end)
						end
					end
				end
				for _, line in ipairs(cl) do
					logLine(s, line)
					notice(player, line)
				end
			end
			do
				local reLog = {}
				RealEstate.Tick(s, hours * 24, reLog)
				for _, line in ipairs(reLog) do
					logLine(s, line)
					notice(player, line)
				end
			end
			Companies.Acc(s, hours)
			if s.job then
				s.exp = (s.exp or 0) + hours
			end
			if Life.RunNeeds(s, hours) then
				local c = Data.Cities[(s.home or { city = 1 }).city]
				local bill = math.floor(500 * Life.COL(c) + 0.5)
				s.cash -= bill
				local lost = ""
				if s.job and math.random() < 0.5 then
					s.job = nil
					lost = " You lost your job while you recovered."
				end
				logLine(s, ("Collapsed and hospitalized. Bill: $%d.%s"):format(bill, lost))
				notice(player, "You were hospitalized")
				changed = true
			end
			if s.app and os.time() >= s.app.t then
				local j, app = Life.JobByKey[s.app.k], s.app
				s.app = nil
				if math.random() < Life.HireChance(j, s) then
					s.job = { k = app.k, city = app.city, since = os.time() }
					notice(player, ("Hired: %s in %s"):format(j.name, Data.Cities[app.city].name))
				else
					notice(player, ("Not hired as %s this time. Try again."):format(j.name))
				end
				changed = true
			end
			-- Bank runs once per real hour, like bankHour().
			s.bankAcc = (s.bankAcc or 0) + hours
			while s.bankAcc >= 1 do
				s.bankAcc -= 1
				for _, line in ipairs(Retail.RivalHour(s)) do
					logLine(s, line)
					notice(player, line)
				end
				for _, line in ipairs(World.Hour(s, function(x)
					return Retail.Cost(Retail.ByKey[x.k], Data.Cities[x.city])
				end)) do
					logLine(s, line)
					notice(player, line)
				end
				for _, line in ipairs(HQ.Hour(s, Bank.IncomeHr(s), netWorth(s))) do
					logLine(s, line)
					notice(player, line)
				end
				do
					for _, x in ipairs(s.shops or {}) do
						if x.k == "smkt" then
							Supermarket.S(s, x.city)
						end
					end
					local smLog = {}
					Supermarket.Hour(s, smLog)
					RealEstate.Day(s, smLog)
					Gov.Hour(s, smLog)
					Antitrust.Hour(s, smLog, Economy.IsDev(player) and not Config.AntitrustTestNoImmunity)
					War.Hour(s, smLog)
					Army.Hour(s, smLog)
					Office.Hour(s, smLog)
					Pres.Day(s, smLog)
					Travel.Day(s, smLog)
					for _, line in ipairs(smLog) do
						logLine(s, line)
						notice(player, line)
					end
				end
				for _, line in ipairs(Bank.Hour(s)) do
					logLine(s, line)
					notice(player, line)
				end
				changed = true
			end
			local before = s.cash
			Bank.CardCover(s)
			if s.cash ~= before then
				changed = true
			end
			push(player, not changed)
		end
	end
end)

-- Street view: build a city's 3D district the first time anyone zooms into it.
local cityFolder = Instance.new("Folder")
cityFolder.Name = "Streets"
cityFolder.Parent = workspace
local building = {}
local MapTiles = require(game:GetService("ServerScriptService"):WaitForChild("MeridiaMap"))
local streetBlds, streetRoads = {}, {}
function handlers.streetsRoads(player, s, cityIndex)
	return streetRoads[cityIndex]
end
-- Building footprints for the client's lit 3D buildings, in pages of 1500.
function handlers.streetsBld(player, s, cityIndex, page)
	local all = streetBlds[cityIndex]
	if not all or type(page) ~= "number" then
		return nil
	end
	local out = {}
	for k = (page - 1) * 1500 + 1, math.min(#all, page * 1500) do
		table.insert(out, all[k])
	end
	return out, #all
end

function handlers.streets(player, s, cityIndex)
	if type(cityIndex) ~= "number" or not Data.Cities[cityIndex] then
		return false
	end
	if not cityFolder:FindFirstChild("City" .. cityIndex) and not building[cityIndex] then
		building[cityIndex] = true
		-- Real streets from OpenFreeMap (like the web game); a generated city if that fails.
		local ok, res, blds, roads = pcall(MapTiles.Build, Data.Cities[cityIndex], CityWorld.Origin(cityIndex), cityFolder)
		if ok then
			res.Name = "City" .. cityIndex
			streetBlds[cityIndex] = blds
			streetRoads[cityIndex] = roads
		else
			warn("Meridia: OpenFreeMap streets unavailable for " .. Data.Cities[cityIndex].name .. ": " .. tostring(res))
			CityWorld.Build(cityIndex, cityFolder)
		end
		building[cityIndex] = nil
	end
	return true
end

local applyImport
-- Players link their web cloud save: we show a code, they type it in the web Saves tab, and the rbxImport Cloud Function
-- hands us their save. The secret key is in Roblox Secrets ("meridia_import"); it never reaches the client.
local LINK_ABC = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
local linking = {}
local function importKey()
	local ok, key = pcall(function()
		return HttpService:GetSecret("meridia_import")
	end)
	return ok and key or nil
end
-- POST to the rbxImport Cloud Function; returns status code and decoded body (or nil)
local function callImport(key, body)
	local ok, r = pcall(function()
		return HttpService:RequestAsync({
			Url = Config.ImportURL,
			Method = "POST",
			Headers = { ["Content-Type"] = "application/json", ["x-key"] = key },
			Body = HttpService:JSONEncode(body),
		})
	end)
	if not ok then
		return 0, nil
	end
	local okj, b = pcall(HttpService.JSONDecode, HttpService, r.Body)
	return r.StatusCode, okj and type(b) == "table" and b or nil
end
local function linkDone(player, code, body)
	local st = states[player]
	if not st then
		return
	end
	st.rbxLink = nil
	if code == 200 and body then
		local _, msg = applyImport(player, st, body)
		st.rbxLinked = true
		notice(player, "🎮 " .. msg)
	else
		notice(player, "Link failed: " .. tostring(body and body.err or code))
	end
	push(player)
end
function handlers.rbxlink(player, s)
	if linking[player] then
		return false, "Already waiting for your code"
	end
	local key = importKey()
	if not key then
		return false, "Save linking isn't set up on this server yet"
	end
	local code = ""
	for _ = 1, 8 do
		local i = math.random(1, #LINK_ABC)
		code ..= LINK_ABC:sub(i, i)
	end
	linking[player] = true
	s.rbxLink = { code = code, till = os.time() + 600 }
	task.spawn(function()
		while player.Parent and states[player] and states[player].rbxLink and os.time() < states[player].rbxLink.till do
			task.wait(5)
			local st, body = callImport(key, { mode = "code", code = code, rbx = tostring(player.UserId) })
			if st ~= 202 and st ~= 0 then
				linkDone(player, st, body)
				break
			end
		end
		if states[player] and states[player].rbxLink then
			states[player].rbxLink = nil
			push(player)
		end
		linking[player] = nil
	end)
	return true, "Your code is " .. code .. ". Type it in the web game's Saves tab."
end
-- linked accounts: copy the web save here any time
-- Dev only (Mark 2026-12-14): wipe this save and start over with $500B, Leader of Canada,
-- World Council Leader and sole owner of the stock exchange. Council and exchange are stored
-- as s.wcl / s.exch until those systems are ported to Roblox.
function handlers.devstart(player, s)
	if not Economy.IsDev(player) then
		return false, "Developer only"
	end
	-- the exchange only if no one else owns it (atomic claim; never taken from a different current owner)
	local nyse = NYSE.claim(player.UserId)
	for k in pairs(s) do
		s[k] = nil
	end
	for k, v in pairs(newState()) do
		s[k] = v
	end
	s.cash = 500e9
	local p = Office.P(s)
	p.r, p.c, p.since, p.appr = #Office.O, "Canada", os.time(), 80
	local g = Gov.G(s, "Canada")
	g.ctrl, g.polCtrl = true, true
	s.wcl = { at = os.time() }
	if nyse == "ok" then
		s.exch = { name = "Meridia Stock Exchange", at = os.time(), mgr = 1, cap = 0, tot = 0 }
	end
	s.devp = true -- web dev powers: government immunity, 100% approval
	task.spawn(save, player)
	return true, "Fresh start: $500B, Leader of Canada, World Council Leader"
		.. (nyse == "ok" and ", stock exchange owner" or nyse == "other" and " (the stock exchange belongs to another player)" or " (the stock exchange couldn't be reached: buy it in its city later)")
end
function handlers.council(player, s, a, k, v)
	return Council.Act(s, a, k, v)
end
function handlers.exch(player, s, a, v)
	local here = s.loc and Data.Cities[s.loc.city] and Data.Cities[s.loc.city].name
	local city = Economy.IsDev(player) and Exchange.C.city or here
	local claimed = false
	if a == "buy" and type(s.exbuy) == "table" then
		return false, "Your exchange purchase is still going through"
	end
	if a == "buy" and store and not Exchange.Own(s) and city == Exchange.C.city and s.cash >= Exchange.C.cost and not (NYSE.owner and NYSE.owner ~= player.UserId) then
		-- web exClaim: one exchange for every server, so claim world_nyse in one atomic write (a stale server can't sell it twice)
		local r = NYSE.claim(player.UserId)
		if r == "err" then
			return false, "Couldn't reach the exchange, try again in a moment"
		elseif r == "other" then
			return false, "Another player owns the exchange"
		end
		claimed = true
	end
	local ok, msg = Exchange.Act2(s, a, v, NYSE.owner, player.UserId, city)
	if ok and a == "buy" then
		nyseShow(player.UserId)
	elseif claimed then
		NYSE.release(player.UserId) -- not bought after all: give the claim back
	end
	return ok, msg
end
function handlers.rbxpull(player, s)
	local key = importKey()
	if not key then
		return false, "Save linking isn't set up on this server yet"
	end
	local st, body = callImport(key, { mode = "pull", rbx = tostring(player.UserId) })
	if st ~= 200 or not body then
		return false, tostring(body and body.err or ("Couldn't reach the web game (" .. st .. ")"))
	end
	local ok, msg = applyImport(player, s, body)
	s.rbxLinked = true
	return ok, "🎮 Web save loaded: " .. msg
end
-- linked accounts: send this Roblox progress to the web game (the player accepts it there)
function handlers.rbxpush(player, s)
	local key = importKey()
	if not key then
		return false, "Save linking isn't set up on this server yet"
	end
	local sites = {}
	for _, b in ipairs(s.biz or {}) do
		table.insert(sites, { c = b.city - 1, o = b.op, l = b.level or 1 })
	end
	local inv = {}
	for ci, v in pairs(s.inv or {}) do
		local id = tonumber(ci)
		if id then
			inv[tostring(id - 1)] = v
		end
	end
	local st, body = callImport(key, { mode = "push", rbx = tostring(player.UserId), data = { cash = math.floor(s.cash), sites = sites, inv = inv } })
	if st ~= 200 then
		return false, tostring(body and body.err or ("Couldn't reach the web game (" .. st .. ")"))
	end
	s.rbxLinked = true
	return true, "🎮 Sent to the web game: open it and choose Use Roblox progress"
end
function handlers.import(player, s, code)
	if not Economy.IsDev(player) then
		return false, "Import is for the developer account only"
	end
	if type(code) ~= "string" or code:sub(1, 5) ~= "MRB1:" then
		return false, "That isn't a Meridia save code"
	end
	local ok, w = pcall(function()
		return HttpService:JSONDecode(b64decode(code:sub(6)))
	end)
	if not ok or type(w) ~= "table" then
		return false, "Couldn't read the code"
	end
	return applyImport(player, s, w)
end
-- w = {cash, sites = {{c = city name or web city id, o, l}}, stock}
applyImport = function(player, s, w)
	local cityByName = {}
	for i, c in ipairs(Data.Cities) do
		cityByName[c.name] = i
	end
	local fresh = newState()
	fresh.cash = tonumber(w.cash) or Config.StartCash
	local skipped = 0
	local skipK = {}
	for _, site in ipairs(w.sites or {}) do
		local ci = type(site.c) == "number" and Data.Cities[site.c + 1] and site.c + 1 or cityByName[site.c]
		if ci and Economy.OpByKey[site.o] then
			-- plot size, registration, crew and lease decide output like on the web (effHa, crewF)
			local sz = Economy.LAND[site.sz] and site.sz or nil
			table.insert(fresh.biz, {
				id = fresh.nextId, op = site.o, city = ci, level = math.clamp(tonumber(site.l) or 1, 1, 10),
				size = sz, reg = sz and site.r or nil, lease = sz and site.ls or nil,
				nocrew = (sz and site.cr == false) or nil,
				zone = sz and (site.z or Economy.ZoneOf(Economy.OpByKey[site.o])) or nil,
			})
			fresh.nextId += 1
		else
			skipped += 1
			skipK["site " .. tostring(site.o)] = (skipK["site " .. tostring(site.o)] or 0) + 1
		end
	end
	-- Retail (shops, hotels, casinos...) and research, so imported cities earn like on the web.
	fresh.shops = {}
	for _, x in ipairs(w.shops or {}) do
		local ci = type(x.c) == "number" and Data.Cities[x.c + 1] and x.c + 1 or cityByName[x.c]
		local cbd = (w.cb or {})[x.k]
		if ci and cbd and Retail.ByKey[cbd.t] then
			-- custom brand: runs like its template with the web's size/style multipliers
			table.insert(fresh.shops, { id = fresh.nextId, k = cbd.t, city = ci, level = math.clamp(tonumber(x.l) or 1, 1, Retail.MAXLV), gm = tonumber(cbd.g) or 1, um = tonumber(cbd.u) or 1, brand = cbd.n })
			fresh.nextId += 1
		elseif ci and Retail.ByKey[x.k] then
			table.insert(fresh.shops, { id = fresh.nextId, k = x.k, city = ci, level = math.clamp(tonumber(x.l) or 1, 1, Retail.MAXLV) })
			fresh.nextId += 1
		else
			skipped += 1
			local kk = "shop " .. tostring(cbd and ("brand of " .. tostring(cbd.t)) or x.k) .. (ci and "" or (" in unknown city " .. tostring(x.c)))
			skipK[kk] = (skipK[kk] or 0) + 1
		end
	end
	fresh.ofMkt = math.clamp(tonumber(w.ofm) or 1, 1, 3)
	-- Interstellar ship bonuses (web ishE): {biz, ret, farm, mine, fac} fractions
	if type(w.ish) == "table" then
		fresh.ish = {}
		for _, k in ipairs({ "biz", "ret", "farm", "mine", "fac" }) do
			fresh.ish[k] = tonumber(w.ish[k]) or 0
		end
	end
	fresh.tech = {}
	for _, k in ipairs(w.tech or {}) do
		fresh.tech[k] = true
	end
	-- Mars base and Moon colonies from the web save.
	if type(w.mb) == "table" then
		local b = {}
		for _, x in ipairs(w.mb.b or {}) do
			if Mars.K[x.k] then
				table.insert(b, { k = x.k, lv = math.clamp(tonumber(x.lv) or 1, 1, Mars.UP.max) })
			end
		end
		fresh.mb = { b = b, tf = tonumber(w.mb.tf) or 0, earned = tonumber(w.mb.earned) or 0, crew = w.mb.crew and { at = os.time() } or nil }
	end
	if type(w.col) == "table" and #w.col > 0 then
		local now, list = os.time(), {}
		for _, x in ipairs(w.col) do
			if tonumber(x.s) then
				table.insert(list, { s = tonumber(x.s), c = x.c, lv = math.max(1, tonumber(x.lv) or 1), sup = Colony.C.sup0, supAt = now, ore = 0, gar = { armored = 0, drones = 0 }, up = { dome = 0, driver = 0, lab = 0, turret = 0 }, tour = 0, crewTo = 0 })
			end
		end
		fresh.col = { ms = {}, list = list, seq = 0, tourists = 0 }
	end
	if type(w.gop) == "table" or type(w.roy) == "table" then
		local op, roy = {}, {}
		for _, v in ipairs(w.gop or {}) do
			if tonumber(v) then
				table.insert(op, tonumber(v))
			end
		end
		for _, v in ipairs(w.roy or {}) do
			if tonumber(v) then
				table.insert(roy, tonumber(v))
			end
		end
		fresh.gal = { op = op, roy = roy, t = os.time() }
	end
	local home = fresh.biz[1] and fresh.biz[1].city or 1
	fresh.inv = { [tostring(home)] = {} }
	for good, n in pairs(w.stock or {}) do
		if Data.Goods[good] and tonumber(n) then
			fresh.inv[tostring(home)][good] = tonumber(n)
		end
	end
	for k in pairs(s) do
		s[k] = nil
	end
	for k, v in pairs(fresh) do
		s[k] = v
	end
	task.spawn(save, player)
	local det = {}
	for k, n in pairs(skipK) do
		table.insert(det, k .. " ×" .. n)
	end
	table.sort(det)
	if #det > 0 then
		logLine(s, "Import skipped: " .. table.concat(det, ", "))
	end
	return true, ("Imported %d businesses and %d shops%s"):format(#s.biz, #s.shops, skipped > 0 and (" (" .. skipped .. " not on Roblox yet: " .. table.concat(det, ", ") .. ")") or "")
end

Action.OnServerInvoke = function(player, kind, ...)
	local s = states[player]
	local h = handlers[kind]
	if not (s and h) then
		return false, "Not ready"
	end
	-- NaN and infinite numbers survive Remote transport and slip past `<` checks (NaN < 1 is false): refuse them for every action
	local function bad(v, d)
		if type(v) == "number" then
			return v ~= v or v == math.huge or v == -math.huge
		elseif type(v) == "table" and d < 3 then
			for _, x in pairs(v) do
				if bad(x, d + 1) then
					return true
				end
			end
		end
		return false
	end
	for i = 1, select("#", ...) do
		if bad((select(i, ...)), 0) then
			return false, "Bad number"
		end
	end
	local ok, success, msg = pcall(h, player, s, ...)
	if not ok then
		warn("Meridia action error:", success)
		return false, "Something went wrong"
	end
	push(player)
	return success, msg
end

-- Players -----------------------------------------------------------------------
Players.PlayerAdded:Connect(function(player)
	NYSE.ls[player.UserId] = nil -- LostCheck note from an earlier visit never carries over
	if Config.ComingSoon then
		local isDev = Economy.IsDev(player)
		for _, n in ipairs(Config.DevUsernames or {}) do
			if string.lower(n) == string.lower(player.Name) then
				isDev = true
			end
		end
		if not isDev then
			player:SetAttribute("Gate", "soon")
			task.delay(60, function()
				if player.Parent then
					player:Kick("Meridia Tycoon is coming soon. Thanks for stopping by!")
				end
			end)
			return
		end
	end
	player:SetAttribute("Gate", "ok")
	local ls = Instance.new("Folder")
	ls.Name = "leaderstats"
	local cash = Instance.new("IntValue")
	cash.Name = "Cash"
	cash.Parent = ls
	local nw = Instance.new("IntValue")
	nw.Name = "Net worth"
	nw.Parent = ls
	ls.Parent = player
	do
		-- Offline catch-up (Shared/Offline.lua, web catchUp/accrue/saleTick, OFFCAP 30 days): once per join, the window starts at
		-- the later of the save's stamp and a per-player ledger moved forward by one atomic UpdateAsync, so a stale or duplicate
		-- save never pays the same hours twice; no ledger (DataStore off or error) = no catch-up.
		if not SL.Acquire(player.UserId) then
			player:Kick("Your save is open on another server. Wait a minute and rejoin.")
			return
		elseif not player.Parent then
			SL.Release(player.UserId)
			return
		end
		local s, O, now = load(player), require(Shared:WaitForChild("Offline")), os.time()
		local prev, okL = nil, false
		if store then
			okL = pcall(function()
				DataStoreService:GetDataStore("meridia_off_v1"):UpdateAsync("o" .. player.UserId, function(old)
					prev = old
					return O.Led(old, now)
				end)
			end)
		end
		if not player.Parent then
			return
		end
		local d, capped = 0, false
		if okL then
			d, capped = O.Span(s, now, prev)
		end
		if d > 0 then
			-- a copy of the save before the run: if the catch-up errors part way, the player gets this back (no pay, stamp moved on)
			local function copy(v)
				if type(v) ~= "table" then
					return v
				end
				local o = {}
				for k, x in pairs(v) do
					o[copy(k)] = copy(x)
				end
				return o
			end
			local before = copy(s)
			local okR, r = pcall(O.Run, s, d, {
				inc = function(x)
					return Life.Income(x) - Economy.LandRent(x) + RealEstate.Income(x)
				end,
				shops = function(x, h)
					Retail.Step(x, h)
					Companies.Acc(x, h)
				end,
				bal = function(x)
					local b = 0
					for _, co in ipairs(Companies.State(x).l) do
						b += co.bal or 0
					end
					return b
				end,
				space = Space.Acc,
				upk = HQ.TotalUpkeep,
				tax = function(x, h)
					local reg, un = HQ.Taxable(x, true)
					local t = HQ.State(x).tax
					t.reg += reg * h
					t.unreg += un * h
				end,
				hour = Bank.Hour,
				yield = task.wait, -- every O.YIELD simulated hours
			})
			if okR then
				local okC, err = pcall(function()
					Bank.CardCover(s)
					local line = O.Line(d, r, capped)
					if line then
						logLine(s, line)
					end
				end)
				if not okC then
					warn("Meridia: offline catch-up summary failed for", player.Name, err)
				end
			else
				warn("Meridia: offline catch-up failed for", player.Name, "- no pay for the time away:", r)
				s = before
			end
		end
		s.offT = now
		if not player.Parent then
			-- left during the catch-up (it yields): PlayerRemoving found no state, so save this one here and drop it
			states[player] = s
			save(player)
			states[player] = nil
			SL.Release(player.UserId)
			return
		end
		states[player] = s
	end
	push(player)
end)

-- Leaderboard (Shared/Online.lua): net worth in an OrderedDataStore, top 25 mirrored to ReplicatedStorage.LB
task.spawn(function()
	local ok, ods = pcall(function()
		return DataStoreService:GetOrderedDataStore("meridia_networth_v1")
	end)
	if not ok or not ods then
		return
	end
	local names = {}
	while true do
		task.wait(25)
		for player, s in pairs(states) do
			pcall(function()
				ods:SetAsync(tostring(player.UserId), math.max(0, math.floor(netWorth(s) / 1000)))
			end)
		end
		local ok2, pages = pcall(function()
			return ods:GetSortedAsync(false, 25)
		end)
		if ok2 and pages then
			local out = {}
			for _, e in ipairs(pages:GetCurrentPage()) do
				local uid = tonumber(e.key)
				if uid then
					if not names[uid] then
						local okn, nm = pcall(function()
							return Players:GetNameFromUserIdAsync(uid)
						end)
						names[uid] = okn and nm or ("Player " .. e.key)
					end
					table.insert(out, { n = names[uid], v = e.value * 1000, u = uid })
				end
			end
			RS:SetAttribute("LB", HttpService:JSONEncode(out))
		end
		task.wait(155)
	end
end)

-- Player business auctions (Shared/PAuction.lua): listings in a MemoryStore sorted map shared by every server (UpdateAsync makes bids
-- atomic), each seller's payout queue in a DataStore. The open list is mirrored to ReplicatedStorage.PAUC (JSON), availability to PAucOk.
-- Studio without API services: every call is pcall'd and the app says auctions are unavailable here.
local PA = { ok = false, R = require(Shared:WaitForChild("PAuction")), qAt = {} }
do
	local okM, map = pcall(function()
		return game:GetService("MemoryStoreService"):GetSortedMap("meridia_pauc_v1")
	end)
	local okD, qs = pcall(function()
		return DataStoreService:GetDataStore("meridia_pauc_v1")
	end)
	PA.map, PA.qs = okM and map or nil, okD and qs or nil
	local function noCache()
		local ok, o = pcall(function()
			local x = Instance.new("DataStoreGetOptions")
			x.UseCache = false
			return x
		end)
		return ok and o or nil
	end
	PA.st = {
		get = function(id)
			return pcall(function()
				return (PA.map:GetAsync(id))
			end)
		end,
		update = function(id, fn)
			return pcall(function()
				return PA.map:UpdateAsync(id, function(old)
					local v = fn(old)
					if v == nil then
						return nil
					end
					-- sort key: the end time while open, 0 once settled, so the open list can skip ended and dead listings
					return v, (v.st == "open" and tonumber(v.e)) or 0
				end, PA.R.RTTL) -- every write lives 45 days (MemoryStore maximum): a sold/back result outlives both claims
			end)
		end,
		remove = function(id)
			return (pcall(function()
				PA.map:RemoveAsync(id)
			end))
		end,
		qget = function(uid)
			return pcall(function()
				local o = noCache()
				if o then
					return (PA.qs:GetAsync("q" .. uid, o))
				end
				return (PA.qs:GetAsync("q" .. uid))
			end)
		end,
		qupdate = function(uid, fn)
			return (pcall(function()
				PA.qs:UpdateAsync("q" .. uid, function(old)
					return fn(old)
				end)
			end))
		end,
	}
	PA.ctx = function(player, s)
		return {
			uid = player.UserId,
			name = string.sub(player.Name, 1, 20),
			dev = Economy.IsDev(player),
			now = os.time(),
			-- true only if written (player still here, s theirs, save lock held)
			save = function()
				if not store or states[player] ~= s or not SL.Held(player.UserId) then
					return false
				end
				local ok, err = pcall(function()
					store:SetAsync("u" .. player.UserId, s)
				end)
				if not ok then
					warn("Meridia: auction save failed for", player.Name, err)
				end
				return ok
			end,
			value = function(x)
				local b, c = Retail.ByKey[x.k], Data.Cities[x.city]
				return (b and c) and Retail.Value(b, c, x.level or 1) * (x.cm or 1) or 0
			end,
			block = function(k, ci)
				local b, c = Retail.ByKey[k], Data.Cities[ci]
				if not (b and c) then
					return "That business isn't on Roblox"
				end
				return Retail.Block(b, c, ci, s)
			end,
			unh = function(ci)
				return require(Shared:WaitForChild("Civil")).Unh(s, ci)
			end,
			bizName = function(k)
				return Retail.ByKey[k] and Retail.ByKey[k].name or tostring(k)
			end,
			cityName = function(ci)
				return Data.Cities[ci] and Data.Cities[ci].name or "?"
			end,
		}
	end
	function handlers.pauc(player, s, a, x, y)
		if not (PA.ok and PA.map and PA.qs) then
			return false, PA.R.DOWN
		end
		local ctx, ok, msg = PA.ctx(player, s), false, "Unknown action"
		if a == "list" then
			ok, msg = PA.R.List(s, ctx, PA.st, x, y)
		elseif a == "bid" then
			ok, msg = PA.R.Bid(s, ctx, PA.st, x, y)
		elseif a == "cancel" then
			ok, msg = PA.R.Cancel(s, ctx, PA.st, x)
		elseif a == "collect" then
			ok, msg = PA.R.Collect(s, ctx, PA.st, x)
		end
		return ok, msg
	end
	-- availability probe (3 tries), then the open list and each player's sweep every 30 s
	task.spawn(function()
		local okP = false
		for try = 1, 3 do
			okP = (PA.map and PA.qs and pcall(function()
				PA.map:GetRangeAsync(Enum.SortDirection.Ascending, 1)
			end)) and true or false
			if okP or not (PA.map and PA.qs) then
				break
			end
			task.wait(5 * try)
		end
		PA.ok = okP
		RS:SetAttribute("PAucOk", PA.ok)
		if not PA.ok then
			warn("Meridia: business auctions unavailable (MemoryStore/DataStore not reachable; turn on Studio API access to test)")
			return
		end
		local last, sweepAt, qAt, bound = -30, 0, PA.qAt, true
		while true do
			task.wait(5)
			local t = os.clock()
			if t - last >= 30 then
				last = t
				-- listings still running, by sort key (end time); without sort-key bounds, the first 100 by key
				local okR, items = false, nil
				if bound then
					okR, items = pcall(function()
						return PA.map:GetRangeAsync(Enum.SortDirection.Ascending, 100, { sortKey = os.time() })
					end)
					if okR then
						PA.noBound = 0 -- only consecutive failures count
					end
				end
				if not okR then
					okR, items = pcall(function()
						return PA.map:GetRangeAsync(Enum.SortDirection.Ascending, 100)
					end)
					-- the bounded call failed but the plain one works: after 3 such refreshes stop asking for bounds
					if okR and bound then
						PA.noBound = (PA.noBound or 0) + 1
						bound = PA.noBound < 3
					end
				end
				if okR then
					local out = {}
					for i, l in ipairs(PA.R.Browse(items, os.time())) do
						if i > 60 then
							break
						end
						table.insert(out, { id = l.id, uid = l.uid, name = l.name, c = l.c, k = l.k, lv = l.lv, min = l.min, hi = l.hi, hb = l.hb, hn = l.hn, e = l.e, st = l.st })
					end
					RS:SetAttribute("PAUC", HttpService:JSONEncode(out))
				end
			end
			if t - sweepAt >= 30 then
				sweepAt = t
				for player, s in pairs(states) do
					task.spawn(function()
						local uid = player.UserId
						-- the payout queue is read every 30 s while I have listings, otherwise every 5 min
						local q = not qAt[uid] or t - qAt[uid] >= 300
						if q then
							qAt[uid] = t
						end
						local okS, log = pcall(PA.R.Sweep, s, PA.ctx(player, s), PA.st, { queue = q })
						if not okS then
							warn("Meridia: auction sweep failed for", player.Name, log)
							return
						end
						if #log > 0 and states[player] == s then
							for _, line in ipairs(log) do
								logLine(s, line)
								notice(player, line)
							end
							push(player)
						end
					end)
				end
			end
		end
	end)
end

local civLeave -- (player, s): writes the player's queued shared fallout / rebuild-job ops; set by the shared fallout loop below
Players.PlayerRemoving:Connect(function(player)
	local s0 = states[player]
	if civLeave and s0 then
		pcall(civLeave, player, s0)
	end
	save(player)
	SL.Release(player.UserId)
	states[player] = nil
	NYSE.ls[player.UserId] = nil -- LostCheck note: a rejoin starts over
	PA.qAt[player.UserId] = nil
	PA.R.Forget(player.UserId)
end)

game:BindToClose(function()
	for _, p in ipairs(Players:GetPlayers()) do
		save(p)
	end
	SL.ReleaseAll()
end)
game:BindToClose(function()
	MKT.sm:Release(os.time()) -- the market runner frees the lease
end)

-- Production days -------------------------------------------------------------------
task.spawn(function()
	local sinceSave = 0
	workspace:SetAttribute("DayStart", workspace:GetServerTimeNow())
	while true do
		task.wait(Config.DaySeconds)
		workspace:SetAttribute("DayStart", workspace:GetServerTimeNow())
		sinceSave += 1
		for player, s in pairs(states) do
			local upkeep, earned = 0, 0
			for _, b in ipairs(s.biz) do
				local opd = Economy.OpByKey[b.op]
				local _, up = Economy.RunDay(b, Fleet.Inv(s, b.city), HQ.Mult(s, b.city) * Economy.SiteMult(b, s) * WX.Mult(s, b.city, nil) * Gov.Mult(s, Data.Cities[b.city], nil) * Gov.SiteLaw(s, Data.Cities[b.city]) * (opd and Research.Out(s, opd) or 1), Fleet.Room(s, b.city), s, Economy.IsDev(player))
				up *= (opd and Research.Up(s, opd) or 1) * More.mods.baz.UpMult(s)
				upkeep += up * ((s.bonus or {})[tostring(b.city)] and 1.25 or 1)
			end
			-- auto-sell is per city depot and needs an HQ in that country; 3% handling cut (web S.auto)
			for ci, gs in pairs(s.auto or {}) do
				local c = Data.Cities[tonumber(ci)]
				local inv = s.inv[ci]
				if c and inv and HQ.Has(s, c) then
					for good in pairs(gs) do
						local n = inv[good] or 0
						if n > 0 then
							local before = s.cash
							sellGood(s, good, n, tonumber(ci))
							local got = s.cash - before
							s.cash -= got * 0.03
							earned += got * 0.97
						end
					end
				end
			end
			upkeep += WX.Upk(s)
			s.cash -= upkeep
			do
				local lcLog = {}
				LC.Day(s, lcLog)
				WX.Day(s, lcLog)
				for _, line in ipairs(lcLog) do
					logLine(s, line)
					notice(player, line)
				end
			end
			s.rp = (s.rp or 0) + Research.Rate(s, Economy.EffHa, function(b)
				return Economy.CrewF(b, s)
			end) + Office.BaseRP(s) / 24
			s.days = (s.days or 0) + 1
			push(player)
			if #s.biz > 0 then
				notice(player, ("Day %d: upkeep -$%d%s"):format(s.days, upkeep, earned > 0 and (", auto-sold +$" .. math.floor(earned)) or ""))
			end
			if sinceSave >= 3 then
				task.spawn(save, player)
			end
		end
		if sinceSave >= 3 then
			sinceSave = 0
		end
	end
end)

-- Globe --------------------------------------------------------------------------------
local function latLonToVector(lat, lon, r)
	local la, lo = math.rad(lat), math.rad(lon)
	-- x towards lon 0, y up, z towards lon -90 so the map reads correctly from the front
	return Vector3.new(r * math.cos(la) * math.sin(lo), r * math.sin(la), r * math.cos(la) * math.cos(lo))
end

local function buildGlobe()
	local R = Config.GlobeRadius
	local C = Config.GlobeCenter
	local terrain = workspace.Terrain
	-- Smooth terrain is far rounder than a Ball part: an ocean ball with
	-- continents painted on from the web game's Earth map (WorldMap).
	-- Dark night-side planet like the web game's globe: navy ocean, dark land,
	-- glowing cities, a soft atmosphere and a starry sky.
	terrain:SetMaterialColor(Enum.Material.Asphalt, Color3.fromRGB(14, 22, 30))
	terrain:SetMaterialColor(Enum.Material.Slate, Color3.fromRGB(34, 44, 44))
	terrain:SetMaterialColor(Enum.Material.Ground, Color3.fromRGB(40, 48, 46))
	terrain:SetMaterialColor(Enum.Material.Snow, Color3.fromRGB(70, 82, 86))
	terrain:FillBall(C, R - 6, Enum.Material.Asphalt)

	local Lighting = game:GetService("Lighting")
	Lighting.ClockTime = 0
	Lighting.Brightness = 1
	Lighting.Ambient = Color3.fromRGB(128, 128, 128)
	Lighting.OutdoorAmbient = Color3.fromRGB(128, 128, 128)
	Lighting.EnvironmentDiffuseScale = 0
	Lighting.EnvironmentSpecularScale = 0
	Lighting.GlobalShadows = false
	Lighting.FogEnd = 1e6
	for _, o in ipairs(Lighting:GetChildren()) do
		if o:IsA("Atmosphere") or o:IsA("Clouds") then
			o:Destroy()
		end
	end
	local sky = Lighting:FindFirstChildOfClass("Sky") or Instance.new("Sky", Lighting)
	sky.StarCount = 5000
	sky.CelestialBodiesShown = false
	local bloom = Lighting:FindFirstChildOfClass("BloomEffect") or Instance.new("BloomEffect", Lighting)
	bloom.Intensity = 1.2
	bloom.Size = 36
	bloom.Threshold = 0.9

	local folder = Instance.new("Folder")
	folder.Name = "Planet"
	local cities = Instance.new("Folder")
	cities.Name = "Cities"
	cities.Parent = folder
	local scale = R / 60
	for i, c in ipairs(Data.Cities) do
		local p = Instance.new("Part")
		p.Name = tostring(i)
		p.Shape = Enum.PartType.Ball
		p.Size = Vector3.one * (0.5 + c.size * 0.18) * scale
		p.Position = C + latLonToVector(c.lat, c.lon, R + 1.2)
		p.Anchored = true
		p.CanCollide = false
		p.CastShadow = false
		p.Material = Enum.Material.Neon
		p.Color = Color3.fromRGB(255, 236, 190)
		p:SetAttribute("CityIndex", i)
		p:SetAttribute("CityName", c.name)
		p.Parent = cities
	end
	local halo = Instance.new("Part")
	halo.Name = "Atmosphere"
	halo.Shape = Enum.PartType.Ball
	halo.Size = Vector3.one * (R * 2 + R * 0.08)
	halo.Position = C
	halo.Anchored = true
	halo.CanCollide = false
	halo.CanQuery = false
	halo.CastShadow = false
	-- Soft blue atmosphere glow around the planet, like the web globe's rim.
	halo.Material = Enum.Material.Neon
	halo.Color = Color3.fromRGB(70, 130, 160)
	halo.Transparency = 0.94
	local hm = Instance.new("SpecialMesh")
	hm.MeshType = Enum.MeshType.Sphere
	hm.Parent = halo
	halo.Parent = folder
	folder.Parent = workspace
	-- The smooth textured globe with country borders is built on each client
	-- (EditableMesh); this terrain ball is only the fallback if that fails.
end
buildGlobe()

-- A floor to stand on in front of the planet.
if not workspace:FindFirstChild("Baseplate") then
	local base = Instance.new("Part")
	base.Name = "Baseplate"
	base.Size = Vector3.new(400, 2, 400)
	base.Position = Vector3.new(0, -1, 0)
	base.Anchored = true
	base.Material = Enum.Material.Concrete
	base.Color = Color3.fromRGB(70, 74, 82)
	base.Parent = workspace
end

-- Market ticks every 10 s: MKT.sm:Run steps the prices on the lease holder only and syncs the shared record (Shared/SharedMarket.lua).
-- The dev crash (MKT.cf) stays per server: it only scales the shown / traded price here.
task.spawn(function()
	mktCandles(MKT.sm:Tick(os.time())) -- first read: follow, take the market, or fall back to a local one
	while true do
		task.wait(10)
		local now = os.time()
		local news, all = MKT.sm:Run(now, More.mods.baz.WevStk)
		MarketFolder:SetAttribute("Rally", Market.RplOn(MKT, now) and MKT.xb2.t0 or 0)
		mktCandles(all)
		do -- stock index for the banks' margin desks
			local t, n = 0, 0
			for _, a in ipairs(Market.ASSETS) do
				if a.t == "s" and MKT.px[a.s] then
					t += MKT.px[a.s] / a.p0
					n += 1
				end
			end
			OB.IX = n > 0 and t / n * 1000 or 1000
		end
		-- dev market crash (web mktCrashF, MKTC): prices dip to 14% and recover over 10 minutes
		local cf = 1
		if MKT.crash then
			local t = (os.clock() - MKT.crash) / 600
			if t >= 1 then
				MKT.crash = nil
			elseif t > 0 then
				local function ease(x)
					return x * x * (3 - 2 * x)
				end
				cf = 1 - (1 - 0.14) * (t < 0.1 and ease(t * 10) or t < 0.5 and 1 or ease((1 - t) / 0.5))
			end
		end
		MKT.cf = cf
		for _, a in ipairs(Market.ASSETS) do
			local v = MarketFolder:FindFirstChild(a.s)
			if v then
				v.Value = MKT.px[a.s] * cf
				local h = MKT.hist[a.s] or {}
				local parts = {}
				for i = math.max(1, #h - 29), #h do
					table.insert(parts, ("%.4g"):format(h[i]))
				end
				v:SetAttribute("Hist", table.concat(parts, ","))
			end
		end
		for _, line in ipairs(news) do
			for _, s in pairs(states) do
				logLine(s, line)
			end
		end
	end
end)

-- RPL rally start (web xrpBoomGo / mkwBoom / mkwAdopt): Army.Wmd calls this when any government fires a WMD. A running rally is not
-- restarted. The start time goes to the other servers on MessagingService "meridia_rpl" so they run the same rally (adopted only while
-- it still runs and none is running there); only the market runner (MKT.sm) moves the price, the others copy it.
do
	local MS = game:GetService("MessagingService")
	local function start(by, t0, remote)
		local now = os.time()
		if not Market.RplGo(MKT, now, t0) then
			return
		end
		MarketFolder:SetAttribute("Rally", MKT.xb2.t0)
		local line = ("Markets: RPL spikes as %s uses weapons of mass destruction"):format(type(by) == "string" and by ~= "" and by:sub(1, 40) or "a government")
		for _, st in pairs(states) do
			logLine(st, line)
		end
		if not remote then
			task.spawn(function()
				pcall(function()
					MS:PublishAsync("meridia_rpl", { t0 = MKT.xb2.t0, by = type(by) == "string" and by:sub(1, 40) or nil })
				end)
			end)
		end
	end
	Army.OnWmd = function(by)
		start(by, nil, false)
	end
	task.spawn(function()
		pcall(function()
			MS:SubscribeAsync("meridia_rpl", function(m)
				local d = type(m) == "table" and m.Data
				if type(d) == "table" and type(d.t0) == "number" then
					start(d.by, d.t0, true)
				end
			end)
		end)
	end)
end

-- Money transfers across servers (Shared/Online.lua; web xfSend / xfClaim with XF_MIN, XF_CAP, XF_DEV_CAP): each recipient has an inbox
-- in DataStore "meridia_xfer_v1" (key "x<UserId>", UpdateAsync, idempotent by transfer id). The sender's save is written first (the send
-- stops and is undone if it fails); unsent entries stay in the sender's save and are retried every minute. The recipient's server sweeps
-- the inbox when they join, every minute and on a MessagingService ping ("meridia_xf"); a recipient in this server is swept at once.
-- Without the DataStore API (Studio without API access, XF.ds nil) Send Money falls back to the old same-server direct transfer
-- (Online.Act). With the API, sends are refused while the availability probe is pending or failed ("The bank is unavailable").
-- Join window: a player's first Online.JOIN (20) s are not swept and can't send (old guard for a server hop; SaveLock now covers it).
local joinSyncing -- (player) -> true in the join window; the player goods exchange below uses it too
do
	local XO = require(Shared:WaitForChild("Online"))
	local XF = { ok = false, joinT = {} }
	pcall(function()
		XF.ds = DataStoreService:GetDataStore("meridia_xfer_v1")
	end)
	-- join time per UserId (os.clock), for the join window
	Players.PlayerAdded:Connect(function(player)
		XF.joinT[player.UserId] = os.clock()
	end)
	for _, p in ipairs(Players:GetPlayers()) do
		XF.joinT[p.UserId] = XF.joinT[p.UserId] or os.clock()
	end
	Players.PlayerRemoving:Connect(function(player)
		XF.joinT[player.UserId] = nil
	end)
	local function syncing(player)
		local t0 = XF.joinT[player.UserId]
		return t0 ~= nil and os.clock() - t0 < XO.JOIN
	end
	joinSyncing = syncing
	XF.st = {
		qget = function(uid)
			return pcall(function()
				local o = Instance.new("DataStoreGetOptions")
				o.UseCache = false
				return (XF.ds:GetAsync("x" .. uid, o))
			end)
		end,
		qupdate = function(uid, fn)
			return (pcall(function()
				XF.ds:UpdateAsync("x" .. uid, function(old)
					return fn(old)
				end)
			end))
		end,
	}
	XF.ctx = function(player, s)
		return {
			uid = player.UserId,
			name = string.sub(player.Name, 1, 20),
			dev = Economy.IsDev(player),
			now = os.time(),
			syncing = syncing(player),
			id = function()
				return player.UserId .. "-" .. HttpService:GenerateGUID(false)
			end,
			devUid = function(uid)
				return Economy.IsDev({ UserId = uid })
			end,
			devPending = Economy.DevPending,
			-- true only if written (player still here, s theirs, save lock held)
			save = function()
				if not store or states[player] ~= s or not SL.Held(player.UserId) then
					return false
				end
				local ok, err = pcall(function()
					store:SetAsync("u" .. player.UserId, s)
				end)
				if not ok then
					warn("Meridia: transfer save failed for", player.Name, err)
				end
				return ok
			end,
		}
	end
	local function report(player, s, log)
		if #log > 0 and states[player] == s then
			for _, line in ipairs(log) do
				logLine(s, line)
				notice(player, line)
			end
			push(player)
		end
	end
	-- retry my unsent transfers, then claim my inbox
	local function sweep(player)
		local s = states[player]
		if not (XF.ok and s and store) or syncing(player) then
			return -- the 60 s timer or the join sweep picks it up after the join window
		end
		local okF, l1 = pcall(XO.Flush, s, XF.ctx(player, s), XF.st)
		if okF then
			report(player, s, l1)
		else
			warn("Meridia: transfer flush failed for", player.Name, l1)
		end
		local okS, l2 = pcall(XO.Sweep, s, XF.ctx(player, s), XF.st)
		if okS then
			report(player, s, l2)
		else
			warn("Meridia: transfer sweep failed for", player.Name, l2)
		end
	end
	-- the dev grant block below sweeps a recipient in this server at once (kept on Economy: no new top-level local)
	Economy.XfSweep = sweep
	local function ping(uid)
		pcall(function()
			game:GetService("MessagingService"):PublishAsync("meridia_xf", uid)
		end)
	end
	local function nameOf(uid)
		local p = Players:GetPlayerByUserId(uid)
		if p then
			return p.Name
		end
		local ok, nm = pcall(function()
			return Players:GetNameFromUserIdAsync(uid)
		end)
		return ok and nm or nil
	end
	function handlers.xfer(player, s, a, x, y, z)
		if a ~= "send" then
			return false, "Unknown action"
		end
		local to
		if type(x) == "number" then
			to = math.floor(x)
		elseif type(x) == "string" then
			local nm = x:gsub("^%s*@?", ""):gsub("%s+$", "")
			if not nm:match("^[%w_]+$") or #nm < 3 or #nm > 20 then
				return false, "Type a Roblox username"
			end
			local ok, id = pcall(function()
				return Players:GetUserIdFromNameAsync(nm)
			end)
			if not (ok and tonumber(id)) then
				return false, "No Roblox player called " .. nm
			end
			to = tonumber(id)
		else
			return false, "Pick who to send to"
		end
		if to == player.UserId then
			return false, "That is you"
		end
		if XF.ds and not (XF.ok and store) then
			-- DataStore API present but the probe is pending or failed: never fall back to the unsaved direct path
			return false, "The bank is unavailable, try again shortly"
		end
		if not XF.ds then
			-- no DataStore API here (Studio without API access): same-server direct transfer only, nothing saved
			return More.Act(s, { direct = true, dev = Economy.IsDev(player), now = os.time(), player = player, peer = function(uid)
				for p, st in pairs(states) do
					if p.UserId == uid then
						return st, p.Name
					end
				end
				return nil
			end }, "online", "send", to, y)
		end
		if syncing(player) then
			return false, XO.SYNC
		end
		local tn = nameOf(to)
		if not tn then
			return false, "Couldn't find that player. Try again"
		end
		local ok, msg, r = XO.Send(s, XF.ctx(player, s), XF.st, to, tn, y, type(z) == "string" and z or "")
		if ok and r == "ok" then
			-- fast path: recipient here is credited now; elsewhere their server is pinged (and sweeps every minute anyway)
			local p = Players:GetPlayerByUserId(to)
			if p and states[p] then
				task.spawn(sweep, p)
			else
				task.spawn(ping, to)
			end
		end
		return ok, msg
	end
	task.spawn(function()
		-- availability probe, then sweeps: on join, on a ping, and every 60 s
		if not XF.ds then
			warn("Meridia: no DataStore API; Send Money works inside this server only")
			return
		end
		local try = 0
		while not XF.ok do
			XF.ok = XF.st.qget(0) and true or false
			if not XF.ok then
				try += 1
				if try == 3 then
					warn("Meridia: transfer bank not reachable (DataStore); Send Money is refused until it is, retrying every minute")
				end
				task.wait(try < 3 and 5 * try or 60)
			end
		end
		pcall(function()
			game:GetService("MessagingService"):SubscribeAsync("meridia_xf", function(m)
				local p = Players:GetPlayerByUserId(tonumber(m and m.Data) or 0)
				if p then
					task.spawn(sweep, p)
				end
			end)
		end)
		-- first sweep once the save is loaded and the join window is over (see the comment above this block)
		local function onJoin(player)
			for _ = 1, 30 do
				if states[player] or not player.Parent then
					break
				end
				task.wait(1)
			end
			local t0 = XF.joinT[player.UserId]
			if t0 then
				task.wait(math.max(0, XO.JOIN - (os.clock() - t0)) + 0.1)
			end
			if player.Parent then
				sweep(player)
			end
		end
		Players.PlayerAdded:Connect(onJoin)
		for _, p in ipairs(Players:GetPlayers()) do
			task.spawn(onJoin, p)
		end
		while true do
			task.wait(60)
			for player in pairs(states) do
				task.spawn(sweep, player)
			end
		end
	end)
end

-- Player markets (Shared/PMarket.lua): goods (web gxList / gxBuy / gxCancel / gxClaim, Firestore gdask / gdsale), ore (oxList /
-- oxBuy / oxCancel / oxClaim, oreask / oresale) and fuel (foEnsure / foOrder, fuelsell / fuelord). Lots live in the MemoryStore
-- sorted map "meridia_pmkt_v1" keyed "<kind>:<TMAX - listed at>-<uid>-<GUID>" (kind gd, ore or fu; key order = newest first), so
-- UpdateAsync makes a buy atomic (no double sale); seller payouts go to a per-seller inbox in DataStore "meridia_pmkt_v1" (key
-- "p<UserId>", same format and Deliver as Send Money). Each kind's board (PM.KB: gd newest 200 in at most 5 range reads of 100
-- every 60 s; ore newest 80 / fuel newest 30 in one read of 100 every 120 s; see PM.KB for the request-unit budget) is mirrored to
-- ReplicatedStorage.PMKT / PMKT_ore / PMKT_fu (JSON), or sooner after an action on that kind (never more than once per PM.KB.soon
-- s per kind); no board reads while
-- the server has no players; availability to PMktOk. Every player with lots, purchases or payouts is swept every
-- 30 s (their inbox every 5 min otherwise). Like Send Money, nothing runs in a player's first Online.JOIN seconds (joinSyncing).
-- Studio without API services: every call is pcall'd and the app says the market is unavailable here.
do
	local PM = More.mods.pmkt
	local PX = { ok = false, qAt = {}, dirty = {}, at = {} }
	pcall(function()
		PX.map = game:GetService("MemoryStoreService"):GetSortedMap("meridia_pmkt_v1")
	end)
	pcall(function()
		PX.ds = DataStoreService:GetDataStore("meridia_pmkt_v1")
	end)
	PX.st = {
		get = function(k)
			return pcall(function()
				return (PX.map:GetAsync(k))
			end)
		end,
		update = function(k, fn)
			return pcall(function()
				return (PX.map:UpdateAsync(k, function(old)
					return fn(old)
				end, PM.TTL))
			end)
		end,
		remove = function(k)
			return (pcall(function()
				PX.map:RemoveAsync(k)
			end))
		end,
		qget = function(uid)
			return pcall(function()
				local o = Instance.new("DataStoreGetOptions")
				o.UseCache = false
				return (PX.ds:GetAsync("p" .. uid, o))
			end)
		end,
		qupdate = function(uid, fn)
			return (pcall(function()
				PX.ds:UpdateAsync("p" .. uid, function(old)
					return fn(old)
				end)
			end))
		end,
	}
	PX.ctx = function(player, s)
		local function city(c)
			return Data.Cities[tonumber(c)]
		end
		local function wh(c, g, q)
			Fleet.EnsureWh(s, c)
			local inv = Fleet.Inv(s, c)
			inv[g] = (inv[g] or 0) + q
		end
		-- web rigTick, with its log: tanker arrivals in this tick are told like in the hourly tick
		local function rigTick()
			local lg = {}
			Rigs.Tick(s, lg, os.time())
			for _, line in ipairs(lg) do
				logLine(s, line)
				notice(player, line)
			end
		end
		return {
			uid = player.UserId,
			name = string.sub(player.Name, 1, 20),
			now = os.time(),
			syncing = joinSyncing ~= nil and joinSyncing(player) or false,
			id = function()
				return player.UserId .. "-" .. HttpService:GenerateGUID(false)
			end,
			-- true only if written (player still here, s theirs, save lock held)
			save = function()
				if not store or states[player] ~= s or not SL.Held(player.UserId) then
					return false
				end
				local ok, err = pcall(function()
					store:SetAsync("u" .. player.UserId, s)
				end)
				if not ok then
					warn("Meridia: player market save failed for", player.Name, err)
				end
				return ok
			end,
			city = city,
			good = function(g)
				return Data.Goods[g]
			end,
			hasHQ = function(c)
				return HQ.Has(s, city(c))
			end,
			lcInv = function(c)
				local L = LC.Get(s, c)
				return L and L.inv or nil
			end,
			lcSub = function(c, g, q)
				LC.Sub(LC.Get(s, c), g, q)
			end,
			-- web pmBack: to the logistics center it came from, else the warehouse. Fuel goes back onto the rigs (web keeps it there
			-- until an order is filled): Rigs.Tick keeps room on them for my escrowed listing, so it fits. Only if that room is gone
			-- (no rigs left) is the rest sold at the rigs' market price (web rigSell), never written above a rig's room or lost
			back = function(c, g, q, src)
				if src == "rig" then
					rigTick() -- produce up to now with the escrow still reserved, then hand it back
					local left = q > 0 and Rigs.Back(s, q) or 0
					if left > 1e-9 then
						local v = math.floor(left * Rigs.Px("fuel") * Rigs.C.sell + 0.5)
						s.cash = (s.cash or 0) + v
						return ("rigs (%s fuel with no room on a rig sold for %s)"):format(PM.gq(left), PM.money(v))
					end
					return "rigs"
				end
				if not (city(c) and q > 0) then
					return "warehouse"
				end
				local L = LC.Get(s, c)
				if src == "lc" and L then
					L.inv[g] = (L.inv[g] or 0) + q
					return "logistics center"
				end
				wh(c, g, q)
				return "warehouse"
			end,
			hasWh = function(c)
				return Fleet.HasWh(s, c)
			end,
			room = function(c)
				return Fleet.Room(s, c)
			end,
			tpu = Fleet.Tpu,
			idle = function()
				return PM.Idle(s)
			end,
			capU = function(v, g)
				return Fleet.CapU(v, g, s)
			end,
			vname = function(v)
				local c = city(v.city)
				return ("%s #%s (%s)"):format(Fleet.ByKey[v.type] and Fleet.ByKey[v.type].name or "Vehicle", tostring(v.id), c and c.name or "?")
			end,
			-- web gxBuy: the vehicle drives to the lot's city with the goods (at least 2 min, no fuel); they arrive like any delivery
			fetch = function(v, c, g, q)
				local from = v.city
				local sec = 120
				pcall(function()
					sec = math.max(120, Fleet.LegSec(v, from, c, s) or 0)
				end)
				local now = os.time()
				v.from, v.dest, v.cargo, v.dep, v.arr, v.city = from, c, { g = g, q = q }, now, now + sec, nil
				return sec
			end,
			toWh = wh,
			hasTech = function(k)
				return Research.Has(s, k)
			end,
			-- web spPorts: a city where I run a spaceport
			port = function(c)
				for _, b in ipairs(s.biz or {}) do
					if b.op == "spaceport" and tonumber(b.city) == tonumber(c) then
						return true
					end
				end
				return false
			end,
			whInv = function(c)
				return Fleet.HasWh(s, c) and Fleet.Inv(s, c) or nil
			end,
			whSub = function(c, g, q)
				local inv = Fleet.Inv(s, c)
				inv[g] = math.max(0, (inv[g] or 0) - q)
			end,
			rigs = function()
				return #Rigs.List(s)
			end,
			-- web rigTick before reading the rigs' fuel
			rigFuel = function()
				rigTick()
				return Rigs.Fuel(s)
			end,
			rigTake = function(q)
				Rigs.Take(s, q)
			end,
			fuelPx = function()
				return Rigs.Px("fuel")
			end,
		}
	end
	local function refresh(kind)
		local cfg = PM.KB[kind]
		local lots = PM.Board(function(after)
			return pcall(function()
				return PX.map:GetRangeAsync(Enum.SortDirection.Ascending, cfg.page, { key = after or (kind .. ":") }, { key = kind .. ";" })
			end)
		end, function(a)
			return PM.Valid(kind, a, Data)
		end, cfg)
		if not lots then
			return
		end
		local out = {}
		for _, a in ipairs(lots) do
			table.insert(out, { id = a.id, uid = a.uid, name = a.name, c = tonumber(a.c), g = a.g, q = math.floor(a.q), px = a.px, at = a.at })
		end
		RS:SetAttribute(PM.Attr(kind), HttpService:JSONEncode(out))
	end
	local function report(player, s, log)
		if #log > 0 and states[player] == s then
			for _, line in ipairs(log) do
				logLine(s, line)
				notice(player, line)
			end
			push(player)
		end
	end
	function handlers.pmkt(player, s, a, x, y, z, w)
		if not (PX.ok and store) then
			return false, PM.DOWN
		end
		local ctx, ok, msg = PX.ctx(player, s), false, "Unknown action"
		local kind = PM.Kind(x)
		if a == "list" then
			kind = "gd"
			ok, msg = PM.List(s, ctx, PX.st, "gd", x, y, z, w)
		elseif a == "lore" then
			kind = "ore"
			ok, msg = PM.List(s, ctx, PX.st, "ore", x, y, z, w)
		elseif a == "lfu" then
			kind = "fu"
			ok, msg = PM.List(s, ctx, PX.st, "fu", x, y)
		elseif a == "buy" then
			ok, msg = PM.Buy(s, ctx, PX.st, x, y, z)
		elseif a == "cancel" then
			ok, msg = PM.Cancel(s, ctx, PX.st, x)
		end
		if ok then
			if kind and PM.KB[kind] then
				PX.dirty[kind] = true -- that board is refreshed at the loop's next tick
			end
			-- a seller in this server is paid now, not at their next sweep (skipped in their join window, like every sweep)
			local lot = PM.Seller(x)
			local p = a == "buy" and lot and Players:GetPlayerByUserId(lot)
			if p and states[p] and not (joinSyncing and joinSyncing(p)) then
				task.spawn(function()
					local sp = states[p]
					local okS, log = pcall(PM.Sweep, sp, PX.ctx(p, sp), PX.st, { queue = true })
					if okS then
						report(p, sp, log)
					end
				end)
			end
		end
		return ok, msg
	end
	Players.PlayerRemoving:Connect(function(player)
		PX.qAt[player.UserId] = nil
		PM.Forget(player.UserId)
	end)
	task.spawn(function()
		for try = 1, 3 do
			PX.ok = (PX.map and PX.ds and pcall(function()
				PX.map:GetRangeAsync(Enum.SortDirection.Ascending, 1)
			end)) and true or false
			if PX.ok or not (PX.map and PX.ds) then
				break
			end
			task.wait(5 * try)
		end
		RS:SetAttribute("PMktOk", PX.ok)
		if not PX.ok then
			warn("Meridia: player market unavailable (MemoryStore/DataStore not reachable; turn on Studio API access to test)")
			return
		end
		local sweepAt = -30
		while true do
			local t = os.clock()
			if next(states) then
				for _, kind in ipairs(PM.ORDER) do
					local last = PX.at[kind] or -math.huge
					if t - last >= PM.KB[kind].every or (PX.dirty[kind] and t - last >= PM.KB[kind].soon) then
						PX.at[kind], PX.dirty[kind] = t, nil
						pcall(refresh, kind)
					end
				end
			end
			if t - sweepAt >= 30 then
				sweepAt = t
				for player, s in pairs(states) do
					task.spawn(function()
						local uid = player.UserId
						if joinSyncing and joinSyncing(player) then
							return -- join window: the first sweep after it also claims the inbox
						end
						local q = not PX.qAt[uid] or t - PX.qAt[uid] >= 300
						if q then
							PX.qAt[uid] = t
						end
						if not store then
							return
						end
						local okS, log = pcall(PM.Sweep, s, PX.ctx(player, s), PX.st, { queue = q })
						if okS then
							report(player, s, log)
						else
							warn("Meridia: player market sweep failed for", player.Name, log)
						end
					end)
				end
			end
			task.wait(5)
		end
	end)
end

-- Player share trading (Shared/IPOTrade.lua; web ipoTrade / ipoSync / ipoDiv / ipoAuto / ipoDev, Firestore ipo / hold / ipotk): every
-- player's online listing lives in the MemoryStore sorted map "meridia_ipo_v1" under "ipo:<uid>-<GUID>" (holder entries inside it, so
-- UpdateAsync checks pool, caps and holdings in one atomic write), ticker reservations under "tk:<TICKER>". The board (up to 600 keys
-- in 3 range reads, every 30 s and 5 s after a trade; none while the server is empty) is cached here and mirrored to
-- ReplicatedStorage.IPOT (JSON, top 200 by market cap); availability to IPOTOk. Every player is swept every 30 s (orders whose answer
-- was lost, founder publish, dividends, delisted cash-outs), never in the Online.JOIN window. Go Public's buyback / secondary offering
-- / delisting go through here once the listing is online (handlers.more is wrapped for key "ipo").
do
	local IT = More.mods.ipot
	local IX = { ok = false, all = {}, full = false, at = -math.huge, dirty = false }
	pcall(function()
		IX.map = game:GetService("MemoryStoreService"):GetSortedMap("meridia_ipo_v1")
	end)
	IX.st = {
		get = function(k)
			return pcall(function()
				return (IX.map:GetAsync(k))
			end)
		end,
		update = function(k, fn)
			return pcall(function()
				return (IX.map:UpdateAsync(k, function(old)
					return fn(old)
				end, IT.TTL))
			end)
		end,
		remove = function(k)
			return (pcall(function()
				IX.map:RemoveAsync(k)
			end))
		end,
	}
	IX.ctx = function(player, s)
		return {
			uid = player.UserId,
			name = string.sub(player.Name, 1, 20),
			now = os.time(),
			dev = Economy.IsDev(player),
			syncing = joinSyncing ~= nil and joinSyncing(player) or false,
			id = function()
				return player.UserId .. "-" .. HttpService:GenerateGUID(false)
			end,
			save = function()
				if not store or states[player] ~= s or not SL.Held(player.UserId) then
					return false
				end
				local ok, err = pcall(function()
					store:SetAsync("u" .. player.UserId, s)
				end)
				if not ok then
					warn("Meridia: player stock save failed for", player.Name, err)
				end
				return ok
			end,
			real = function(tk)
				return Market.ByS[tk] ~= nil
			end,
			all = IX.all,
			full = IX.full,
		}
	end
	local function refresh()
		local all, after, n = {}, nil, 0
		for _ = 1, IT.PAGES do
			local ok, items = pcall(function()
				return IX.map:GetRangeAsync(Enum.SortDirection.Ascending, IT.PAGE, { key = after or "ipo:" }, { key = "ipo;" })
			end)
			if not ok then
				return
			end
			for _, it in ipairs(items) do
				local x = IT.Clean(it.value, it.key)
				if x then
					all[it.key] = x
				end
			end
			n = #items
			after = n > 0 and items[n].key or nil
			if n < IT.PAGE or not after then
				break
			end
		end
		IX.all = all -- a new table: a sweep still walking the old one is not disturbed
		IX.full = n < IT.PAGE
		local keep = {} -- listings held or founded by players here stay on the board past the top 200
		for _, s in pairs(states) do
			for k, h in pairs(type(s.iph) == "table" and s.iph or {}) do
				if type(h) == "table" and (tonumber(h.q) or 0) > 0 then
					keep[k] = true
				end
			end
			if type(s.ipo) == "table" and type(s.ipo.key) == "string" then
				keep[s.ipo.key] = true
			end
		end
		RS:SetAttribute(IT.ATTR, HttpService:JSONEncode(IT.Board(IX.all, os.time(), keep)))
	end
	local function report(player, s, log)
		if #log > 0 and states[player] == s then
			for _, line in ipairs(log) do
				logLine(s, line)
				notice(player, line)
			end
			push(player)
		end
	end
	function handlers.ipot(player, s, a, x, y)
		if not (IX.ok and store) then
			return false, IT.DOWN
		end
		local ctx = IX.ctx(player, s)
		local ok, msg
		if a == "tr" then
			ok, msg = IT.Trade(s, ctx, IX.st, x, y)
		elseif a == "tk" then
			return IT.Rename(s, ctx, x)
		elseif a == "dev" then
			ok, msg = IT.Dev(ctx, IX.st, x, y)
		else
			return false, "Unknown action"
		end
		if ok then -- refresh the board soon only when a listing changed
			IX.dirty = true
		end
		return ok, msg
	end
	local more = handlers.more
	function handlers.more(player, s, key, a, x, ...)
		if key == "ipo" then
			local handled, ok, msg = IT.Route(s, IX.ctx(player, s), (IX.ok and store) and IX.st or nil, a, x)
			if handled then
				if ok then
					IX.dirty = true
				end
				return ok, msg
			end
		end
		return more(player, s, key, a, x, ...)
	end
	Players.PlayerRemoving:Connect(function(player)
		IT.Forget(player.UserId)
	end)
	task.spawn(function()
		for try = 1, 3 do
			IX.ok = (IX.map and pcall(function()
				IX.map:GetRangeAsync(Enum.SortDirection.Ascending, 1)
			end)) and true or false
			if IX.ok or not IX.map then
				break
			end
			task.wait(5 * try)
		end
		RS:SetAttribute(IT.OKATTR, IX.ok)
		if not IX.ok then
			warn("Meridia: player stock market unavailable (MemoryStore not reachable; turn on Studio API access to test)")
			return
		end
		local sweepAt = -30
		while true do
			local t = os.clock()
			if next(states) and (t - IX.at >= IT.EVERY or (IX.dirty and t - IX.at >= 5)) then
				IX.at, IX.dirty = t, false
				pcall(refresh)
			end
			if t - sweepAt >= IT.EVERY and store then
				sweepAt = t
				for player, s in pairs(states) do
					task.spawn(function()
						if joinSyncing and joinSyncing(player) then
							return
						end
						local okS, log = pcall(IT.Sweep, s, IX.ctx(player, s), IX.st)
						if okS and type(log) == "table" then
							report(player, s, log)
						elseif not okS then
							warn("Meridia: player stock sweep failed for", player.Name, log)
						end
					end)
				end
			end
			task.wait(5)
		end
	end)
end

-- Shared ICBM fallout and rebuild jobs (Shared/Civil.lua ShQueue / ShWrite / ShRead / ShMerge; web unhPub / unhListen, rbjPub / rbjDel /
-- rbjListen, Firestore unh / rbjob). One MemoryStore sorted map shared by every server: "u<city>" = {u, by, at} (a player's ICBM fallout,
-- u = 0 when a government paid to rebuild early), "r<city>" = {by, name, till, at} (who is rebuilding the city). Every 30 s this server
-- writes each player's queued ops (s.civo, built only from server state), reads the map, applies fallout to each save (ShMerge) and
-- mirrors the rebuild jobs to ReplicatedStorage "RBJ" (JSON) for the Rebuilding screen. No money moves here. Nothing runs in a player's
-- Online.JOIN window. Studio without API access: every call is pcall'd and the shared part simply does nothing.
task.spawn(function()
	local CV = require(Shared:WaitForChild("Civil"))
	local okM, map = pcall(function()
		return game:GetService("MemoryStoreService"):GetSortedMap("meridia_civil_v1")
	end)
	if not (okM and map) then
		return
	end
	-- every write is one atomic UpdateAsync: ShWrite sees what is stored and refuses (false = cancel) a stale fallout op older than the
	-- stored entry, a job over another player's live job, or clearing a job that isn't this player's
	local function drain(player, s, now, max)
		local q = type(s.civo) == "table" and s.civo or {}
		local n = 0
		while #q > 0 and n < (max or 5) do
			n += 1
			local op = q[1]
			local key = CV.ShKey(op)
			local ok = pcall(function()
				local ttl = CV.ShTtl(CV.ShWrite(op, nil, player.UserId, player.Name, now), now)
				map:UpdateAsync(key, function(old)
					local v = CV.ShWrite(op, old, player.UserId, player.Name, now)
					if type(v) ~= "table" then
						return nil
					end
					return v
				end, ttl)
			end)
			if not ok then
				break -- MemoryStore busy: keep the op for the next round
			end
			-- by identity: the leave drain and this loop can both be mid-write, and a newer op may have replaced this one
			for i = #q, 1, -1 do
				if q[i] == op then
					table.remove(q, i)
				end
			end
		end
	end
	-- a player who leaves within 30 s of a strike, a paid clear or a cancelled job still has it written
	civLeave = function(player, s)
		if type(s.civo) == "table" and #s.civo > 0 and not (joinSyncing and joinSyncing(player)) then
			drain(player, s, os.time(), CV.SH.max)
		end
	end
	local function readAll()
		local all, after = {}, nil
		for _ = 1, 5 do
			local ok, page = pcall(function()
				return map:GetRangeAsync(Enum.SortDirection.Ascending, 200, after and { key = after } or nil)
			end)
			if not ok or type(page) ~= "table" then
				return nil
			end
			for _, e in ipairs(page) do
				all[e.key] = e.value
				after = e.key
			end
			if #page < 200 then
				break
			end
		end
		return all
	end
	while true do
		task.wait(30)
		if next(states) then
			local now = os.time()
			for player, s in pairs(states) do
				if not (joinSyncing and joinSyncing(player)) and type(s.civo) == "table" and #s.civo > 0 then
					pcall(drain, player, s, now)
				end
			end
			local all = readAll()
			if all then
				now = os.time()
				local unh, rbj = CV.ShRead(all, now)
				CV.RBJ = rbj
				local out = {}
				for ci, j in pairs(rbj) do
					out["r" .. ci] = { by = j.by, name = j.name, till = j.till, at = now }
				end
				pcall(function()
					RS:SetAttribute("RBJ", HttpService:JSONEncode(out))
				end)
				for player, s in pairs(states) do
					if not (joinSyncing and joinSyncing(player)) then
						local ok, ch = pcall(CV.ShMerge, s, unh, player.UserId, now)
						if ok and ch and states[player] == s then
							push(player)
						end
					end
				end
			end
		end
	end
end)

-- Dev grant cash (web gcSend / gcTick, the "☠ Revive or 💰 grant cash" dev row): Shared/Online.lua O.Grant. Writes an entry marked g = 1
-- into the recipient's Send Money inbox (DataStore "meridia_xfer_v1", same key, UpdateAsync, idempotent id); only a server-verified dev
-- (Economy.IsDev) can send one, and the recipient's server pays it on its normal sweep (join after the Online.JOIN window / 60 s / ping),
-- capped at Online.DEVCAP because the entry's sender is the dev UserId. An undelivered grant stays in the dev's s.xfo and the Send Money
-- 60 s flush retries it (no refund: nothing was taken). The dev gets a history row (g = 1, "granted"); a recipient in this server is
-- swept at once (Economy.XfSweep); a failed grant save warns. Revive is not ported: Roblox has no GAME OVER state (a fatal strike only takes
-- cash, Shared/Deep.lua), so there is nobody to bring back.
do
	local GO = require(Shared:WaitForChild("Online"))
	local gds
	pcall(function()
		gds = DataStoreService:GetDataStore("meridia_xfer_v1")
	end)
	local gst = {
		qget = function(uid)
			return pcall(function()
				return (gds:GetAsync("x" .. uid))
			end)
		end,
		qupdate = function(uid, fn)
			return (pcall(function()
				gds:UpdateAsync("x" .. uid, function(old)
					return fn(old)
				end)
			end))
		end,
	}
	local xfer = handlers.xfer
	function handlers.xfer(player, s, a, x, y, z)
		if a ~= "grant" then
			return xfer(player, s, a, x, y, z)
		end
		if not Economy.IsDev(player) then
			return false, "Developer only"
		end
		if not (gds and store) then
			return false, "The bank is unavailable here (no DataStores)"
		end
		if joinSyncing and joinSyncing(player) then
			return false, GO.SYNC
		end
		local to
		if type(x) == "number" and x == x then
			to = math.floor(x)
		elseif type(x) == "string" then
			local nm = x:gsub("^%s*@?", ""):gsub("%s+$", "")
			if not nm:match("^[%w_]+$") or #nm < 3 or #nm > 20 then
				return false, "Type a Roblox username"
			end
			local ok, id = pcall(function()
				return Players:GetUserIdFromNameAsync(nm)
			end)
			if not (ok and tonumber(id)) then
				return false, "No Roblox player called " .. nm
			end
			to = tonumber(id)
		else
			return false, "Pick who to grant to"
		end
		local p = Players:GetPlayerByUserId(to)
		local tn = p and p.Name
		if not tn then
			local ok, nm = pcall(function()
				return Players:GetNameFromUserIdAsync(to)
			end)
			tn = ok and nm or nil
		end
		if not tn then
			return false, "Couldn't find that player. Try again"
		end
		local ctx = {
			uid = player.UserId,
			name = string.sub(player.Name, 1, 20),
			dev = true,
			now = os.time(),
			syncing = false,
			id = function()
				return player.UserId .. "-g-" .. HttpService:GenerateGUID(false)
			end,
			devUid = function(uid)
				return Economy.IsDev({ UserId = uid })
			end,
			devPending = Economy.DevPending,
			save = function()
				if not store or states[player] ~= s or not SL.Held(player.UserId) then
					warn("Meridia: grant save skipped for", player.Name, "(no DataStore or the save is no longer loaded)")
					return false
				end
				local okS, err = pcall(function()
					store:SetAsync("u" .. player.UserId, s)
				end)
				if not okS then
					warn("Meridia: grant save failed for", player.Name, err)
				end
				return okS
			end,
		}
		local ok, msg, r = GO.Grant(s, ctx, gst, to, tn, y, type(z) == "string" and z or "")
		if ok and r == "ok" then
			-- a recipient in this server is swept at once; other servers sweep on this ping (every 60 s anyway)
			local rp = Players:GetPlayerByUserId(to)
			if rp and Economy.XfSweep then
				task.spawn(Economy.XfSweep, rp)
			end
			task.spawn(function()
				pcall(function()
					game:GetService("MessagingService"):PublishAsync("meridia_xf", to)
				end)
			end)
		end
		return ok, msg
	end
end

-- Exchange stock (Shared/ExStock.lua; web exiDo / exiTx world/exinv / exiCollect exfill / exiAcctPub exacct / exiPool / exOnTrade excom):
-- the owner stocks the exchange and other players buy from / sell back to that stock with the 0.4% fee. One exchange for every server:
-- DataStore "meridia_exch_v1" key "inv" (the stock, owner, per-player trade ids; one UpdateAsync a trade), key "acct" (published
-- accounts) and the owner's fill / commission inbox "f<UserId>" (Online.Deliver format). Board mirrored to ReplicatedStorage.ExInv
-- (JSON) every 60 s and 5 s after a trade here; ExAcct only while the owner plays in this server. The exchange owner (world_nyse) is
-- re-read every 60 s so every server routes fills to the same owner. Players with open trades, waiting fills or an unpublished account,
-- and the owner, are swept every 30 s (never in the Online.JOIN window). Without DataStores the exchange stock is unavailable.
do
	local XS = require(Shared:WaitForChild("ExStock"))
	-- jd[player] = the join sale-payment check ran (weak keys: a rejoin is a new Player, so it checks again)
	local EXS = { ok = false, inv = {}, dirty = false, at = -math.huge, nm = nil, jd = setmetatable({}, { __mode = "k" }) }
	pcall(function()
		EXS.ds = DataStoreService:GetDataStore("meridia_exch_v1")
	end)
	EXS.st = {
		-- cached = a read for the board / account mirror only (up to a few seconds old is fine); trades always go through UpdateAsync
		get = function(k, cached)
			return pcall(function()
				local o = Instance.new("DataStoreGetOptions")
				o.UseCache = cached == true
				return (EXS.ds:GetAsync(k, o))
			end)
		end,
		update = function(k, fn)
			return (pcall(function()
				EXS.ds:UpdateAsync(k, function(old)
					return fn(old)
				end)
			end))
		end,
		qget = function(uid)
			return pcall(function()
				local o = Instance.new("DataStoreGetOptions")
				o.UseCache = false
				return (EXS.ds:GetAsync("f" .. uid, o))
			end)
		end,
		qupdate = function(uid, fn)
			return (pcall(function()
				EXS.ds:UpdateAsync("f" .. uid, function(old)
					return fn(old)
				end)
			end))
		end,
		ny = NYSE.ny, -- world_nyse (selling the exchange: ExStock.Offer / Unoffer / Accept and the buyer's retries)
	}
	EXS.ctx = function(player, s)
		return {
			uid = player.UserId,
			name = string.sub(player.Name, 1, 20),
			dev = Economy.IsDev(player),
			now = os.time(),
			owner = NYSE.owner,
			syncing = joinSyncing ~= nil and joinSyncing(player) or false,
			id = function()
				return player.UserId .. "-" .. HttpService:GenerateGUID(false)
			end,
			px = function(sym)
				return MKT.px[sym] and MKT.px[sym] * (MKT.cf or 1)
			end,
			pxAll = MKT.px,
			stock = function(sym)
				return EXS.inv[sym] or 0
			end,
			-- true only if written (player still here, s theirs, save lock held)
			save = function()
				if not store or states[player] ~= s or not SL.Held(player.UserId) then
					return false
				end
				local ok, err = pcall(function()
					store:SetAsync("u" .. player.UserId, s)
				end)
				if not ok then
					warn("Meridia: exchange save failed for", player.Name, err)
				end
				return ok
			end,
		}
	end
	local function report(player, s, log)
		if #log > 0 and states[player] == s then
			for _, line in ipairs(log) do
				logLine(s, line)
				notice(player, line)
			end
			push(player)
		end
	end
	local function sweep(player)
		local s = states[player]
		if not (EXS.ok and store and s) or (joinSyncing and joinSyncing(player)) then
			return
		end
		local ctx = EXS.ctx(player, s)
		ctx.join = not EXS.jd[player]
		local ok, log = pcall(XS.Sweep, s, ctx, EXS.st)
		if ok and ctx.jd then
			EXS.jd[player] = true
		end
		if ok then
			report(player, s, log)
		else
			warn("Meridia: exchange sweep failed for", player.Name, log)
		end
	end
	local function refresh()
		NYSE.read() -- follows world_nyse, including back to no owner
		-- web exEnsure: tell the player an offer is waiting for them (once per offer)
		local of = NYSE.offer
		local bp = of and of.id ~= NYSE.seen and Players:GetPlayerByUserId(of.to)
		if bp and states[bp] then
			NYSE.seen = of.id
			notice(bp, ("🏛 %s offers you %s for %s. Open the Exchange app to buy it"):format(of.on, of.nm, XS.money(of.p)))
		end
		local okI, doc = EXS.st.get("inv", true)
		if okI then
			local d = XS.Norm(doc)
			EXS.inv = XS.Inv(doc, NYSE.owner)
			EXS.nm = d.uid == NYSE.owner and d.nm or nil
			pcall(function()
				RS:SetAttribute("ExInv", HttpService:JSONEncode({ u = NYSE.owner or 0, nm = EXS.nm, on = d.uid == NYSE.owner and d.on or nil, i = EXS.inv }))
			end)
		end
		local op = NYSE.owner and Players:GetPlayerByUserId(NYSE.owner)
		if op then
			local okA, acct = EXS.st.get("acct", true)
			if okA then
				pcall(function()
					RS:SetAttribute("ExAcct", HttpService:JSONEncode(XS.Accts(acct, NYSE.owner)))
				end)
			end
		else
			RS:SetAttribute("ExAcct", "[]")
		end
	end
	function handlers.exstk(player, s, a, x, y)
		if not (EXS.ok and store) then
			return false, "The exchange stock is unavailable here (no DataStores)"
		end
		local ctx = EXS.ctx(player, s)
		if a == "via" then
			return XS.SetVia(s, ctx, x, EXS.nm)
		elseif a == "dep" or a == "wd" then
			return XS.Pool(s, ctx, a, x)
		elseif a == "offer" then
			-- web exOffer: x = the buyer's name (a player here, or any Roblox user name), y = price
			if type(x) ~= "string" or #x < 1 or #x > 40 or type(y) ~= "number" then
				return false, "Pick a player to sell to"
			end
			-- an exact user name wins; a display name only when one player here has it and it isn't someone else's user name
			local here = {}
			for p, ps in pairs(states) do
				if p ~= player then
					table.insert(here, { uid = p.UserId, name = p.Name, dn = p.DisplayName, cash = ps.cash })
				end
			end
			local c, why = XS.PickTo(here, x, function(n)
				local okU, to = pcall(Players.GetUserIdFromNameAsync, Players, n)
				if not okU or not tonumber(to) then
					return nil
				end
				local okN, nm = pcall(Players.GetNameFromUserIdAsync, Players, to)
				return tonumber(to), okN and nm or n
			end)
			if not c then
				return false, why
			end
			local okO, msg = XS.Offer(s, EXS.ctx(player, s), EXS.st.ny, c.uid, c.name, y, c.cash)
			EXS.dirty = EXS.dirty or (okO and c.cash ~= nil) -- a buyer here hears about it at the next refresh (5 s)
			return okO, msg
		elseif a == "unoffer" then
			return XS.Unoffer(s, ctx, EXS.st.ny)
		elseif a == "accept" then
			-- web exAccept: read world_nyse fresh, then pay and take it over in one atomic write (x = offer id, y = price seen)
			NYSE.read()
			return XS.Accept(s, EXS.ctx(player, s), EXS.st.ny, NYSE.offer, type(x) == "string" and x or nil, type(y) == "number" and y or nil)
		end
		if type(a) ~= "string" or type(x) ~= "string" or type(y) ~= "number" then
			return false, "Pick a stock"
		end
		local ok, msg = XS.Trade(s, ctx, EXS.st, a, x, y)
		if ok then
			EXS.dirty = true
			-- the owner in this server is credited now, not at the next sweep
			local op = NYSE.owner and NYSE.owner ~= player.UserId and Players:GetPlayerByUserId(NYSE.owner)
			if op then
				task.spawn(sweep, op)
			end
		end
		return ok, msg
	end
	task.spawn(function()
		if not EXS.ds then
			warn("Meridia: no DataStore API; the exchange stock is unavailable")
			return
		end
		for try = 1, 3 do
			EXS.ok = (EXS.st.get("inv", true)) and true or false
			if EXS.ok then
				break
			end
			task.wait(5 * try)
		end
		if not EXS.ok then
			warn("Meridia: exchange stock unavailable (DataStore not reachable); retrying every minute")
		end
		local sweepAt, tryAt = -30, os.clock()
		while true do
			local t = os.clock()
			if not EXS.ok then
				-- startup probe failed: retry on the 60 s refresh beat (and keep world_nyse fresh meanwhile)
				if t - tryAt >= 60 then
					tryAt = t
					NYSE.read()
					EXS.ok = (EXS.st.get("inv", true)) and true or false
				end
			elseif next(states) and (t - EXS.at >= 60 or (EXS.dirty and t - EXS.at >= 5)) then
				EXS.at, EXS.dirty = t, false
				pcall(refresh)
			end
			if t - sweepAt >= 30 then
				sweepAt = t
				for player, s in pairs(states) do
					if XS.Due(s, NYSE.owner, player.UserId, not EXS.jd[player]) then
						task.spawn(sweep, player)
					end
				end
			end
			task.wait(5)
		end
	end)
end
-- player-Leader antitrust cases + the antitrust handlers (Shared/ATCase.lua)
require(Shared:WaitForChild("ATCase")).Roblox({ h = handlers, st = states, log = logLine, nt = notice, push = push, js = joinSyncing, sv = save, dev = function(p)
	return Economy.IsDev(p) and not Config.AntitrustTestNoImmunity
end })
