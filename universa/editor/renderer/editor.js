// Universa Editor (stage 1): projects, 3D scene editing, Play mode with object scripts, and the server panel.
import * as THREE from "three";
import { OrbitControls } from "three/addons/controls/OrbitControls.js";
import { TransformControls } from "three/addons/controls/TransformControls.js";
import { Assets, prepare, buildObject, applyObject, Game, TYPES, D2R } from "./runtime.js";

const U = window.universa;
const $ = id => document.getElementById(id);
const esc = s => String(s).replace(/[&<>"']/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
const ICON = { box: "■", sphere: "●", cylinder: "▮", cone: "▲", plane: "▬", light: "☀", model: "◆" };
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
scene.add(new THREE.HemisphereLight(0xdfe8ff, 0x3a3428, 0.9));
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
  scene.background = new THREE.Color(E.project.scene.sky || "#87b5e8");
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
  play = new Game({ objects: objs(), meshes, camera, dom: renderer.domElement, keys, log }).start();
  orbit.enabled = !play.player;
  $("tb-play").textContent = "■ Stop"; $("tb-play").classList.add("on"); $("playbadge").classList.remove("hidden");
  $("playbadge").textContent = play.player ? "Playing: WASD or arrows to move, Space to jump, drag to look. Esc stops." : "Playing. Press Stop or Esc to return.";
  log(`Play started (${play.scripts.length} script${play.scripts.length === 1 ? "" : "s"}, ${play.bodies.length} physics object${play.bodies.length === 1 ? "" : "s"}${play.player ? ", player" : ""})`);
}
function stopPlay() {
  if (!E.playing) return;
  play.stop(); E.playing = false; play = null; grid.visible = true; orbit.enabled = true;
  camera.position.copy(E.cam[0]); orbit.target.copy(E.cam[1]);
  E.project.scene = JSON.parse(E.before);   // Play never changes the saved scene
  rebuild(); renderTree(); renderInspector();
  $("tb-play").textContent = "▶ Play"; $("tb-play").classList.remove("on"); $("playbadge").classList.add("hidden");
  log("Play stopped");
}
const clock = new THREE.Clock();
function frame() {
  const dt = Math.min(0.1, clock.getDelta());
  if (play) play.update(dt);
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
  rebuild(); renderTree(); renderInspector(); markDirty();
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
    el.innerHTML = `<label>Sky colour</label><input type="color" id="i-sky" value="${esc(E.project.scene.sky || "#87b5e8")}"><p class="mut">Select an object to edit it. Keys: W move, E rotate, R scale, Delete remove, Ctrl/Cmd+D duplicate.</p>`;
    $("i-sky").oninput = e => { E.project.scene.sky = e.target.value; scene.background.set(e.target.value); markDirty(); };
    $("i-sky").onchange = () => snapshot();
    return;
  }
  const v3 = (k, lab) => `<label>${lab}</label><div class="v3">${["X", "Y", "Z"].map((a, i) => `<div class="ax"><span>${a}</span><input type="number" step="${k === "rot" ? 5 : 0.1}" data-k="${k}" data-i="${i}" value="${o[k][i]}"></div>`).join("")}</div>`;
  el.innerHTML = `<label>Name</label><input id="i-name" value="${esc(o.name)}" maxlength="40">
    <label>Type</label><div>${TYPE_NAME[o.type]}</div>
    ${v3("pos", "Position")}${v3("rot", "Rotation (degrees)")}${v3("scale", "Scale")}
    ${o.type === "model" ? `<label>Model file</label><div>${esc(o.src || "none")}</div>` : `<label>Colour</label><input type="color" id="i-color" value="${esc(o.color)}">`}
    ${["light", "model"].includes(o.type) ? "" : `<label>Texture</label><select id="i-tex"><option value="">None</option>${E.assets.filter(a => a.kind === "texture").map(a => `<option${a.name === o.texture ? " selected" : ""}>${esc(a.name)}</option>`).join("")}</select>`}
    ${o.type === "light" ? "" : `<label>Physics</label><select id="i-phys"${o.player ? " disabled" : ""}>${[["none", "None (not solid)"], ["static", "Static (solid, never moves)"], ["dynamic", "Dynamic (falls, can be pushed)"]].map(([v, l]) => `<option value="${v}"${(o.physics || "none") === v ? " selected" : ""}>${l}</option>`).join("")}</select>
    ${o.physics === "dynamic" || o.player ? `<label>Mass (kg)</label><input type="number" id="i-mass" min="0.01" step="0.5" value="${+o.mass || 1}">` : ""}
    <label class="chk"><input type="checkbox" id="i-player"${o.player ? " checked" : ""}> Player (WASD to move, Space to jump, camera follows)</label>
    ${o.player ? `<div class="v3" style="grid-template-columns:1fr 1fr"><div class="ax"><span>Speed</span><input type="number" id="i-speed" step="0.5" value="${+o.speed || 5}"></div><div class="ax"><span>Jump</span><input type="number" id="i-jump" step="0.5" value="${+o.jump || 5}"></div></div>` : ""}`}
    <label>Script (runs every frame in Play)</label><textarea id="i-script" spellcheck="false" placeholder="obj.rotation.y += dt;">${esc(o.script || "")}</textarea>
    <button class="del" id="i-del">Delete object</button>`;
  $("i-name").onchange = e => { snapshot(); o.name = e.target.value.trim().slice(0, 40) || o.name; renderTree(); markDirty(); };
  el.querySelectorAll("[data-k]").forEach(f => f.onchange = () => {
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
$("tb-add").onclick = e => { e.stopPropagation(); $("addmenu").classList.toggle("hidden"); };
$("addmenu").onclick = async e => {
  const b = e.target.closest("button"); if (!b) return;
  $("addmenu").classList.add("hidden");
  if (b.dataset.t !== "import") return add(b.dataset.t);
  try { const got = await U.assets.import(E.name); await refreshAssets(); for (const a of got) if (/\.(glb|gltf)$/i.test(a)) add("model", a); }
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
document.querySelector(".tabs").onclick = e => {
  const b = e.target.closest("button"); if (!b) return;
  document.querySelectorAll(".tabs button").forEach(x => x.classList.toggle("on", x === b));
  $("tab-console").classList.toggle("hidden", b.dataset.tab !== "console");
  $("tab-server").classList.toggle("hidden", b.dataset.tab !== "server");
  $("tab-assets").classList.toggle("hidden", b.dataset.tab !== "assets");
};
U.onFocus(() => { if (E.project) refreshServer(); });

// ---------- assets + export ----------
E.assets = [];
async function refreshAssets() {
  E.assets = await U.assets.list(E.name);
  $("assets").innerHTML = E.assets.map(a => `<button class="asset" data-a="${esc(a.name)}" data-k="${a.kind}" title="${a.kind === "model" ? "Add to scene" : "Use on the selected object"}"><span class="ic">${a.kind === "model" ? "◆" : "▦"}</span>${esc(a.name)}<span class="mut">${(a.size / 1024).toFixed(0)} KB</span></button>`).join("")
    || '<div class="empty">No assets yet. Import .glb/.gltf models (for example from Blender) or .png/.jpg textures.</div>';
}
$("as-import").onclick = async () => {
  try { const got = await U.assets.import(E.name); if (got.length) { log("Imported " + got.join(", ")); await refreshAssets(); renderInspector(); } }
  catch (err) { log("Import failed: " + err.message, 1); }
};
$("assets").onclick = async e => {
  const b = e.target.closest(".asset"); if (!b || E.playing) return;
  if (b.dataset.k === "model") return add("model", b.dataset.a);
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
  $("home").classList.add("hidden"); $("editor").classList.remove("hidden");
  $("tb-name").textContent = n; $("tb-saved").textContent = "Saved"; document.title = n + " · Universa Editor";
  assets = new Assets(a => U.assets.read(n, a));
  await refreshAssets();
  resize(); await rebuildAsync(); renderTree(); renderInspector(); refreshServer();
  log(`Opened ${n}`);
}

window.__universaEditor = { E, meshes, startPlay, stopPlay, add, select, saveProject, get play() { return play; } };   // used by tests
showHome();
requestAnimationFrame(frame);
