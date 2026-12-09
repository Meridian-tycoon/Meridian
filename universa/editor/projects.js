// Universa Editor projects: one folder per project in ~/Universa/Projects, each with project.json.
"use strict";
const fs = require("fs");
const path = require("path");
const os = require("os");

const DIR = process.env.UNIVERSA_PROJECTS || path.join(os.homedir(), "Universa", "Projects");
const NAME = /^[A-Za-z0-9][A-Za-z0-9 _-]{0,39}$/;

function starterScene() {
  return {
    sky: "#87b5e8",
    objects: [
      { id: "ground", name: "Ground", type: "plane", pos: [0, 0, 0], rot: [-90, 0, 0], scale: [20, 20, 1], color: "#5f8f4e", script: "" },
      { id: "sun", name: "Sun", type: "light", pos: [5, 10, 4], rot: [0, 0, 0], scale: [1, 1, 1], color: "#ffffff", script: "" },
      { id: "cube", name: "Spinning cube", type: "box", pos: [0, 1, 0], rot: [0, 0, 0], scale: [1, 1, 1], color: "#e8a33d",
        script: "// Runs every frame in Play mode.\n// obj: this object, dt: seconds since last frame, t: seconds since Play, keys: keys held down\nobj.rotation.y += dt;" }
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

module.exports = { DIR, list, create, load, save, starterScene };
