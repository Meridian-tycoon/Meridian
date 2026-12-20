-- Stub tests for the story layer in Shared/Bazaar.lua (web flNews 5236, story 5251, stNews 5254, ysLv/ysBeat/ysEpi/ysStep 5256-5282,
-- stSeen 5283, stHour 5292, stRvHour / stFeudBeat / wfFeudEnd 5343-5380; docs/story/arc-yellow-sea.md, arc-rivalries.md):
-- Yellow Sea beats 1-5 from tension stage / war level of China, South Korea and Japan, 40 / 15-day cooldowns, one offline summary
-- line, company feud lines F1-F5, and narration only (tension, wars, rulers and feuds are never written).
-- Bazaar.lua reads `script.Parent` at load and the luau CLI sandboxes required modules, so its source is passed in as an argument
-- and loaded with loadstring + setfenv into a stub environment (stub Retail with the rival names, controllable math.random).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_story.luau -a "$(cat roblox/src/shared/Bazaar.lua)"
local src = ...
assert(type(src) == "string" and #src > 1000, "pass Bazaar.lua source as an argument (see header)")

local Data = require("../src/shared/GameData")

local pass, fail = 0, 0
local function check(name, cond, extra)
	if cond then
		pass += 1
	else
		fail += 1
		print("FAIL " .. name .. (extra ~= nil and (" :: " .. tostring(extra)) or ""))
	end
end

local fakeMath = setmetatable({
	random = function(a, b)
		if a == nil then
			return 0.5
		end
		if b == nil then
			return 1
		end
		return a
	end,
}, { __index = math })
local RetailStub = {
	RIVALS = { { n = "Bramble Mart" }, { n = "Parcelia" }, { n = "Kaizo Motors" }, { n = "Harbor Petroleum" }, { n = "Lumen Devices" }, { n = "Nordwave Lines" }, { n = "Granite Hall Bank" }, { n = "Alpenrose Foods" } },
	RIVAL_START = { { 7, 5, 8, 1 }, { 2, 3, 13, 36 }, { 39, 3, 16, 38 }, { 13, 7, 18, 27 }, { 4, 3, 36, 39 }, { 19, 32, 36, 18 }, { 3, 13, 35, 39 }, { 14, 11, 3, 29 } },
	CARTS = {},
	RivalsIn = function()
		return {}
	end,
}
local Stubs = { GameData = Data, Retail = RetailStub }
local Shared = {
	WaitForChild = function(_, n)
		return n
	end,
}
local env = setmetatable({ script = { Parent = Shared }, math = fakeMath, warn = function(...)
	print("warn", ...)
end }, { __index = getfenv(1) })
env.require = function(n)
	local m = Stubs[n]
	assert(m ~= nil, "unstubbed module " .. tostring(n))
	return m
end
local f, err = loadstring(src, "=Bazaar")
assert(f, err)
setfenv(f, env)
local B = f()

for _, n in ipairs({ "FlNews", "YsLv", "YsStep", "StSeen", "StRv", "StoryStep" }) do
	check("B." .. n .. " exists", type(B[n]) == "function")
end
if fail > 0 then
	-- wave 12: WarFund story hooks (web stOffer, stOfferDone, stPriya, stPriyaAns, B3/B4 echoes)
do
	local s = { days = 5, pol = { r = 2, c = "Chad" }, cash = 100 }
	local log = {}
	B.StOffer(s, { fr = "Government of Japan", ty = "gov", amt = 5e6, to = "Chad", vs = "Niger", k = "e" }, log)
	check("Mr Gray: office and minister", has(log, "Good afternoon, 👑 Leader. The office of Shingo Kurata has") and has(log, "take a firmer line with Niger"), log[1])
	log = {}
	B.StOffer(s, { fr = "Parcelia", ty = "co", amt = 1e6, to = "Chad", vs = "Niger", k = "w" }, log)
	check("Mr Gray: company figure", has(log, "Sasha Kovalenko of Parcelia") and has(log, "press on against"), log[1])
	for _ = 1, 3 do
		B.StOfferDone(s, { fr = "X" }, false, log)
	end
	check("3 declines: Nwosu thanks", has(log, "Dr Amara Nwosu") and s.story.rv.off.declined == 3)
	local n0 = #log
	B.StOfferDone(s, { fr = "X" }, false, log)
	local nw = 0
	for _, l in ipairs(log) do
		nw += l:find("Nwosu", 1, true) and 1 or 0
	end
	check("Nwosu only once", nw == 1 and #log == n0 + 1)
	local t = { days = 10, cash = 100 }
	local lg = {}
	for i = 1, 3 do
		B.StOfferDone(t, { fr = "Y", amt = i * 1e6, to = "A", vs = "B" }, true, lg)
	end
	check("3rd taken: Priya calls", has(lg, "Priya Lindqvist") and t.story.rv.pc and t.story.rv.pc.d == 10 and t.cash == 100)
	check("answer no comment", B.StPriyaAns(t, false, lg) == true and t.story.rv.pc == nil)
	check("no call: refused", B.StPriyaAns(t, true, lg) == false)
	t.story.rv.off.pr = 0
	lg = {}
	B.StEcho(t, lg, function(a, b) return a == "A" and b == "B" end)
	check("echo on war: Counting House + Priya", has(lg, "Counting House") and has(lg, "tied to A and B"))
	local q = { 0.1, 0 }
	local ok = B.StPriyaAns(t, true, lg, function() return table.remove(q, 1) or 0 end)
	check("talk: Ines leak at 35%", ok and has(lg, "Ines Barros (leak)") and t.story.rv.off.il == 30)
	t.days = 20
	B.StEcho(t, lg, function() return false end)
	check("echoes expire after 3 days", #t.story.rv.ech == 0)
	local old = { days = 1 }
	check("old save: no Priya call", B.StPriyaAns(old, true, {}) == false)
end
-- wave 14 §27: all fault-line rows (web FL), generals (stBattle), conquest (stConq), liberation (stFree), occupation (stOcc)
do
	check("Europe row tense (filtered by @UK,France)", B.FlNews("Germany", "Poland", 1, {}) == 'Ewa Kowalczyk accuses Matthias Brandl of pipeline "games"', B.FlNews("Germany", "Poland", 1, {}))
	check("Europe row war", B.FlNews("France", "Germany", 4, { fav = "Germany" }) == "Europe at war: Germany and France exchange fire. Kerem Aydınlı calls for talks", B.FlNews("France", "Germany", 4, { fav = "Germany" }))
	check("USA-Canada row: Canada line", B.FlNews("Canada", "USA", 1, {}):find("taxes cloud traffic") ~= nil)
	check("no real brands in any row", B.FlNews("USA", "Canada", 1, {}):find("Amazon") == nil and B.FlNews("USA", "Canada", 2, {}):find("Walmart") == nil)
	local tk = B.FlNews("Greece", "Türkiye", 1, {})
	check("Bosporus row: Türkiye either side", tk:find("Drone sales") ~= nil, tk)
	check("Gulf row brink", B.FlNews("UAE", "Saudi Arabia", 3, {}):find("Fujairah") ~= nil)
	local s = { days = 10, pol = { c = "USA" } }
	local log = {}
	local w = { a = "USA", b = "Canada", id = 7 }
	local c = Data.Cities[1]
	B.StBattle(s, log, w, "USA", c, 1)
	check("general speaks on capture", #log == 1 and log[1]:find("General Dana Reyes after taking " .. c.name, 1, true) ~= nil, log[1])
	B.StBattle(s, log, w, "USA", c, 0)
	check("one line per war per 5 days", #log == 1)
	s.days = 15
	B.StBattle(s, log, w, "USA", c, 0)
	check("after 5 days: hold line", #log == 2 and log[2]:find("holding") ~= nil)
	B.StBattle(s, log, { a = "Chad", b = "Niger" }, "Chad", c, 1)
	check("no general: silent", #log == 2)
	log = {}
	B.StConq(s, log, "China", "Japan", "USA")
	check("conquest: general + exile minister", #log == 2 and log[1]:find("General Gao Wenbo", 1, true) ~= nil and log[2]:find("Shingo Kurata, from exile in Istanbul", 1, true) ~= nil, log[1])
	log = {}
	B.StConq(s, log, "Chad", "Niger", "USA")
	check("conquest without general", #log == 1 and log[1]:find("Chad takes control of Niger", 1, true) ~= nil)
	log = {}
	B.StFree(s, log, "Niger", "Chad")
	check("liberation line", log[1]:find("Niger is free again", 1, true) ~= nil)
	log = {}
	local o = { calm = 1, resist = 19.6 }
	B.StOcc(s, log, "Mexico", o, 12, " · ⏳ ~11h left", { Mexico = o })
	check("occupation calm line from the general", #log == 1 and log[1]:find("Dana Reyes", 1, true) ~= nil and log[1]:find("down to 20%", 1, true) ~= nil and log[1]:find("11h left", 1, true) ~= nil, log[1])
	B.StOcc(s, log, "Mexico", o, 12, "", { Mexico = o })
	check("once a day", #log == 1)
	o.calm = 6
	B.StOcc(s, log, "Mexico", o, 12, "", { Mexico = o })
	check("half-way line", #log == 2 and log[2]:find("6 h until Mexico is ours", 1, true) ~= nil, log[2])
	s.story.oc.Gone = { d = 1 }
	o.calm = 7
	B.StOcc(s, log, "Mexico", o, 12, "", { Mexico = o })
	check("no line between beats", #log == 2)
end
print(("story: %d passed, %d failed"):format(pass, fail))
	error("story API missing")
end

local function deep(a)
	if type(a) ~= "table" then
		return a
	end
	local t = {}
	for k, v in pairs(a) do
		t[k] = deep(v)
	end
	return t
end
local function same(a, b)
	if type(a) ~= type(b) then
		return false
	end
	if type(a) ~= "table" then
		return a == b
	end
	for k, v in pairs(a) do
		if not same(v, b[k]) then
			return false
		end
	end
	for k in pairs(b) do
		if a[k] == nil then
			return false
		end
	end
	return true
end
local function has(log, pat)
	for _, l in ipairs(log) do
		if l:find(pat, 1, true) then
			return true
		end
	end
	return false
end

-- fault-line text
do
	local t = B.FlNews("China", "Japan", 2, {})
	check("YS hostile line", t:find("Kestrel Shoal") ~= nil or t:find("Our waters") ~= nil, t)
	check("YS order: Japan first (A earlier in the row)", B.FlNews("China", "Japan", 2, {}):find("Japan and China") ~= nil)
	local w = B.FlNews("China", "Japan", 4, { fav = "China" })
	check("war line fav", w:find("China and Japan exchange fire") ~= nil, w)
	check("no real brand names", B.FlNews("Japan", "South Korea", 4, {}):find("Toyota") == nil)
	check("generic row", B.FlNews("Egypt", "Mexico", 1, {}):find("^Old wounds: Egypt recalls its ambassador from ") ~= nil)
	check("generic war empty", B.FlNews("Egypt", "Mexico", 4, {}) == "")
end

local function world(v, wars)
	return { days = 100, wf = { tens = { ["China|Japan"] = { v = v, f = { China = 500, Japan = 100 } } }, cr = {}, mine = {} }, wars = wars or {}, dip = { ruler = {} } }
end

-- beats follow tension stage; narration only
do
	local s = world(30)
	local before = { deep(s.wf), deep(s.wars), deep(s.dip) }
	local log = {}
	B.YsStep(s, false, log)
	local ys = s.story.ys
	check("starts at Shoal", ys.st == 1 and ys.pair == "China|Japan" and ys.d0 == 100, ys.st)
	check("fav from funding", ys.fav == "China")
	check("beat 1 Japan line", has(log, "yen and won wobble, Kaizo Motors shares dip"))
	check("first step wrote nothing", same(s.wf, before[1]) and same(s.wars, before[2]) and same(s.dip, before[3]))
	s.wf.tens["China|Japan"].v = 85
	before = { deep(s.wf), deep(s.wars), deep(s.dip) }
	log = {}
	B.YsStep(s, false, log)
	check("jumps to Mobilisation", ys.st == 3)
	check("beat 2 Talia", has(log, "Talia Okonjo, Busan"))
	check("beat 3 Counting House", has(log, "$600 in anonymous money"))
	check("no tension written", same(s.wf, before[1]) and same(s.wars, before[2]) and same(s.dip, before[3]))
	-- war
	s.wars = { { a = "Japan", b = "China", l = 4, att = "Japan" } }
	local w0 = deep(s.wars)
	log = {}
	B.YsStep(s, false, log)
	check("war beat", ys.st == 4 and ys.fav == "Japan")
	check("war line", has(log, "Japan and China exchange fire") and has(log, "Funds cleared by the Notary"))
	check("war unchanged", same(s.wars, w0))
	-- ceasefire: w.l 2 -> frozen line
	s.wars[1].l = 2
	log = {}
	B.YsStep(s, false, log)
	check("aftermath frozen", ys.st == 5 and ys.ch.e == "f" and has(log, "shaky ceasefire"))
	check("war level not touched", s.wars[1].l == 2)
	s.days = 104
	log = {}
	B.YsStep(s, false, log)
	check("epilogue", ys.ch.l == 1 and has(log, "Nobody here calls it peace"))
	s.days = 108
	B.YsStep(s, false, {})
	check("back to dormant, 40-day cooldown", ys.st == 0 and ys.pair == nil and ys.cd == 148)
	s.days = 147
	B.YsStep(s, false, {})
	check("cooldown holds", ys.st == 0)
	s.days = 148
	s.wars = {}
	B.YsStep(s, false, {})
	check("new run after cooldown", ys.st == 3)
end

-- cools off: 6 calm steps reset with a 15-day cooldown
do
	local s = world(30)
	B.YsStep(s, false, {})
	s.wf.tens["China|Japan"].v = 0
	for _ = 1, 5 do
		B.YsStep(s, false, {})
	end
	check("still running after 5", s.story.ys.st == 1)
	local log = {}
	B.YsStep(s, false, log)
	check("cooled", s.story.ys.st == 0 and s.story.ys.cd == 115 and has(log, "Yellow Sea cools"))
end

-- conquest ending and no start while one of the three is ruled
do
	local s = world(30)
	s.dip.ruler = { ["South Korea"] = "China" }
	B.YsStep(s, false, {})
	check("no start when ruled", s.story.ys.st == 0)
	s.dip.ruler = {}
	s.wars = { { a = "China", b = "Japan", l = 4 } }
	s.wf.tens = {}
	B.YsStep(s, false, {})
	check("no start on a war above level 1", s.story.ys.st == 0)
end

-- offline: quiet steps leave one summary line
do
	local s = world(85)
	s.story = { t = 0 }
	local log = {}
	B.StoryStep(s, log, 10 * 3600 + 5)
	check("caught up", s.story.ys.st == 3)
	check("quiet: no beat lines", not has(log, "Talia"))
	check("one summary", #log == 1 and log[1]:find("^World: while you were away the Yellow Sea went through The Shoal, The Incident, Mobilisation") ~= nil, log[1])
	local log2 = {}
	B.StoryStep(s, log2, 11 * 3600 + 5)
	check("summary only once", not has(log2, "while you were away"))
	check("step clock", s.story.t == 11 * 3600)
end

-- fault lines for other pairs (stSeen), at most 2, not the arc's own pair
do
	local s = { days = 5, wf = { tens = { ["Egypt|Mexico"] = { v = 30 }, ["China|Japan"] = { v = 60 } } }, wars = {} }
	s.story = { ys = { st = 2, pair = "China|Japan" } }
	local log = {}
	B.StSeen(s, false, log)
	check("seen line", has(log, "Old wounds: Egypt"))
	check("arc pair skipped", not has(log, "Kestrel") and not has(log, "Our waters"))
	check("seen stored", s.story.seen["Egypt|Mexico"] == 1 and s.story.seen["China|Japan"] == 2)
	log = {}
	B.StSeen(s, false, log)
	check("no repeat", #log == 0)
	s.wf.tens["Egypt|Mexico"] = nil
	B.StSeen(s, false, {})
	check("dropped when calm", s.story.seen["Egypt|Mexico"] == nil)
end

-- feud lines F1-F5
do
	local now = 1e6
	local s = { days = 10, rivals = { { cities = { 8 } }, { cities = { 8, 3 } }, { cities = {} }, { cities = {} }, { cities = {} }, { cities = {} }, { cities = {} }, { cities = {} } }, shops = { { city = 8 } }, wf = { tens = {}, cr = { { a = 1, b = 2, ["end"] = now + 5 * 3600 } } }, wars = {} }
	local cr0 = deep(s.wf.cr)
	local log = {}
	B.StRv(s, false, log, now)
	check("F1 snub", has(log, "Bramble Mart snubs Parcelia"))
	check("F1 marquee", has(log, "Vancouver delivers.") and has(log, "Houston delivers first."))
	check("feud list untouched", same(s.wf.cr, cr0))
	log = {}
	B.StRv(s, false, log, now)
	check("no repeat F1", #log == 0)
	s.days = 12
	log = {}
	B.StRv(s, false, log, now)
	check("F2 after 2 days", has(log, "money flows from the boardroom"))
	log = {}
	B.StRv(s, false, log, now + 4 * 3600 + 1)
	check("F4 last day", has(log, "CEOs shake hands"))
	log = {}
	B.StRv(s, false, log, now + 5 * 3600 + 1)
	check("F5 end", has(log, "rivalry is over"))
	local any = false
	for _ in pairs(s.story.rv.feud) do
		any = true
	end
	check("ended feud pruned", not any)
	-- feud against you
	local s2 = { days = 1, rivals = s.rivals, shops = { { city = 8 } }, wf = { tens = {}, cr = { { a = 1, b = -1, ["end"] = now + 9e5 } } }, wars = {} }
	log = {}
	B.StRv(s2, false, log, now)
	check("F1 vs you phone line", has(log, "We noticed.") and has(log, "Dale Pruett, Bramble Mart"))
	-- quiet counts
	local s3 = { days = 1, rivals = s.rivals, wf = { tens = {}, cr = { { a = 3, b = 7, ["end"] = now + 9e5 } } }, wars = {} }
	log = {}
	B.StRv(s3, true, log, now)
	check("quiet no lines", #log == 0 and s3.story.rv.sk.f == 1)
	B.StRv(s3, false, log, now)
	check("quiet summary", has(log, "boardroom rivalries went through 1 story beat"))
	-- second feud of the same pair within 30 days stays quiet
	local s4 = { days = 1, rivals = s.rivals, wf = { tens = {}, cr = { { a = 1, b = 2, ["end"] = now + 3600 * 2 } } }, wars = {} }
	B.StRv(s4, false, {}, now)
	s4.wf.cr = { { a = 1, b = 2, ["end"] = now + 3600 * 50 } }
	log = {}
	B.StRv(s4, false, log, now + 3600 * 3)
	check("repeat pair muted", not has(log, "snubs"))
end
do -- F2 needle trigger (web stNeedle): a needling donation by the feud's company fires F2 before 2 days pass
	local now = 1e6
	local rv = { { cities = { 8 } }, { cities = { 8, 3 } }, { cities = {} }, { cities = {} }, { cities = {} }, { cities = {} }, { cities = {} }, { cities = {} } }
	local s = { days = 10, rivals = rv, shops = {}, wf = { tens = {}, cr = { { a = 1, b = 2, ["end"] = now + 9e5 } } }, wars = {} }
	B.StRv(s, false, {}, now)
	s.days = 11
	local log = {}
	B.StRv(s, false, log, now)
	check("no F2 on day 1 without needle", not has(log, "money flows from the boardroom"))
	s.story.rv.nd["1"] = 11
	B.StRv(s, false, log, now)
	check("needle fires F2 early", has(log, "money flows from the boardroom"))
	s.story.rv.nd["5"] = 1
	s.days = 30
	B.StRv(s, false, {}, now)
	check("old needles pruned", s.story.rv.nd["5"] == nil)
end

-- wave 12: WarFund story hooks (web stOffer, stOfferDone, stPriya, stPriyaAns, B3/B4 echoes)
do
	local s = { days = 5, pol = { r = 2, c = "Chad" }, cash = 100 }
	local log = {}
	B.StOffer(s, { fr = "Government of Japan", ty = "gov", amt = 5e6, to = "Chad", vs = "Niger", k = "e" }, log)
	check("Mr Gray: office and minister", has(log, "Good afternoon, 👑 Leader. The office of Shingo Kurata has") and has(log, "take a firmer line with Niger"), log[1])
	log = {}
	B.StOffer(s, { fr = "Parcelia", ty = "co", amt = 1e6, to = "Chad", vs = "Niger", k = "w" }, log)
	check("Mr Gray: company figure", has(log, "Sasha Kovalenko of Parcelia") and has(log, "press on against"), log[1])
	for _ = 1, 3 do
		B.StOfferDone(s, { fr = "X" }, false, log)
	end
	check("3 declines: Nwosu thanks", has(log, "Dr Amara Nwosu") and s.story.rv.off.declined == 3)
	local n0 = #log
	B.StOfferDone(s, { fr = "X" }, false, log)
	local nw = 0
	for _, l in ipairs(log) do
		nw += l:find("Nwosu", 1, true) and 1 or 0
	end
	check("Nwosu only once", nw == 1 and #log == n0 + 1)
	local t = { days = 10, cash = 100 }
	local lg = {}
	for i = 1, 3 do
		B.StOfferDone(t, { fr = "Y", amt = i * 1e6, to = "A", vs = "B" }, true, lg)
	end
	check("3rd taken: Priya calls", has(lg, "Priya Lindqvist") and t.story.rv.pc and t.story.rv.pc.d == 10 and t.cash == 100)
	check("answer no comment", B.StPriyaAns(t, false, lg) == true and t.story.rv.pc == nil)
	check("no call: refused", B.StPriyaAns(t, true, lg) == false)
	t.story.rv.off.pr = 0
	lg = {}
	B.StEcho(t, lg, function(a, b) return a == "A" and b == "B" end)
	check("echo on war: Counting House + Priya", has(lg, "Counting House") and has(lg, "tied to A and B"))
	local q = { 0.1, 0 }
	local ok = B.StPriyaAns(t, true, lg, function() return table.remove(q, 1) or 0 end)
	check("talk: Ines leak at 35%", ok and has(lg, "Ines Barros (leak)") and t.story.rv.off.il == 30)
	t.days = 20
	B.StEcho(t, lg, function() return false end)
	check("echoes expire after 3 days", #t.story.rv.ech == 0)
	local old = { days = 1 }
	check("old save: no Priya call", B.StPriyaAns(old, true, {}) == false)
end
print(("story: %d passed, %d failed"):format(pass, fail))
if fail > 0 then
	error("story tests failed")
end
