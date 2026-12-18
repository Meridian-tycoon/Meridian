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
	-- Mark's UserId goes here (it is not written anywhere in the repo yet). Until it is, dev rights come from DevUsernames below.
	DevUserIds = { 11329658657 },
	-- true = the place's owner (game.CreatorId when a user, not a group, owns the place) is a dev at once. Off by default: anyone who
	-- owns a copy of the place would get every dev power. Turn it on only in Mark's own place if the username lookup keeps failing.
	PlaceOwnerIsDev = false,
	-- Usernames work too; the server looks up their user id when it starts and retries until the lookup works (5 s doubling, then
	-- every 5 min for as long as the name is not found).
	DevUsernames = { "Vanzmtl" },
	-- Testing switch: true = dev accounts are treated as normal players by antitrust probes, fines and lobbying only
	-- (all other dev powers stay). Mark turned it on 2026-12-17 to test the probe card; set it back to false when done.
	AntitrustTestNoImmunity = false,
	-- Coming soon gate: while true, only dev accounts can play; everyone else sees a Coming soon screen.
	ComingSoon = true,
	ImportURL = "https://us-central1-meridian-world-players.cloudfunctions.net/rbxImport",
	-- Globe
	GlobeRadius = 160,
	GlobeCenter = Vector3.new(0, 260, 0),
	-- Not used any more: the planet is smooth terrain painted from WorldMap.
	EarthTexture = "",
}
