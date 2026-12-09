"use strict";
const test = require("node:test");
const assert = require("node:assert");
const fs = require("fs");
const os = require("os");
const path = require("path");

const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "universa-test-"));
process.env.UNIVERSA_HOME = path.join(tmp, "home");
process.env.UNIVERSA_GAMES = path.join(tmp, "games");

const { Firebase, enc, dec } = require("../src/firebase");
const { Engine } = require("../src/engine");
const { main } = require("../bin/universa");
const app = require("../src/app");
const session = require("../src/session");
const cfg = require("../src/config");

// A fake Firebase that records every request.
function fakeFetch(log) {
  return async (url, o = {}) => {
    log.push({ url, method: o.method || "GET", body: o.body && (o.body.startsWith("{") ? JSON.parse(o.body) : o.body), headers: o.headers });
    const json = (j, status = 200) => ({ ok: status < 300, status, json: async () => j });
    if (url.includes("signInWithPassword")) {
      const b = JSON.parse(o.body);
      return b.password === "good" ? json({ localId: "u1", email: b.email, idToken: "tok1", refreshToken: "r1", expiresIn: "3600" }) : json({ error: { message: "INVALID_PASSWORD" } }, 400);
    }
    if (url.includes("signInWithIdp")) {
      const b = new URLSearchParams(JSON.parse(o.body).postBody);
      return b.get("id_token") === "gid" ? json({ localId: "g1", email: "g@x.com", idToken: "tokg", refreshToken: "rg", expiresIn: "3600" }) : json({ error: { message: "INVALID_IDP_RESPONSE" } }, 400);
    }
    if (url.includes("securetoken")) return json({ id_token: "tok2", refresh_token: "r2", expires_in: "3600" });
    if (url.endsWith("/world/gdp")) return json({ fields: { g: { mapValue: { fields: { Canada: { doubleValue: 2.1 }, France: { integerValue: "3" } } } } } });
    if (url.endsWith("/world/none")) return json({}, 404);
    if (o.method === "POST") return json({ name: "projects/p/databases/(default)/documents/universapost/abc123" });
    return json({ error: { status: "PERMISSION_DENIED" } }, 403);
  };
}
const FB = { apiKey: "k", authDomain: "x.firebaseapp.com", projectId: "p" };
function mkGame(name, systems) {
  const d = path.join(process.env.UNIVERSA_GAMES, name);
  fs.mkdirSync(d, { recursive: true });
  fs.writeFileSync(path.join(d, "game.json"), JSON.stringify({ name, title: "T " + name, firebase: FB, tickMs: 5 }));
  if (systems) fs.writeFileSync(path.join(d, "systems.js"), systems);
  return d;
}

test("values round-trip through Firestore encoding", () => {
  const v = { a: 1, b: 1.5, c: "x", d: true, e: null, f: [1, "y"], g: { h: { i: 2 } } };
  assert.deepStrictEqual(dec(enc(v)), v);
});

test("sign in, read, refresh token and add", async () => {
  const log = [];
  const fb = new Firebase(FB, { fetch: fakeFetch(log) });
  await assert.rejects(fb.signIn("a@b.c", "bad"), /INVALID_PASSWORD/);
  const u = await fb.signIn("a@b.c", "good");
  assert.strictEqual(u.uid, "u1");
  assert.deepStrictEqual(await fb.get("world/gdp"), { g: { Canada: 2.1, France: 3 } });
  assert.strictEqual(await fb.get("world/none"), null);
  assert.strictEqual(log.at(-1).headers.Authorization, "Bearer tok1");
  assert.strictEqual(log.at(-1).headers.Referer, "https://x.firebaseapp.com/");
  fb.useRefreshToken("u1", "r1");
  assert.strictEqual(await fb.add("universapost", { t: 1 }), "abc123");
  assert.ok(log.some(l => l.url.includes("securetoken")));
  assert.strictEqual(log.at(-1).headers.Authorization, "Bearer tok2");
});

test("engine ticks every system and keeps going past a failing one", async () => {
  const d = mkGame("ticky", `module.exports=[{name:"bad",tick(){throw new Error("boom")}},{name:"good",tick(c){c.state.n=(c.state.n||0)+1;return c.state.n}}]`);
  const e = new Engine(d, { fetch: fakeFetch([]), log: () => {} });
  const errs = []; e.on("error", x => errs.push(x.system));
  const out = await e.tick();
  assert.deepStrictEqual(out, { bad: { error: "boom" }, good: 1 });
  assert.deepStrictEqual(errs, ["bad"]);
  e.start(); await new Promise(r => setTimeout(r, 40)); e.stop();
  assert.ok(e.state.n >= 3, "run loop keeps ticking");
});

test("posting needs sign-in and writes a tidy doc", async () => {
  const log = [];
  const e = new Engine(mkGame("poster"), { fetch: fakeFetch(log), log: () => {} });
  await assert.rejects(e.post("Hi"), /Sign in first/);
  await e.server.signIn("a@b.c", "good");
  await assert.rejects(e.post(""), /needs a title/);
  await assert.rejects(e.post("x", "", "spam"), /Kind must be/);
  const id = await e.post("Patch 1.2".repeat(30), "Body", "patch");
  assert.strictEqual(id, "abc123");
  const sent = log.at(-1);
  assert.ok(sent.url.endsWith("/universapost"));
  const f = sent.body.fields;
  assert.deepStrictEqual(Object.keys(f).sort(), ["at", "body", "game", "kind", "title", "uid"]);
  assert.strictEqual(f.title.stringValue.length, 120);
  assert.strictEqual(f.uid.stringValue, "u1");
  assert.ok(f.at.timestampValue);
});

test("login keeps only a refresh token, and logout forgets it", async () => {
  mkGame("loginy");
  const orig = globalThis.fetch; globalThis.fetch = fakeFetch([]);
  try {
    await session.login("loginy", "a@b.c", "good");
    const saved = JSON.stringify(cfg.load());
    assert.ok(saved.includes("r1") && !saved.includes("good"));
    assert.strictEqual(session.open("loginy").server.user.uid, "u1");
    session.logout("loginy");
    assert.strictEqual(session.open("loginy").server.user, null);
  } finally { globalThis.fetch = orig; }
  if (process.platform !== "win32") assert.strictEqual(fs.statSync(cfg.FILE).mode & 0o777, 0o600);
});

test("cli: new game from template, bad names refused", async () => {
  const logs = []; const o = console.log; console.log = m => logs.push(m);
  try {
    await main(["new", "space-race"]);
    await assert.rejects(main(["new", "../evil"]), /Pick a name/);
    await assert.rejects(main(["new", "space-race"]), /already exists/);
    await assert.rejects(main(["read", "nope", "x"]), /No game called/);
    await main(["games"]);
  } finally { console.log = o; }
  const g = JSON.parse(fs.readFileSync(path.join(process.env.UNIVERSA_GAMES, "space-race", "game.json"), "utf8"));
  assert.strictEqual(g.name, "space-race");
  assert.ok(logs.join("\n").includes("space-race"));
});

test("app only answers this computer and only JSON posts", async () => {
  process.env.UNIVERSA_PORT = "0";
  const srv = await app.start(0);
  const port = srv.address().port;
  // handler checks the Host header against the port it was started with (0 here), so build one for the real port
  srv.removeAllListeners("request"); srv.on("request", app.handler(port));
  const base = `http://127.0.0.1:${port}`;
  try {
    const page = await fetch(base + "/");
    assert.strictEqual(page.status, 200);
    assert.match(await page.text(), /UNIVERSA/);
    const games = await (await fetch(base + "/api/games")).json();
    assert.ok(games.some(g => g.name === "poster"));
    const form = await fetch(base + "/api/logout", { method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" }, body: "game=poster" });
    assert.strictEqual(form.status, 404);
    const notSignedIn = await fetch(base + "/api/post", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ game: "poster", title: "x" }) });
    assert.match((await notSignedIn.json()).error, /Sign in first/);
    const http = require("http");
    const evil = await new Promise(ok => http.get({ host: "127.0.0.1", port, path: "/api/games", headers: { Host: "evil.example:" + port } }, ok));
    assert.strictEqual(evil.statusCode, 403);
    evil.resume();
  } finally { srv.close(); }
});

test("shipped Meridian game loads", () => {
  const e = new Engine(path.join(__dirname, "..", "games", "meridian"));
  assert.strictEqual(e.game.firebase.projectId, "meridian-world-players");
  assert.deepStrictEqual(e.systems.map(s => s.name), ["world-watch"]);
});

test("Google sign-in hand-off: only a state this app made is accepted", async () => {
  const d = mkGame("googly");
  const gj = JSON.parse(fs.readFileSync(path.join(d, "game.json"), "utf8"));
  gj.googleSignIn = "https://example.test/signin.html"; fs.writeFileSync(path.join(d, "game.json"), JSON.stringify(gj));
  const orig = globalThis.fetch;
  const srv = await app.start(0); const port = srv.address().port;
  srv.removeAllListeners("request"); srv.on("request", app.handler(port));
  const base = `http://127.0.0.1:${port}`;
  try {
    const { url } = await (await orig(base + "/api/google?game=googly")).json();
    const q = new URL(url).searchParams;
    assert.strictEqual(q.get("to"), "universa"); assert.strictEqual(q.get("port"), String(port));
    const forged = await orig(base + "/auth?state=nope&id=gid");
    assert.strictEqual(forged.status, 400);
    globalThis.fetch = fakeFetch([]);
    const ok = await orig(`${base}/auth?state=${q.get("state")}&id=gid&at=x`);
    assert.strictEqual(ok.status, 200);
    assert.match(await ok.text(), /Signed in as g@x.com/);
    assert.strictEqual(cfg.load().logins.googly.uid, "g1");
    const again = await orig(`${base}/auth?state=${q.get("state")}&id=gid`);
    assert.strictEqual(again.status, 400, "a state works once");
  } finally { globalThis.fetch = orig; srv.close(); }
});
