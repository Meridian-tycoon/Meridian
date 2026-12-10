// Meridian World Control: read the live world and use the admin ("god") powers the server already allows
// for the dev account. Every power checks here that the signed-in account is in game.json "admins";
// the Firestore rules check it again on the server.
"use strict";
const cities = require("./cities.json");

const DISASTERS = { quake: "Earthquake", storm: "Severe storm", flood: "Flood", fire: "Wildfire", drought: "Drought", tsunami: "Tsunami", plague: "Plague swarm", blacksun: "Black sun" };
const PARTIES = { lab: "Workers' Party", lib: "Liberal Alliance", con: "Conservatives", pop: "National Front" };
const ONLINE_MS = 10 * 60 * 1000;

function isAdmin(eng) { const u = eng.server && eng.server.user; return !!(u && (eng.game.admins || []).includes(u.uid)); }
function needAdmin(eng) { if (!isAdmin(eng)) throw new Error("World Control is for admins only. Sign in with an admin account."); }
const str = (v, n) => String(v == null ? "" : v).slice(0, n);
const uidOk = u => /^[A-Za-z0-9]{10,40}$/.test(String(u || ""));

async function snapshot(eng) {
  needAdmin(eng);
  const s = eng.server, now = Date.now();
  const [players, gdp, wars, strikes, bans, queue] = await Promise.all([
    s.listAll("players"), s.get("world/gdp"), s.get("world/wars"), s.listOrdered("strikes", "at desc", 40).catch(() => []), s.listAll("bans").catch(() => []),
    s.listAll("godcmd").catch(() => [])
  ]);
  const banned = new Set(bans.map(b => b.id));
  const ps = players.map(p => {
    const seen = Date.parse(p.lastSeen || p._updated || 0) || 0;
    return { uid: p.id, name: str(p.name || "Player", 30), col: /^#[0-9a-f]{6}$/i.test(p.col || "") ? p.col : "#ffffff", home: +p.home || 0, loc: p.loc == null ? +p.home || 0 : +p.loc,
      nw: +p.nw || 0, rank: +p.rank || 0, nb: +p.nb || 0, nc: +p.nc || 0, seen, online: now - seen < ONLINE_MS, banned: banned.has(p.id) };
  }).sort((a, b) => b.nw - a.nw);
  const g = (gdp && gdp.g) || {};
  return {
    at: now, cities, players: ps,
    gdp: Object.entries(g).map(([c, v]) => ({ country: c, gdp: +v || 0 })).sort((a, b) => b.gdp - a.gdp),
    wars: ((wars && wars.list) || []).slice(0, 30), rulers: (wars && wars.ruler) || {},
    strikes: strikes.map(x => ({ id: x.id, k: str(x.k, 20), nm: str(x.nm, 40), f: str(x.f, 40), c: +x.c, at: x.at })).sort((a, b) => String(b.at).localeCompare(String(a.at))).slice(0, 40),
    disasters: DISASTERS, parties: PARTIES,
    gov: Object.fromEntries(Object.entries((wars && wars.gp) || {}).map(([c, v]) => [c, Array.isArray(v) ? v[0] : null])),
    countries: [...new Set(cities.map(c => c.country))].sort(),
    queue: queue.map(q => ({ id: q.id, k: q.k, a: q.a, at: q.at }))
  };
}

// Big changes go through godcmd: the dev's master save (Meridian open on the dev account) applies them.
async function queue(eng, k, a) {
  const s = eng.server;
  await s.commit([{ path: "godcmd/" + s.newId(), data: { k, a, by: s.user.uid }, serverTime: ["at"], exists: false }]);
}
const countryOk = c => cities.some(x => x.country === c);

const powers = {
  async war(eng, { a, b, days }) {
    needAdmin(eng); if (!countryOk(a) || !countryOk(b) || a === b) throw new Error("Pick two different countries");
    await queue(eng, "war", { a, b, days: Math.max(1, Math.min(60, +days || 3)) });
    return `War ${a} vs ${b} queued. It starts when your Meridian game is open on the dev account.`;
  },
  async peace(eng, { a, b }) {
    needAdmin(eng); if (!countryOk(a) || !countryOk(b)) throw new Error("Pick two countries");
    await queue(eng, "peace", { a, b });
    return `Peace between ${a} and ${b} queued.`;
  },
  async elect(eng, { c, p }) {
    needAdmin(eng); if (!countryOk(c) || !PARTIES[p]) throw new Error("Pick a country and a party");
    await queue(eng, "elect", { c, p });
    return `Election result queued: ${PARTIES[p]} to govern ${c}.`;
  },
  async approval(eng, { c, v }) {
    needAdmin(eng); v = Math.round(+v); if (!countryOk(c) || !(v >= 0 && v <= 100)) throw new Error("Approval must be 0 to 100");
    await queue(eng, "appr", { c, v });
    return `${c} approval set to ${v}% (queued).`;
  },
  async market(eng, { dir, sym, pct, mins, stop }) {
    needAdmin(eng);
    if (stop) { await queue(eng, "mkt", { stop: 1 }); return "Stop market event queued."; }
    const z = Math.round(+pct), u = Math.round(+mins);
    if (!(z >= 1 && z <= (dir > 0 ? 10000 : 95))) throw new Error(dir > 0 ? "Boom size 1 to 10000%" : "Crash size 1 to 95%");
    if (!(u >= 1 && u <= 60)) throw new Error("Length 1 to 60 minutes");
    const s = sym && sym !== "*" ? String(sym).toUpperCase().slice(0, 12) : "*";
    await queue(eng, "mkt", { d: dir > 0 ? 1 : -1, s, z, u });
    return `Market ${dir > 0 ? "boom" : "crash"} ${z}% on ${s === "*" ? "everything" : s} for ${u} min queued.`;
  },
  // Adds cash to a player's game the next time it's open (stacks with earlier grants).
  async grant(eng, { uid, amt }) {
    needAdmin(eng); if (!uidOk(uid)) throw new Error("Bad player id");
    amt = Number(amt); if (!(amt > 0 && isFinite(amt))) throw new Error("Type an amount above 0");
    await eng.server.commit([{ path: "grant/" + uid, data: { by: eng.server.user.uid }, mask: ["by"], increment: { amt }, serverTime: ["at"] }]);
    return `Granted ${amt.toLocaleString()} to the player (arrives next time their game is open)`;
  },
  async setCash(eng, { uid, amt }) {
    needAdmin(eng); if (!uidOk(uid)) throw new Error("Bad player id");
    amt = Number(amt); if (!(amt >= 0 && isFinite(amt))) throw new Error("Type an amount of 0 or more");
    await eng.server.commit([{ path: "grant/" + uid, data: { set: amt, amt: 0, by: eng.server.user.uid }, serverTime: ["at"] }]);
    return `Cash will be set to ${amt.toLocaleString()} next time their game is open`;
  },
  async revive(eng, { uid }) {
    needAdmin(eng); if (!uidOk(uid)) throw new Error("Bad player id");
    await eng.server.commit([{ path: "revive/" + uid, data: { by: eng.server.user.uid }, serverTime: ["at"] }]);
    return "The player will be revived next time their game is open";
  },
  async ban(eng, { uid, why, name }) {
    needAdmin(eng); if (!uidOk(uid)) throw new Error("Bad player id");
    if ((eng.game.admins || []).includes(uid)) throw new Error("Admins can't be banned");
    await eng.server.commit([{ path: "bans/" + uid, data: { why: str(why || "Banned by an admin", 200), name: str(name, 30), at: Date.now() } }]);
    return "Player banned";
  },
  async unban(eng, { uid }) {
    needAdmin(eng); if (!uidOk(uid)) throw new Error("Bad player id");
    await eng.server.commit([{ path: "bans/" + uid, del: true }]);
    return "Ban lifted";
  },
  // God's Scythe disaster on a city: every open game applies it, like the in-game Scythe.
  async disaster(eng, { city, kind }) {
    needAdmin(eng);
    const c = cities.find(x => x.id === +city); if (!c) throw new Error("Unknown city");
    if (!DISASTERS[kind]) throw new Error("Unknown disaster");
    const s = eng.server;
    await s.commit([{ path: "strikes/" + s.newId(), data: { uid: s.user.uid, nm: "Universa", k: "scy_" + kind, f: "God's Scythe", c: c.id, i: 0 }, serverTime: ["at"], exists: false }]);
    return `${DISASTERS[kind]} unleashed on ${c.name}`;
  },
  async news(eng, { title, body, kind, secs, lock }) {
    needAdmin(eng);
    // Banner settings ride in a hidden prefix of the body (the game strips it): d = seconds shown, x = 1 if it can't be closed early.
    const d = Math.max(3, Math.min(300, Math.round(+secs || 12)));
    const id = await eng.post(title, `⟦d=${d};x=${lock ? 1 : 0}⟧` + String(body || "").slice(0, 1980), kind || "news");
    return "World news posted (" + id + ")";
  }
};

Object.assign(powers, require("./code.js"));   // Meridian Code + Ask Claude

module.exports = { isAdmin, snapshot, powers, DISASTERS, PARTIES, cities };
