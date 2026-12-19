-- Client-only bank sheets (web obTabs2 "an" Analytics with obChart, and "cu" Customers with the obCust detail sheet), shown under the
-- Bank app. Charts are text sparklines (Roblox has no SVG): one bar per month, scaled to the series range. Lazily required.
-- ctx = {state, text, pill, section, buttons, money, T, SANS, MONO, repaint}
local Shared = script.Parent
local OB = require(Shared:WaitForChild("OBank"))

local U = {}
U.tab = nil -- "an" | "cu" | nil (client view state)
U.cu = 0 -- open customer id (0 = list)
local BARS = { "▁", "▂", "▃", "▄", "▅", "▆", "▇", "█" }
-- web obChart: one series as a sparkline (min includes 0, like the web), with the last value
function U.Spark(v)
	if #v < 2 then
		return nil
	end
	local mn, mx = 0, -math.huge
	for _, x in ipairs(v) do
		mn, mx = math.min(mn, x), math.max(mx, x)
	end
	if mx == mn then
		mx = mn + 1
	end
	local t = {}
	for _, x in ipairs(v) do
		table.insert(t, BARS[math.clamp(math.floor((x - mn) / (mx - mn) * 7 + 0.5) + 1, 1, 8)])
	end
	return table.concat(t)
end
local function risk(r)
	return OB.Risk(r)
end

function U.Render(body, n, c)
	local s, text, pill, section, buttons, money, T = c.state, c.text, c.pill, c.section, c.buttons, c.money, c.T
	local o = s.ob
	if type(o) ~= "table" then
		return n
	end
	local function nx()
		n += 1
		return n
	end
	local tb = buttons(body, nx())
	for _, k in ipairs({ { "an", "📈 Analytics" }, { "cu", "👥 Customers" } }) do
		pill(tb, k[2], U.tab == k[1] and "chipOn" or "chip", function()
			U.tab = U.tab ~= k[1] and k[1] or nil
			U.cu = 0
			c.repaint()
		end)
	end
	if U.tab == "an" then
		local hi = o.hist or {}
		local function chart(title, ser, f)
			section(body, title, nx())
			local any = false
			for _, x in ipairs(ser) do
				local sp = U.Spark(x.v)
				if sp then
					any = true
					text(body, ("%s  %s %s"):format(sp, x.n, (f or money)(x.v[#x.v])), 12, x.c or T.ink, c.MONO, nx())
				end
			end
			if not any then
				text(body, "Not enough months yet.", 12, T.muted, c.SANS, nx())
			end
		end
		local function col(k)
			local a = {}
			for _, x in ipairs(hi) do
				table.insert(a, tonumber(x[k]) or 0)
			end
			return a
		end
		chart("Monthly profit", { { n = "Profit", v = col("p"), c = T.good } })
		chart("Reserves vs deposits", { { n = "Reserves", v = col("r") }, { n = "Deposits", v = col("dep"), c = T.muted } })
		chart("Customers", { { n = "Customers", v = col("c") } }, function(v)
			return tostring(math.floor(v + 0.5))
		end)
		chart("Collections: write-offs vs recoveries", { { n = "Defaults", v = col("d"), c = T.bad }, { n = "Recovered", v = col("recov"), c = T.good } })
		local EH = (s.econ or {}).h or {}
		local b, phs = {}, {}
		for _, x in ipairs(EH) do
			table.insert(b, (x.b or 0) * 100)
			table.insert(phs, (OB.C.econ[x.ph] or {}).n or "?")
		end
		chart("Base rate", { { n = "Base", v = b } }, function(v)
			return ("%.2f%%"):format(v)
		end)
		if #phs > 0 then
			text(body, "Phases (oldest → newest): " .. table.concat(phs, " · "), 11, T.muted, c.SANS, nx())
		end
		-- web yearly summary (12 bank months a year)
		section(body, "Yearly summary", nx())
		local ys, order = {}, {}
		for _, x in ipairs(hi) do
			local y = math.floor(((x.m or 1) - 1) / 12) + 1
			if not ys[y] then
				ys[y] = { y = y, p = 0, d = 0, r = 0, n = 0 }
				table.insert(order, y)
			end
			local Q = ys[y]
			Q.p += x.p or 0
			Q.d += x.d or 0
			Q.r += x.recov or 0
			Q.n += 1
		end
		table.sort(order, function(a, b2)
			return a > b2
		end)
		for _, y in ipairs(order) do
			local Q = ys[y]
			text(body, ("Year %d%s · %s · write-offs %s · recovered %s"):format(y, Q.n < 12 and y == math.floor(((o.m or 1) - 1) / 12) + 1 and " (so far)" or "", money(Q.p), money(Q.d), money(Q.r)), 12, Q.p >= 0 and T.good or T.bad, c.SANS, nx())
		end
		if #order == 0 then
			text(body, "No full months yet", 12, T.muted, c.SANS, nx())
		end
	elseif U.tab == "cu" then
		local cm = OB.CustMap(o)
		local cu = U.cu ~= 0 and cm[U.cu]
		if cu then
			pill(buttons(body, nx()), "‹ All customers", "chip", function()
				U.cu = 0
				c.repaint()
			end)
			local p = cu.ph or {}
			section(body, ("%s %s · %s customer #%d"):format(cu.ty == "c" and "🏢" or "👤", cu.n, cu.ty == "c" and "Corporate" or "Personal", cu.id), nx())
			text(body, ("Credit score %d · risk %s (%d%%) · income %s/yr%s"):format(cu.cr or 0, risk(cu.risk or 0), math.floor((cu.risk or 0) * 100 + 0.5), money(cu.inc or 0), cu.dep and (" · deposit " .. money(cu.dep)) or ""), 12, T.ink, c.SANS, nx())
			text(body, ("Payments on time %d · missed %d · defaults %d"):format(p.ok or 0, p.late or 0, p.def or 0), 12, (p.def or 0) > 0 and T.bad or (p.late or 0) > 0 and T.muted or T.good, c.SANS, nx())
			if type(p.h) == "table" and #p.h > 0 then
				local d = {}
				for _, v in ipairs(p.h) do
					table.insert(d, ('<font color="#%s">▮</font>'):format(v > 0 and "4ade80" or v == 0 and "fbbf24" or "f87171"))
				end
				text(body, "Recent payments (oldest → newest)  " .. table.concat(d), 12, T.ink, c.SANS, nx())
			end
			local any = false
			for _, x in ipairs(o.loans or {}) do
				if x.cid == cu.id then
					any = true
					text(body, ("📄 %s of %s · %d mo @ %.2f%% · %s/mo%s"):format(money(x.bal), money(x.amt), x.term, x.rate * 100, money(x.pay), (x.miss or 0) > 0 and (" · " .. x.miss .. " missed") or ""), 12, T.ink, c.SANS, nx())
				end
			end
			for _, x in ipairs(o.cards or {}) do
				if x.cid == cu.id then
					any = true
					text(body, ("💳 %s / %s · APR %.2f%%%s"):format(money(x.bal), money(x.lim or 0), x.rate * 100, (x.miss or 0) > 0 and (" · " .. x.miss .. " missed") or ""), 12, T.ink, c.SANS, nx())
				end
			end
			for _, x in ipairs(o.dlog or {}) do
				if x.cid == cu.id then
					any = true
					text(body, ("%s Defaulted · %s · month %d"):format(x.src == "card" and "💳" or "📄", money(x.bal), x.m or 0), 12, T.bad, c.SANS, nx())
				end
			end
			if not any then
				text(body, "No credit with you", 12, T.muted, c.SANS, nx())
			end
		else
			local lk, corp, cr = {}, 0, 0
			for _, x in ipairs(o.loans or {}) do
				if x.cid then
					lk[x.cid] = (lk[x.cid] or 0) + 1
				end
			end
			for _, x in ipairs(o.cards or {}) do
				if x.cid then
					lk[x.cid] = (lk[x.cid] or 0) + 1
				end
			end
			local cs = o.customers or {}
			for _, x in ipairs(cs) do
				corp += x.ty == "c" and 1 or 0
				cr += x.cr or 0
			end
			section(body, ("%d customers · sample of %d (%d corporate) · avg credit %s"):format(o.nc or 0, #cs, corp, #cs > 0 and tostring(math.floor(cr / #cs + 0.5)) or "—"), nx())
			for i = #cs, math.max(1, #cs - 59), -1 do
				local x = cs[i]
				local p = x.ph or {}
				local r = buttons(body, nx())
				pill(r, ("%s %s · %s · credit %d · income %s/yr%s%s"):format(x.ty == "c" and "🏢" or "👤", x.n, risk(x.risk or 0), x.cr or 0, money(x.inc or 0), lk[x.id] and (" · %d account%s"):format(lk[x.id], lk[x.id] > 1 and "s" or "") or "", (p.late or 0) > 0 and (" · " .. p.late .. " missed") or ""), "chip", function()
					U.cu = x.id
					c.repaint()
				end)
			end
		end
	end
	return n
end

return U
