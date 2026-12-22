-- Stub tests for Shared/StreetLook.lua. Run from the repo root: luau roblox/tools/test_streetlook.luau
local SL = require("../src/shared/StreetLook")
local pass, fail = 0, 0
local function check(name, cond)
	if cond then pass += 1 else fail += 1; print("FAIL " .. name) end
end
check("planet off", SL.Want(nil, true) == false)
check("street on", SL.Want(3, true) == true)
check("room opened from the street off", SL.Want(3, false) == false)
local b = { Intensity = 1.2, Size = 36, Threshold = 0.9 }
local old = SL.Swap(b, SL.BLOOM)
check("swapped", b.Intensity == 1.6 and old.Intensity == 1.2)
SL.Restore(b, SL.BLOOM, old)
check("restored", b.Intensity == 1.2 and b.Size == 36 and b.Threshold == 0.9)
-- supermarket: Interior saves the street bloom and sets its own, then the camera changes and the look turns off
old = SL.Swap(b, SL.BLOOM)
local saved = { b.Intensity, b.Threshold }
b.Intensity, b.Threshold = 0.2, 1.8
SL.Restore(b, SL.BLOOM, old)
check("room bloom kept", b.Intensity == 0.2 and b.Threshold == 1.8 and b.Size == 36)
-- Exit puts the street values back, then the look turns on again; it must still know the planet's own values later
b.Intensity, b.Threshold = saved[1], saved[2]
check("planet bloom comes back after a room", (function()
	local o2 = SL.Swap(b, SL.BLOOM, old)
	SL.Restore(b, SL.BLOOM, o2)
	return b.Intensity == 1.2 and b.Threshold == 0.9
end)())
print(("streetlook: %d passed, %d failed"):format(pass, fail))
