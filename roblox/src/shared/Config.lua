-- Settings for Meridia on Roblox. Change numbers here, not in the scripts.
return {
	StartCash = 50000,
	DaySeconds = 60, -- one game day (one production cycle) in real seconds
	SellSpread = 1.0, -- share of the base price you get when selling
	BuyMarkup = 1.15, -- what you pay over the base price when buying inputs
	NoDepositOutput = 0.5, -- mines in a city without that deposit produce at this rate
	MaxBusinessesPerPlayer = 60,
	DataStoreName = "MeridiaSave_v1",
	-- Roblox user ids allowed to import a web save ("Copy save for Roblox" in the web game's Dev tab).
	-- Find yours on your Roblox profile URL: roblox.com/users/<id>/profile
	DevUserIds = {},
	-- Usernames work too; the server looks up their user id when it starts.
	DevUsernames = { "Vanzmtl" },
	-- Globe
	GlobeRadius = 60,
	GlobeCenter = Vector3.new(0, 80, 0),
	-- Upload docs/roblox/earth.jpg to Roblox (Studio > Asset Manager > Import) and paste
	-- its id here, e.g. "rbxassetid://1234567890". Empty = plain blue planet.
	EarthTexture = "",
}
