"use strict";
const test = require("node:test");
const assert = require("node:assert");
const path = require("path");
const { Engine } = require("../src/engine");
const god = require("../games/meridian/god");

function eng(uid) {
  const log = [];
  const fetch = async (url, o = {}) => { log.push({ url, body: o.body ? JSON.parse(o.body) : null }); return { ok: true, status: 200, json: async () => ({ name: "projects/p/databases/(default)/documents/universapost/n1" }) }; };
  const e = new Engine(path.join(__dirname, "..", "games", "meridian"), { fetch, log: () => {} });
  if (uid) e.server.user = { uid, idToken: "t", exp: Date.now() + 1e7 };
  return { e, log };
}
const ADMIN = "BRGRStgYLlbkVbrBTagBrDbpVyg1";

test("only admins get World Control", async () => {
  for (const u of [null, "someoneElse12345"]) {
    const { e, log } = eng(u);
    assert.strictEqual(god.isAdmin(e), false);
    await assert.rejects(god.snapshot(e), /admins only/);
    for (const [p, a] of [["grant", { uid: "abcdefghij12", amt: 5 }], ["disaster", { city: 0, kind: "storm" }], ["ban", { uid: "abcdefghij12" }], ["news", { title: "x" }]])
      await assert.rejects(god.powers[p](e, a), /admins only/);
    assert.strictEqual(log.length, 0, "nothing was sent to the server");
  }
});

test("powers send exactly what the server rules accept", async () => {
  const { e, log } = eng(ADMIN);
  await god.powers.grant(e, { uid: "abcdefghij12", amt: 1000 });
  let w = log.at(-1).body.writes[0];
  assert.match(w.update.name, /grant\/abcdefghij12$/);
  assert.deepStrictEqual(w.updateMask.fieldPaths, ["by"]);
  assert.deepStrictEqual(w.updateTransforms.map(t => t.fieldPath).sort(), ["amt", "at"]);
  await god.powers.setCash(e, { uid: "abcdefghij12", amt: 0 });
  assert.deepStrictEqual(Object.keys(log.at(-1).body.writes[0].update.fields).sort(), ["amt", "by", "set"]);
  await god.powers.disaster(e, { city: 0, kind: "quake" });
  w = log.at(-1).body.writes[0];
  assert.deepStrictEqual(Object.keys(w.update.fields).sort(), ["c", "f", "i", "k", "nm", "uid"]);
  assert.strictEqual(w.update.fields.k.stringValue, "scy_quake");
  assert.strictEqual(w.updateTransforms[0].fieldPath, "at");
  await god.powers.ban(e, { uid: "abcdefghij12", why: "cheating", name: "x" });
  assert.deepStrictEqual(Object.keys(log.at(-1).body.writes[0].update.fields).sort(), ["at", "name", "why"]);
  await god.powers.unban(e, { uid: "abcdefghij12" });
  assert.ok(log.at(-1).body.writes[0].delete);
});

test("bad input is refused before reaching the server", async () => {
  const { e, log } = eng(ADMIN);
  await assert.rejects(god.powers.grant(e, { uid: "../x", amt: 5 }), /Bad player/);
  await assert.rejects(god.powers.grant(e, { uid: "abcdefghij12", amt: -5 }), /above 0/);
  await assert.rejects(god.powers.disaster(e, { city: 99999, kind: "quake" }), /Unknown city/);
  await assert.rejects(god.powers.disaster(e, { city: 0, kind: "nuke" }), /Unknown disaster/);
  await assert.rejects(god.powers.ban(e, { uid: ADMIN }), /can't be banned/);
  assert.strictEqual(log.length, 0);
});

test("big powers queue a godcmd the rules accept", async () => {
  const { e, log } = eng(ADMIN);
  await god.powers.war(e, { a: "Canada", b: "France", days: 5 });
  let w = log.at(-1).body.writes[0];
  assert.match(w.update.name, /godcmd\/[A-Za-z0-9]{20}$/);
  assert.deepStrictEqual(Object.keys(w.update.fields).sort(), ["a", "by", "k"]);
  assert.strictEqual(w.updateTransforms[0].fieldPath, "at");
  assert.deepStrictEqual(w.currentDocument, { exists: false });
  await god.powers.elect(e, { c: "France", p: "con" });
  await god.powers.market(e, { dir: -1, pct: 40, mins: 10 });
  assert.deepStrictEqual(log.slice(-3).map(l => l.body.writes[0].update.fields.k.stringValue), ["war", "elect", "mkt"]);
  await assert.rejects(god.powers.war(e, { a: "Canada", b: "Canada" }), /two different/);
  await assert.rejects(god.powers.war(e, { a: "Narnia", b: "Canada" }), /two different/);
  await assert.rejects(god.powers.elect(e, { c: "France", p: "x" }), /party/);
  await assert.rejects(god.powers.market(e, { dir: -1, pct: 99, mins: 5 }), /1 to 95/);
  const n = log.length; const { e: e2 } = eng("someoneElse12345");
  await assert.rejects(god.powers.war(e2, { a: "Canada", b: "France" }), /admins only/);
});
