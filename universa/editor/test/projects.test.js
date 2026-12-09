"use strict";
const test = require("node:test");
const assert = require("node:assert");
const fs = require("fs"), os = require("os"), path = require("path");
process.env.UNIVERSA_PROJECTS = fs.mkdtempSync(path.join(os.tmpdir(), "uproj-"));
const P = require("../projects");

test("create, list, load, save a project", () => {
  const p = P.create("Space Race", "meridian");
  assert.strictEqual(p.game, "meridian");
  assert.ok(p.scene.objects.some(o => o.script));
  assert.throws(() => P.create("Space Race"), /already exists/);
  assert.deepStrictEqual(P.list().map(x => x.name), ["Space Race"]);
  const l = P.load("Space Race"); l.scene.objects.push({ id: "x" });
  P.save("Space Race", l);
  assert.strictEqual(P.load("Space Race").scene.objects.length, P.starterScene().objects.length + 1);
  assert.throws(() => P.save("Space Race", { scene: {} }), /Bad project/);
});

test("project names can't escape the projects folder", () => {
  for (const bad of ["../x", "a/b", "", ".hidden", "x".repeat(41)]) assert.throws(() => P.create(bad), /Use letters/);
});

test("assets import safely and export makes a playable folder", () => {
  P.create("Jets", "");
  const src = path.join(process.env.UNIVERSA_PROJECTS, "my jet!.glb"); fs.writeFileSync(src, "glb");
  const a = P.importAsset("Jets", src), b = P.importAsset("Jets", src);
  assert.strictEqual(a, "my jet_.glb"); assert.strictEqual(b, "my jet_ 2.glb");
  assert.throws(() => P.importAsset("Jets", __filename), /can import/);
  assert.throws(() => P.readAsset("Jets", "../project.json"), /Bad asset/);
  assert.deepStrictEqual(P.listAssets("Jets").map(x => x.kind), ["model", "model"]);
  const p = P.load("Jets"); p.scene.objects.push({ id: "j", name: "J", type: "model", src: a, pos: [0, 0, 0], rot: [0, 0, 0], scale: [1, 1, 1], color: "#fff", script: "" }); P.save("Jets", p);
  const out = fs.mkdtempSync(path.join(os.tmpdir(), "uexp-"));
  const files = P.exportWeb("Jets", out, path.join(__dirname, ".."));
  for (const f of ["index.html", "runtime.js", "player.js", "lib/three.module.js", "lib/cannon-es.js", "game.json", "assets/my jet_.glb"]) assert.ok(files.includes(f) && fs.existsSync(path.join(out, f)), f);
  assert.ok(!files.includes("assets/my jet_ 2.glb"), "only used assets are exported");
});

test("export includes every level, prefab assets, sounds and the features module", () => {
  const P2 = require("../projects");
  P2.create("Levels Demo", "");
  const p = P2.load("Levels Demo");
  p.levels = { "Level 2": { objects: [{ id: "s", name: "Bell", type: "box", pos: [0, 0, 0], rot: [0, 0, 0], scale: [1, 1, 1], sound: { src: "bell.mp3" } }] } };
  p.level = "Main"; P2.save("Levels Demo", p);
  const dest = require("path").join(require("os").tmpdir(), "u-exp-" + Date.now());
  const out = P2.exportWeb("Levels Demo", dest, require("path").join(__dirname, ".."));
  assert.ok(out.includes("features.js"));
  const g = JSON.parse(require("fs").readFileSync(require("path").join(dest, "game.json"), "utf8"));
  assert.equal(g.start, "Main");
  assert.deepEqual(Object.keys(g.levels).sort(), ["Level 2", "Main"]);
  assert.equal(P2.listAssets("Levels Demo").length, 0);
});
