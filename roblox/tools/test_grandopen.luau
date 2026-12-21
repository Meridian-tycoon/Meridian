-- Stub tests for Shared/GrandOpen.lua (Roblox-only grand opening ceremony): eligibility window, one per shop, boost cap and expiry,
-- badges, old saves. Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_grandopen.luau
local GO = require("../src/shared/GrandOpen")
local pass, fail = 0, 0
local function check(name, cond, extra)
	if cond then pass += 1 else fail += 1; print("FAIL " .. name .. (extra ~= nil and (" :: " .. tostring(extra)) or "")) end
end
local now = 1000000
check("old shop (no ot) not eligible", GO.Why({ id = 1 }, now, nil) ~= "")
check("new shop eligible", GO.Why({ id = 1, ot = now - 60 }, now, nil) == "")
check("window edge ok", GO.Why({ ot = now - GO.WINDOW }, now, nil) == "")
check("past window refused", GO.Why({ ot = now - GO.WINDOW - 1 }, now, nil) ~= "")
check("future stamp refused", GO.Why({ ot = now + 10 }, now, nil) ~= "")
check("second ceremony refused", GO.Why({ ot = now, go = 1 }, now, nil) ~= "")
check("busy host refused", GO.Why({ ot = now }, now, {}) ~= "")
check("boost 0", GO.Boost(0) == 0)
check("boost 1 = 2%", math.abs(GO.Boost(1) - 0.02) < 1e-9)
check("boost 3 = 6%", math.abs(GO.Boost(3) - 0.06) < 1e-9)
check("boost capped 10%", math.abs(GO.Boost(50) - 0.10) < 1e-9)
check("boost bad input", GO.Boost(-3) == 0 and GO.Boost(nil) == 0)
local x = { ot = now }
check("no boost mult 1", GO.Mult(x, now) == 1)
local host, v1, v2 = {}, {}, { bdg = { guest = 2 } }
local b = GO.Finish(host, x, { v1, v2 }, now)
check("finish boost 4%", math.abs(b - 0.04) < 1e-9)
check("mult live", math.abs(GO.Mult(x, now + 10) - 1.04) < 1e-9)
check("mult expires after LAST", GO.Mult(x, now + GO.LAST) == 1)
check("tampered gb capped", GO.Mult({ gb = 5, ge = now + 1 }, now) == 1 + GO.CAP)
check("host badge", host.bdg.host == 1)
check("guest badge", v1.bdg.guest == 1 and v2.bdg.guest == 3)
check("tags", GO.Tags(v2):find("×3") ~= nil and GO.Tags({}) == "")
local y = { ot = now }
check("no guests no boost", GO.Finish({}, y, {}, now) == 0 and y.gb == nil)
check("cooldown: never hosted", GO.Cool({}, now) == "")
check("cooldown: hosted 1 h ago", GO.Cool({ gol = now - 3600 }, now) ~= "")
check("cooldown: 24 h edge still blocked", GO.Cool({ gol = now - GO.WINDOW + 1 }, now) ~= "")
check("cooldown: after 24 h", GO.Cool({ gol = now - GO.WINDOW }, now) == "")
check("cooldown: future stamp ignored", GO.Cool({ gol = now + 50 }, now) == "")
check("cooldown: junk ignored", GO.Cool({ gol = "x" }, now) == "")
check("Close is safe before Install", pcall(GO.Close))
print(("%d passed, %d failed"):format(pass, fail))
