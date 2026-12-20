-- Dev market event (web dvmHtml / data-dev dvgo / dvstop) on the shared market. The handler (Main.server.lua mktdev) checks the
-- dev account first; this module validates the numbers (Market.DvmReq) and hands them to the SharedMarket lease path.
local RS = game:GetService("ReplicatedStorage")
local Market = require(RS:WaitForChild("Shared"):WaitForChild("Market"))
local Http = game:GetService("HttpService")
local D = {}
function D.Act(MKT, kind, d, sym, z, mins)
	local sm = MKT.sm
	if not sm then
		return false, "Market not ready"
	end
	local now = os.time()
	local q
	if kind == "dvgo" then
		q = Market.DvmReq(d, sym, z, mins, now)
		if not q then
			return false, "Pick crash or boom, a stock (or all), a size and 1-60 minutes"
		end
	elseif kind == "dvstop" then
		q = { stop = true, t0 = now }
	else
		return false, "Unknown"
	end
	q.id = Http:GenerateGUID(false)
	local ok, how = sm:DevMkt(q)
	if not ok then
		return false, how
	end
	if q.stop then
		return true, how == "now" and "Dev market event stopped" or "Stop sent to the server that runs the market"
	end
	return true, ("Dev: %s %s%d%% on %s for %d min%s"):format(q.d > 0 and "boom" or "crash", q.d > 0 and "+" or "-", math.floor(q.z * 100 + 0.5), q.s == "*" and "all stocks and crypto" or q.s, q.dur // 60, how == "now" and "" or " (starts with the market server's next write)")
end
return D
