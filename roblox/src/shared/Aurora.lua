-- Station Aurora shared parts across every Roblox server (wave 10). Web systems (index.html ~17313-17340):
--   antAlarm (Firestore balarm): a non-cleared player opening the restricted facility trips an intruder alarm (at most once a minute per
--     player) that every moderator online sees ("🚨 Intruder alert: X tried to reach Station Aurora").
--   bchat k = "c": a moderator calls a meeting; every other moderator online gets "📣 X called a meeting in Station Aurora".
--   bwarn/{uid}: a moderator sends a warning to a player; the player sees it once ("⚠ Warning from the Meridian moderators (X): ...")
--     the next time their server looks (live ping, join, or every 60 s), then it is deleted.
-- Roblox: moderators = the dev account (Economy.IsDev), as for the bunker itself. Warning text is filtered with TextService
--   (FilterStringAsync from the moderator, GetNonChatStringForBroadcastAsync) before it is stored; if filtering fails nothing is sent.
-- Stores: MessagingService "meridia_ant" (alarm / call / warning ping); DataStore "meridia_bwarn_v1" key "w<UserId>" = {q = {{id, n, t, at}}}
--   (at most 5 waiting; the recipient's server removes the ones it showed: one UpdateAsync when there is something to show).
local A = { KEY = "ant", GAP = 60, QMAX = 5, LEN = 300 }
local function clean(x, n)
	return (tostring(x or ""):gsub("[%c<>&\"]", " ")):sub(1, n or 20)
end
A.clean = clean
-- pure: add a warning to an inbox doc (nil when full)
function A.Push(old, w)
	local d = type(old) == "table" and old or {}
	d.q = type(d.q) == "table" and d.q or {}
	if #d.q >= A.QMAX then
		return nil
	end
	table.insert(d.q, w)
	return d
end
-- pure: drop the shown ids
function A.Drop(old, ids)
	local d = type(old) == "table" and old or {}
	local q = {}
	for _, w in ipairs(type(d.q) == "table" and d.q or {}) do
		if type(w) == "table" and not ids[w.id] then
			table.insert(q, w)
		end
	end
	d.q = q
	return d
end
-- pure: throttle gate
function A.Gate(tbl, key, now, gap)
	if now - (tbl[key] or -1e9) < gap then
		return false
	end
	tbl[key] = now
	return true
end

local srv
function A.Act(s, ctx, a, x, y)
	if not srv then
		return false, "Station Aurora's network is offline here"
	end
	return srv(s, ctx, a, x, y)
end

function A.Install(deps)
	local Players = game:GetService("Players")
	local Http = game:GetService("HttpService")
	local Msg = game:GetService("MessagingService")
	local TS = game:GetService("TextService")
	local ds
	pcall(function()
		ds = game:GetService("DataStoreService"):GetDataStore("meridia_bwarn_v1")
	end)
	local gate = {}
	local function pub(v)
		return pcall(function()
			Msg:PublishAsync("meridia_ant", Http:JSONEncode(v))
		end)
	end
	local function toMods(line, except)
		for p, s in pairs(deps.states) do
			if deps.dev(p) and p.UserId ~= except then
				deps.report(p, s, { line })
			end
		end
	end
	local check -- recipient sweep
	local function onMsg(v)
		if type(v) ~= "table" then
			return
		end
		if v.k == "a" then
			toMods(("🚨 Intruder alert: %s tried to reach Station Aurora"):format(clean(v.n)), nil)
		elseif v.k == "c" then
			toMods(("📣 %s called a meeting in Station Aurora"):format(clean(v.n)), tonumber(v.u))
		elseif v.k == "w" and tonumber(v.u) then
			for _, p in ipairs(Players:GetPlayers()) do
				if p.UserId == tonumber(v.u) then
					task.spawn(check, p)
				end
			end
		end
	end
	pcall(function()
		Msg:SubscribeAsync("meridia_ant", function(m)
			local ok, v = pcall(Http.JSONDecode, Http, m.Data)
			if ok then
				onMsg(v)
			end
		end)
	end)
	local busy = {}
	check = function(p)
		local s = deps.states[p]
		if not (ds and s) or busy[p] then
			return
		end
		busy[p] = true
		local ok, d = pcall(function()
			local o = Instance.new("DataStoreGetOptions")
			o.UseCache = false
			return ds:GetAsync("w" .. p.UserId, o)
		end)
		if ok and type(d) == "table" and type(d.q) == "table" and #d.q > 0 then
			local ids, lines = {}, {}
			for _, w in ipairs(d.q) do
				if type(w) == "table" and w.id then
					ids[w.id] = true
					table.insert(lines, ("⚠ Warning from the Meridian moderators (%s): %s"):format(clean(w.n), clean(w.t, A.LEN)))
				end
			end
			local okD = pcall(function()
				ds:UpdateAsync("w" .. p.UserId, function(old)
					return A.Drop(old, ids)
				end)
			end)
			if okD and deps.states[p] == s and #lines > 0 then
				deps.report(p, s, lines) -- shown once: only after the delete went through
			end
		end
		busy[p] = nil
	end
	srv = function(s, ctx, a, x, y)
		local p = ctx.player
		if not p then
			return false, "Not ready"
		end
		local dev = deps.dev(p)
		if a == "alarm" then
			if dev then
				return true, ""
			end
			if A.Gate(gate, "a" .. p.UserId, os.clock(), A.GAP) then
				pub({ k = "a", n = clean(p.Name) })
			end
			return true, "🔒 Restricted airspace: only moderators can land at this facility"
		end
		if not dev then
			return false, "🔒 Moderator clearance required"
		end
		if a == "call" then
			if not A.Gate(gate, "c" .. p.UserId, os.clock(), A.GAP) then
				return false, "You called a meeting less than a minute ago"
			end
			pub({ k = "c", n = clean(p.Name), u = p.UserId })
			return true, "📣 Meeting called: every moderator online is told"
		elseif a == "warn" then
			if not ds then
				return false, "Warnings need DataStores"
			end
			local who, txt = clean(x, 20), tostring(y or ""):sub(1, A.LEN)
			if who == "" or #txt < 2 then
				return false, "Name a player and write the warning"
			end
			if not A.Gate(gate, "w" .. p.UserId, os.clock(), 10) then
				return false, "One warning every 10 s"
			end
			local okU, uid = pcall(function()
				return Players:GetUserIdFromNameAsync(who)
			end)
			if not okU or not tonumber(uid) then
				return false, "No player called " .. who
			end
			local okF, f = pcall(function()
				return TS:FilterStringAsync(txt, p.UserId):GetNonChatStringForBroadcastAsync()
			end)
			if not okF or type(f) ~= "string" then
				return false, "The warning couldn't be checked by the text filter; not sent"
			end
			local w = { id = Http:GenerateGUID(false), n = clean(p.Name), t = f, at = os.time() }
			local full = false
			local okW = pcall(function()
				ds:UpdateAsync("w" .. uid, function(old)
					local d = A.Push(old, w)
					full = d == nil
					return d
				end)
			end)
			if not okW then
				return false, "Couldn't send the warning, try again"
			end
			if full then
				return false, who .. " already has 5 unread warnings"
			end
			pub({ k = "w", u = uid })
			return true, "⚠ Warning sent to " .. who
		end
		return false, "Unknown action"
	end
	task.spawn(function()
		while true do
			task.wait(60)
			for _, p in ipairs(Players:GetPlayers()) do
				if deps.joinOk == nil or deps.joinOk(p) then
					pcall(check, p)
				end
			end
		end
	end)
	Players.PlayerRemoving:Connect(function(p)
		busy[p] = nil
	end)
end

-- ===== client: extra rows under the Station Aurora screen (Main.client.lua "ant" app) =====
local ui = { t = -1e9, who = "", txt = "" }
function A.UI(body, kit)
	local T = kit.T
	if not kit.dev then
		-- web antTap -> antAlarm: opening the facility as a normal player trips the moderators' alarm (client asks at most once a minute)
		if os.clock() - ui.t >= A.GAP then
			ui.t = os.clock()
			task.defer(kit.act, "more", "ant", "alarm")
		end
		return
	end
	kit.text(body, "Moderator tools", 13, T.ink, kit.BOLD, 4)
	local br = kit.buttons(body, 5)
	kit.pill(br, "📣 Call a meeting", "solid", function()
		kit.act("more", "ant", "call")
	end)
	local function box(ph, val, order, cb)
		local b = Instance.new("TextBox")
		b.Text, b.PlaceholderText, b.ClearTextOnFocus, b.TextSize, b.Font = val, ph, false, 13, kit.SANS
		b.TextColor3, b.BackgroundColor3, b.Size, b.LayoutOrder = Color3.new(1, 1, 1), Color3.fromRGB(11, 18, 32), UDim2.new(1, 0, 0, 32), order
		b.FocusLost:Connect(function()
			cb(b.Text)
		end)
		b.Parent = body
	end
	box("Player name", ui.who, 6, function(v)
		ui.who = v
	end)
	box("Warning text (filtered by Roblox)", ui.txt, 7, function(v)
		ui.txt = v
	end)
	local wr = kit.buttons(body, 8)
	kit.pill(wr, "⚠ Send warning", "solid", function()
		kit.act("more", "ant", "warn", ui.who, ui.txt)
	end)
end
return A
