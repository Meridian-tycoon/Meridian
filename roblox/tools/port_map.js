// Builds roblox/PORTING.md: a map from each web-game system (index.html, the source of truth)
// to its Luau module, with live line numbers, plus an index of every top-level data/config table.
// Run from the repo root:  node roblox/tools/port_map.js
// Edit SYSTEMS below when a system is ported; never hand-edit PORTING.md.
const fs = require("fs"), path = require("path");
const root = path.join(__dirname, "..", "..");
const src = fs.readFileSync(path.join(root, "index.html"), "utf8").split("\n");
const find = name => {
  const re = new RegExp("(^|[\\s;])(const|let|var|function)\\s+" + name.replace(/[$]/g, "\\$") + "\\b");
  const i = src.findIndex(l => re.test(l));
  return i < 0 ? "?" : i + 1;
};
// status: done | partial | todo
const SYSTEMS = [
  ["Cities, deposits, prices", ["CITIES", "PRICE", "CITYCAP"], "Shared/GameData.lua (export_data.js)", "done"],
  ["Businesses (BIZ), levels, sites", ["BIZ", "MAXLV", "ONE_PER_CITY", "saleTick"], "Shared/GameData.lua, Shared/Economy.lua", "partial"],
  ["Life: needs, homes, jobs, shop items", ["COL", "JOBS", "HOMES", "ITEMS", "RENT", "WAGECUT"], "Shared/Life.lua", "done"],
  ["Education", ["EDU", "JREQ"], "Shared/Life.lua (HasEdu, EduCost, EduBlock), Life tab", "done"],
  ["Stock market (stocks, coins)", ["ASSETS", "mktStep", "trade", "MKT_LIM"], "Shared/Market.lua, phone Stocks app", "partial"],
  ["Hired carriers, trucking contracts, hubs, logistics center", ["LCO", "lcTake", "HU", "CARR", "carrierQuote", "runHired", "LU", "makeOffer", "runLogi"], "Shared/Logistics.lua, Shared/LogiCenter.lua, Depot Hire/Center tabs, phone Freight app", "partial"],
  ["Supermarket", ["SM_TIER", "smS", "smParts", "smHour", "smFill"], "Shared/Supermarket.lua, Business tab store panel", "partial"],
  ["Real estate developments", ["SKY", "skyQuote", "skyStep", "skyDay", "skyRent"], "Shared/RealEstate.lua, Business tab", "partial"],
  ["Disasters, insurance, seasons, lottery, sports clubs", ["GXCFG", "dzHit", "dzDay", "ssnMult", "ltDraw", "spSeason", "gxAct"], "Shared/WorldExtras.lua, phone Weather/Lottery/Sports", "partial"],
  ["Governments, laws, elections, lobbying, strikes, research licence", ["PARTIES", "LAWS", "lawMult", "govHour", "election", "lobby"], "Shared/Gov.lua, city Gov tab, phone Government", "partial"],
  ["City Market Leader and antitrust probes", ["MLD", "mlShare", "mlMult", "atFine", "lobbyScan", "mlFine", "mlAi", "mlCourt", "mlOpen", "mlHour", "mlAct", "mlLine"], "Shared/Antitrust.lua, city Business tab (share bar, probe answers). Every case is decided by the AI government (or the courts when you lead the country): the player-Leader case card (Firestore atc docs) and cartel turf are not ported", "partial"],
  ["Conflicts between countries, war damage, talks, arms, supply contracts", ["WARL", "warHour", "warAct", "wsupDay"], "Shared/War.lua, Gov tab + phone Government", "partial"],
  ["Player offices and military base", ["GOVCFG", "polRun", "polHour", "polSetTax", "MBACFG"], "Shared/Office.lua, Gov tab + phone Government", "partial"],
  ["Presidential computer government apps", ["PRESCFG", "presEo", "presBud", "presInvest", "presDip", "presRed", "PCW.eo", "PCW.nuke", "PCW.cc"], "Shared/Pres.lua, Shared/GovApps.lua, presidential computer", "partial"],
  ["Airline (planes, routes, hubs, upgrades) + Trucking/Airline dashboards", ["const ALP", "function airEst", "function airTick", "function axPlaneBuy", "function axAct", "function txRender"], "Shared/Airline.lua, Shared/Dash.lua (truck, air)", "done"],
  ["Your own bank (loans, cards, collections)", ["BANKCFG", "econMonth", "obMonth", "obGenApps", "obApprove", "obFound", "obCardMonth", "obCollect"], "Shared/OBank.lua, phone My Bank", "partial"],
  ["Underground hustles, gangs, turf, prison and bail", ["UGJ", "GANGS", "ugDo", "ugAct", "ugTick", "arrest"], "Shared/Underground.lua, phone Underground", "partial"],
  ["Space program (satellites, launches, registry)", ["SPC", "SPT", "spLaunch", "spAcc", "spAiAt"], "Shared/Space.lua, phone Space", "partial"],
  ["Moon colonies + asteroid mining", ["COLCFG", "COLT", "colSend", "colArrive", "colProd", "colAi", "ASTCFG", "astLaunch"], "Shared/Colony.lua, phone Space", "partial"],
  ["Anonymous war funding: tension meters, war budgets, AI donors, company feuds, backer offers (solo world)", ["WFCFG", "wfApply", "wfBreak", "wfHour", "WFHOT", "wfAI", "wfFeud", "wfFeudHit", "wfBack", "wfOffer", "wfSend", "tensAct"], "Shared/WarFund.lua (via Shared/More.lua, data in GameData.WarFund from export_data.js), Military Command → Anonymous War Funding page (GovApps MXP.wf). Hooks: War.Hour honours w.pin, Retail.CompMult × FeudHit. Not ported: the shared online board and player-to-player offers (wfund/wfoffer), player alliances, story-layer news, tension lines on the map and the Gov-tab Rising tensions list; war budgets only buy troops once living wars (w.tr/w.t0) are ported", "partial"],
  ["Army, wars of conquest, occupation, weapons", ["MILCFG", "milHour", "milDeclare", "milEndWar", "WPNCFG", "wpnBuild", "wpnFire", "wpnRetal", "wpnLand"], "Shared/Army.lua, phone Army", "partial"],
  ["Diplomacy: GDP, allies, peace deals, embargoes", ["DIPCFG", "dipGrow", "ALLYCFG", "allyDay", "warJoin", "PEACE", "peaceOffer", "EMBCFG"], "Shared/Diplomacy.lua, phone Army", "partial"],
  ["Travel: location, flights, trains, coaches, cars", ["hasAirport", "CARS", "cityOptions", "startTrip", "runTrip", "landmass"], "Shared/Travel.lua, phone Travel", "partial"],
  ["Government transport (Air One, Ground One, Sea One), private jets and boats", ["AIRCFG", "G1CFG", "S1CFG", "LUX", "airBuy", "g1Buy", "s1Buy", "luxJetSpd", "luxBoatOpt"], "Shared/Travel.lua, phone Travel", "partial"],
  ["Air defence (Patriot, THAAD, GMD, interceptor charges)", ["ADCFG", "adCover", "adRoll", "adBuy", "adChg"], "Shared/Army.lua, phone Army", "partial"],
  ["Offshore oil rigs, tankers, export and supply contracts", ["RIGCFG", "rigTick", "rigShip", "rigSell", "rigPermit", "rigPlace", "rigUp", "rigTkBuy", "FXCFG", "fxTick", "fxDeliver", "SCCFG", "scTick", "scSign"], "Shared/Rigs.lua, phone Oil Rigs, Desk Oil rigs", "partial"],
  ["Gold and silver reserves", ["GLD", "SLV", "gldDay", "slvDay"], "Shared/Metals.lua (via Shared/More.lua), phone Gold & Silver", "done"],
  ["Commodity futures", ["FUTC", "FUTWAR", "futPx", "futOpen", "futClose", "futTick"], "Shared/Futures.lua (via Shared/More.lua), phone Futures", "done"],
  ["Rental property and property flipping", ["PROPS", "propCost", "mktRent", "simProps", "FLIP", "flipMk", "flipList", "flipDay", "flipTick"], "Shared/Props.lua (via Shared/More.lua), phone Real Estate", "partial"],
  ["Going public: IPO, dividends, buybacks, secondary offerings, delisting, board of directors", ["IPOC", "ipoRoad", "ipoList", "ipoAcc", "ipoDay", "ipoBuyback", "ipoSO", "ipoDelist", "BDPOL", "BDTG", "bdDay", "bdVote"], "Shared/IPO.lua (via Shared/More.lua), phone Go Public. Solo listing only: players trading each other's shares is not ported", "done"],
  ["Franchising and custom brands", ["FRC", "frStart", "frSign", "frBuyout", "frSell", "frTick", "franIncome", "CB_SIZE", "CB_STY", "cbEcon", "cbFee"], "Shared/Brands.lua (via Shared/More.lua), phone Franchising / My Brands. Brand names come from a word list (no free text on Roblox)", "done"],
  ["Population, pandemics, city damage, uninhabitable cities, reconstruction, courts", ["POPCFG", "popTick", "popKill", "popStrike", "DEATHCFG", "PANDS", "pandDay", "pandMult", "DMG", "dmgStrike", "dmgLvl", "dmgMult", "UNH_DAYS", "unhBuy", "ROY", "RCN", "rcnAward", "RB", "rbBid", "rbTick", "CRTCFG", "crtClaim", "crtSued", "crtFile", "crtSettle", "crtVerdict"], "Shared/Civil.lua (via Shared/More.lua), phone Population / Courts / Rebuilding. Hooks: World.EvMult, Retail.Profit. Court claims come from rival disputes and enemy strikes (spy and freight hooks not ported); shared online fallout and rebuild jobs not ported", "done"],
  ["Intelligence Agency, corporate spies, nuclear licence, weapon tests, AI missile strikes", ["INTCFG", "intRun", "intEffect", "intExpose", "intFoil", "SPYCFG", "spyHire", "spySend", "spyResolve", "NLC", "nlcOk", "nlcApply", "WTCFG", "wtPlayer", "wtDay", "AIMCFG", "aimHour", "aimHit"], "Shared/Intel.lua (via Shared/More.lua), phone Intelligence / Spies. Hooks in Army (licence, foiled strikes) and Civil (missile hits, claims). Tension is the s.wars level; weapon tests fire at open sea (no map picking)", "done"],
  ["Command Station, galaxy, probes, alien species, ships, outposts, gates, God's Scythe, bunker and vault", ["ICSCFG", "icsCost", "icsBuild", "glxGen", "GXT", "GATECFG", "PRBCFG", "prbCost", "ALCFG", "alGift", "alTrib", "SHP", "shpSend", "shpArrive", "shpTrade", "ALWCFG", "alRaidHit", "OPCFG", "opBuild", "opTick", "SCY", "scyAct0", "scyBlocks", "BUNKCFG", "bunkBuy", "bunkEnter", "VAULT_CAP"], "Shared/Deep.lua (via Shared/More.lua), phone Galaxy / Scythe / Bunker. Hooks in WorldExtras (shelter) and Civil (mirror). Galaxy is a list, fuel is cash, raids and battles are one roll; no 3D map, trade routes, Scythe manager, bunker HUD", "partial"],
  ["Auction house, item shop, weekly world events, story chapters", ["AUCL", "aucLots", "aucBid", "aucMult", "aucIncome", "ISH_DEFS", "ishE", "ishQuote", "ishBuy", "ishSell", "WEVK", "WEVFX", "WEVR", "wevAdd", "wevSale", "wevBuy", "STORYCH", "stUnlock", "stJournal"], "Shared/Bazaar.lua (via Shared/More.lua), phone Auctions / Item Shop / Events / Story. Hooks in Retail, Economy, Fleet and the server (sale, buy, upgrade, upkeep); Harvest/Oil sales score net of market buys (B.Bought). Auctions and event rankings run against the rival companies; no item financing, event price moves or Yellow Sea arc", "partial"],
  ["Head office departments, CFO desk, HR schedules and pay", ["OFD", "ofHire", "ofFire", "ofLv", "ofP", "ofCamp", "ofSign", "cfoTaxK", "cfoSweep", "cfoBrief", "HRCFG", "hrOut", "hrPay", "hrDay", "hrAct"], "Shared/Staff.lua (via Shared/More.lua), phone Head Office. Eight heads with working perks (Marketing, HR, Finance, R&D, Security, Real Estate, Legal, Trucking); hooks in Retail, HQ and Civil. No Logistics, Space, Airline, Energy, Depot, Campaign, Warehouse or Exchange heads, CFO loan and credit perks, stock tip", "partial"],
  ["Leaderboard and money transfers between players", ["onPublish", "XF_MIN", "XF_CAP", "XF_DEV_CAP", "xfSend", "xfClaim"], "Shared/Online.lua (via Shared/More.lua) + server leaderboard loop (OrderedDataStore) + transfer block at the end of Main.server.lua, phone Leaderboard / Send Money. Transfers reach any player in any server or offline: per-recipient DataStore inbox meridia_xfer_v1 (UpdateAsync, idempotent ids), sender save first, outbox retry, sweep on join (after a 20 s window) / 60 s / MessagingService ping; same-server direct fallback only without DataStores. Test: roblox/tools/test_online.luau. Player goods exchange, ore exchange and fuel market: see the player market rows (business auctions: two rows down)", "partial"],
  ["Player markets: goods exchange (player lots, buy, cancel, seller payout)", ["PMX", "PMXS", "gxList", "gxCancel", "gxBuy", "gxClaim", "gxTidy", "gxIdle", "gxHtml", "gxPhone"], "Shared/PMarket.lua (rules, stub-tested by tools/test_pmarket.luau; via Shared/More.lua) + server block at the end of Main.server.lua, phone Player Market. Lots in MemoryStore sorted map meridia_pmkt_v1 keyed <kind>:<TMAX-time>-<uid>-<GUID> (newest first; UpdateAsync: no double sale; every sale id recorded on the lot; GUID lot/sale ids), seller payouts to a DataStore inbox meridia_pmkt_v1 (Online.Deliver format, buyer outbox retry), save-first and idempotent; up to 10 lots per seller (Roblox only), board = newest 200 open lots (paged, at most 5 reads), mirrored every 15 s (debounced after actions), sweeps every 30 s (10 lots / purchases read each), nothing in the 20 s join window. Needs a logistics center + HQ to list, a warehouse, room and a free vehicle (which drives there to fetch the goods) to buy; 2% fee. Not ported: the city Industry tab section (phone app only), manager auto-restock from player lots (gxRestock/RSG/REALPX), the 2-min idle board unsubscribe, logistics-center lcLog lines; lots untouched 45 days expire (MemoryStore limit) and the goods go back. Fuel (fu) and ore lots: next two rows, same map; boards mirrored per kind (PMKT / PMKT_ore / PMKT_fu), no board reads while the server is empty", "partial"],
  ["Player markets: ore exchange (player ore lots, buy, cancel, seller payout)", ["OX", "oxEnsure", "oxTidy", "oxClaim", "oxWhy", "oxList", "oxCancel", "oxBuy", "oxTab"], "Shared/PMarket.lua kind ore (same map, inbox, GUID ids, sweeps and join-window guard as the goods exchange; stub-tested by tools/test_pmarket.luau) + PMarket block of Main.server.lua (action lore), phone Player Market › Ore tab. Needs Lunar outpost to list or buy; lists Moon/Mars ore (COLORE) from a spaceport depot, 1..100,000 units, whole-dollar price 50%..200% of the government price, up to 10 lots (COLCFG.ox); buyer picks any depot, room checked, delivered at once; 5% fee from the seller. Board = newest 80 open lots (one read of 100 keys, every 60 s or 5 s after an ore action). Not ported: the Recent trades feed (S.col.oxh), the Space dashboard tab layout (phone tab instead); Mars ores only matter once Mars colonies exist on Roblox", "partial"],
  ["Player markets: fuel market between rig owners (player orders)", ["FO", "foEnsure", "foOrder", "foFill", "foCancel", "foSettle"], "Shared/PMarket.lua kind fu (same map and payout pattern) + PMarket block of Main.server.lua (action lfu), phone Player Market › Fuel tab. A rig owner lists rig fuel (100 at least, one listing at a time) at 90/100/110/125% of the market price (FXCFG.asks); buyers take 100 or more into any depot (no room check, as foSettle), total Math.round(q*px), seller paid in full (no fee); a buy may not leave 1-99 units (take all or leave 100+); escrowed fuel keeps its room on the rigs (Rigs.Esc in Rigs.Tick), so cancelled, expired or unsold fuel always fits back onto the rigs (with no rigs left it is sold at the rig price, never lost); own listings have a Cancel button under Your player market. Board = newest 30 (one read, every 60 s). Differs from web on purpose: web buyers place orders the seller must Fill or Decline while online (fuelord, at most 5 open orders) and the seller's whole rig stock is advertised; on Roblox the listed fuel is held in escrow so a buy fills at once while the seller is offline. Not ported: the Fill/Decline order flow and its 5-open-orders cap, wevAdd(oil) world-event credit on fuel sales", "partial"],
  ["Player business auctions (list a business, escrowed bids, seller payout)", ["BAC", "baMinBid", "baCan", "baList", "baBid", "baClaim", "baCancel", "baSweep", "baFee", "baCollect", "baRefund"], "Shared/PAuction.lua (rules, stub-tested by tools/test_pauction.luau; via Shared/More.lua) + server block in Main.server.lua (MemoryStore sorted map for listings, DataStore payout queues), phone Biz Auctions. Escrow and payouts as in web PR #979 (besc/bpay); one listing per business (shop id), not per city and type; no free-text price (price chips)", "partial"],
  ["Personal life: happiness, car comfort, dating, marriage, kids, pets", ["plHtml", "plAct", "plCut", "plUpkeep", "happy", "happyMult", "carTier", "PETS", "FAM"], "Shared/Personal.lua, phone Personal Life app", "done"],
  ["Home gear, gigs, rideshare, career ranks, daily reward, goals, ranks, achievements", ["GEAR", "GEARFX", "GIGS", "gigTap", "rideStart", "CAREER", "careerTick", "careerAsk", "GOALS", "RANKS", "ACH", "achCheck"], "Shared/LifeX.lua + Shared/MoreData.lua (tools/export_more.js), phone Home Shop / Gigs / Trophies", "done"],
  ["Mars base and terraforming", ["MBCFG", "MBK", "MBUP", "mbShip", "mbTick", "mbLife", "mbEco", "mbPay", "mbUpgrade", "TFCFG", "tfFund"], "Shared/Mars.lua, phone Space", "partial"],
  ["Research / tech tree", ["TIERS", "TECH"], "Shared/Research.lua, phone Research app", "partial"],
  ["Vehicles, depots, logistics", ["VEH", "TPU", "FUELFIX", "depart", "runFleet"], "Shared/Fleet.lua, city Depot tab", "partial"],
  ["Land and zoning", ["LAND", "ZONE", "plotPrice", "siteEst"], "Shared/Economy.lua (land), city Land tab", "partial"],
  ["Retail (BIZ shops)", ["BIZ", "cost", "upCost", "profit", "bizWage"], "Shared/Retail.lua, city Business tab", "partial"],
  ["Laws and government", ["LAWS", "GOVCFG"], "-", "todo"],
  ["Credit score, loans, credit card", ["LOANT", "creditScore", "bankHour"], "Shared/Bank.lua, phone Bank app", "done"],
  ["Own bank (player-run bank)", ["BANKCFG", "obFix"], "-", "todo"],
  ["Country HQ, registration, taxes, HQ network", ["hqCost", "HQNET", "runTax", "renderHQ"], "Shared/HQ.lua, city HQ tab", "partial"],
  ["Companies, HQ dashboard", ["COCFG", "coAcc", "coNew"], "Shared/Companies.lua, phone HQ app", "done"],
  ["Rivals (AI companies)", ["RIVALS", "RIVAL_START"], "-", "todo"],
  ["Landmarks / street view", ["LANDMARKS"], "Server/MapTiles.lua, client street view", "partial"],
  ["Military base", ["MBACFG"], "-", "todo"],
];
let out = [];
out.push("# Porting the web game to Roblox");
out.push("");
out.push("Generated by `node roblox/tools/port_map.js`. Do not edit by hand.");
out.push("");
out.push("**Rule (Mark, 2026-12-12):** the web game (`index.html`) is the source of truth. Roblox Meridia is a Luau copy of it and must match. Port one system per PR. Copy numbers and rules from the web code; data tables come from `node roblox/tools/export_data.js` into `src/shared/GameData.lua`, never typed by hand.");
out.push("");
out.push("## Systems");
out.push("");
out.push("| System | Web code (index.html line) | Luau | Status |");
out.push("|---|---|---|---|");
for (const [name, anchors, luau, st] of SYSTEMS)
  out.push(`| ${name} | ${anchors.map(a => "`" + a + "` " + find(a)).join(", ")} | ${luau} | ${st} |`);
out.push("");
out.push("## Every top-level table and config in index.html");
out.push("");
out.push("Constants in CAPS are the game's data and tuning. Line numbers are current as of the last run.");
out.push("");
const seen = new Set();
src.forEach((l, i) => {
  const m = /^\s{0,2}(?:const|let)\s+([A-Z][A-Z0-9_]{2,})\s*=/.exec(l);
  if (m && !seen.has(m[1])) { seen.add(m[1]); out.push(`- \`${m[1]}\` line ${i + 1}`); }
});
out.push("");
fs.writeFileSync(path.join(__dirname, "..", "PORTING.md"), out.join("\n"));
console.log("PORTING.md:", SYSTEMS.length, "systems,", seen.size, "tables");
