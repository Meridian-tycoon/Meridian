/* Meridian light anti-cheat (Firebase Cloud Functions, needs the Blaze plan).
   Watches players/{uid} (public profile) and saves/{uid} (cloud save summary) and flags impossible jumps.
   - Writes acflags/{uid}: one doc per suspect with the latest reasons. Read by the dev Suspects list (Settings > Online)
     and by the Desk watchdog agent (.claude/agents/meridian-watchdog.md).
   - A profile with an impossible net worth jump is put back to its previous net worth, so the leaderboard stays clean.
   - Bans (bans/{uid}, written by Mark from the Suspects list) are enforced by firestore.rules.
   - Mark's dev account is never flagged.
   Thresholds can be tuned without a deploy in Firestore config/anticheat (same keys as DEFAULTS in check.js). */
const { onDocumentWritten } = require("firebase-functions/v2/firestore");
const admin = require("firebase-admin");
const { check, num } = require("./check");
admin.initializeApp();
const db = admin.firestore();

const DEV_UIDS = ["BRGRStgYLlbkVbrBTagBrDbpVyg1"];
let cfgCache = null, cfgAt = 0;
async function cfg() {
  if (cfgCache && Date.now() - cfgAt < 600000) return cfgCache;
  let c = {};
  try { const s = await db.doc("config/anticheat").get(); if (s.exists) c = s.data() || {}; } catch (e) { /* defaults */ }
  cfgCache = c; cfgAt = Date.now();
  return c;
}
const msOf = d => {
  const u = d && (d.updated || d.lastSeen);
  return u && u.toMillis ? u.toMillis() : num(d && d.at) || Date.now();
};
async function flag(uid, src, reasons, nw, name) {
  const ref = db.doc("acflags/" + uid);
  await db.runTransaction(async t => {
    const s = await t.get(ref), o = s.exists ? s.data() : {};
    const list = [{ src, why: reasons.join("; "), nw, at: Date.now() }].concat(o.list || []).slice(0, 20);
    t.set(ref, { uid, name: name || o.name || "", n: (o.n || 0) + 1, last: Date.now(), list, st: o.st === "banned" ? "banned" : "new" }, { merge: true });
  });
}
function sides(ev) {
  return [ev.data.before.exists ? ev.data.before.data() : null, ev.data.after.exists ? ev.data.after.data() : null];
}

exports.acProfile = onDocumentWritten({ document: "players/{uid}", region: "us-central1" }, async ev => {
  const uid = ev.params.uid;
  if (DEV_UIDS.includes(uid)) return;
  const [a, b] = sides(ev);
  if (!b || (a && a.nw === b.nw)) return; // deleted, or no net worth change (also our own correction below)
  const r = check(a && { nw: a.nw, ms: msOf(a) }, { nw: b.nw, ms: msOf(b) }, await cfg());
  if (!r.length) return;
  await flag(uid, "profile", r, num(b.nw), b.name);
  if (a && num(a.nw) !== null) await ev.data.after.ref.update({ nw: a.nw }).catch(() => null);
});

exports.acSave = onDocumentWritten({ document: "saves/{uid}", region: "us-central1" }, async ev => {
  const uid = ev.params.uid;
  if (DEV_UIDS.includes(uid)) return;
  const [a, b] = sides(ev);
  if (!b) return;
  const r = check(a && { nw: a.nw, day: a.day, ms: msOf(a) }, { nw: b.nw, day: b.day, ms: msOf(b) }, await cfg());
  if (!r.length) return;
  let name = "";
  try { const p = await db.doc("players/" + uid).get(); name = p.exists ? p.data().name || "" : ""; } catch (e) { /* no name */ }
  await flag(uid, "save", r, num(b.nw), name);
});

/* Meridia on Roblox save import (2026-12-12). The Roblox server POSTs {code, rbx} with header x-key = RBX_KEY.
   rbxlink/{code} {uid, at} is written by the signed-in player from the web Saves tab. We read their cloud save
   server-side, so the player never handles (or edits) the data. One web save links to one Roblox account (rbximp/{uid}). */
const { onRequest } = require("firebase-functions/v2/https");
const { defineSecret } = require("firebase-functions/params");
const RBX_KEY = defineSecret("RBX_KEY");
async function rbxUid(rbx) {
  const q = await db.collection("rbximp").where("rbx", "==", rbx).limit(1).get();
  return q.empty ? null : q.docs[0].id;
}
async function rbxSave(uid) {
  const sref = db.doc("saves/" + uid), s = await sref.get();
  if (!s.exists) return { code: 404, err: "No cloud save found. Press Save now in the web game first." };
  const d = s.data() || {};
  let str = d.d || "";
  if (d.n > 0) {
    str = "";
    for (let i = 0; i < d.n; i++) {
      const p = await sref.collection("parts").doc(String(i)).get();
      if (!p.exists || p.data().sid !== d.sid) return { code: 409, err: "Cloud save is mid-upload, try again" };
      str += p.data().d;
    }
  }
  let S;
  try { S = JSON.parse(str); } catch (e) { return { code: 500, err: "Cloud save unreadable" }; }
  const stock = {};
  for (const id in S.inv || {}) { const v = S.inv[id] || {}; for (const g in v) if (v[g] > 0) stock[g] = (stock[g] || 0) + v[g]; }
  const sites = (S.sites || []).filter(x => x && x.op && Number.isInteger(x.city)).map(x => ({ c: x.city, o: x.op, l: x.lv || 1, sz: x.size || null, r: !!x.reg, cr: !!x.crew, ls: !!x.lease, z: x.type || null }));
  // Retail (shops, hotels, casinos...): S.own[cityId][key] = level of unit #1, S.xu[cityId][key] = levels of extra units.
  const shops = [];
  for (const id in S.own || {}) for (const k in S.own[id] || {}) {
    const lv = S.own[id][k]; if (!(lv > 0)) continue; const c = +id;
    shops.push({ c, k, l: lv });
    for (const x of ((S.xu || {})[id] || {})[k] || []) if (x > 0) shops.push({ c, k, l: x });
  }
  // Custom brands (BIZ keys "cx…", S.cbiz): send template key + gross/upkeep multipliers (web cbEcon: size m × style g/u).
  const CBS = { xs: .35, s: .6, m: 1, l: 1.8, xl: 3, fl: 5 }, CBY = { bud: [.9, 1], std: [1, 1], disc: [.8, .85], exp: [1.05, .9], fam: [1.05, 1.05], eco: [1.1, 1.05], art: [1.35, 1.3], lux: [1.6, 1.5] };
  const cb = {};
  for (const d of Array.isArray(S.cbiz) ? S.cbiz : []) if (d && d.k && d.t) { const m = CBS[d.sz] || 1, y = CBY[d.st] || [1, 1]; cb[d.k] = { t: d.t, g: m * y[0], u: m * y[1], n: String(d.n || "").slice(0, 30) }; }
  const tech = Object.keys(S.tech || {}).filter(k => S.tech[k]);
  // Mars base (S.mb) and the player's own Moon colonies (S.col.list, shared list: keep only this uid's).
  const m = S.mb || {};
  const mb = { b: (Array.isArray(m.b) ? m.b : []).filter(x => x && x.k).map(x => ({ k: x.k, lv: x.lv || 1 })), crew: !!m.crew, tf: +m.tf || 0, earned: +m.earned || 0 };
  const col = ((S.col || {}).list || []).filter(x => x && x.uid === uid && (!x.p || x.p === "moon")).map(x => ({ s: x.s, c: x.c, lv: x.lv || 1 }));
  // Galaxy outposts (web stores each one's daily pay in o.v) and rebuild royalties (1% of amt per game day).
  const gop = Object.values(((S.gal || {}).op) || {}).map(o => +(o && o.v) || 0).filter(v => v > 0);
  const roy = Object.values(S.roy || {}).map(r => +(r && r.amt) || 0).filter(v => v > 0);
  return { code: 200, body: { cash: Math.floor((S.cash || 0) + Math.max(0, +((S.bunk || {}).vault) || 0)), sites, stock, shops, tech, mb, col, gop, roy, cb, ish: S.ishSnap || null, ofm: +S.ofMktSnap || 1 } };
}
// modes: "code" (first link, body.code), "pull" (linked: web save → Roblox), "push" (linked: body.data from Roblox → rbxsync/{uid})
exports.rbxImport = onRequest({ region: "us-central1", secrets: [RBX_KEY] }, async (req, res) => {
  if (req.method !== "POST" || req.get("x-key") !== RBX_KEY.value()) return res.status(403).json({ err: "forbidden" });
  const b = req.body || {}, mode = b.mode || "code", rbx = String(b.rbx || "");
  if (!/^\d{1,20}$/.test(rbx)) return res.status(400).json({ err: "bad request" });
  let uid;
  if (mode === "code") {
    const code = String(b.code || "").toUpperCase();
    if (!/^[A-HJ-NP-Z2-9]{8}$/.test(code)) return res.status(400).json({ err: "bad request" });
    const lref = db.doc("rbxlink/" + code), l = await lref.get();
    if (!l.exists) return res.status(202).json({ wait: 1 });
    const ld = l.data() || {}, at = ld.at && ld.at.toMillis ? ld.at.toMillis() : 0;
    uid = ld.uid;
    await lref.delete();
    if (!uid || Date.now() - at > 15 * 60000) return res.status(410).json({ err: "That code expired. Press Link web save again." });
    const imp = await db.doc("rbximp/" + uid).get();
    if (imp.exists && imp.data().rbx !== rbx) return res.status(409).json({ err: "This web save is already linked to another Roblox account" });
    const old = await rbxUid(rbx);
    if (old && old !== uid) await db.doc("rbximp/" + old).delete(); // a Roblox account links to one web save at a time
    await db.doc("rbximp/" + uid).set({ rbx, at: Date.now() });
  } else {
    uid = await rbxUid(rbx);
    if (!uid) return res.status(404).json({ err: "Link your web save first (Link web save)" });
  }
  if ((await db.doc("bans/" + uid).get()).exists) return res.status(403).json({ err: "This account is banned" });
  if (mode === "push") {
    const d = b.data || {}, sites = Array.isArray(d.sites) ? d.sites.slice(0, 2000) : [], inv = {};
    for (const id in d.inv || {}) { if (!/^\d{1,4}$/.test(id)) continue; const v = {}; for (const g in d.inv[id]) { const n = Number(d.inv[id][g]); if (/^[a-z0-9_]{1,24}$/i.test(g) && n > 0 && n < 1e12) v[g] = Math.floor(n); } inv[id] = v; }
    const clean = sites.filter(x => x && Number.isInteger(x.c) && typeof x.o === "string" && x.o.length < 32).map(x => ({ c: x.c, o: x.o, l: Math.max(1, Math.min(10, Math.floor(Number(x.l) || 1))), s: ["s", "m", "l"].includes(x.s) ? x.s : "s" }));
    const cash = Math.max(0, Math.min(1e15, Math.floor(Number(d.cash) || 0)));
    await db.doc("rbxsync/" + uid).set({ cash, sites: clean, inv, at: Date.now() });
    return res.json({ ok: 1 });
  }
  const r = await rbxSave(uid);
  if (r.code !== 200) return res.status(r.code).json({ err: r.err });
  res.json(r.body);
});
