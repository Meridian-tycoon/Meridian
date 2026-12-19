-- Research tree (web TECH, TIERS, hasTech, techFx, techOut, techUp, techBiz, techWage, techWh, applyTechs, rpRate).
-- s.tech[k] = true once researched; s.rp = research points. Labs (ops with rp) and a base 8 RP per production day earn points.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))

local Research = {}
Research.TECH = Data.Tech
Research.TIERS = Data.Tiers
Research.ByKey = {}
for _, t in ipairs(Data.Tech) do
	Research.ByKey[t.key] = t
end
Research.RPX = 4
Research.LICENCE = 5e6 -- tiers 3 and 4 need a government research permit on the web

local function has(s, k)
	return (s.tech or {})[k] == true
end
Research.Has = has

-- product of (1 + fx[key]) over researched techs
function Research.Fx(s, key)
	local m = 1
	for k in pairs(s.tech or {}) do
		local t = Research.ByKey[k]
		local f = t and t.fx and t.fx[key]
		if f then
			m *= 1 + f
		end
	end
	return m
end

-- web t.need for the deep-space techs: shpTechWhy (16415: Command Station level 3+ and 3 surveyed systems) and glxNeed (16091:
-- Command Station level 6/8/10 for the gate techs). "" when met, else what is missing.
local NEEDLV = { gatedrive = 6, deepgate = 8, fargate = 10 }
function Research.Need(s, k)
	local d = type(s.deep) == "table" and s.deep or {}
	local lv = tonumber(d.lv) or 0
	if k == "deepspace" then
		if lv < 3 then
			return "Command Station level 3+"
		end
		local n = 0
		for _, v in pairs(type(d.sys) == "table" and d.sys or {}) do
			if (tonumber(v) or 0) >= 2 then
				n += 1
			end
		end
		return n < 3 and ("3 surveyed systems (%d so far)"):format(n) or ""
	end
	local need = NEEDLV[k]
	return need and lv < need and ("Command Station level %d+"):format(need) or ""
end
-- web colGov (14567): you hold an office in a country
function Research.Gov(s)
	return s.pol ~= nil and (tonumber(s.pol.r) or -1) >= 0 and s.pol.c ~= nil
end

-- "done" | "open" | "lic" (needs research permit) | "gov" (needs a government) | "need" (Research.Need) | "locked"
-- web canResearch (1530): government techs need a player government (colGov) or the dev account (spDev), then t.need.
function Research.State(s, t, dev)
	if has(s, t.key) then
		return "done"
	end
	for _, r in ipairs(t.req or {}) do
		if not has(s, r) then
			return "locked"
		end
	end
	if t.gov and not (Research.Gov(s) or dev or s.devp) then
		return "gov"
	end
	if t.need and Research.Need(s, t.key) ~= "" then
		return "need"
	end
	if (t.tier == 3 or t.tier == 4) and not (s.rpermit or require(script.Parent:WaitForChild("Gov")).RPermit(s, dev)) then
		return "lic"
	end
	return "open"
end

function Research.Out(s, op)
	local c, lab = op.cat, (op.rp or 0) > 0
	local farm, mine, fac = c == "Farm" or c == "Ranch", c == "Mine", c == "Factory" and not lab
	local m = 1
	if farm then
		m *= (has(s, "mechfarm") and 1.25 or 1) * (has(s, "croprot") and 1.1 or 1) * (has(s, "geneng") and 1.2 or 1) * (has(s, "precag") and 1.15 or 1) * Research.Fx(s, "farm")
	end
	if mine then
		m *= (has(s, "blasting") and 1.1 or 1) * (has(s, "deepmine") and 1.2 or 1) * (has(s, "asteroid") and 1.3 or 1) * Research.Fx(s, "mine")
	end
	if fac then
		m *= (has(s, "leanmfg") and 1.1 or 1) * (has(s, "twin") and 1.1 or 1) * (has(s, "nanofab") and 1.15 or 1) * (has(s, "robotics") and 1.2 or 1) * Research.Fx(s, "fac")
	end
	if lab then
		m *= (has(s, "quantum") and 1.25 or 1) * Research.Fx(s, "rp")
	end
	local e = s.ish or {}
	m *= 1 + ((c == "Farm" or c == "Ranch") and (e.farm or 0) or c == "Mine" and (e.mine or 0) or fac and (e.fac or 0) or 0)
	return m * (has(s, "marsciv") and 1.25 or 1)
end

function Research.Up(s, op)
	local c = op.cat
	local site = c == "Farm" or c == "Ranch" or c == "Mine" or c == "Factory"
	local m = 1
	if c == "Factory" then
		m *= (has(s, "renew") and 0.75 or 1) * (has(s, "fusion") and 0.8 or 1)
	end
	if site then
		m *= (has(s, "maint") and 0.9 or 1) * (has(s, "selfrepair") and 0.85 or 1) * Research.Fx(s, "up")
	end
	if c == "Farm" or c == "Ranch" or c == "Mine" then
		m *= has(s, "leanops") and 0.85 or 1
	end
	return m
end

local SHOPS = { cart = 1, coffeecart = 1, icecream = 1, taco = 1, pretzel = 1, noodle = 1, smoothie = 1, kiosk = 1, shop = 1, gasstation = 1, rest = 1 }
local BLD = { apt = 1, office = 1, hotel = 1 }
function Research.Biz(s, k)
	return (has(s, "retail") and SHOPS[k] and 1.05 or 1) * (has(s, "smartbld") and BLD[k] and 1.06 or 1) * (has(s, "aimgmt") and 1.08 or 1) * Research.Fx(s, "biz") * (SHOPS[k] and Research.Fx(s, "shop") or 1) * (BLD[k] and Research.Fx(s, "bld") or 1) * (1 + ((s.ish or {}).biz or 0) + (SHOPS[k] and (s.ish or {}).ret or 0)) * (s.ofMkt or 1)
end
function Research.Wage(s)
	return (has(s, "payroll") and 0.95 or 1) * Research.Fx(s, "wage")
end
function Research.Wh(s)
	return (has(s, "coldchain") and 1.25 or 1) * Research.Fx(s, "wh")
end
-- vehicle speed and capacity multipliers (applyTechs)
function Research.VehSpd(s, cls)
	local af = has(s, "autofreight") and 1.2 or 1
	if cls == "truck" then
		return (has(s, "logi") and 1.3 or 1) * af * Research.Fx(s, "truck")
	elseif cls == "ship" then
		return af * Research.Fx(s, "ship")
	end
	return (has(s, "aero") and 1.4 or 1) * (has(s, "hypersonic") and 1.25 or 1) * Research.Fx(s, "plane")
end
function Research.VehCap(s, cls)
	if cls == "truck" then
		return has(s, "haulage") and 1.2 or 1
	elseif cls == "ship" then
		return has(s, "container") and 2 or 1
	end
	return 1
end

-- research points per production day: base 8 + labs (rp × ha × crew × output bonus)
function Research.Rate(s, effHa, crewF)
	local r = Research.RPX * 2
	for _, b in ipairs(s.biz or {}) do
		local op = nil
		for _, o in ipairs(Data.Ops) do
			if o.key == b.op then
				op = o
				break
			end
		end
		if op and (op.rp or 0) > 0 then
			r += Research.RPX * op.rp * effHa(b) * (crewF and crewF(b) or 1) * Research.Out(s, op)
		end
	end
	return r
end

-- label for a State that is not "open" (web rsHtml "Needs ..." line, 4313)
function Research.Why(s, t, st)
	return st == "need" and "Needs " .. Research.Need(s, t.key) or ({ done = "Already researched", locked = "Research the earlier steps first", lic = "Needs a research permit", gov = "Needs a government: hold an office first" })[st]
end

function Research.Buy(s, k, dev)
	local t = Research.ByKey[k]
	if not t then
		return false, "Unknown research"
	end
	local st = Research.State(s, t, dev)
	if st ~= "open" then
		return false, Research.Why(s, t, st)
	end
	if (s.rp or 0) < t.rp then
		return false, "Not enough research points"
	end
	if s.cash < t.cash then
		return false, "Not enough cash"
	end
	s.rp -= t.rp
	s.cash -= t.cash
	s.tech = s.tech or {}
	s.tech[k] = true
	return true, k == "marsciv" and "Mars Civilization researched. Humanity is multi-planetary." or "Researched " .. t.name
end

return Research
