// Universa Editor (stage 1): projects, 3D scene editing, Play mode with object scripts, and the server panel.
import * as THREE from "three";
import { OrbitControls } from "three/addons/controls/OrbitControls.js";
import { TransformControls } from "three/addons/controls/TransformControls.js";
import { Assets, prepare, buildObject, applyObject, Game, TYPES, D2R, applyEnv, envOf, Hud, Sounds, WHEN, DO, FX_PRESETS, FX_DEFAULT, TERRAIN_DEFAULT, tickParticles } from "./runtime.js";

const U = window.universa;
const $ = id => document.getElementById(id);
const esc = s => String(s).replace(/[&<>"']/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
const ICON = { box: "■", sphere: "●", cylinder: "▮", cone: "▲", plane: "▬", light: "☀", model: "◆", terrain: "⛰", particles: "✦" };
const TYPE_NAME = TYPES;

const E = { name: null, project: null, sel: null, playing: false, undo: [], redo: [], dirty: false, games: [] };

// ---------- console ----------
function log(msg, err) {
  const c = $("console"), d = document.createElement("div");
  if (err) d.className = "e";
  const t = document.createElement("span"); t.className = "t"; t.textContent = new Date().toLocaleTimeString();
  d.append(t, document.createTextNode(String(msg)));
  c.append(d); while (c.childNodes.length > 300) c.firstChild.remove();
  c.parentElement.scrollTop = 1e9;
}

// ---------- 3D view ----------
const view = $("view");
const renderer = new THREE.WebGLRenderer({ antialias: true, preserveDrawingBuffer: true });
renderer.setPixelRatio(Math.min(2, window.devicePixelRatio || 1));
renderer.shadowMap.enabled = true;
view.prepend(renderer.domElement);
const scene = new THREE.Scene();
const camera = new THREE.PerspectiveCamera(55, 1, 0.1, 2000);
camera.position.set(7, 6, 9);
const orbit = new OrbitControls(camera, renderer.domElement);
orbit.target.set(0, 1, 0); orbit.enableDamping = true;
const hemi = new THREE.HemisphereLight(0xdfe8ff, 0x3a3428, 0.9); scene.add(hemi);
const grid = new THREE.GridHelper(40, 40, 0x556070, 0x2c323c); scene.add(grid);
const root = new THREE.Group(); scene.add(root);
const tc = new TransformControls(camera, renderer.domElement);
scene.add(tc.getHelper());
tc.addEventListener("dragging-changed", e => {
  orbit.enabled = !e.value;
  if (e.value) snapshot(); else { readBack(); renderInspector(); markDirty(); }
});
tc.addEventListener("objectChange", () => { readBack(); renderInspector(true); });

const meshes = new Map();   // id -> Object3D

let assets = null;
const build = o => buildObject(o, assets);
const apply = (m, o) => applyObject(m, o, assets);
async function rebuildAsync() { await prepare(assets, objs(), log); rebuild(); }
function rebuild() {
  tc.detach();
  for (const m of meshes.values()) { root.remove(m); m.traverse(c => { c.geometry && c.geometry.dispose(); c.material && c.material.dispose(); }); }
  meshes.clear();
  for (const o of objs()) { const m = build(o); meshes.set(o.id, m); root.add(m); }
  applyEnv(scene, E.project.scene, hemi);
  if (!E.playing) renderHud();
  attach();
}
const objs = () => E.project.scene.objects;
const cur = () => objs().find(o => o.id === E.sel) || null;
function attach() { const m = E.sel && meshes.get(E.sel); if (m && !E.playing) tc.attach(m); else tc.detach(); }
const r3 = v => Math.round(v * 1000) / 1000;
function readBack() {   // gizmo moved a mesh: copy it into the scene data
  const o = cur(), m = o && meshes.get(o.id); if (!m) return;
  o.pos = m.position.toArray().map(r3);
  o.rot = [m.rotation.x, m.rotation.y, m.rotation.z].map(a => r3(a / D2R));
  o.scale = m.scale.toArray().map(r3);
}

function resize() {
  const w = view.clientWidth, h = view.clientHeight; if (!w || !h) return;
  renderer.setSize(w, h, false); camera.aspect = w / h; camera.updateProjectionMatrix();
}
const ro = new ResizeObserver(resize); ro.observe(view);

// click to select (ignore drags)
let down = null;
renderer.domElement.addEventListener("pointerdown", e => { down = [e.clientX, e.clientY]; });
renderer.domElement.addEventListener("pointerup", e => {
  if (!down || Math.hypot(e.clientX - down[0], e.clientY - down[1]) > 4 || E.playing || tc.dragging) return;
  const r = renderer.domElement.getBoundingClientRect();
  const ray = new THREE.Raycaster();
  ray.setFromCamera(new THREE.Vector2(((e.clientX - r.left) / r.width) * 2 - 1, -((e.clientY - r.top) / r.height) * 2 + 1), camera);
  const hit = ray.intersectObjects(root.children, true)[0];
  let n = hit && hit.object; while (n && !n.userData.id) n = n.parent;
  select(n ? n.userData.id : null);
});

// ---------- play mode ----------
const keys = new Set();
addEventListener("keydown", e => { keys.add(e.key.toLowerCase()); if (E.playing && e.key === " ") e.preventDefault(); });
addEventListener("keyup", e => keys.delete(e.key.toLowerCase()));
addEventListener("blur", () => keys.clear());
let play = null;
function startPlay() {
  if (E.playing) return;
  E.playing = true; E.before = JSON.stringify(E.project.scene); E.cam = [camera.position.clone(), orbit.target.clone()];
  tc.detach(); grid.visible = false;
  play = new Game({ objects: objs(), meshes, camera, dom: renderer.domElement, keys, log, hud, ui: E.project.scene.ui, sounds, assets, onLevel: name => { stopPlay(); if (switchLevel(name)) setTimeout(startPlay, 50); } }).start();
  orbit.enabled = !play.player;
  $("tb-play").textContent = "■ Stop"; $("tb-play").classList.add("on"); $("playbadge").classList.remove("hidden");
  $("playbadge").textContent = play.player ? "Playing: WASD or arrows to move, Space to jump, drag to look. Esc stops." : "Playing. Press Stop or Esc to return.";
  log(`Play started (${play.scripts.length} script${play.scripts.length === 1 ? "" : "s"}, ${play.bodies.length} physics object${play.bodies.length === 1 ? "" : "s"}${play.player ? ", player" : ""})`);
}
function stopPlay() {
  if (!E.playing) return;
  play.stop(); E.playing = false; play = null; renderHud(); grid.visible = true; orbit.enabled = true;
  camera.position.copy(E.cam[0]); orbit.target.copy(E.cam[1]);
  E.project.scene = JSON.parse(E.before);   // Play never changes the saved scene
  rebuild(); renderTree(); renderInspector();
  $("tb-play").textContent = "▶ Play"; $("tb-play").classList.remove("on"); $("playbadge").classList.add("hidden");
  log("Play stopped");
}
const clock = new THREE.Clock();
function frame() {
  const dt = Math.min(0.1, clock.getDelta());
  if (play) play.update(dt); else for (const m of meshes.values()) if (m.userData.fx) tickParticles(m, dt);
  if (!play || !play.player) orbit.update();
  renderer.render(scene, camera);
  requestAnimationFrame(frame);
}

// ---------- editing ----------
function snapshot() { E.undo.push(JSON.stringify({ s: E.project.scene, sel: E.sel })); if (E.undo.length > 100) E.undo.shift(); E.redo = []; }
function restore(from, to) {
  if (!from.length || E.playing) return;
  to.push(JSON.stringify({ s: E.project.scene, sel: E.sel }));
  const x = JSON.parse(from.pop()); E.project.scene = x.s; E.sel = x.sel;
  rebuild(); renderTree(); renderInspector(); renderUI(); markDirty();
}
function markDirty() { E.dirty = true; $("tb-saved").textContent = "Not saved"; }
let uid = 0;
const newId = () => Date.now().toString(36) + (uid++).toString(36);
function add(type, src) {
  if (E.playing) return;
  snapshot();
  const n = objs().filter(o => o.type === type).length + 1;
  const o = { id: newId(), name: `${TYPE_NAME[type]} ${n}`, type, pos: type === "light" ? [3, 8, 3] : [0, type === "plane" ? 0.01 : 0.5, 0],
    rot: type === "plane" ? [-90, 0, 0] : [0, 0, 0], scale: [1, 1, 1], color: type === "light" ? "#ffffff" : "#9aa7bd", physics: "none", script: "" };
  if (src) { o.src = src; o.name = src.replace(/\.[^.]+$/, ""); o.pos[1] = 0; }
  if (type === "terrain") Object.assign(o, { pos: [0, 0, 0], rot: [0, 0, 0], color: "#5f8f4e", physics: "static", terrain: { ...TERRAIN_DEFAULT, seed: Math.floor(Math.random() * 1000) } });
  if (type === "particles") Object.assign(o, { pos: [0, 1, 0], fx: { ...FX_DEFAULT, ...FX_PRESETS.fire }, preset: "fire" });
  objs().push(o); rebuildAsync().then(() => select(o.id)); markDirty();
}
function duplicate() {
  const o = cur(); if (!o || E.playing) return;
  snapshot();
  const c = JSON.parse(JSON.stringify(o)); c.id = newId(); c.name = o.name + " copy"; c.pos[0] += 1;
  objs().push(c); rebuild(); select(c.id); markDirty();
}
function remove() {
  const o = cur(); if (!o || E.playing) return;
  snapshot();
  E.project.scene.objects = objs().filter(x => x !== o); E.sel = null;
  rebuild(); renderTree(); renderInspector(); markDirty();
  log(`Deleted ${o.name}`);
}
function select(id) { E.sel = id; attach(); renderTree(); renderInspector(); }

function renderTree() {
  $("tree").innerHTML = objs().map(o => `<div class="it${o.id === E.sel ? " sel" : ""}" data-id="${esc(o.id)}"><span class="ic">${o.player ? "☺" : ICON[o.type] || "■"}</span>${esc(o.name)}</div>`).join("")
    || '<div class="empty">Empty scene. Use ＋ Add.</div>';
}
$("tree").addEventListener("click", e => { const it = e.target.closest(".it"); if (it) select(it.dataset.id); });

function renderInspector(numbersOnly) {
  const o = cur(), el = $("insp");
  if (numbersOnly && o) {   // while dragging: only refresh the numbers, keep focus
    for (const k of ["pos", "rot", "scale"]) o[k].forEach((v, i) => { const f = el.querySelector(`[data-k="${k}"][data-i="${i}"]`); if (f && document.activeElement !== f) f.value = v; });
    return;
  }
  if (!o) {
    const v = envOf(E.project.scene);
    el.innerHTML = `<div class="sect" style="margin-top:0;border:0">Environment (this level)</div>
      <label>Sky</label><select id="e-sky"><option value="gradient"${v.sky === "gradient" ? " selected" : ""}>Gradient sky</option><option value="flat"${v.sky !== "gradient" ? " selected" : ""}>Flat colour</option></select>
      <div class="v3" style="grid-template-columns:1fr 1fr"><div><label>Top</label><input type="color" id="e-top" value="${esc(v.top)}"></div><div><label>Horizon</label><input type="color" id="e-bottom" value="${esc(v.bottom)}"></div></div>
      <label>Fog (0 = none)</label><input type="range" id="e-fog" min="0" max="20" step="0.5" value="${v.fog}">
      <label>Fog colour</label><input type="color" id="e-fogColor" value="${esc(v.fogColor)}">
      <label>Ambient light</label><input type="range" id="e-ambient" min="0" max="2" step="0.05" value="${v.ambient}">
      <p class="mut">Select an object to edit it. Keys: W move, E rotate, R scale, Delete remove, Ctrl/Cmd+D duplicate.</p>`;
    for (const k of ["sky", "top", "bottom", "fog", "fogColor", "ambient"]) {
      const f = $("e-" + k);
      f.onfocus = f.onpointerdown = () => { if (!f._s) { snapshot(); f._s = 1; } };
      f[k === "sky" ? "onchange" : "oninput"] = () => { E.project.scene.env = { ...envOf(E.project.scene), [k]: f.type === "range" ? +f.value : f.value }; if (k === "top") E.project.scene.sky = f.value; applyEnv(scene, E.project.scene, hemi); markDirty(); };
    }
    return;
  }
  const v3 = (k, lab) => `<label>${lab}</label><div class="v3">${["X", "Y", "Z"].map((a, i) => `<div class="ax"><span>${a}</span><input type="number" step="${k === "rot" ? 5 : 0.1}" data-k="${k}" data-i="${i}" value="${o[k][i]}"></div>`).join("")}</div>`;
  el.innerHTML = `<label>Name</label><input id="i-name" value="${esc(o.name)}" maxlength="40">
    <label>Type</label><div>${TYPE_NAME[o.type]}</div>
    ${v3("pos", "Position")}${v3("rot", "Rotation (degrees)")}${v3("scale", "Scale")}
    ${o.type === "particles" ? "" : o.type === "model" ? `<label>Model file</label><div>${esc(o.src || "none")}</div>` : `<label>Colour</label><input type="color" id="i-color" value="${esc(o.color)}">`}
    ${["light", "model", "terrain", "particles"].includes(o.type) ? "" : `<label>Texture</label><select id="i-tex"><option value="">None</option>${E.assets.filter(a => a.kind === "texture").map(a => `<option${a.name === o.texture ? " selected" : ""}>${esc(a.name)}</option>`).join("")}</select>`}
    ${["light", "terrain", "particles"].includes(o.type) ? "" : `<label>Physics</label><select id="i-phys"${o.player ? " disabled" : ""}>${[["none", "None (not solid)"], ["static", "Static (solid, never moves)"], ["dynamic", "Dynamic (falls, can be pushed)"]].map(([v, l]) => `<option value="${v}"${(o.physics || "none") === v ? " selected" : ""}>${l}</option>`).join("")}</select>
    ${o.physics === "dynamic" || o.player ? `<label>Mass (kg)</label><input type="number" id="i-mass" min="0.01" step="0.5" value="${+o.mass || 1}">` : ""}
    <label class="chk"><input type="checkbox" id="i-player"${o.player ? " checked" : ""}> Player (WASD to move, Space to jump, camera follows)</label>
    ${o.player ? `<div class="v3" style="grid-template-columns:1fr 1fr"><div class="ax"><span>Speed</span><input type="number" id="i-speed" step="0.5" value="${+o.speed || 5}"></div><div class="ax"><span>Jump</span><input type="number" id="i-jump" step="0.5" value="${+o.jump || 5}"></div></div>` : ""}`}
    ${typeFields(o)}${soundFields(o)}${blockFields(o)}
    <label>Script (runs every frame in Play)</label><textarea id="i-script" spellcheck="false" placeholder="obj.rotation.y += dt;">${esc(o.script || "")}</textarea>
    <div class="row" style="margin-top:12px"><button id="i-prefab">Save as prefab</button></div>
    <button class="del" id="i-del">Delete object</button>`;
  wireExtras(o);
  $("i-name").onchange = e => { snapshot(); o.name = e.target.value.trim().slice(0, 40) || o.name; renderTree(); markDirty(); };
  el.querySelectorAll("[data-k][data-i]").forEach(f => f.onchange = () => {
    const n = parseFloat(f.value); if (!isFinite(n)) { f.value = o[f.dataset.k][+f.dataset.i]; return; }
    snapshot(); o[f.dataset.k][+f.dataset.i] = n; apply(meshes.get(o.id), o); markDirty();
  });
  const ch = (id, fn, full) => { const f = $(id); if (f) f.onchange = e => { snapshot(); fn(e.target); apply(meshes.get(o.id), o); markDirty(); if (full) renderInspector(); }; };
  if ($("i-color")) { $("i-color").onfocus = () => snapshot(); $("i-color").oninput = e => { o.color = e.target.value; apply(meshes.get(o.id), o); markDirty(); }; }
  ch("i-tex", f => { if (f.value) o.texture = f.value; else delete o.texture; prepare(assets, [o], log).then(() => apply(meshes.get(o.id), o)); });
  ch("i-phys", f => { o.physics = f.value; }, 1);
  ch("i-mass", f => { o.mass = Math.max(0.01, +f.value || 1); });
  ch("i-player", f => { if (f.checked) { for (const x of objs()) delete x.player; o.player = true; o.speed = o.speed || 5; o.jump = o.jump || 5; } else delete o.player; renderTree(); }, 1);
  ch("i-speed", f => { o.speed = +f.value || 5; });
  ch("i-jump", f => { o.jump = +f.value || 5; });
  $("i-script").onfocus = () => snapshot();
  $("i-script").oninput = e => { o.script = e.target.value; markDirty(); };
  $("i-script").onkeydown = e => { if (e.key === "Tab") { e.preventDefault(); document.execCommand("insertText", false, "  "); } };
  $("i-del").onclick = remove;
}

function setMode(m) { tc.setMode(m); for (const [id, k] of [["tb-move", "translate"], ["tb-rot", "rotate"], ["tb-scale", "scale"]]) $(id).classList.toggle("on", k === m); }
$("tb-move").onclick = () => setMode("translate");
$("tb-rot").onclick = () => setMode("rotate");
$("tb-scale").onclick = () => setMode("scale");
$("tb-add").onclick = e => {
  e.stopPropagation();
  const pf = Object.keys(E.project.prefabs || {});
  $("pfmenu").innerHTML = pf.length ? '<div class="mut" style="padding:4px 8px">Prefabs</div>' + pf.map(n => `<button data-pf="${esc(n)}">◈ ${esc(n)}</button>`).join("") : "";
  $("addmenu").classList.toggle("hidden");
};
$("addmenu").onclick = async e => {
  const b = e.target.closest("button"); if (!b) return;
  $("addmenu").classList.add("hidden");
  if (b.dataset.pf) return addPrefab(b.dataset.pf);
  if (b.dataset.t !== "import") return add(b.dataset.t);
  try { const got = await U.assets.import(E.name); await refreshAssets(); for (const a of got) if (/\.(glb|gltf)$/i.test(a)) add("model", a); else if (/\.(mp3|wav|ogg)$/i.test(a)) log(`Imported ${a}. Pick it under Sound on any object.`); }
  catch (err) { log("Import failed: " + err.message, 1); }
};
document.addEventListener("click", () => $("addmenu").classList.add("hidden"));
$("tb-undo").onclick = () => restore(E.undo, E.redo);
$("tb-redo").onclick = () => restore(E.redo, E.undo);
$("tb-play").onclick = () => E.playing ? stopPlay() : startPlay();
$("tb-save").onclick = () => saveProject();
$("tb-home").onclick = async () => { if (E.playing) stopPlay(); if (E.dirty) await saveProject(); showHome(); };

addEventListener("keydown", e => {
  const typing = /^(INPUT|TEXTAREA|SELECT)$/.test(document.activeElement.tagName);
  const mod = e.metaKey || e.ctrlKey;
  if ($("editor").classList.contains("hidden")) return;
  if (mod && e.key.toLowerCase() === "s") { e.preventDefault(); saveProject(); return; }
  if (mod && e.key.toLowerCase() === "p") { e.preventDefault(); E.playing ? stopPlay() : startPlay(); return; }
  if (e.key === "Escape" && E.playing) { stopPlay(); return; }
  if (typing || E.playing) return;
  if (mod && e.key.toLowerCase() === "z") { e.preventDefault(); e.shiftKey ? restore(E.redo, E.undo) : restore(E.undo, E.redo); return; }
  if (mod && e.key.toLowerCase() === "d") { e.preventDefault(); duplicate(); return; }
  if (e.key === "Delete" || e.key === "Backspace") { remove(); return; }
  if (e.key === "w") setMode("translate"); else if (e.key === "e") setMode("rotate"); else if (e.key === "r") setMode("scale");
  else if (e.key === "f" && cur()) { orbit.target.copy(meshes.get(E.sel).position); }
});

async function saveProject() {
  if (!E.name) return;
  const scene0 = E.playing ? JSON.parse(E.before) : E.project.scene;
  try { await U.projects.save(E.name, { ...E.project, scene: scene0 }); E.dirty = false; $("tb-saved").textContent = "Saved"; log("Saved"); }
  catch (err) { log("Couldn't save: " + err.message, 1); }
}

// ---------- server panel ----------
const game = () => E.project && E.project.game;
async function refreshServer() {
  E.games = await U.games();
  const g = E.games.find(x => x.name === game());
  $("srv-game").textContent = g ? g.title : "No server game";
  $("srv-who").textContent = g ? (g.signedIn ? "Signed in as " + g.signedIn : "Not signed in") : "Pick one when you make a project.";
  for (const id of ["srv-google", "srv-out", "srv-tick", "srv-read", "srv-post"]) $(id).disabled = !g;
  $("srv-google").classList.toggle("hidden", !!(g && g.signedIn) || !(g && g.google));
}
const run = (label, p) => p.then(r => { log(label + (r === undefined ? "" : ": " + (typeof r === "string" ? r : JSON.stringify(r)))); refreshServer(); return r; }).catch(err => log(label + " failed: " + err.message, 1));
$("srv-google").onclick = () => run("Opened Google sign-in in your browser. Come back here when it says you're signed in", U.server.google(game()).then(() => undefined));
$("srv-out").onclick = () => run("Signed out", U.server.logout(game()).then(() => undefined));
$("srv-tick").onclick = () => run("Server tick", U.server.tick(game()));
$("srv-read").onclick = () => run("Read " + ($("srv-path").value || "world/gdp"), U.server.read(game(), $("srv-path").value || "world/gdp"));
$("srv-post").onclick = () => {
  const t = $("srv-title").value.trim(); if (!t) return log("Give the update a title first", 1);
  run("Posted update", U.server.post(game(), t, $("srv-body").value, $("srv-kind").value)).then(id => { if (id) { $("srv-title").value = ""; $("srv-body").value = ""; } });
};
document.querySelector("#editor .tabs").onclick = e => {
  const b = e.target.closest("button"); if (!b) return;
  document.querySelectorAll("#editor .tabs button").forEach(x => x.classList.toggle("on", x === b));
  $("tab-console").classList.toggle("hidden", b.dataset.tab !== "console");
  $("tab-server").classList.toggle("hidden", b.dataset.tab !== "server");
  $("tab-assets").classList.toggle("hidden", b.dataset.tab !== "assets");
  $("tab-ui").classList.toggle("hidden", b.dataset.tab !== "ui"); if (b.dataset.tab === "ui") renderUI();
};
U.onFocus(() => { if (E.project) refreshServer(); });

// ---------- assets + export ----------
E.assets = [];
async function refreshAssets() {
  E.assets = await U.assets.list(E.name);
  $("assets").innerHTML = E.assets.map(a => `<button class="asset" data-a="${esc(a.name)}" data-k="${a.kind}" title="${a.kind === "model" ? "Add to scene" : "Use on the selected object"}"><span class="ic">${a.kind === "model" ? "◆" : a.kind === "sound" ? "♪" : "▦"}</span>${esc(a.name)}<span class="mut">${(a.size / 1024).toFixed(0)} KB</span></button>`).join("")
    || '<div class="empty">No assets yet. Import .glb/.gltf models (for example from Blender) or .png/.jpg textures.</div>';
}
$("as-import").onclick = async () => {
  try { const got = await U.assets.import(E.name); if (got.length) { log("Imported " + got.join(", ")); await refreshAssets(); renderInspector(); } }
  catch (err) { log("Import failed: " + err.message, 1); }
};
$("assets").onclick = async e => {
  const b = e.target.closest(".asset"); if (!b || E.playing) return;
  if (b.dataset.k === "model") return add("model", b.dataset.a);
  if (b.dataset.k === "sound") { const o = cur(); if (!o) return log("Select an object first, then click a sound to attach it", 1); snapshot(); o.sound = { volume: 1, spatial: true, ...(o.sound || {}), src: b.dataset.a }; renderInspector(); markDirty(); return log(`${b.dataset.a} attached to ${o.name}`); }
  const o = cur(); if (!o || ["light", "model"].includes(o.type)) return log("Select a shape first, then click a texture to put it on", 1);
  snapshot(); o.texture = b.dataset.a; await prepare(assets, [o], log); apply(meshes.get(o.id), o); renderInspector(); markDirty();
};
$("tb-export").onclick = async () => {
  if (E.dirty) await saveProject();
  try { const d = await U.exporter.web(E.name); if (d) log("Exported to " + d + ". Upload that folder to GitHub Pages (or any web host) to share the game."); }
  catch (err) { log("Export failed: " + err.message, 1); }
};
$("tb-preview").onclick = async () => {
  if (E.dirty) await saveProject();
  try { log("Opened in your browser: " + await U.exporter.preview(E.name)); } catch (err) { log("Preview failed: " + err.message, 1); }
};

// ---------- part 3: terrain, particles, sound, animation, blocks, prefabs, levels, game UI ----------
const hud = new Hud(view);
let sounds = null;
const num = (v, d) => (isFinite(parseFloat(v)) ? parseFloat(v) : d);
function field(id, label, val, attrs) { return `<div><label>${label}</label><input id="${id}" type="number" value="${esc(val)}" ${attrs || ""}></div>`; }
function typeFields(o) {
  if (o.type === "terrain") {
    const t = { ...TERRAIN_DEFAULT, ...o.terrain };
    return `<div class="sect">Terrain</div><div class="v3">${field("t-size", "Size", t.size, 'min="5" step="5"')}${field("t-height", "Height", t.height, 'min="0" step="0.5"')}${field("t-bumps", "Hills", t.bumps, 'min="0.5" step="0.5"')}${field("t-flat", "Flat land", t.flat, 'min="0" max="0.9" step="0.05"')}${field("t-seed", "Seed", t.seed, 'step="1"')}</div>
      <div class="row" style="margin-top:6px"><button id="t-new">🎲 New shape</button></div>
      <label class="chk"><input type="checkbox" id="t-solid"${o.physics !== "none" ? " checked" : ""}> Solid (things can walk on it)</label>`;
  }
  if (o.type === "particles") {
    const f = { ...FX_DEFAULT, ...o.fx };
    return `<div class="sect">Particles</div><label>Preset</label><select id="p-preset"><option value="">Custom</option>${Object.keys(FX_PRESETS).map(k => `<option${o.preset === k ? " selected" : ""}>${k}</option>`).join("")}</select>
      <div class="v3">${field("p-rate", "Per second", f.rate, 'min="0"')}${field("p-life", "Life (s)", f.life, 'min="0.1" step="0.1"')}${field("p-speed", "Speed", f.speed, 'step="0.5"')}${field("p-spread", "Spread", f.spread, 'min="0" step="0.1"')}${field("p-size", "Size", f.size, 'min="0.01" step="0.05"')}${field("p-gravity", "Gravity", f.gravity, 'step="0.5"')}${field("p-area", "Area", f.area || 0, 'min="0" step="1"')}</div>
      <div class="v3" style="grid-template-columns:1fr 1fr"><div><label>Start colour</label><input type="color" id="p-color" value="${esc(f.color)}"></div><div><label>End colour</label><input type="color" id="p-color2" value="${esc(f.color2)}"></div></div>`;
  }
  if (o.type === "model") {
    const clips = (assets && assets.clips.get(o.src)) || [];
    return clips.length ? `<label>Animation (plays in Play)</label><select id="m-anim"><option value="">None</option>${clips.map(c => `<option${c.name === o.anim ? " selected" : ""}>${esc(c.name)}</option>`).join("")}</select>` : "";
  }
  return "";
}
function soundFields(o) {
  const snd = E.assets.filter(a => a.kind === "sound"), s = o.sound || {};
  return `<div class="sect">Sound</div><select id="s-src"><option value="">None</option>${snd.map(a => `<option${a.name === s.src ? " selected" : ""}>${esc(a.name)}</option>`).join("")}</select>
    ${s.src ? `<label>Volume</label><input type="range" id="s-vol" min="0" max="1" step="0.05" value="${s.volume ?? 1}">
    <label class="chk"><input type="checkbox" id="s-auto"${s.auto ? " checked" : ""}> Play when the game starts</label>
    <label class="chk"><input type="checkbox" id="s-loop"${s.loop ? " checked" : ""}> Loop</label>
    <label class="chk"><input type="checkbox" id="s-3d"${s.spatial !== false ? " checked" : ""}> 3D (quieter far away)</label>` : snd.length ? "" : `<p class="mut">Import .mp3, .wav or .ogg files in Assets.</p>`}`;
}
function argInput(bi, ai, k, def, val) {
  const v = val ?? (Array.isArray(def) ? def[0] : def), at = `data-b="${bi}" data-ai="${ai}" data-k="${k}"`;
  if (Array.isArray(def)) return `<select ${at}>${def.map(x => `<option${x === v ? " selected" : ""}>${x}</option>`).join("")}</select>`;
  if (typeof def === "string" && def.startsWith("#")) return `<input type="color" ${at} value="${esc(v)}">`;
  if (k === "ui") return `<select ${at}><option value="">UI item…</option>${(E.project.scene.ui || []).map(u => `<option${u.name === v ? " selected" : ""}>${esc(u.name)}</option>`).join("")}</select>`;
  if (k === "name" && false) return "";
  return `<input ${typeof def === "number" ? 'type="number" step="any"' : ""} ${at} value="${esc(v)}" placeholder="${k}" title="${k}">`;
}
function actionRow(bi, ai, d) {
  const spec = DO[d.a] || { args: {} };
  return `<div class="act row"><select data-b="${bi}" data-ai="${ai}" data-k="a">${Object.entries(DO).map(([k, v]) => `<option value="${k}"${k === d.a ? " selected" : ""}>${v.label}</option>`).join("")}</select>
    ${Object.entries(spec.args).map(([k, def]) => argInput(bi, ai, k, def, d[k])).join("")}<button class="x" data-delact="${bi}:${ai}" title="Remove">✕</button></div>`;
}
function blockFields(o) {
  const bl = o.blocks || [];
  return `<div class="sect">Blocks <span class="mut" style="font-weight:400">(visual scripting, no code)</span></div>
    ${bl.map((b, bi) => `<div class="blk"><div class="row"><b>When</b><select data-b="${bi}" data-k="when">${Object.entries(WHEN).map(([k, v]) => `<option value="${k}"${k === b.when ? " selected" : ""}>${v}</option>`).join("")}</select>
      ${b.when === "key" || b.when === "keydown" ? `<input data-b="${bi}" data-k="key" value="${esc(b.key || " ")}" maxlength="10" title="Key (letter, space, arrowup…)" style="max-width:70px">` : ""}
      ${b.when === "timer" ? `<input type="number" data-b="${bi}" data-k="every" value="${esc(b.every || 1)}" min="0.05" step="0.5" style="max-width:60px" title="Seconds">` : ""}
      <button class="x" data-delblk="${bi}" title="Remove block">✕</button></div>
      ${(b.do || []).map((d, ai) => actionRow(bi, ai, d)).join("")}<button data-addact="${bi}">＋ do</button></div>`).join("")}
    <button id="b-add">＋ Add block</button>`;
}
function wireExtras(o) {
  const m = () => meshes.get(o.id), el = $("insp");
  const rebuildOne = () => { const old = m(); root.remove(old); const n = build(o); meshes.set(o.id, n); root.add(n); attach(); };
  // terrain
  for (const k of ["size", "height", "bumps", "flat", "seed"]) { const f = $("t-" + k); if (f) f.onchange = () => { snapshot(); o.terrain = { ...TERRAIN_DEFAULT, ...o.terrain, [k]: num(f.value, TERRAIN_DEFAULT[k]) }; rebuildOne(); markDirty(); }; }
  if ($("t-new")) $("t-new").onclick = () => { snapshot(); o.terrain = { ...TERRAIN_DEFAULT, ...o.terrain, seed: Math.floor(Math.random() * 1000) }; rebuildOne(); renderInspector(); markDirty(); };
  if ($("t-solid")) $("t-solid").onchange = e => { snapshot(); o.physics = e.target.checked ? "static" : "none"; markDirty(); };
  if (o.type === "terrain" && $("i-color")) $("i-color").onchange = () => rebuildOne();
  // particles
  if ($("p-preset")) $("p-preset").onchange = e => { snapshot(); o.preset = e.target.value; if (o.preset) o.fx = { ...FX_DEFAULT, ...FX_PRESETS[o.preset] }; rebuildOne(); renderInspector(); markDirty(); };
  for (const k of ["rate", "life", "speed", "spread", "size", "gravity", "area", "color", "color2"]) { const f = $("p-" + k); if (f) f.onchange = () => { snapshot(); o.fx = { ...FX_DEFAULT, ...o.fx, [k]: f.type === "color" ? f.value : num(f.value, 0) }; o.preset = ""; rebuildOne(); renderInspector(); markDirty(); }; }
  // animation
  if ($("m-anim")) $("m-anim").onchange = e => { snapshot(); if (e.target.value) o.anim = e.target.value; else delete o.anim; markDirty(); };
  // sound
  $("s-src").onchange = e => { snapshot(); if (e.target.value) o.sound = { volume: 1, spatial: true, ...(o.sound || {}), src: e.target.value }; else delete o.sound; renderInspector(); markDirty(); };
  if ($("s-vol")) $("s-vol").onchange = e => { snapshot(); o.sound.volume = +e.target.value; markDirty(); };
  for (const [id, k] of [["s-auto", "auto"], ["s-loop", "loop"], ["s-3d", "spatial"]]) if ($(id)) $(id).onchange = e => { snapshot(); o.sound[k] = e.target.checked; markDirty(); };
  // blocks
  $("b-add").onclick = () => { snapshot(); (o.blocks = o.blocks || []).push({ when: "update", do: [{ a: "rotate", axis: "y", speed: 90 }] }); renderInspector(); markDirty(); };
  el.querySelectorAll("[data-addact]").forEach(b => b.onclick = () => { snapshot(); o.blocks[+b.dataset.addact].do.push({ a: "log", text: "Hello" }); renderInspector(); markDirty(); });
  el.querySelectorAll("[data-delblk]").forEach(b => b.onclick = () => { snapshot(); o.blocks.splice(+b.dataset.delblk, 1); renderInspector(); markDirty(); });
  el.querySelectorAll("[data-delact]").forEach(b => b.onclick = () => { const [bi, ai] = b.dataset.delact.split(":").map(Number); snapshot(); o.blocks[bi].do.splice(ai, 1); renderInspector(); markDirty(); });
  el.querySelectorAll(".blk [data-b]").forEach(f => f.onchange = () => {
    snapshot();
    const b = o.blocks[+f.dataset.b], k = f.dataset.k;
    if (f.dataset.ai === undefined) { b[k] = k === "every" ? num(f.value, 1) : k === "key" ? f.value.toLowerCase() : f.value; }
    else {
      const d = b.do[+f.dataset.ai];
      if (k === "a") { b.do[+f.dataset.ai] = { a: f.value, ...Object.fromEntries(Object.entries(DO[f.value].args).map(([x, v]) => [x, Array.isArray(v) ? v[0] : v])) }; }
      else d[k] = f.type === "number" ? num(f.value, 0) : f.value;
    }
    renderInspector(); markDirty();
  });
  $("i-prefab").onclick = () => {
    const n = o.name.trim().slice(0, 40); E.project.prefabs[n] = JSON.parse(JSON.stringify(o)); markDirty();
    log(`Saved prefab "${n}". Find it under ＋ Add, in every level of this project.`);
  };
}
function addPrefab(n) {
  const p = E.project.prefabs[n]; if (!p || E.playing) return;
  snapshot();
  const c = JSON.parse(JSON.stringify(p)); c.id = newId(); c.pos = [orbit.target.x, p.pos[1], orbit.target.z].map(r3);
  objs().push(c); rebuildAsync().then(() => select(c.id)); markDirty();
}
// levels
function renderLevels() {
  const names = [E.project.level, ...Object.keys(E.project.levels)].sort((a, b) => (a === "Main" ? -1 : b === "Main" ? 1 : a.localeCompare(b)));
  $("tb-level").innerHTML = names.map(n => `<option${n === E.project.level ? " selected" : ""}>${esc(n)}</option>`).join("");
}
function switchLevel(n) {
  if (n === E.project.level) return true;
  if (!E.project.levels[n]) { log(`There is no level called "${n}"`, 1); return false; }
  E.project.levels[E.project.level] = E.project.scene;
  E.project.scene = E.project.levels[n]; delete E.project.levels[n]; E.project.level = n;
  E.sel = null; E.undo = []; E.redo = [];
  rebuildAsync(); renderTree(); renderInspector(); renderLevels(); renderUI(); markDirty();
  log(`Level: ${n}`);
  return true;
}
$("tb-level").onchange = e => { if (E.playing) stopPlay(); switchLevel(e.target.value); };
$("tb-newlevel").onclick = () => {
  if (E.playing) stopPlay();
  const all = [E.project.level, ...Object.keys(E.project.levels)];
  let i = all.length + 1; while (all.includes("Level " + i)) i++;
  const n = "Level " + i;
  E.project.levels[n] = { sky: "#87b5e8", objects: [
    { id: newId(), name: "Ground", type: "plane", pos: [0, 0, 0], rot: [-90, 0, 0], scale: [30, 30, 1], color: "#5f8f4e", physics: "static", script: "" },
    { id: newId(), name: "Sun", type: "light", pos: [6, 12, 5], rot: [0, 0, 0], scale: [1, 1, 1], color: "#ffffff", script: "" }] };
  switchLevel(n);
};
// game UI (HUD)
function renderHud() { if (E.project) hud.render(E.project.scene.ui || [], true); }
function renderUI() {
  if (!E.project) return;
  const list = E.project.scene.ui || [];
  $("uilist").innerHTML = list.map((u, i) => `<div class="uirow" data-i="${i}"><b style="min-width:16px">${u.kind === "button" ? "▭" : u.kind === "bar" ? "▬" : u.kind === "panel" ? "▢" : "T"}</b>
    <input data-f="name" value="${esc(u.name)}" title="Name (used by Blocks)">
    ${u.kind === "bar" ? `<input type="number" data-f="value" value="${esc(u.value ?? 100)}" title="Starts at"> / <input type="number" data-f="max" value="${esc(u.max ?? 100)}" title="Max">` : `<input data-f="text" value="${esc(u.text || "")}" title="Text" style="max-width:200px">`}
    <span class="mut">x</span><input type="number" data-f="x" value="${u.x}" min="0" max="100"><span class="mut">y</span><input type="number" data-f="y" value="${u.y}" min="0" max="100">
    <span class="mut">size</span><input type="number" data-f="size" value="${u.size || 18}"><input type="color" data-f="color" value="${esc(u.color || "#ffffff")}" title="Colour">
    ${u.kind === "button" || u.kind === "panel" ? `<input type="color" data-f="bg" value="${esc(u.bg || "#4f8cff")}" title="Background">` : ""}
    ${u.kind === "button" ? `<span class="mut">on click</span><select data-f="do">${Object.entries(DO).filter(([k]) => ["level", "sound", "text", "add", "teleport", "log", "jump"].includes(k)).map(([k, v]) => `<option value="${k}"${u.do && u.do[0] && u.do[0].a === k ? " selected" : ""}>${v.label}</option>`).join("")}</select><input data-f="arg" value="${esc((u.do && u.do[0] && (u.do[0].name ?? u.do[0].text ?? u.do[0].ui)) || "")}" placeholder="level / sound / text" title="What it uses">` : ""}
    <button class="x" data-del="${i}">✕</button></div>`).join("") || '<div class="empty">No game UI yet. Add a score, a health bar or a button.</div>';
}
$("tab-ui").addEventListener("click", e => {
  const k = e.target.dataset.ui, d = e.target.dataset.del;
  if (k) {
    snapshot(); const list = E.project.scene.ui = E.project.scene.ui || [];
    const n = { text: "Score", button: "Button", bar: "Health", panel: "Panel" }[k];
    list.push({ id: newId(), name: n + (list.filter(u => u.kind === k).length ? " " + (list.filter(u => u.kind === k).length + 1) : ""), kind: k, text: k === "text" ? "0" : k === "button" ? "Start" : k === "panel" ? "Find the key" : "", x: 50, y: k === "bar" ? 92 : 10 + list.length * 8, size: 20, color: k === "bar" ? "#3ddc84" : "#ffffff", value: 100, max: 100, do: k === "button" ? [{ a: "log", text: "Clicked" }] : undefined });
    renderUI(); renderHud(); markDirty();
  } else if (d !== undefined) { snapshot(); E.project.scene.ui.splice(+d, 1); renderUI(); renderHud(); markDirty(); }
});
$("uilist").addEventListener("change", e => {
  const f = e.target, row = f.closest(".uirow"); if (!row || !f.dataset.f) return;
  snapshot(); const u = E.project.scene.ui[+row.dataset.i], k = f.dataset.f;
  if (k === "do" || k === "arg") {
    const a = row.querySelector('[data-f="do"]').value, arg = row.querySelector('[data-f="arg"]').value;
    u.do = [{ a, ...(a === "level" || a === "sound" ? { name: arg } : a === "text" ? { ui: arg, text: "" } : a === "add" ? { ui: arg, amount: 1 } : a === "log" ? { text: arg } : {}) }];
  } else u[k] = f.type === "number" ? num(f.value, 0) : f.value;
  renderHud(); markDirty();
});
// drag HUD items in the view to place them
hud.el.addEventListener("pointerdown", e => {
  const t = e.target.closest("[data-ui]"); if (!t || E.playing) return;
  e.preventDefault(); e.stopPropagation(); snapshot();
  const u = (E.project.scene.ui || []).find(x => x.id === t.dataset.ui), r = view.getBoundingClientRect();
  const mv = ev => { u.x = Math.round(Math.max(0, Math.min(100, (ev.clientX - r.left) / r.width * 100))); u.y = Math.round(Math.max(0, Math.min(100, (ev.clientY - r.top) / r.height * 100))); t.style.left = u.x + "%"; t.style.top = u.y + "%"; };
  const up = () => { removeEventListener("pointermove", mv); removeEventListener("pointerup", up); renderUI(); markDirty(); };
  addEventListener("pointermove", mv); addEventListener("pointerup", up);
});

// ---------- projects screen ----------
async function showHome() {
  E.name = null; E.project = null;
  $("editor").classList.add("hidden"); $("home").classList.remove("hidden");
  const [list, games] = await Promise.all([U.projects.list(), U.games()]);
  $("np-game").innerHTML = '<option value="">No server</option>' + games.map(g => `<option value="${esc(g.name)}">${esc(g.title)}</option>`).join("");
  if (games.length) $("np-game").value = games[0].name;
  $("plist").innerHTML = list.map(p => `<button data-n="${esc(p.name)}"><span>${esc(p.name)}</span><span class="mut">${new Date(p.changed).toLocaleDateString()}</span></button>`).join("")
    || '<div class="empty">No projects yet. Make your first one.</div>';
}
if (U.version) U.version().then(v => { const u = v.update || {}; $("home-ver").textContent = `Version ${v.version}${v.live ? " · build " + v.live : ""}${u.status === "updated" ? " · just updated" : u.status === "installer" ? " · a new installer is available" : ""}`; }).catch(() => {});
$("plist").onclick = e => { const b = e.target.closest("button"); if (b) openProject(b.dataset.n); };
$("np-go").onclick = async () => {
  const n = $("np-name").value.trim();
  try { await U.projects.create(n, $("np-game").value); $("np-name").value = ""; openProject(n); }
  catch (err) { $("np-msg").textContent = String(err.message).replace(/^Error invoking remote method '[^']+': (Error: )?/, ""); $("np-msg").className = "msg bad"; }
};
$("np-name").onkeydown = e => { if (e.key === "Enter") $("np-go").click(); };

async function openProject(n) {
  try { E.project = await U.projects.load(n); } catch (err) { $("np-msg").textContent = "Couldn't open " + n; return; }
  E.name = n; E.sel = null; E.undo = []; E.redo = []; E.dirty = false;
  E.project.level = E.project.level || "Main"; E.project.levels = E.project.levels || {}; E.project.prefabs = E.project.prefabs || {};
  sounds = new Sounds(camera, a => U.assets.read(n, a)); renderLevels();
  $("home").classList.add("hidden"); $("editor").classList.remove("hidden");
  $("tb-name").textContent = n; $("tb-saved").textContent = "Saved"; document.title = n + " · Universa Editor";
  assets = new Assets(a => U.assets.read(n, a));
  await refreshAssets();
  resize(); await rebuildAsync(); renderTree(); renderInspector(); refreshServer();
  log(`Opened ${n}`);
}

window.__universaEditor = { E, meshes, startPlay, stopPlay, add, select, saveProject, switchLevel, addPrefab, renderInspector, get play() { return play; } };   // used by tests
showHome();
requestAnimationFrame(frame);
