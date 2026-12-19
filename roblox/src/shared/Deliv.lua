-- Deliveries engine (web index.html 13449-13556): custom deliveries and repeating lines (S.dvl, dvStep, dvLines, dvCreate, dvEst),
-- recall / cancel (dvRecall, dvCancel, lxRecall, v.hm + dvHome), Auto-line standing lines (alPlan) and the offline catch-up of
-- vehicles (alRun, AL_STEP). Server rules; the Deliveries dashboard (Shared/DashX.lua) only shows them and sends "dv" actions.
-- s.dvl = {{id, v, src, to, g, q, on, n, qd, why, t, au}} (au = an Auto-line standing line); v.al = {cu = 1, ln, home, src, to, g, q,
-- st = "go"|"del"|"back", lq, why} for a vehicle on a custom delivery; v.hm = city a recalled vehicle drives back to once parked.
-- Web S.alNoBuy is forced on, so a standing line never buys a load at the market (alMkt false): it waits for depot stock.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local Fleet = require(Shared:WaitForChild("Fleet"))

local D = {}
D.STEP = 900 -- web AL_STEP = DAYMS / 4 (seconds)
D.MAXN = 200 -- web AL_MAXN
D.LINEN = 100 -- cap on custom lines kept in a save

local function AL()
	return require(Shared:WaitForChild("AutoLine"))
end
local function now0()
	return Fleet.NOW or os.time()
end
local function city(ci)
	return Data.Cities[tonumber(ci) or 0]
end
local function gn(g)
	return string.lower(Data.Goods[g] and Data.Goods[g].name or tostring(g))
end
local function inv0(s, ci, g)
	local inv = (s.inv or {})[tostring(ci)]
	return inv and (inv[g] or 0) or 0
end
local function vname(v)
	return ("%s #%s"):format(Fleet.ByKey[v.type] and Fleet.ByKey[v.type].name or "Vehicle", tostring(v.id))
end
local function okV(v, c, d) -- web lxVehOK
	local V = Fleet.ByKey[v.type]
	return V and (V.cls ~= "truck" or Fleet.Landmass(c) == Fleet.Landmass(d))
end
local function block(s, c, d)
	local b = AL().Block(s, c, d)
	return b ~= "" and b or nil
end
function D.L(s)
	s.dvl = type(s.dvl) == "table" and s.dvl or {}
	return s.dvl
end
function D.Line(s, id)
	for _, x in ipairs(D.L(s)) do
		if x.id == id then
			return x
		end
	end
	return nil
end
local function nid(s)
	s.dvN = (s.dvN or 0) + 1
	return s.dvN
end
local function drop(s, line)
	local a = {}
	for _, x in ipairs(D.L(s)) do
		if x ~= line then
			table.insert(a, x)
		end
	end
	s.dvl = a
end
local function findV(s, id)
	for _, v in ipairs(s.fleet or {}) do
		if v.id == id then
			return v
		end
	end
	return nil
end

-- web dvHome: a recalled vehicle drives home once parked
function D.Home(s, v)
	local H, c = v.hm, v.city
	if v.route or v.job or v.lco or not city(H) or not city(c) or c == H then
		v.hm = nil
		return
	end
	if v.cargo then
		return
	end
	if block(s, c, H) or not okV(v, c, H) or not Fleet.Depart(s, v, H) then
		v.hm = nil
	end
end

-- web dvStep
function D.Step(s, v, now, depth)
	local a = v.al
	local line = a.ln and a.ln ~= 0 and D.Line(s, a.ln) or nil
	local live = (a.ln and a.ln ~= 0) and (line ~= nil and line.on == true) or not (a.ln and a.ln ~= 0)
	local H, W, N, here = a.home, a.src, a.to, v.city
	if not (city(H) and city(W) and city(N) and Data.Goods[a.g] and city(here)) then
		v.al = nil
		return
	end
	if v.route or v.job or v.lco then
		v.al = nil
		if line then
			line.on, line.why = false, "vehicle was given other work"
		end
		return
	end
	if v.cargo then
		return -- waiting to unload
	end
	local function why(m)
		a.why = m
		if line then
			line.why = m
		end
	end
	if a.st == "del" then
		if here == a.to and line then
			line.n = (line.n or 0) + 1
			line.qd = (line.qd or 0) + (a.lq or 0)
		end
		if here == a.to and live and line and depth < 2 then
			a.st, a.q, a.to, a.g, a.src, a.lq = "go", line.q, line.to, line.g, line.src, 0
			why("")
			return D.Step(s, v, now, depth + 1)
		end
		a.st = "back"
	end
	if a.st == "go" and not live then
		a.st = "back"
	end
	if a.st == "go" then
		if here ~= W then
			local b = block(s, here, W)
			if b or not okV(v, here, W) then
				why(b or "trucks can't cross oceans")
				if line then
					return
				end
				a.st = "back"
			else
				if Fleet.Depart(s, v, W) then
					why("")
				else
					why("not enough cash for fuel")
				end
				return
			end
		else
			local b = block(s, W, N)
			if b then
				why(b)
				return
			end
			local q = math.floor(math.min(a.q, Fleet.CapU(v, a.g, s), inv0(s, W, a.g)))
			if q < 1 then
				if line then
					why(("waiting for %s in %s"):format(gn(a.g), city(W).name))
					return
				end
				AL().Once(s, "cu" .. v.id, ("%s: no %s left in %s, delivery to %s dropped"):format(vname(v), gn(a.g), city(W).name, city(N).name))
				a.st = "back"
			else
				local ok = Fleet.Depart(s, v, N, a.g, q)
				if not ok then
					why("not enough cash for fuel")
					return
				end
				a.st, a.lq = "del", v.cargo and v.cargo.q or q
				why("")
				if type(s.alMiss) == "table" then
					s.alMiss["cu" .. v.id] = nil
				end
				return
			end
		end
	end
	if a.st == "back" then
		if here == H then
			v.al = nil
			return
		end
		if block(s, here, H) or not okV(v, here, H) or not Fleet.Depart(s, v, H) then
			v.al = nil
		end
	end
end

-- web dvLines: start every running line whose vehicle is free
function D.Lines(s, now)
	for _, line in ipairs(D.L(s)) do
		if line.on then
			local v = findV(s, line.v)
			if not v then
				line.on, line.why = false, "vehicle no longer owned"
			elseif not (type(v.al) == "table" and v.al.cu and v.al.ln == line.id) then
				if v.route or v.job or v.lco then
					line.on, line.why = false, "vehicle was given other work"
				elseif not Fleet.Idle(v) then
					line.why = "waiting for the vehicle"
				else
					v.al = { cu = 1, ln = line.id, home = line.src, src = line.src, to = line.to, g = line.g, q = line.q, st = "go" }
					line.why = ""
					D.Step(s, v, now, 0)
				end
			end
		end
	end
end

-- web lxRecall: turn back now; the trip so far is driven back (cargo returns to where it was loaded)
function D.Back(v, now)
	if not v.arr or (v.cargo and v.cargo.rc) or (v.cargo and v.cargo.lco) then
		return false
	end
	local T = v.arr - v.dep
	local el = math.max(0, math.min(T, now - v.dep))
	v.from, v.dest = v.dest, v.from
	v.dep = now - (T - el)
	v.arr = now + el
	v.route, v.job = nil, nil
	if v.cargo then
		v.cargo.rc = 1
	end
	return true
end
-- web dvRecall
function D.Recall(s, v, now)
	local a = v.al
	if a and (a.st == "back" or (not a.fx and not a.cu and v.arr and not v.cargo)) then
		return false -- already heading home
	end
	if v.arr then
		local r = v.route
		if not D.Back(v, now) then
			return false
		end
		if r then
			v.route = r
		end
	elseif not a then
		return false
	end
	if a then
		v.al = nil
		if city(a.home) and a.home ~= v.city then
			v.hm = a.home
		end
	end
	return true
end
-- web dvCancel
function D.Cancel(s, v, now)
	local a = v.al
	if a and a.cu then
		if a.ln and a.ln ~= 0 then
			drop(s, D.Line(s, a.ln))
		end
		if not D.Recall(s, v, now) and not v.arr then
			v.al = nil
		end
		return true
	end
	if a then
		s.alPause = type(s.alPause) == "table" and s.alPause or {}
		s.alPause[tostring(a.to) .. ":" .. tostring(a.g)] = true
		D.Recall(s, v, now)
		return true
	end
	if v.route then
		if v.arr then
			return D.Back(v, now)
		end
		v.route = nil
		return true
	end
	return false
end
-- web dvEst: legs (seconds) and fuel of a delivery
function D.Est(s, v, W, N, g, q, rep)
	local H = v.city
	local z = { go = 0, f0 = 0, s1 = 0, f1 = 0, s2 = 0, f2 = 0 }
	if city(H) and H ~= W then
		z.go = Fleet.LegSec(v, H, W, s)
		z.f0 = Fleet.Fuel(v, Fleet.Km(city(H), city(W)), 0, s, H, W)
	end
	z.s1 = Fleet.LegSec(v, W, N, s)
	z.f1 = Fleet.Fuel(v, Fleet.Km(city(W), city(N)), q * Fleet.Tpu(g), s, W, N)
	local B = rep and W or H
	if city(B) and B ~= N then
		z.s2 = Fleet.LegSec(v, N, B, s)
		z.f2 = Fleet.Fuel(v, Fleet.Km(city(N), city(B)), 0, s, N, B)
	end
	z.arr = z.go + z.s1
	z.done = z.arr + z.s2
	z.fuel = z.f0 + z.f1 + z.f2
	return z
end
local function cityOk(s, ci) -- web dvCityOk: a depot or a business there
	if Fleet.HasWh(s, ci) then
		return true
	end
	for _, x in ipairs(s.shops or {}) do
		if x.city == ci then
			return true
		end
	end
	for _, b in ipairs(s.biz or {}) do
		if b.city == ci then
			return true
		end
	end
	return false
end
-- web dvCreate: one-off (home = where the vehicle is) or repeating (a line), returns ok, message
function D.Create(s, f, now)
	now = now or now0()
	local v = findV(s, tonumber(f.v))
	local W, N, g = tonumber(f.from), tonumber(f.to), f.g
	if not (v and Fleet.Idle(v)) then
		return false, "That vehicle is no longer free."
	end
	if not (city(W) and Fleet.HasWh(s, W)) then
		return false, "Pick a depot to load from."
	end
	if not (city(N) and N ~= W and cityOk(s, N)) then
		return false, "Pick a destination city."
	end
	if not Data.Goods[g] then
		return false, "Pick the goods."
	end
	local H = v.city
	local b = block(s, W, N) or (Fleet.EmbWhy(s, W, N) ~= "" and Fleet.EmbWhy(s, W, N)) or (H ~= W and block(s, H, W)) or nil
	if b then
		return false, b
	end
	if not okV(v, H, W) or not okV(v, W, N) then
		return false, "Trucks can't cross oceans."
	end
	local q = math.floor(math.min(tonumber(f.q) or 0, Fleet.CapU(v, g, s), inv0(s, W, g)))
	if q < 1 then
		return false, ("No %s in %s."):format(gn(g), city(W).name)
	end
	local z = D.Est(s, v, W, N, g, q, f.rep)
	local need = H == W and z.f1 or z.f0
	if s.cash < need then
		return false, ("Need $%d for fuel."):format(math.ceil(need))
	end
	if f.rep then
		if #D.L(s) >= D.LINEN then
			return false, "Too many lines"
		end
		local line = { id = nid(s), v = v.id, src = W, to = N, g = g, q = q, on = true, n = 0, qd = 0, why = "", t = now }
		table.insert(D.L(s), line)
		D.Lines(s, now)
		if not v.arr and not (v.al and v.al.st == "del") then
			local w = line.why
			drop(s, line)
			if v.al and v.al.ln == line.id then
				v.al = nil
			end
			return false, w ~= "" and w or "Could not start that line."
		end
		return true, ("Repeating delivery started: %s %s → %s"):format(gn(g), city(W).name, city(N).name)
	end
	v.al = { cu = 1, ln = 0, home = H, src = W, to = N, g = g, q = q, st = "go" }
	D.Step(s, v, now, 0)
	if not v.arr then
		local w = v.al and v.al.why
		v.al = nil
		return false, w and w ~= "" and w or "Could not start that delivery."
	end
	return true, ("Delivery started: %d %s %s → %s"):format(q, gn(g), city(W).name, city(N).name)
end

-- web alPlan: Auto-line standing lines, enough vehicles looping depot -> city non-stop to match each use rate
function D.Plan(s, R, now)
	local P = s.alPause or {}
	local made = 0
	local function cyc(v, W, N)
		return math.max(0.05, (Fleet.LegSec(v, W, N, s) + Fleet.LegSec(v, N, W, s)) / 3600)
	end
	local function thr(x)
		local v = findV(s, x.v)
		return (v and city(x.src)) and x.q / cyc(v, x.src, x.to) or 0
	end
	local ids = {}
	for ci in pairs(R) do
		table.insert(ids, ci)
	end
	table.sort(ids)
	for _, id in ipairs(ids) do
		local gs = {}
		for g in pairs(R[id]) do
			table.insert(gs, g)
		end
		table.sort(gs)
		for _, g in ipairs(gs) do
			local rate = R[id][g]
			if rate > 0 and Data.Goods[g] and city(id) then
				local mine = {}
				for _, x in ipairs(D.L(s)) do
					if x.au and x.to == id and x.g == g then
						table.insert(mine, x)
					end
				end
				if P[tostring(id) .. ":" .. g] then
					for _, x in ipairs(mine) do
						drop(s, x)
					end
				else
					local cov = 0
					for _, x in ipairs(mine) do
						cov += thr(x)
					end
					while #mine > 1 do -- use went down: drop spare vehicles
						local x = mine[#mine]
						local t = thr(x)
						if cov - t < rate then
							break
						end
						cov -= t
						table.remove(mine)
						drop(s, x)
					end
					local guard = 0
					while cov < rate and made < 24 and guard < 24 do
						guard += 1
						local ws = {}
						for k in pairs(s.wh or {}) do
							local w = tonumber(k)
							if w and w ~= id and city(w) and inv0(s, w, g) >= 1 and not block(s, w, id) then
								table.insert(ws, w)
							end
						end
						table.sort(ws, function(a, b)
							return Fleet.Km(city(a), city(id)) < Fleet.Km(city(b), city(id))
						end)
						local pick
						for _, w in ipairs(ws) do
							local best, bd
							for _, v in ipairs(s.fleet or {}) do
								local taken = false
								for _, x in ipairs(D.L(s)) do
									if x.on and x.v == v.id then
										taken = true
									end
								end
								if Fleet.Idle(v) and not taken and okV(v, v.city, w) and okV(v, w, id) and Fleet.CapU(v, g, s) >= 1 then
									local d = Fleet.Km(city(v.city), city(w))
									if not best or d < bd then
										best, bd = v, d
									end
								end
							end
							if best then
								pick = { w = w, v = best }
								break
							end
						end
						if not pick then
							if #ws == 0 then
								AL().Once(s, tostring(id) .. ":" .. g .. "P", ("no depot of yours holds %s to run a line to %s"):format(gn(g), city(id).name))
							else
								AL().Once(s, tostring(id) .. ":" .. g .. "V", ("no free vehicle for a %s line to %s"):format(gn(g), city(id).name))
							end
							break
						end
						local line = { id = nid(s), v = pick.v.id, src = pick.w, to = id, g = g, q = Fleet.CapU(pick.v, g, s), on = true, n = 0, qd = 0, why = "", t = now, au = 1 }
						table.insert(D.L(s), line)
						table.insert(mine, line)
						cov += thr(line)
						made += 1
						AL().Log(s, ("%s now runs %s %s → %s non-stop"):format(vname(pick.v), gn(g), city(pick.w).name, city(id).name))
					end
				end
			end
		end
	end
	if made > 0 then
		D.Lines(s, now)
	end
	return made
end

-- web alRun (offline catch-up): step the gap in AL_STEP slices so deliveries arrive, unload, drive home and go again.
-- Called by Shared/Offline.lua once per simulated hour (h hours ending at t). Fleet.NOW stands in for the clock meanwhile.
function D.Busy(s)
	if s.aline then
		return true
	end
	for _, v in ipairs(s.fleet or {}) do
		if v.al or v.hm ~= nil then
			return true
		end
	end
	for _, x in ipairs(s.dvl or {}) do
		if x.on then
			return true
		end
	end
	return false
end
function D.Catch(s, h, t)
	if not (type(s.fleet) == "table" and #s.fleet > 0 and D.Busy(s)) then
		return
	end
	local n = math.max(1, math.min(D.MAXN, math.ceil(h * 3600 / D.STEP)))
	local t0 = t
	local ok, err = pcall(function()
		for i = 1, n do
			Fleet.NOW = t0 + h * 3600 * i / n
			Fleet.Run(s)
			AL().Run(s, Fleet.NOW)
		end
	end)
	Fleet.NOW = nil
	if not ok then
		warn("Deliv.Catch: " .. tostring(err))
	end
end

-- server action "dv": create (f table) | recall (vehicle id) | cancel (vehicle id) | line (id, on/off/del)
function D.Act(s, a, x, y)
	local now = now0()
	if a == "create" then
		if type(x) ~= "table" then
			return false, "Bad delivery"
		end
		return D.Create(s, { v = x.v, from = x.from, to = x.to, g = x.g, q = x.q, rep = x.rep == true }, now)
	elseif a == "recall" or a == "cancel" then
		local v = findV(s, tonumber(x))
		if not v then
			return false, "Vehicle not found"
		end
		local ok = a == "recall" and D.Recall(s, v, now) or (a == "cancel" and D.Cancel(s, v, now))
		return ok, ok and (a == "recall" and ("%s turned back"):format(vname(v)) or ("%s cancelled"):format(vname(v))) or "Nothing to " .. a
	elseif a == "line" then
		local line = D.Line(s, tonumber(x))
		if not line then
			return false, "Line not found"
		end
		if y == "del" then
			drop(s, line)
			return true, "Line removed"
		end
		line.on = y == "on"
		line.why = ""
		if line.on then
			D.Lines(s, now)
		end
		return true, line.on and "Line on" or "Line paused"
	end
	return false, "Unknown action"
end

return D
