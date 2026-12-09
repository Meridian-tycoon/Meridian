// Universa Editor projects: one folder per project in ~/Universa/Projects, each with project.json.
"use strict";
const fs = require("fs");
const path = require("path");
const os = require("os");

const DIR = process.env.UNIVERSA_PROJECTS || path.join(os.homedir(), "Universa", "Projects");
const NAME = /^[A-Za-z0-9][A-Za-z0-9 _-]{0,39}$/;

function starterScene() {
  const crate = (i, x, z) => ({ id: "crate" + i, name: "Crate " + i, type: "box", pos: [x, 0.5 + (i % 2) * 1.2, z], rot: [0, i * 20, 0], scale: [1, 1, 1], color: "#b07a3c", physics: "dynamic", mass: 1, script: "" });
  return {
    sky: "#87b5e8",
    objects: [
      { id: "ground", name: "Ground", type: "plane", pos: [0, 0, 0], rot: [-90, 0, 0], scale: [30, 30, 1], color: "#5f8f4e", physics: "static", script: "" },
      { id: "sun", name: "Sun", type: "light", pos: [6, 12, 5], rot: [0, 0, 0], scale: [1, 1, 1], color: "#ffffff", script: "" },
      { id: "player", name: "Player", type: "cylinder", pos: [0, 1, 4], rot: [0, 0, 0], scale: [0.8, 1.8, 0.8], color: "#4f8cff", player: true, speed: 5, jump: 5, script: "" },
      crate(1, -2, 0), crate(2, -2, 0.1), crate(3, 2, -1), crate(4, 2.2, -1),
      { id: "cube", name: "Spinning cube", type: "box", pos: [0, 2, -4], rot: [0, 0, 0], scale: [1.4, 1.4, 1.4], color: "#e8a33d", physics: "none",
        script: "// Runs every frame in Play.\n// obj: this object, dt: seconds since last frame, t: seconds since Play,\n// keys: keys held down, scene.find(name): another object\nobj.rotation.y += dt;\nobj.position.y = 2 + Math.sin(t * 2) * 0.3;" }
    ]
  };
}

function file(name) {
  if (!NAME.test(String(name || ""))) throw new Error("Use letters, numbers, spaces, - or _ (up to 40)");
  return path.join(DIR, name, "project.json");
}
function list() {
  if (!fs.existsSync(DIR)) return [];
  return fs.readdirSync(DIR).filter(n => NAME.test(n) && fs.existsSync(path.join(DIR, n, "project.json"))).map(n => {
    const st = fs.statSync(path.join(DIR, n, "project.json"));
    return { name: n, changed: st.mtimeMs };
  }).sort((a, b) => b.changed - a.changed);
}
function create(name, game) {
  const f = file(name);
  if (fs.existsSync(f)) throw new Error(`A project called ${name} already exists`);
  fs.mkdirSync(path.dirname(f), { recursive: true });
  const p = { name, game: game || "", version: 1, scene: starterScene() };
  fs.writeFileSync(f, JSON.stringify(p, null, 2));
  return p;
}
function load(name) { return JSON.parse(fs.readFileSync(file(name), "utf8")); }
function save(name, project) {
  if (!project || !project.scene || !Array.isArray(project.scene.objects)) throw new Error("Bad project data");
  const f = file(name), tmp = f + ".tmp";
  fs.writeFileSync(tmp, JSON.stringify(project, null, 2));
  fs.renameSync(tmp, f);   // never leaves a half-written project
  return true;
}

// ---------- assets: files in <project>/assets ----------
const ASSET = /^[A-Za-z0-9][A-Za-z0-9 ._-]{0,79}\.(glb|gltf|png|jpe?g|webp|mp3|wav|ogg)$/i;
function assetDir(name) { return path.join(path.dirname(file(name)), "assets"); }
function assetPath(name, a) { if (!ASSET.test(String(a || "")) || a.includes("..")) throw new Error("Bad asset name"); return path.join(assetDir(name), a); }
function listAssets(name) {
  const d = assetDir(name); if (!fs.existsSync(d)) return [];
  return fs.readdirSync(d).filter(a => ASSET.test(a)).map(a => ({ name: a, kind: /\.(glb|gltf)$/i.test(a) ? "model" : /\.(mp3|wav|ogg)$/i.test(a) ? "sound" : "texture", size: fs.statSync(path.join(d, a)).size }));
}
function importAsset(name, src) {
  let base = path.basename(src).replace(/[^A-Za-z0-9 ._-]/g, "_").replace(/^[^A-Za-z0-9]+/, "");
  if (!ASSET.test(base)) throw new Error("Universa can import .glb, .gltf, .png, .jpg, .webp, .mp3, .wav and .ogg files");
  fs.mkdirSync(assetDir(name), { recursive: true });
  const ext = path.extname(base), stem = base.slice(0, -ext.length);
  for (let i = 2; fs.existsSync(path.join(assetDir(name), base)); i++) base = `${stem} ${i}${ext}`;
  fs.copyFileSync(src, path.join(assetDir(name), base));
  return base;
}
function readAsset(name, a) { return fs.readFileSync(assetPath(name, a)); }

// ---------- export: a folder that plays the game in any browser ----------
// editorDir: this editor's folder (for the runtime and libraries). Returns the files written.
function exportWeb(name, dest, editorDir, rendererDir) {
  rendererDir = rendererDir || path.join(editorDir, "renderer");
  const p = load(name), nm = path.join(editorDir, "node_modules");
  // the packaged app has no node_modules/three/examples (electron-builder strips "examples"), so use the vendored copy
  const jsm = fs.existsSync(path.join(editorDir, "renderer", "vendor", "jsm")) ? path.join(editorDir, "renderer", "vendor", "jsm") : path.join(nm, "three", "examples", "jsm");
  const copy = (from, to) => { fs.mkdirSync(path.dirname(path.join(dest, to)), { recursive: true }); fs.copyFileSync(from, path.join(dest, to)); return to; };
  fs.mkdirSync(dest, { recursive: true });
  const out = [
    copy(path.join(rendererDir, "player.html"), "index.html"),
    copy(path.join(rendererDir, "player.js"), "player.js"),
    copy(path.join(rendererDir, "runtime.js"), "runtime.js"),
    copy(path.join(rendererDir, "features.js"), "features.js"),
    copy(path.join(nm, "three", "build", "three.module.js"), "lib/three.module.js"),
    copy(path.join(jsm, "loaders", "GLTFLoader.js"), "lib/addons/loaders/GLTFLoader.js"),
    copy(path.join(jsm, "utils", "BufferGeometryUtils.js"), "lib/addons/utils/BufferGeometryUtils.js"),
    copy(path.join(jsm, "utils", "SkeletonUtils.js"), "lib/addons/utils/SkeletonUtils.js"),
    copy(path.join(nm, "cannon-es", "dist", "cannon-es.js"), "lib/cannon-es.js")
  ];
  const levels = Object.assign({}, p.levels || {}, { [p.level || "Main"]: p.scene });
  const start = levels.Main ? "Main" : (p.level || "Main");
  const used = new Set([...Object.values(levels), { objects: Object.values(p.prefabs || {}) }].flatMap(l => l.objects).flatMap(o => [o.type === "model" && o.src, o.texture, o.sound && o.sound.src]).filter(Boolean));
  for (const a of used) { try { out.push(copy(assetPath(name, a), "assets/" + a)); } catch (e) {} }
  fs.writeFileSync(path.join(dest, "game.json"), JSON.stringify({ name: p.name, start, scene: levels[start], levels }, null, 2)); out.push("game.json");
  fs.writeFileSync(path.join(dest, ".nojekyll"), "");
  return out;
}

module.exports = { DIR, list, create, load, save, starterScene, listAssets, importAsset, readAsset, exportWeb };
