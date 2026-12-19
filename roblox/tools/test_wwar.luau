-- Stub tests for Shared/WWar.lua (web wwPubData, wwMirror, wwGovMirror, wjPub / wlRemote, WWCFG, wwarCount, wwarDay, wwStory) and the
-- World War market shock in Shared/Market.lua (web wwarStocks: Market.WwStep, once per war).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_wwar.luau -a "$(cat roblox/src/shared/WWar.lua)" "$(cat roblox/src/shared/War.lua)" "$(cat roblox/src/shared/Market.lua)"
local srcW, srcWar, srcM = ...
assert(type(srcW) == "string" and type(srcWar) == "string" and type(srcM) == "string", "pass sources (see header)")
local Data = require("../src/shared/GameData")
local pass, fail = 0, 0
local function check(n, c, x)
	if c then
		pass += 1
	else
		fail += 1
		print("FAIL " .. n .. (x ~= nil and (" :: " .. tostring(x)) or ""))
	end
end
local PARTIES = { lab = { n = "Labour", pl = { tax = 3 } }, con = { n = "Conservatives", pl = { tax = 0 } } }
local Gov = { PARTIES = PARTIES }
function Gov.G(s, n)
	s.gov = s.gov or {}
	s.gov[n] = s.gov[n] or { party = "lab", laws = { tax = 3 }, appr = 40 }
	return s.gov[n]
end
function Gov.OwnsIn()
	return true
end
local Dip = {}
function Dip.S(s)
	s.dip = s.dip or { day = 10, ruler = {} }
	return s.dip
end
local mods = { GameData = Data, Gov = Gov, Diplomacy = Dip, WarFund = { Pair = function(a, b)
	return a < b and a .. "|" .. b or b .. "|" .. a
end, Split = function(k)
	return k:match("^(.-)|(.*)$")
end }, Army = { Str = function()
	return 3
end }, Fleet = {}, Market = {} }
local function load(src, name)
	local env = setmetatable({ script = { Parent = { WaitForChild = function(_, n)
		return n
	end } }, warn = function() end, require = function(n)
		return assert(mods[n], "unstubbed " .. tostring(n))
	end }, { __index = getfenv(1) })
	local f = assert(loadstring(src, "=" .. name))
	setfenv(f, env)
	return f()
end
local War = load(srcWar, "War")
mods.War = War
local WW = load(srcW, "WWar")
mods.WWar = WW
local Market = load(srcM, "Market")
local C = War.COUNTRIES
local cA, cB, cC, cD = C[1], C[2], C[3], C[4]

-- master publish
local M = { devp = true, wars = { { id = 1, a = cA, b = cB, l = 4, tr = { a = 10, b = 20 }, cc = {} }, { id = 2, a = cC, b = cD, l = 0 }, { id = 3, a = cC, b = cD, l = 2, gid = 9 } }, dip = { ruler = { [cD] = cA } }, gov = { [cA] = { party = "con", next = 99, laws = {} } } }
local d = WW.PubData(M, 5)
check("publish: live master wars only", #d.list == 1 and d.list[1].id == 1 and d.list[1].tr.b == 20)
check("publish: rulers and parties", d.ruler[cD] == cA and d.gp[cA][1] == "con" and d.gp[cA][2] == 99)
d.list[1].tr.b = 7
check("publish copies (no shared tables)", M.wars[1].tr.b == 20)
-- mirror into a player's save that governs cC and fights its own war with cA
local P = { pol = { r = 3, c = cC, mil = { units = {} } }, wars = { { id = 1, a = cC, b = cA, l = 3 }, { id = 5, a = cA, b = cD, l = 2 } }, dip = { day = 10, ruler = { [cB] = cA } }, gov = { [cC] = { party = "lab", laws = { tax = 1 }, ctrl = true } } }
d = WW.PubData(M, 5)
d.gp[cC] = { "con", 50 }
local log = {}
check("mirror", WW.Mirror(P, d, true, log))
local ids = {}
for _, w in ipairs(P.wars) do
	ids[w.id] = w
end
check("mirror keeps own war, drops local AI wars, adds shared", ids[1] and not ids[5] and ids[100001] and ids[100001].gid == 1)
check("mirror rulers follow master", P.dip.ruler[cD] == cA and P.dip.ruler[cB] == nil)
check("mirror leaves a government you run alone", P.gov[cC].party == "lab" and P.gov[cC].laws.tax == 1 and P.gov[cC].next == nil)
check("mirror sets other parties", P.gov[cA].party == "con" and P.gov[cA].laws.tax == 0)
do -- gp mirror skips the governed country (pol.r >= 1) and owned countries (pol.own), even without g.ctrl
	local Q = { pol = { r = 1, c = cB, own = { [cD] = { since = 1 } } }, wars = {}, dip = { day = 10, ruler = {} }, gov = {} }
	local d2 = WW.PubData(M, 6)
	d2.gp[cB], d2.gp[cD], d2.gp[cC] = { "con", 70 }, { "con", 71 }, { "con", 72 }
	WW.Mirror(Q, d2, true, {})
	check("gp: governed country untouched", Q.gov[cB] == nil)
	check("gp: owned country untouched", Q.gov[cD] == nil)
	check("gp: other country follows", Q.gov[cC] and Q.gov[cC].party == "con" and Q.gov[cC].next == 72)
	local R = { pol = { r = -1, c = cB }, wars = {}, dip = { day = 10, ruler = {} }, gov = {} }
	WW.Mirror(R, d2, true, {})
	check("gp: out of office follows everywhere", R.gov[cB] and R.gov[cB].party == "con")
end
-- the player joins the shared war; the next mirror keeps the side and the troops
ids[100001].al = { [cC] = "a" }
d.list[1].cc = { [tostring(1)] = "b" }
log = {}
WW.Mirror(P, d, false, log)
local sw
for _, w in ipairs(P.wars) do
	if w.gid == 1 then
		sw = w
	end
end
check("mirror keeps my side", sw.al[cC] == "a" and sw.at[cC] == 300)
check("capture news", #log >= 1 and log[1]:find("captured"), log[1])
local j = WW.Join(P)
check("wjoin entry", j and j.w == 1 and j.s == "a" and j.n == 300 and j.c == cC)
check("no wjoin outside office", WW.Join({ pol = { r = -1 }, wars = P.wars }) == nil)
-- remote troops (web wlRemote): count other players only, the master counts them on its own war ids
WW.list = { { u = 1, w = 1, s = "a", n = 500 }, { u = 2, w = 1, s = "b", n = 70 }, { u = 3, w = 1, s = "a", n = 1e12 } }
check("remote: others on a side", WW.Remote(P, sw, "a", 1) == 1e9 and WW.Remote(P, sw, "b", 1) == 70)
check("remote: master's own war ids", WW.Remote(M, M.wars[1], "b", 9) == 70 and WW.Remote({}, M.wars[1], "b", 9) == 0)
War.Remote = function(s, w, sd)
	return WW.Remote(s, w, sd, 1)
end
check("WlSide adds remote troops", War.WlSide(P, sw, "b") == (sw.tr.b or 0) + 70)
War.Remote = nil

-- World War (web wwarDay): 6 full wars, 2 allied
local S = { dip = { day = 100, ruler = {} }, wars = {} }
for i = 1, 6 do
	table.insert(S.wars, { id = i, a = C[i], b = C[i + 6], l = 4, al = i <= 2 and { [C[20]] = "a" } or nil })
end
log = {}
check("starts", WW.Day(S, log, false) == "start" and S.wwar.n == 6 and S.wwHist == 1 and log[1]:find("WORLD WAR"))
check("banner", WW.Banner(S):find("6 wars raging"))
S.dip.day = 107
S.wars[7] = { id = 7, a = C[30], b = C[31], l = 4 }
log = {}
check("update + weekly report", WW.Day(S, log, false) == "on" and S.wwar.peak == 7 and #log >= 2)
S.wars = {}
log = {}
check("armistice", WW.Day(S, log, false) == "end" and S.wwar == nil and log[1]:find("ARMISTICE") and S.wwLast.days == 7)
check("no war, no start", WW.Day({ dip = { day = 1 }, wars = {} }, {}, false) == nil)
-- player wars count as allied with a player alliance (wwPlayerWars)
local Q = { dip = { day = 1, ruler = {} }, wars = {}, pol = { r = 3, c = C[40], mil = { wars = {} } }, pal = { x = {} } }
for i = 1, 6 do
	Q.pol.mil.wars[C[i]] = {}
end
check("player wars + alliance start it", War.WwCount(Q).al == 6 and WW.Day(Q, {}, true) == "start")

-- market shock once per war
local MK = { px = {} }
for _, a in ipairs(Market.ASSETS) do
	MK.px[a.s] = a.p0
end
local st, def
for _, a in ipairs(Market.ASSETS) do
	if a.t == "s" and a.sec == "tech" and not st then
		st = a
	end
	if a.t == "s" and a.sec == "defense" and not def then
		def = a
	end
end
check("crash", Market.WwStep(MK, { d0 = 5 }) and math.abs(MK.px[st.s] - st.p0 * 0.85) < 1e-6 and math.abs(MK.px[def.s] - def.p0 * 1.1) < 1e-6)
check("crash once", not Market.WwStep(MK, { d0 = 5 }) and math.abs(MK.px[st.s] - st.p0 * 0.85) < 1e-6)
check("unknown (nil) never bounces", not Market.WwStep(MK, nil) and MK.wwx == 5 and math.abs(MK.px[st.s] - st.p0 * 0.85) < 1e-6)
check("bounce at the armistice", Market.WwStep(MK, false) and math.abs(MK.px[st.s] - st.p0 * 0.85 * 1.08) < 1e-6 and MK.wwx == nil)
check("bounce once", not Market.WwStep(MK, false))
do -- failed read between good reads: nil keeps state, the war re-reads without a second crash
	local p0 = MK.px[st.s]
	check("ww: start again", Market.WwStep(MK, { d0 = 9 }))
	local p1 = MK.px[st.s]
	check("ww: unknown mid-war keeps the war", not Market.WwStep(MK, nil) and MK.wwx == 9 and MK.px[st.s] == p1)
	check("ww: good read after unknown, no re-crash", not Market.WwStep(MK, { d0 = 9 }) and MK.px[st.s] == p1 and p1 < p0)
	local MK2 = { px = {}, hist = {} }
	check("ww: unknown before first read, no state", not Market.WwStep(MK2, nil) and MK2.wwx == nil)
end

do -- web wwPubData tl / wwMirror WW.tl: the master's AI weapon tests reach every save once
	mods.Army.W = { nuke = { n = "Nuclear warhead" }, msl = { n = "Missile" } }
	mods.Intel = { WT = { keep = 8 } }
	local now = os.time()
	local Mx = { wtest = { l = { { k = "nuke", by = cA, t = now - 10, ai = 1, txt = "x" }, { k = "msl", by = cB, t = now - 20, txt = "mine" }, { k = "msl", by = cB, t = now - 7200, ai = 1 } } } }
	local dd = WW.PubData(Mx, now)
	check("tl: AI tests of the last day only", #dd.tl == 1 and dd.tl[1].by == cA and dd.tl[1].k == "nuke")
	local Px = { wars = {}, wtest = { l = { { k = "msl", by = cD, t = now - 50 } } } }
	local lg = {}
	WW.Mirror(Px, dd, false, lg)
	check("tl: mirrored with g", #Px.wtest.l == 2 and Px.wtest.l[1].by == cA and Px.wtest.l[1].g == 1)
	check("tl: fresh test news", #lg >= 1 and lg[#lg]:find("tested a nuclear warhead") ~= nil, lg[#lg])
	WW.Mirror(Px, dd, false, {})
	check("tl: not added twice", #Px.wtest.l == 2)
	local Py = { wars = {} }
	dd.tl[1].k = "laser"
	WW.Mirror(Py, dd, true, {})
	check("tl: unknown weapon ignored", #Py.wtest.l == 0)
	check("tl: mirrored entries not republished", #WW.PubData(Px, now).tl == 0)
end
print(("wwar: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("wwar tests failed")
end
