-- Multiple named companies (index.html COCFG / coSt / coHr / coAcc / coNew / coWithdraw / coMove / coClose).
-- Each shop belongs to a company; its profit goes to that company's profits account
-- (losses are covered from personal cash). Withdraw profits to your personal account.
local Shared = script.Parent

local Companies = {}
Companies.CFG = { fee = 250000, max = 12, nm = 32 }

function Companies.State(s)
	local c = s.cos
	if type(c) ~= "table" or type(c.l) ~= "table" or #c.l == 0 then
		c = { l = { { id = "m", n = "My Company", bal = 0, rev = 0, pr = 0, wd = 0 } }, b = (c and c.b) or {}, nx = 1 }
		s.cos = c
	end
	c.b = c.b or {}
	return c
end
function Companies.Get(s, id)
	for _, x in ipairs(Companies.State(s).l) do
		if x.id == id then
			return x
		end
	end
	return nil
end
-- Company id of a shop (main company unless moved).
function Companies.Of(s, shopId)
	local c = Companies.State(s)
	local id = c.b[tostring(shopId)]
	return (id and Companies.Get(s, id)) and id or c.l[1].id
end
function Companies.Clean(n)
	n = tostring(n or ""):gsub("[<>\"'`&]", ""):gsub("%s+", " ")
	n = n:match("^%s*(.-)%s*$") or ""
	return n:sub(1, Companies.CFG.nm)
end
-- Per company, per real hour: revenue, profit, number of businesses.
function Companies.Hr(s)
	local HQ = require(Shared:WaitForChild("HQ"))
	local Retail = require(Shared:WaitForChild("Retail"))
	local Data = require(Shared:WaitForChild("GameData"))
	local o = {}
	for _, x in ipairs(Companies.State(s).l) do
		o[x.id] = { rev = 0, pr = 0, n = 0 }
	end
	for _, x in ipairs(s.shops or {}) do
		local r = o[Companies.Of(s, x.id)]
		if r then
			local p = HQ.ShopProfit(s, x)
			local b, c = Retail.ByKey[x.k], Data.Cities[x.city]
			local w = (b and c) and Retail.Wage(b, c, x.level or 1, s, x.city, x) or 0
			r.pr += p
			r.rev += math.max(0, p + w)
			r.n += 1
		end
	end
	return o
end
-- Pay h real hours of shop profit into the company accounts.
function Companies.Acc(s, h)
	local h2 = Companies.Hr(s)
	for _, x in ipairs(Companies.State(s).l) do
		local r = h2[x.id]
		if r then
			local p = r.pr * h
			x.bal += p
			x.pr += p
			x.rev += r.rev * h
			if x.bal < 0 then
				s.cash += x.bal
				x.bal = 0
			end
		end
	end
end
function Companies.Total(s)
	local t = 0
	for _, x in ipairs((s.cos and s.cos.l) or {}) do
		t += math.max(0, tonumber(x.bal) or 0)
	end
	return t
end

return Companies
