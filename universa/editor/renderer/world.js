// World Control (admins only): a live 3D globe of the game's world, with the admin powers the server allows.
import * as THREE from "three";
import { OrbitControls } from "three/addons/controls/OrbitControls.js";

const U = window.universa, $ = id => document.getElementById(id);
const esc = s => String(s).replace(/[&<>"']/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
const GAME = "meridian";
const W = { snap: null, sel: null, timer: null, open: false };
const money = n => { n = +n || 0; const a = Math.abs(n); return (n < 0 ? "-" : "") + "$" + (a >= 1e12 ? (a / 1e12).toFixed(2) + "T" : a >= 1e9 ? (a / 1e9).toFixed(2) + "B" : a >= 1e6 ? (a / 1e6).toFixed(1) + "M" : a >= 1e3 ? (a / 1e3).toFixed(1) + "K" : a.toFixed(0)); };
const ago = t => { const s = (Date.now() - t) / 1000; return !t ? "never" : s < 60 ? "just now" : s < 3600 ? Math.round(s / 60) + " min ago" : s < 86400 ? Math.round(s / 3600) + " h ago" : Math.round(s / 86400) + " days ago"; };
const clean = e => String(e && e.message || e).replace(/^Error invoking remote method '[^']+': (Error: )?/, "");

function wlog(m, cls) {
  const d = document.createElement("div"); if (cls) d.className = cls;
  d.textContent = new Date().toLocaleTimeString() + "  " + m; $("w-log").prepend(d);
  while ($("w-log").childNodes.length > 60) $("w-log").lastChild.remove();
}

// ---------- globe ----------
const view = $("w-view");
const renderer = new THREE.WebGLRenderer({ antialias: true, preserveDrawingBuffer: true });
renderer.setPixelRatio(Math.min(2, devicePixelRatio || 1));
view.prepend(renderer.domElement);
const scene = new THREE.Scene(); scene.background = new THREE.Color("#04060f");
const camera = new THREE.PerspectiveCamera(45, 1, 0.1, 500); camera.position.set(0, 4, 15);
const orbit = new OrbitControls(camera, renderer.domElement); orbit.enableDamping = true; orbit.minDistance = 6.5; orbit.maxDistance = 40; orbit.enablePan = false;
scene.add(new THREE.AmbientLight(0xffffff, 0.75));
const sun = new THREE.DirectionalLight(0xffffff, 1.6); sun.position.set(10, 6, 8); scene.add(sun);
const R = 5;
const earth = new THREE.Mesh(new THREE.SphereGeometry(R, 96, 64), new THREE.MeshStandardMaterial({ color: 0xffffff, roughness: 0.9 }));
new THREE.TextureLoader().load("earth.jpg", t => { t.colorSpace = THREE.SRGBColorSpace; earth.material.map = t; earth.material.needsUpdate = true; });
scene.add(earth);
const atmo = new THREE.Mesh(new THREE.SphereGeometry(R * 1.04, 64, 32), new THREE.MeshBasicMaterial({ color: 0x4f8cff, transparent: true, opacity: 0.12, side: THREE.BackSide }));
scene.add(atmo);
{ const g = new THREE.BufferGeometry(), n = 1500, p = new Float32Array(n * 3);   // stars
  for (let i = 0; i < n; i++) { const v = new THREE.Vector3().randomDirection().multiplyScalar(120 + Math.random() * 80); p.set([v.x, v.y, v.z], i * 3); }
  g.setAttribute("position", new THREE.BufferAttribute(p, 3)); scene.add(new THREE.Points(g, new THREE.PointsMaterial({ color: 0xffffff, size: 0.5 }))); }
const marks = new THREE.Group(); earth.add(marks);

function ll(lat, lon, r = R) {   // matches the equirectangular texture on SphereGeometry
  const phi = (90 - lat) * Math.PI / 180, th = (lon + 180) * Math.PI / 180;
  return new THREE.Vector3(-r * Math.sin(phi) * Math.cos(th), r * Math.cos(phi), r * Math.sin(phi) * Math.sin(th));
}
const cityGeo = new THREE.SphereGeometry(1, 12, 8), pinGeo = new THREE.ConeGeometry(0.06, 0.32, 10);
function drawMarks() {
  marks.clear();
  const s = W.snap; if (!s) return;
  const struck = new Map(); for (const x of s.strikes) if (Date.now() - Date.parse(x.at) < 864e5) struck.set(x.c, x);
  for (const c of s.cities) {
    const m = new THREE.Mesh(cityGeo, new THREE.MeshBasicMaterial({ color: struck.has(c.id) ? 0xff5a3c : W.sel && W.sel.t === "city" && W.sel.id === c.id ? 0xffd27a : 0xffffff }));
    m.scale.setScalar(0.035 + c.size * 0.012); m.position.copy(ll(c.lat, c.lon, R * 1.003)); m.userData = { t: "city", id: c.id };
    marks.add(m);
  }
  const at = new Map();
  for (const p of s.players) {
    const c = s.cities.find(x => x.id === p.loc) || s.cities.find(x => x.id === p.home); if (!c) continue;
    const k = at.get(c.id) || 0; at.set(c.id, k + 1);
    const dir = ll(c.lat, c.lon).normalize();
    const pin = new THREE.Mesh(pinGeo, new THREE.MeshStandardMaterial({ color: p.col, emissive: p.online ? p.col : 0x000000, emissiveIntensity: 0.6 }));
    pin.position.copy(dir.clone().multiplyScalar(R + 0.18 + k * 0.34));
    pin.quaternion.setFromUnitVectors(new THREE.Vector3(0, -1, 0), dir.clone().negate());
    if (W.sel && W.sel.t === "player" && W.sel.id === p.uid) pin.scale.setScalar(1.6);
    pin.userData = { t: "player", id: p.uid };
    marks.add(pin);
  }
}
function resize() { const w = view.clientWidth, h = view.clientHeight; if (!w || !h) return; renderer.setSize(w, h, false); camera.aspect = w / h; camera.updateProjectionMatrix(); }
const ro = new ResizeObserver(resize); ro.observe(view);
function frame() { if (W.open) { orbit.update(); renderer.render(scene, camera); } requestAnimationFrame(frame); }
requestAnimationFrame(frame);

const ray = new THREE.Raycaster();
function pick(e) {
  const r = renderer.domElement.getBoundingClientRect();
  ray.setFromCamera(new THREE.Vector2(((e.clientX - r.left) / r.width) * 2 - 1, -((e.clientY - r.top) / r.height) * 2 + 1), camera);
  const e1 = ray.intersectObject(earth, false)[0], wall = e1 ? e1.distance + 0.05 : Infinity;
  const h = ray.intersectObjects(marks.children, false).find(x => x.distance < wall);   // marks behind the globe don't count
  return h ? h.object.userData : null;
}
let down = null;
renderer.domElement.addEventListener("pointerdown", e => { down = [e.clientX, e.clientY]; });
renderer.domElement.addEventListener("pointerup", e => { if (down && Math.hypot(e.clientX - down[0], e.clientY - down[1]) < 5) { const u = pick(e); if (u) select(u.t, u.id); } down = null; });
renderer.domElement.addEventListener("pointermove", e => {
  const u = W.snap && pick(e), tip = $("w-tip");
  if (!u) { tip.classList.add("hidden"); renderer.domElement.style.cursor = ""; return; }
  const name = u.t === "city" ? (c => `${c.name}, ${c.country}`)(W.snap.cities.find(c => c.id === u.id)) : (W.snap.players.find(p => p.uid === u.id) || {}).name;
  const r = view.getBoundingClientRect();
  tip.textContent = name; tip.style.left = (e.clientX - r.left + 12) + "px"; tip.style.top = (e.clientY - r.top + 12) + "px";
  tip.classList.remove("hidden"); renderer.domElement.style.cursor = "pointer";
});
function focusOn(lat, lon) {   // spin the globe so the point faces the camera
  const p = ll(lat, lon).normalize().multiplyScalar(camera.position.length());
  camera.position.copy(p); orbit.update();
}

// ---------- panels ----------
function tab(t) {
  document.querySelectorAll("#w-tabs button").forEach(b => b.classList.toggle("on", b.dataset.t === t));
  for (const x of ["sel", "players", "countries", "feed", "market", "news"]) $("w-" + x).classList.toggle("hidden", x !== t);
}
$("w-tabs").onclick = e => { const b = e.target.closest("button"); if (b) tab(b.dataset.t); };

function render() {
  const s = W.snap; if (!s) return;
  const on = s.players.filter(p => p.online).length;
  $("w-stats").innerHTML = `<b>${s.players.length}</b> players · <b>${on}</b> online · <b>${s.gdp.length}</b> countries · <b>${s.wars.length}</b> wars`;
  $("w-at").textContent = "updated " + new Date(s.at).toLocaleTimeString();
  $("w-players").innerHTML = '<div class="plist2">' + s.players.map(p => `<div class="pr" data-p="${esc(p.uid)}"><span class="dot${p.online ? " on-dot" : ""}" style="background:${esc(p.col)}"></span><span>${esc(p.name)}${p.banned ? '<span class="badge">banned</span>' : ""}</span><span class="mut">${money(p.nw)}</span></div>`).join("") + "</div>";
  const max = Math.max(1, ...s.gdp.map(g => g.gdp));
  $("w-countries").innerHTML = s.gdp.map(g => `<div class="crow" data-c="${esc(g.country)}" style="margin:6px 0;cursor:pointer"><div class="row" style="justify-content:space-between"><span>${esc(g.country)}${s.rulers[g.country] ? ` <span class="mut">· ruled by ${esc(typeof s.rulers[g.country] === "object" ? s.rulers[g.country].n || "" : s.rulers[g.country])}</span>` : ""}</span><span class="mut">${g.gdp.toLocaleString()}</span></div><div class="bar" style="width:${(g.gdp / max * 100).toFixed(1)}%"></div></div>`).join("")
    + (s.wars.length ? "<h4>Wars</h4>" + s.wars.map(w => `<div>${esc(typeof w === "object" ? [w.a, w.b].filter(Boolean).join(" vs ") || JSON.stringify(w).slice(0, 80) : w)}</div>`).join("") : '<h4>Wars</h4><div class="mut">No wars right now.</div>');
  const qn = s.queue.length;
  $("w-feed").innerHTML = (qn ? `<div class="qnote">⏳ ${qn} World Control command${qn > 1 ? "s" : ""} waiting. They apply when your Meridian game is open on the dev account.</div>` : "") + '<div class="feed">' + (s.strikes.map(x => { const c = s.cities.find(y => y.id === x.c); return `<div class="fi"><b>${esc(x.k.startsWith("scy_") ? "☠ " + (s.disasters[x.k.slice(4)] || x.k) : x.k.toUpperCase())}</b> on ${esc(c ? c.name : "city " + x.c)} <span class="mut">by ${esc(x.nm)} · ${ago(Date.parse(x.at))}</span></div>`; }).join("") || '<div class="empty">No strikes.</div>') + "</div>";
  renderSel(); drawMarks();
}
$("w-countries").onclick = e => { const r = e.target.closest(".crow"); if (r) { select("country", r.dataset.c); tab("sel"); } };
$("w-players").onclick = e => { const r = e.target.closest(".pr"); if (r) { select("player", r.dataset.p); tab("sel"); } };

function select(t, id) {
  W.sel = { t, id }; tab("sel"); renderSel(); drawMarks();
  const s = W.snap, c = t === "country" ? s.cities.filter(x => x.country === id).sort((a, b) => b.size - a.size)[0] : t === "city" ? s.cities.find(x => x.id === id) : (p => p && s.cities.find(x => x.id === p.loc))(s.players.find(p => p.uid === id));
  if (c) focusOn(c.lat, c.lon);
}
function renderSel() {
  const s = W.snap, el = $("w-sel"); if (!W.sel || !s) return;
  if (W.sel.t === "player") {
    const p = s.players.find(x => x.uid === W.sel.id); if (!p) { el.innerHTML = '<div class="empty">Player not found.</div>'; return; }
    const city = id => (c => c ? c.name : "?")(s.cities.find(c => c.id === id));
    el.innerHTML = `<h3 style="margin:4px 0"><span class="dot" style="background:${esc(p.col)}"></span> ${esc(p.name)}${p.banned ? '<span class="badge">banned</span>' : ""}</h3>
      <div class="kv"><div>Net worth</div><div>${money(p.nw)}</div><div>Rank</div><div>${p.rank || "-"}</div><div>Home</div><div>${esc(city(p.home))}</div><div>Now in</div><div>${esc(city(p.loc))}</div>
      <div>Businesses</div><div>${p.nb}</div><div>Last seen</div><div>${p.online ? "online now" : ago(p.seen)}</div><div>Player id</div><div style="user-select:text;font-size:11px">${esc(p.uid)}</div></div>
      <h4>God powers</h4>
      <label>Amount</label><input id="ws-amt" type="number" min="0" step="1000000" placeholder="e.g. 1000000000">
      <div class="pw"><button data-a="grant">💰 Give cash</button><button data-a="setCash">🧮 Set cash</button><button data-a="revive">❤ Revive</button>
      ${p.banned ? '<button data-a="unban">✅ Unban</button>' : '<button data-a="ban" class="danger">⛔ Ban</button>'}</div>
      <p class="mut">Changes reach the player the next time their game is open.</p>`;
  } else if (W.sel.t === "country") {
    const n = W.sel.id, g = s.gdp.find(x => x.country === n), party = (s.gov || {})[n]; s.parties = s.parties || {}; s.countries = s.countries || s.gdp.map(x => x.country);
    const atWar = s.wars.filter(w => w && (w.a === n || w.b === n));
    const opts = s.countries.filter(x => x !== n).map(x => `<option>${esc(x)}</option>`).join("");
    el.innerHTML = `<h3 style="margin:4px 0">${esc(n)}</h3>
      <div class="kv"><div>GDP</div><div>${g ? g.gdp.toLocaleString() : "-"}</div><div>Governed by</div><div>${esc(s.parties[party] || "unknown")}</div>
      <div>Cities</div><div>${s.cities.filter(c => c.country === n).map(c => esc(c.name)).join(", ")}</div>
      <div>Wars</div><div>${atWar.map(w => esc(w.a === n ? w.b : w.a)).join(", ") || "none"}</div></div>
      <h4>Election</h4><div class="row"><select id="wc-party">${Object.entries(s.parties).map(([k, v]) => `<option value="${k}"${k === party ? " selected" : ""}>${esc(v)}</option>`).join("")}</select><button data-a="elect">🗳 Make them win</button></div>
      <h4>Government approval</h4><div class="row"><input id="wc-appr" type="number" min="0" max="100" value="50"><button data-a="approval">Set %</button></div>
      <h4>War</h4><div class="row"><select id="wc-foe">${opts}</select><input id="wc-days" type="number" min="1" max="60" value="3" title="Days the war is locked in" style="width:64px"><button data-a="war" class="danger">⚔ Declare war</button></div>
      ${atWar.map(w => `<div class="row" style="margin-top:6px"><span>at war with ${esc(w.a === n ? w.b : w.a)}</span><button data-a="peace" data-o="${esc(w.a === n ? w.b : w.a)}">🕊 Make peace</button></div>`).join("")}
      <p class="mut">These apply the next time your Meridian game is open on the dev account, then reach every player.</p>`;
  } else {
    const c = s.cities.find(x => x.id === W.sel.id); if (!c) return;
    const here = s.players.filter(p => p.loc === c.id || p.home === c.id);
    el.innerHTML = `<h3 style="margin:4px 0">${esc(c.name)} <span class="mut">${esc(c.country)}</span></h3>
      <div class="kv"><div>City size</div><div>${"★".repeat(c.size)}</div><div>Players here</div><div>${here.map(p => esc(p.name)).join(", ") || "none"}</div></div>
      <h4>God's Scythe</h4>
      <div class="pw">${Object.entries(s.disasters).map(([k, n]) => `<button data-a="disaster" data-k="${k}">${esc(n)}</button>`).join("")}</div>
      <p class="mut">Hits ${esc(c.name)} in every player's game, like the in-game Scythe.</p>`;
  }
}
$("w-sel").onclick = e => {
  const b = e.target.closest("button[data-a]"); if (!b) return;
  const a = b.dataset.a, s = W.snap;
  if (W.sel.t === "country") {
    const n = W.sel.id;
    if (a === "elect") { const pk = $("wc-party").value; return confirmDo(`Make the ${s.parties[pk]} win in ${n}?`, "The government and its laws change for every player.", "elect", { c: n, p: pk }); }
    if (a === "approval") { const v = +$("wc-appr").value; return confirmDo(`Set ${n}'s approval to ${v}%?`, "Low approval can bring an early election.", "approval", { c: n, v }); }
    if (a === "war") { const f = $("wc-foe").value; return confirmDo(`Declare war: ${n} attacks ${f}?`, "Real players' businesses in both countries can be hit.", "war", { a: n, b: f, days: +$("wc-days").value }); }
    if (a === "peace") return confirmDo(`Make peace between ${n} and ${b.dataset.o}?`, "", "peace", { a: n, b: b.dataset.o });
    return;
  }
  if (W.sel.t === "player") {
    const p = s.players.find(x => x.uid === W.sel.id), amt = +($("ws-amt") || {}).value;
    if ((a === "grant" || a === "setCash") && !(amt >= (a === "grant" ? 1 : 0))) return wlog("Type an amount first", "e");
    const what = { grant: `Give ${money(amt)} to ${p.name}?`, setCash: `Set ${p.name}'s cash to ${money(amt)}?`, revive: `Revive ${p.name}?`, ban: `Ban ${p.name} from Meridian?`, unban: `Lift ${p.name}'s ban?` }[a];
    confirmDo(what, a === "ban" ? "They will be locked out of the game." : "This changes the live game for a real player.", a, { uid: p.uid, amt, name: p.name }, a === "ban");
  } else {
    const c = s.cities.find(x => x.id === W.sel.id);
    confirmDo(`Unleash ${s.disasters[b.dataset.k]} on ${c.name}?`, "Every player with a business in this city takes the damage.", "disaster", { city: c.id, kind: b.dataset.k });
  }
};
$("wm-go").onclick = () => {
  const dir = +$("wm-dir").value, sym = $("wm-sym").value.trim().toUpperCase(), pct = +$("wm-pct").value, mins = +$("wm-min").value;
  confirmDo(`${dir > 0 ? "Boom" : "Crash"} ${sym || "the whole market"} by ${pct}% for ${mins} min?`, "Every player's stocks and crypto move.", "market", { dir, sym, pct, mins });
};
$("wm-stop").onclick = () => confirmDo("Stop the current market event?", "Prices go back to where they were.", "market", { stop: 1 });
$("wn-post").onclick = () => {
  const t = $("wn-title").value.trim(); if (!t) return wlog("Give the news a headline", "e");
  confirmDo("Post this to every player?", t, "news", { title: t, body: $("wn-body").value, kind: $("wn-kind").value, secs: +$("wn-secs").value || 12, lock: $("wn-lock").checked });
};

// Confirm box: every power asks first. Ban also needs a reason.
function confirmDo(title, text, power, args, askWhy) {
  $("wm-title").textContent = title; $("wm-text").textContent = text;
  $("wm-extra").innerHTML = askWhy ? '<label>Reason (shown to the player)</label><input id="wm-why" maxlength="200">' : "";
  $("w-modal").classList.remove("hidden");
  $("wm-no").onclick = () => $("w-modal").classList.add("hidden");
  $("wm-yes").onclick = async () => {
    if (askWhy) args.why = $("wm-why").value.trim() || "Banned by an admin";
    $("w-modal").classList.add("hidden");
    try { wlog(await U.world.act(GAME, power, args), "ok"); if (power === "news") { $("wn-title").value = ""; $("wn-body").value = ""; } refresh(); }
    catch (e) { wlog(clean(e), "e"); }
  };
}

// ---------- open / refresh ----------
async function refresh() {
  try { W.snap = await U.world.snapshot(GAME); render(); }
  catch (e) { const m = clean(e); wlog(/RESOURCE_EXHAUSTED/.test(m) ? "Firebase's daily read quota is used up, so the live world can't load. It resets at midnight Pacific (3 AM Toronto). Auto-refresh is paused." : "Couldn't load the world: " + m, "e");
    if (/RESOURCE_EXHAUSTED/.test(m)) { $("w-auto").checked = false; clearInterval(W.timer); } }
}
function schedule() { clearInterval(W.timer); if ($("w-auto").checked) W.timer = setInterval(() => { if (W.open && !document.hidden) refresh(); }, 300000); }
$("w-auto").onchange = schedule;
$("w-refresh").onclick = refresh;

async function openWorld() {
  if (!(await U.world.admin(GAME).catch(() => false))) return;   // admins only
  for (const id of ["home", "editor"]) $(id).classList.add("hidden");
  $("world").classList.remove("hidden"); W.open = true; resize(); $("w-auto").checked = true;
  wlog("Loading the live world…"); await refresh(); schedule();
}
$("w-back").onclick = () => { W.open = false; clearInterval(W.timer); $("world").classList.add("hidden"); $("home").classList.remove("hidden"); checkAdmin(); };
$("home-world").onclick = openWorld;
$("home-admin").onclick = () => U.server.google(GAME).catch(e => alert(clean(e)));
async function checkAdmin() {
  const ok = await U.world.admin(GAME).catch(() => false);
  $("home-world").classList.toggle("hidden", !ok);
  $("home-admin").classList.toggle("hidden", ok);
}
U.onFocus(checkAdmin);
checkAdmin();
window.__universaWorld = { W, openWorld, refresh, select };
