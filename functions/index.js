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
exports.rbxImport = onRequest({ region: "us-central1", secrets: [RBX_KEY] }, async (req, res) => {
  if (req.method !== "POST" || req.get("x-key") !== RBX_KEY.value()) return res.status(403).json({ err: "forbidden" });
  const code = String((req.body && req.body.code) || "").toUpperCase(), rbx = String((req.body && req.body.rbx) || "");
  if (!/^[A-HJ-NP-Z2-9]{8}$/.test(code) || !/^\d{1,20}$/.test(rbx)) return res.status(400).json({ err: "bad request" });
  const lref = db.doc("rbxlink/" + code), l = await lref.get();
  if (!l.exists) return res.status(202).json({ wait: 1 });
  const ld = l.data() || {}, uid = ld.uid, at = ld.at && ld.at.toMillis ? ld.at.toMillis() : 0;
  await lref.delete();
  if (!uid || Date.now() - at > 15 * 60000) return res.status(410).json({ err: "That code expired. Press Link web save again." });
  if ((await db.doc("bans/" + uid).get()).exists) return res.status(403).json({ err: "This account is banned" });
  const iref = db.doc("rbximp/" + uid), imp = await iref.get();
  if (imp.exists && imp.data().rbx !== rbx) return res.status(409).json({ err: "This web save is already linked to another Roblox account" });
  const sref = db.doc("saves/" + uid), s = await sref.get();
  if (!s.exists) return res.status(404).json({ err: "No cloud save found. Press Save now in the web game first." });
  const d = s.data() || {};
  let str = d.d || "";
  if (d.n > 0) {
    str = "";
    for (let i = 0; i < d.n; i++) {
      const p = await sref.collection("parts").doc(String(i)).get();
      if (!p.exists || p.data().sid !== d.sid) return res.status(409).json({ err: "Cloud save is mid-upload, try again" });
      str += p.data().d;
    }
  }
  let S;
  try { S = JSON.parse(str); } catch (e) { return res.status(500).json({ err: "Cloud save unreadable" }); }
  const stock = {};
  for (const id in S.inv || {}) { const v = S.inv[id] || {}; for (const g in v) if (v[g] > 0) stock[g] = (stock[g] || 0) + v[g]; }
  const sites = (S.sites || []).filter(x => x && x.op && Number.isInteger(x.city)).map(x => ({ c: x.city, o: x.op, l: x.lv || 1 }));
  await iref.set({ rbx, at: Date.now() });
  res.json({ cash: Math.floor(S.cash || 0), sites, stock });
});
