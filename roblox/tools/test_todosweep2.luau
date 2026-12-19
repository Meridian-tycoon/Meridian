-- Stub checks for the 2026-12-19 TODO sweep part 2: the dev market crash reaches every server (web world/mkt px._mktc) with a
-- wall-clock start time, the Space launch feed lists 10 per direction (web spFeed(now, ±1, 10)), the exchange dashboard Trade
-- button preselects the listing (IPOTrade.Pick).
-- Run from the repo root:
--   /tmp/dl/luau/luau roblox/tools/test_todosweep2.luau -a "$(grep -n 'MKT.crash\|mcGo\|meridia_rpl\|os.clock' roblox/src/server/Main.server.lua)" "$(grep -n 'Space.Feed(' roblox/src/client/Main.client.lua)" "$(cat roblox/src/shared/IPOTrade.lua)" "$(grep -n 'IPOTrade\")).Pick' roblox/src/shared/Dash.lua)"
local main, cli, ipt, dash = ...
local pass, fail = 0, 0
local function ok(c, n) if c then pass += 1 else fail += 1 print("FAIL " .. n) end end
ok(main:find("MKT.crash = os.clock()", 1, true) == nil, "crash start is not the server clock")
ok(main:find("(os.time() - MKT.crash) / 600", 1, true) ~= nil, "crash factor from wall-clock start")
ok(main:find('PublishAsync("meridia_rpl", { mc = t0 })', 1, true) ~= nil, "crash published to other servers")
ok(main:find("MKT.mcGo(d.mc)", 1, true) ~= nil, "crash adopted from other servers")
ok(main:find("t0 ~= MKT.crash and os.time() - t0 < 600", 1, true) ~= nil, "a crash is adopted once and only while it runs")
ok(cli:find("Space.Feed(now, 10, dir)", 1, true) ~= nil and cli:find("Space.Feed(now, 8", 1, true) == nil, "launch feed 10 per direction")
ok(ipt:find("function T.Pick(id)", 1, true) ~= nil, "IPOTrade.Pick")
ok(dash:find(".Pick, y.id)", 1, true) ~= nil, "dashboard Trade preselects the listing")
print(("todosweep2: %d passed, %d failed"):format(pass, fail))
