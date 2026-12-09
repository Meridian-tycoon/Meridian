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
  assert.strictEqual(P.load("Space Race").scene.objects.length, 4);
  assert.throws(() => P.save("Space Race", { scene: {} }), /Bad project/);
});

test("project names can't escape the projects folder", () => {
  for (const bad of ["../x", "a/b", "", ".hidden", "x".repeat(41)]) assert.throws(() => P.create(bad), /Use letters/);
});
