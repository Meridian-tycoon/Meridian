-- Galaxy outposts and rebuild royalties, imported from the web save (web opTick / royIncome).
-- Not a full port: outposts arrive as their daily pay (web opBase) and royalties as the rebuild price.
-- Both pay once per game day (1 real hour), like the web. s.gal = {op={v,...}, roy={amt,...}, t}
local G = {}
local H = 3600
G.ROY = 0.01
G.AWAY = 7 -- days paid at most while away (web ICSCFG.away)
function G.Hr(s)
	local g = s.gal
	if type(g) ~= "table" then
		return 0
	end
	local t = 0
	for _, v in ipairs(g.op or {}) do
		t += v
	end
	for _, a in ipairs(g.roy or {}) do
		t += a * G.ROY
	end
	return t
end
function G.Tick(s)
	local g = s.gal
	if type(g) ~= "table" then
		return
	end
	local now = os.time()
	g.t = g.t or now
	local dt = math.min(G.AWAY * H, now - g.t)
	if dt < 60 then
		return
	end
	g.t = now
	local amt = math.floor(G.Hr(s) * dt / H)
	if amt > 0 then
		s.cash += amt
		g.earned = (g.earned or 0) + amt
	end
end
return G
