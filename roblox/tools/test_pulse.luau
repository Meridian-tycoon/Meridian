-- Stub tests for the wave 7 shared strike feed and government announcements (Shared/Pulse.lua; web sfPost / govAnn).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_pulse.luau
local P = require("../src/shared/Pulse")
local pass, fail = 0, 0
local function check(n, c)
	if c then pass += 1 else fail += 1; print("FAIL " .. n) end
end
local now = 1e9
local s = {}
check("player strike queued", P.Strike(s, "msl", "France", 3, false, nil, false, now))
check("20 s gap", not P.Strike(s, "msl", "France", 3, false, nil, false, now + 10))
check("after gap", P.Strike(s, "nuke", "France", 4, false, nil, false, now + 21))
check("ai ignores gap", P.Strike(s, "msl", "Spain", 4, true, "Spain government", true, now + 22))
for i = 1, 10 do P.Strike(s, "msl", "X", 1, false, nil, true, now + 30 + i) end
check("queue capped", #s.sfo == P.QMAX)
check("bad args", not P.Strike(s, "msl", "X", "1") and not P.Ann(s, "France", "hack"))
check("text cleaned", P.clean("<b>\"hi\"&") == "bhi")
check("ann", P.Ann(s, "France", "elect", nil, now))
-- drain with a store that fails first
local store, pubs, down = {}, 0, true
local st = {
	put = function(kind, key, rec) if down then return false end store[key] = rec return true end,
	pub = function() pubs += 1 end,
}
local out = P.Drain(st, s, 77, "Bob", now)
check("fail keeps queue", #out == 0 and #s.sfo == 5 and P.back[77] ~= nil)
down = false
check("backoff", #P.Drain(st, s, 77, "Bob", now + 1) == 0)
out = P.Drain(st, s, 77, "Bob", now + 10)
check("budget", #out == P.MAXW and #s.sfo == 0 and #s.gao == 0 and pubs == P.MAXW)
check("uid from server", out[1].u == 77 and out[6].name == "Bob" and out[6].how == "elect")
-- merge / validity
local recs = {}
for _, r in pairs(store) do table.insert(recs, r) end
table.insert(recs, { id = "bad", t = now, k = 5, c = 1 })
table.insert(recs, { id = "old", t = now - 5 * 86400, k = "msl", c = 1 })
local m = P.Merge({}, recs, 60, "s", now + 20)
check("merge filters", #m == 5)
check("newest first", m[1].t >= m[#m].t)
check("dedupe", #P.Merge(m, recs, 60, "s", now + 20) == 5)
check("key order", P.Key({ t = 10, id = "a" }) > P.Key({ t = 20, id = "a" }))
print(("%d passed, %d failed"):format(pass, fail))
