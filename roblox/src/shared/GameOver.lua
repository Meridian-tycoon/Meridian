-- Client: the GAME OVER card (web showGameOver 7722). Shown while s.dead is set; covers every screen. "Start a new game" asks
-- once more, then sends death/new (the server only wipes while dead, Shared/Death.lua). The developer also gets "Revive myself".
-- GameOver.Sync(s, dev) is called from Main.client's State handler.
local Shared = script.Parent
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local G = { gui = nil, sure = false }

local function mk(cls, props, parent)
	local o = Instance.new(cls)
	for k, v in pairs(props) do
		o[k] = v
	end
	o.Parent = parent
	return o
end
local function round(o, r)
	mk("UICorner", { CornerRadius = UDim.new(0, r) }, o)
	return o
end

function G.Sync(s, dev)
	local dead = type(s) == "table" and type(s.dead) == "table"
	if not dead then
		if G.gui then
			G.gui:Destroy()
			G.gui, G.sure = nil, false
		end
		return
	end
	if G.gui then
		return
	end
	local text = require(Shared:WaitForChild("Death")).Text(s) or ""
	local pg = Players.LocalPlayer:WaitForChild("PlayerGui")
	local gui = mk("ScreenGui", { Name = "GameOver", DisplayOrder = 1000, IgnoreGuiInset = true, ResetOnSpawn = false }, pg)
	G.gui = gui
	local back = mk("TextButton", { Text = "", AutoButtonColor = false, BackgroundColor3 = Color3.fromRGB(10, 0, 0), BackgroundTransparency = 0.08, Size = UDim2.fromScale(1, 1) }, gui)
	local card = round(mk("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(0, 360, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = Color3.fromHex("0f172a") }, back), 14)
	mk("UIStroke", { Color = Color3.fromHex("f43f5e"), Thickness = 2 }, card)
	mk("UIPadding", { PaddingTop = UDim.new(0, 20), PaddingBottom = UDim.new(0, 20), PaddingLeft = UDim.new(0, 20), PaddingRight = UDim.new(0, 20) }, card)
	mk("UIListLayout", { Padding = UDim.new(0, 8), HorizontalAlignment = Enum.HorizontalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder }, card)
	local n = 0
	local function label(t, size, col, font)
		n += 1
		return mk("TextLabel", { Text = t, TextSize = size, TextColor3 = col, Font = font or Enum.Font.Gotham, TextWrapped = true, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = n }, card)
	end
	local function button(t, col, fn)
		n += 1
		local b = round(mk("TextButton", { Text = t, TextSize = 15, Font = Enum.Font.GothamBold, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = col, Size = UDim2.new(1, 0, 0, 38), LayoutOrder = n }, card), 8)
		b.MouseButton1Click:Connect(function()
			fn(b)
		end)
		return b
	end
	label("☠", 44, Color3.new(1, 1, 1))
	label("GAME OVER", 22, Color3.fromHex("f43f5e"), Enum.Font.GothamBold)
	label(text, 14, Color3.fromHex("e6ebf5"))
	label("Your empire dies with you. Starting again erases this game and begins a fresh one. Your Roblox account stays.", 12, Color3.fromHex("9aa8bd"))
	local action = RS:WaitForChild("Remotes"):WaitForChild("Action")
	local why = label("", 13, Color3.fromHex("fbbf24")) -- the server's refusal (wave 6)
	local function ask(...)
		local ok, msg = action:InvokeServer(...)
		why.Text = ok == false and tostring(msg or "Refused") or ""
	end
	button("Start a new game", Color3.fromHex("1d4ed8"), function(b)
		if not G.sure then
			G.sure = true
			b.Text = "Tap again: erase this game and start over"
			b.BackgroundColor3 = Color3.fromHex("b91c1c")
			return
		end
		ask("death", "new", "RESTART")
	end)
	if dev then
		button("❤ Revive myself (dev)", Color3.fromHex("15803d"), function()
			ask("death", "revive")
		end)
	end
end
return G
