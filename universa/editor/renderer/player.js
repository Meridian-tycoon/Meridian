// Plays an exported Universa game: loads game.json and its assets, then runs the shared runtime.
import * as THREE from "three";
import { Assets, prepare, buildObject, Game } from "./runtime.js";

const hint = document.getElementById("hint");
try {
  const game = await (await fetch("game.json")).json();
  document.title = game.name || "Universa game";
  const renderer = new THREE.WebGLRenderer({ antialias: true });
  renderer.setPixelRatio(Math.min(2, devicePixelRatio || 1)); renderer.shadowMap.enabled = true;
  document.body.prepend(renderer.domElement);
  const scene = new THREE.Scene(); scene.background = new THREE.Color(game.scene.sky || "#87b5e8");
  scene.add(new THREE.HemisphereLight(0xdfe8ff, 0x3a3428, 0.9));
  const camera = new THREE.PerspectiveCamera(55, 1, 0.1, 2000); camera.position.set(7, 6, 9); camera.lookAt(0, 1, 0);
  const assets = new Assets(async n => (await fetch("assets/" + encodeURIComponent(n))).arrayBuffer());
  await prepare(assets, game.scene.objects, m => console.warn(m));
  const meshes = new Map();
  for (const o of game.scene.objects) { const m = buildObject(o, assets); meshes.set(o.id, m); scene.add(m); }
  const keys = new Set();
  addEventListener("keydown", e => { keys.add(e.key.toLowerCase()); if (e.key === " ") e.preventDefault(); });
  addEventListener("keyup", e => keys.delete(e.key.toLowerCase()));
  addEventListener("blur", () => keys.clear());
  const g = new Game({ objects: game.scene.objects, meshes, camera, dom: renderer.domElement, keys, log: m => console.log(m) }).start();
  hint.textContent = g.player ? "WASD or arrows to move, Space to jump, drag to look" : game.name;
  setTimeout(() => hint.style.display = "none", 6000);
  const size = () => { renderer.setSize(innerWidth, innerHeight, false); camera.aspect = innerWidth / innerHeight; camera.updateProjectionMatrix(); };
  addEventListener("resize", size); size();
  const clock = new THREE.Clock();
  renderer.setAnimationLoop(() => { g.update(Math.min(0.1, clock.getDelta())); renderer.render(scene, camera); });
} catch (e) {
  hint.style.display = "none";
  const el = document.getElementById("err"); el.style.display = "grid";
  el.textContent = "This game couldn't start: " + e.message + ". Open it through a web server, such as GitHub Pages, not straight from the file.";
}
