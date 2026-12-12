-- Stock market (index.html ASSETS, mktStep, trade, fee, MKT_LIM). Prices are shared by every
-- player on the server, like the web's shared world/mkt. Company and coin names are invented
-- versions of the web list (same sector, start price and volatility): no real brands on Roblox.
local Market = {}
Market.FEE = 0.01
Market.LIM = { one = 5e9, all = 20e9, day = 1e9 }
Market.CAP = 800e9
-- { ticker, name, type (s stock / c coin), start price, volatility, sector }
local A = {
	{ "LUMN", "Lumen Devices", "s", 230, 0.012, "tech" },
	{ "MCRS", "Microsys", "s", 480, 0.011, "tech" },
	{ "VRTX", "Vertexa Chips", "s", 170, 0.025, "tech" },
	{ "SRCH", "Searchwell", "s", 190, 0.014, "tech" },
	{ "PRCL", "Parcelia", "s", 220, 0.015, "tech" },
	{ "SOCL", "Socialink", "s", 700, 0.018, "tech" },
	{ "VOLT", "Voltra Motors", "s", 330, 0.032, "auto" },
	{ "STRM", "Streamhaus", "s", 1200, 0.018, "media" },
	{ "SHPY", "Shopwise", "s", 150, 0.026, "tech" },
	{ "OAKH", "Oakhill Holdings", "s", 480, 0.007, "fin" },
	{ "GRNH", "Granite Hall Bank", "s", 280, 0.01, "fin" },
	{ "PAYV", "Payvault", "s", 340, 0.008, "fin" },
	{ "MAPL", "Maple Crown Bank", "s", 170, 0.008, "fin" },
	{ "BRMB", "Bramble Mart", "s", 100, 0.007, "retail" },
	{ "FIZZ", "Fizzco Drinks", "s", 70, 0.005, "retail" },
	{ "DRMW", "Dreamworld Studios", "s", 115, 0.013, "media" },
	{ "HRBR", "Harbor Petroleum", "s", 110, 0.012, "energy" },
	{ "AEGS", "Aegis Defense", "s", 470, 0.01, "defense" },
	{ "SKYW", "Skyward Airlines", "s", 55, 0.02, "travel" },
	{ "MRC", "Meridian Coin", "c", 100000, 0.03, "coin" },
	{ "ETR", "Etherium Gold", "c", 3500, 0.038, "coin" },
	{ "SUNC", "Suncoin", "c", 180, 0.05, "coin" },
	{ "BXC", "Bourse Coin", "c", 650, 0.03, "coin" },
	{ "RPL", "Ripplet", "c", 2.5, 0.045, "coin" },
	{ "CRD", "Cardinal", "c", 0.7, 0.05, "coin" },
	{ "PUP", "Pupcoin", "c", 0.2, 0.06, "coin" },
	{ "LTE", "Litecent", "c", 90, 0.04, "coin" },
	{ "OILP", "Meridian Oil Production", "s", 60, 0.016, "energy" },
	{ "COALP", "Meridian Coal Mining", "s", 25, 0.014, "energy" },
	{ "FUELP", "Meridian Fuel Refining", "s", 45, 0.016, "energy" },
	{ "URANP", "Meridian Uranium Mining", "s", 120, 0.022, "energy" },
	{ "STLP", "Meridian Steel Mills", "s", 80, 0.013, "energy" },
	{ "PWRP", "Meridian Power Plants", "s", 35, 0.01, "energy" },
}
Market.ASSETS = {}
Market.ByS = {}
for _, a in ipairs(A) do
	local x = { s = a[1], n = a[2], t = a[3], p0 = a[4], vol = a[5], sec = a[6] }
	table.insert(Market.ASSETS, x)
	Market.ByS[x.s] = x
end

-- One market step (every 10 s on the web): small drift, noise, and rare ±4×vol shocks with news.
function Market.Step(px, hist)
	local news = {}
	for _, a in ipairs(Market.ASSETS) do
		local p = px[a.s] or a.p0
		local shock = 0
		if math.random() < 0.004 then
			shock = (math.random() < 0.5 and -1 or 1) * a.vol * 4
		end
		p = math.max(a.p0 * 0.05, p * math.exp(0.0002 + (math.random() - 0.5) * 2 * a.vol * 0.25 + shock))
		px[a.s] = p
		local h = hist[a.s] or {}
		table.insert(h, p)
		while #h > 60 do
			table.remove(h, 1)
		end
		hist[a.s] = h
		if shock ~= 0 then
			local good = { "strong earnings", "takeover rumours", "a big contract" }
			local bad = { "a profit warning", "a lawsuit", "a data breach" }
			table.insert(news, ("Markets: %s %s %d%% on %s"):format(a.n, shock > 0 and "surges" or "plunges", math.floor(math.abs(shock) * 100 + 0.5), (shock > 0 and good or bad)[math.random(3)]))
		end
	end
	return news
end
function Market.HoldVal(s, px)
	local v = 0
	for k, h in pairs((s.mkt and s.mkt.hold) or {}) do
		v += h.q * (px[k] or 0)
	end
	return v
end
-- How much more of s can be bought today (one / all / per-day caps).
function Market.Room(st, sym, px, isDev)
	if isDev then
		return math.huge, nil
	end
	local m = st.mkt or {}
	local all = Market.HoldVal(st, px)
	local one = (px[sym] or 0) * (((m.hold or {})[sym] or {}).q or 0)
	local day = (m.bd and m.bd.d == os.date("!%j") and m.bd.s[sym]) or 0
	local r = {
		{ Market.LIM.one - one, ("You can hold at most $%s of %s"):format("5B", sym) },
		{ Market.LIM.all - all, "Your stocks and coins are capped at $20B in total" },
		{ Market.LIM.day - day, ("You can buy at most $1B of %s per day"):format(sym) },
	}
	table.sort(r, function(a, b)
		return a[1] < b[1]
	end)
	return math.max(0, r[1][1]), r[1][2]
end

return Market
