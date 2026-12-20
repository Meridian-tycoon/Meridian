-- Offline catch-up on join (plan task 22; web catchUp 17241, accrue 4368, saleTick 4365, OFFCAP 4367, bankHour in accrue's
-- hourly loop). The web pays the time away at the normal hourly rates, capped at OFFCAP = 720 game hours (one game hour is one
-- real hour, so 30 days), runs bankHour for every hour crossed, and writes "While you were away (X h): $N earned".
--
-- Roblox runs, hour by hour over the window: the personal cash rate of the 5-second loop (Life.Income: wage minus home rent,
-- minus Economy.LandRent, plus RealEstate.Income), shops (Retail.Step stock use + Companies.Acc profit into company accounts),
-- satellite fees (Space.Acc), HQ upkeep, tax build-up on that shop profit, then Bank.Hour once per whole hour.
-- Conservative where Roblox differs from the web (Mark, 2026-12-18):
--   * industry (production days, 60 s each) is NOT run offline: no goods and no upkeep for the time away;
--   * the hourly world (gov/war/army/office/supermarket hours) is not replayed; modules that already catch up from os.time()
--     (Deep/ICS, Galaxy, Mars, Story, IPO decay, ish finance) are left alone so nothing is paid twice;
--   * tax builds up on the full shop profit (no evasion cut, no CFO cut);
--   * cash never goes below where it started or below 0 (the lower of the two): at the hour a bill would push it lower the
--     catch-up stops there (the rest of the window earns and costs nothing);
--   * loans are paid only up to their balance and only from cash on hand (Bank.Hour).
-- Once per join: the server keeps a per-player ledger (DataStore UpdateAsync, `O.Led`) of the last catch-up end, and the window
-- starts at the later of the save's stamp (s.offT, written by every save) and that ledger, so a stale or duplicate save
-- loaded again never pays the same hours twice.
local O = {}

O.CAP = 720 * 3600 -- web OFFCAP (game hours) in real seconds
O.NOTE = 5 * 60 -- web catchUp: the summary only after 5+ minutes away
O.YIELD = 48 -- simulated hours between ctx.yield() calls (the server passes task.wait so a 30-day catch-up doesn't hold the thread)

-- Seconds to catch up and whether the cap cut it. from = the save's stamp, led = the ledger's last catch-up end (nil if none).
function O.Span(s, now, led)
	local from = tonumber(s.offT)
	now = tonumber(now)
	if not (from and now) or from ~= from or now ~= now then
		return 0, false
	end
	led = tonumber(led)
	if led and led == led then
		from = math.max(from, led)
	end
	local d = now - from
	if not (d > 0) then
		return 0, false
	end
	return math.min(d, O.CAP), d > O.CAP
end

-- Ledger update for UpdateAsync on the player's ledger key: always moves forward, never back.
-- Returns the new stored value and the value it had before (the caller keeps `prev` from the callback).
function O.Led(old, now)
	old = tonumber(old)
	if old and old == old and old > now then
		return old
	end
	return now
end

local function fmtMoney(v)
	local n = math.floor(math.abs(v) + 0.5)
	local str = tostring(n):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return (v < 0 and "-$" or "$") .. str
end
O.Fmt = fmtMoney

-- d seconds away (from O.Span). ctx: inc(s) personal cash per hour (may be negative); shops(s, h); bal(s) company balances;
-- space(s, h); upk(s) HQ upkeep per hour; tax(s, h); hour(s) -> log lines (Bank.Hour); yield() called every O.YIELD simulated
-- hours (task.wait on the server; tests leave it out); t0 = start of the window (os.time() - d): inc then gets the simulated
-- time of each hour so a trip that lands while away starts paying wages from its arrival. Missing callbacks are skipped.
-- Returns { got, cost, hrs, stopped, log }: got = income (cash + company accounts), cost = upkeep and bank charges.
function O.Run(s, d, ctx)
	ctx = ctx or {}
	local r = { got = 0, cost = 0, hrs = 0, stopped = false, log = {} }
	d = tonumber(d) or 0
	if not (d > 0) or type(s.cash) ~= "number" or s.cash ~= s.cash then
		return r
	end
	local floor = math.min(s.cash, 0)
	local total = math.min(d, O.CAP) / 3600
	local bal = ctx.bal or function()
		return 0
	end
	local done, steps = 0, 0
	while done < total - 1e-9 do
		local h = math.min(1, total - done)
		local c0, b0 = s.cash, bal(s)
		-- income first (web saleTick), then upkeep and tax
		if ctx.inc then
			local v = tonumber(ctx.inc(s, ctx.t0 and ctx.t0 + done * 3600)) or 0
			if v == v then
				s.cash += v * h
			end
		end
		if ctx.shops then
			ctx.shops(s, h, ctx.t0 and ctx.t0 + done * 3600)
		end
		if ctx.fleet and ctx.t0 then -- web alRun: vehicles, Auto-line and delivery lines stepped through the gap (Shared/Deliv.lua)
			ctx.fleet(s, h, ctx.t0 + done * 3600)
		end
		if ctx.space then
			ctx.space(s, h)
		end
		local g = (s.cash + bal(s)) - (c0 + b0)
		local c1 = s.cash
		if ctx.upk then
			local u = tonumber(ctx.upk(s)) or 0
			if u == u and u > 0 then
				s.cash -= u * h
			end
		end
		if ctx.tax then
			ctx.tax(s, h)
		end
		-- the bank runs once per whole hour crossed (web bankHour in accrue's hourly loop)
		if h >= 1 - 1e-9 and ctx.hour then
			local okB, Bk = pcall(function()
				return require(script.Parent:WaitForChild("Bank"))
			end)
			if okB and type(Bk) == "table" and ctx.t0 then
				Bk.NOW = math.floor(ctx.t0 + (done + h) * 3600)
			end
			local okH, lines = pcall(ctx.hour, s)
			if okB and type(Bk) == "table" then
				Bk.NOW = nil
			end
			if not okH then
				error(lines)
			end
			for _, line in ipairs(lines or {}) do
				table.insert(r.log, line)
			end
		end
		if s.cash ~= s.cash then
			s.cash = c0
		end
		if s.cash < floor then
			-- a bill would take more than the cash on hand: stop the catch-up at this hour, nothing below the floor
			s.cash = floor
			r.stopped = true
		end
		r.got += g
		r.cost += math.max(0, c1 - s.cash)
		done += h
		r.hrs = done
		if r.stopped then
			break
		end
		steps += 1
		if ctx.yield and steps % O.YIELD == 0 and done < total - 1e-9 then
			ctx.yield()
		end
	end
	return r
end

-- The one log line (web catchUp: "While you were away (X h): $N earned"), or nil (under 5 minutes or nothing earned/paid).
function O.Line(d, r, capped)
	if not (d >= O.NOTE) then
		return nil
	end
	local hrs = d / 3600
	local t = hrs >= 1 and (("%.1f h"):format(hrs)) or (("%d min"):format(math.floor(d / 60 + 0.5)))
	local got, cost = r and r.got or 0, r and r.cost or 0
	if not (got > 1 or cost > 1) then
		return nil
	end
	local line = ("While you were away (%s): %s earned"):format(t, fmtMoney(got))
	if cost > 1 then
		line ..= (", %s in bills"):format(fmtMoney(cost))
	end
	if capped then
		line ..= " (paid up to 30 days)"
	end
	if r.stopped then
		line ..= "; cash ran out, so the rest of the time paid nothing"
	end
	return line
end

return O
