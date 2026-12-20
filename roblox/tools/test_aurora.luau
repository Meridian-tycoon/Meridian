-- Stub tests for Shared/Aurora.lua pure parts (web bwarn inbox, antAlarm once a minute): inbox push capped at 5, shown ids dropped once,
-- throttle gate. Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_aurora.luau -a "$(cat roblox/src/shared/Aurora.lua)"
local src = ...
assert(type(src) == "string" and #src > 500, "pass Aurora.lua source")
local pass, fail = 0, 0
local function check(n, c)
	if c then pass += 1 else fail += 1; print("FAIL " .. n) end
end
local f = assert(loadstring(src))
local A = f()
local d
for i = 1, 5 do
	d = A.Push(d, { id = "w" .. i, t = "x" })
end
check("five queued", #d.q == 5)
check("sixth refused", A.Push(d, { id = "w6" }) == nil)
d = A.Drop(d, { w1 = true, w3 = true })
check("dropped shown", #d.q == 3 and d.q[1].id == "w2")
check("drop again no-op", #A.Drop(d, { w1 = true }).q == 3)
local g = {}
check("gate first", A.Gate(g, "a1", 100, 60))
check("gate blocks", not A.Gate(g, "a1", 130, 60))
check("gate reopens", A.Gate(g, "a1", 161, 60))
check("clean", A.clean("a<b>\n\"c", 20) == "a b   c")
print(("aurora: %d passed, %d failed"):format(pass, fail))
