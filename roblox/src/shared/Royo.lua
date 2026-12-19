-- Royalty offers between players (web royOfferPub / royoListen / royoOpen / royTake / royCancel, Firestore royoffer/{cityId}).
-- An ended rebuild-royalty deal goes up for grabs; any other player in government can take it over for the same price and is
-- then paid ROY (1%) of it every game day while an AI governs that country (Civil.Income). Web: the take deletes the offer in a
-- transaction so only one player gets it; the taker's cash is spent (it goes to nobody, as on the web).
-- Roblox: one DataStore record meridia_royo_v1 key "o" = { ["<ci>"] = {n, amt, by, name, at, tk, tt} } written with UpdateAsync.
--   Cancel (Civil royx) queues s.royp[ci] = {n, amt}; the server publishes it (Pub).
--   Take (Civil royt) checks the server's own copy of the board, spends the cash into escrow s.royq[ci] = {n, amt, at} and saves;
--   the server then marks the offer taken by its uid (Take: refused when already taken), and settles from what the record says
--   (Resolve: won = deal granted, lost = escrow refunded, retry = write again later). Escrow is settled exactly once (Settle).
-- Never trusts client numbers: the price comes from the server's board copy and again from the record itself.
local Shared = script.Parent
local Data = require(Shared:WaitForChild("GameData"))
local R = { KEY = "royo", TTL = 86400, LIST = {}, RATE = 0.01 }

local function C(ci)
	ci = tonumber(ci)
	return ci and ci == math.floor(ci) and Data.Cities[ci] and ci or nil
end
-- web royOfferPub: {n, amt, by, name, at}; a newer cancel of the same city replaces the old offer (web .set)
function R.Pub(doc, ci, r, uid, name, now)
	doc = type(doc) == "table" and doc or {}
	ci = C(ci)
	local amt = type(r) == "table" and tonumber(r.amt)
	if not ci or not amt or amt ~= amt or amt <= 0 or amt > 1e15 or not tonumber(uid) then
		return doc
	end
	doc[tostring(ci)] = { n = tostring(r.n or ""):sub(1, 40), amt = math.floor(amt + 0.5), by = tonumber(uid), name = tostring(name or "Tycoon"):sub(1, 20), at = now }
	R.Prune(doc, now)
	return doc
end
-- taken offers stay a day so the taker's server can read who won, then go
function R.Prune(doc, now)
	for k, o in pairs(doc) do
		if type(o) ~= "table" or not C(k) or (o.tk and (now - (tonumber(o.tt) or 0)) > R.TTL) then
			doc[k] = nil
		end
	end
	return doc
end
-- the transaction: refused when gone, taken, my own, or the price changed since I paid
function R.Take(doc, ci, me, amt, now)
	doc = type(doc) == "table" and doc or {}
	local o = doc[tostring(ci)]
	if type(o) ~= "table" or o.tk or o.by == me or o.amt ~= amt then
		return doc, false
	end
	o.tk, o.tt = me, now
	return doc, true
end
-- after a write (or a failed one): what the record says about my escrow
function R.Resolve(doc, ci, me, q)
	local o = type(doc) == "table" and doc[tostring(ci)]
	if type(o) == "table" and o.tk == me then
		return "won"
	end
	if type(o) == "table" and not o.tk and o.by ~= me and o.amt == q.amt then
		return "retry"
	end
	return "lost"
end
-- web royoListen + royoOpen: offers on known cities, not taken, not mine, not a deal I already hold or am taking
function R.List(doc)
	local a = {}
	for k, o in pairs(type(doc) == "table" and doc or {}) do
		if type(o) == "table" and C(k) and not o.tk and (tonumber(o.amt) or 0) > 0 then
			table.insert(a, { ci = tonumber(k), n = o.n, amt = o.amt, by = o.by, name = o.name })
		end
	end
	table.sort(a, function(x, y)
		return x.ci < y.ci
	end)
	return a
end
function R.Open(list, me, s)
	local out = {}
	for _, o in ipairs(list or {}) do
		local k = tostring(o.ci)
		if o.by ~= me and not (type(s.roy) == "table" and s.roy[k]) and not (type(s.royq) == "table" and s.royq[k]) then
			table.insert(out, o)
		end
	end
	return out
end
-- web royTake (cash check, government check), server side: the price is the board's, never the client's
function R.Escrow(s, ci, me, list, now)
	ci = C(ci)
	if not ci then
		return false, "Unknown city"
	end
	if not (s.pol and (s.pol.r or -1) >= 0) then
		return false, "Only a government office holder can take royalty deals"
	end
	local o
	for _, x in ipairs(R.Open(list, me, s)) do
		if x.ci == ci then
			o = x
		end
	end
	if not o then
		return false, "That deal is no longer up for grabs"
	end
	if (s.cash or 0) < o.amt then
		return false, "You need more cash to take this deal"
	end
	s.cash -= o.amt
	s.royq = type(s.royq) == "table" and s.royq or {}
	s.royq[tostring(ci)] = { n = o.n, amt = o.amt, at = now }
	return true, ("Taking over the royalty deal for %s…"):format(Data.Cities[ci].name)
end
-- settle one escrow exactly once: won = deal, lost = refund
function R.Settle(s, ci, res, now, log)
	local k = tostring(ci)
	local q = type(s.royq) == "table" and s.royq[k]
	if not q or (res ~= "won" and res ~= "lost") then
		return false
	end
	s.royq[k] = nil
	local c = Data.Cities[tonumber(ci)]
	if res == "won" then
		s.roy = type(s.roy) == "table" and s.roy or {}
		s.roy[k] = { n = q.n, amt = q.amt, t = now }
		if log then
			log(("You took over the rebuild royalty deal for %s"):format(c and c.name or "?"))
		end
	else
		s.cash = (s.cash or 0) + q.amt
		if log then
			log(("Someone else took the royalty deal for %s first; refunded"):format(c and c.name or "?"))
		end
	end
	return true
end
-- cancel: queue the publish (Civil royx)
function R.Queue(s, ci, r)
	s.royp = type(s.royp) == "table" and s.royp or {}
	s.royp[tostring(ci)] = { n = r.n, amt = r.amt }
end

function R.Install(deps, uidOf)
	local RS = game:GetService("ReplicatedStorage")
	local Http = game:GetService("HttpService")
	local Players = game:GetService("Players")
	local ds
	pcall(function()
		ds = game:GetService("DataStoreService"):GetDataStore("meridia_royo_v1")
	end)
	if not ds then
		return
	end
	local function upd(fn)
		local out
		local ok = pcall(function()
			out = ds:UpdateAsync("o", function(old)
				return fn(type(old) == "table" and old or {})
			end)
		end)
		return ok, out
	end
	local function publish(doc)
		R.LIST = R.List(doc)
		pcall(function()
			RS:SetAttribute("Royo", Http:JSONEncode(R.LIST))
		end)
	end
	task.spawn(function()
		while true do
			local ok, doc = pcall(function()
				return ds:GetAsync("o")
			end)
			if ok then
				publish(doc)
			end
			local now = os.time()
			for _, p in ipairs(Players:GetPlayers()) do
				local s = deps.states[p]
				local uid = p.UserId
				if s and (not deps.joinOk or deps.joinOk(p)) then
					pcall(function()
						for k, r in pairs(table.clone(type(s.royp) == "table" and s.royp or {})) do
							local w = upd(function(d)
								return R.Pub(d, k, r, uid, p.DisplayName, now)
							end)
							if w then
								s.royp[k] = nil
							end
						end
						for k, q in pairs(table.clone(type(s.royq) == "table" and s.royq or {})) do
							-- the escrow is saved before the shared write
							if deps.save(p, s) then
								local w, d = upd(function(d0)
									return (R.Take(d0, k, uid, q.amt, now))
								end)
								if w then
									local res = R.Resolve(d, k, uid, q)
									local log = {}
									if R.Settle(s, k, res, now, function(m)
										table.insert(log, m)
									end) then
										deps.save(p, s)
										if deps.report then
											deps.report(p, s, log)
										end
									end
									publish(d)
								end
							end
						end
					end)
				end
			end
			task.wait(60)
		end
	end)
end

return R
