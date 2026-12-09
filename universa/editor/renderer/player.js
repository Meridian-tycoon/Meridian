// Plays an exported Universa game: loads game.json and its assets, then runs the shared runtime.
import * as THREE from "three";
import { Assets, prepare, buildObject, Game, applyEnv, Hud, Sounds } from "./runtime.js";

const hint = document.getElementById("hint");
try {
  const game = await (await fetch("game.json")).json();
  const levels = game.levels || { Main: game.scene };
  document.title = game.name || "Universa game";
  const renderer = new THREE.WebGLRenderer({ antialias: true });
  renderer.setPixelRatio(Math.min(2, devicePixelRatio || 1)); renderer.shadowMap.enabled = true;
  document.body.prepend(renderer.domElement);
  const scene = new THREE.Scene();
  const hemi = new THREE.HemisphereLight(0xdfe8ff, 0x3a3428, 0.9); scene.add(hemi);
  const camera = new THREE.PerspectiveCamera(55, 1, 0.1, 2000);
  const getBytes = async n => (await fetch("assets/" + encodeURIComponent(n))).arrayBuffer();
  const assets = new Assets(getBytes), sounds = new Sounds(camera, getBytes), hud = new Hud(document.body);
  const keys = new Set();
  addEventListener("keydown", e => { keys.add(e.key.toLowerCase()); if (e.key === " ") e.preventDefault(); });
  addEventListener("keyup", e => keys.delete(e.key.toLowerCase()));
  addEventListener("blur", () => keys.clear());
  let g = null, meshes = new Map();
  async function load(name) {
    const lv = levels[name]; if (!lv) return console.warn("No level " + name);
    if (g) g.stop();
    for (const m of meshes.values()) scene.remove(m);
    meshes = new Map();
    camera.position.set(7, 6, 9); camera.lookAt(0, 1, 0);
    applyEnv(scene, lv, hemi);
    await prepare(assets, lv.objects, m => console.warn(m));
    for (const o of lv.objects) { const m = buildObject(o, assets); meshes.set(o.id, m); scene.add(m); }
    g = new Game({ objects: lv.objects, meshes, camera, dom: renderer.domElement, keys, hud, ui: lv.ui, sounds, assets, onLevel: load, log: m => console.log(m) }).start();
    return g;
  }
  await load(game.start && levels[game.start] ? game.start : Object.keys(levels)[0]);
  hint.textContent = g.player ? "WASD or arrows to move, Space to jump, drag to look" : game.name;
  setTimeout(() => hint.style.display = "none", 6000);
  // browsers only allow sound after the first click or key press
  const unlock = () => { if (sounds.listener) sounds.listener.context.resume(); };
  addEventListener("pointerdown", unlock); addEventListener("keydown", unlock);
  const size = () => { renderer.setSize(innerWidth, innerHeight, false); camera.aspect = innerWidth / innerHeight; camera.updateProjectionMatrix(); };
  addEventListener("resize", size); size();
  const clock = new THREE.Clock();
  renderer.setAnimationLoop(() => { const dt = Math.min(0.1, clock.getDelta()); if (g) g.update(dt); renderer.render(scene, camera); });
} catch (e) {
  hint.style.display = "none";
  const el = document.getElementById("err"); el.style.display = "grid";
  el.textContent = "This game couldn't start: " + e.message + ". Open it through a web server, such as GitHub Pages, not straight from the file.";
}
