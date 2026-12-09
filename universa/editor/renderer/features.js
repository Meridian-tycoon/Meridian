// Universa engine features shared by the editor and exported games:
// sky and fog, terrain, particles, sound, model animation, Blocks (visual scripting) and the game UI.
import * as THREE from "three";
import * as CANNON from "cannon-es";

// ---------- sky and fog ----------
export const ENV_DEFAULT = { sky: "gradient", top: "#3d7fd9", bottom: "#cfe3f5", fog: 0, fogColor: "#cfe3f5", sun: 1, ambient: 0.9 };
export function envOf(scene) { return Object.assign({}, ENV_DEFAULT, { top: scene.sky || ENV_DEFAULT.top }, scene.env || {}); }

let skyMesh = null;
export function applyEnv(scene3, data, hemi) {
  const e = envOf(data);
  if (e.sky === "gradient") {
    if (!skyMesh) {
      skyMesh = new THREE.Mesh(new THREE.SphereGeometry(900, 32, 16), new THREE.ShaderMaterial({
        side: THREE.BackSide, depthWrite: false, fog: false,
        uniforms: { top: { value: new THREE.Color() }, bottom: { value: new THREE.Color() } },
        vertexShader: "varying vec3 vP; void main(){ vP = normalize(position); gl_Position = projectionMatrix * modelViewMatrix * vec4(position,1.0); }",
        fragmentShader: "uniform vec3 top; uniform vec3 bottom; varying vec3 vP; void main(){ float h = clamp(vP.y * 1.6 + 0.15, 0.0, 1.0); gl_FragColor = vec4(mix(bottom, top, h), 1.0); }"
      }));
      skyMesh.userData.sky = true; skyMesh.renderOrder = -1;
    }
    skyMesh.material.uniforms.top.value.set(e.top);
    skyMesh.material.uniforms.bottom.value.set(e.bottom);
    if (skyMesh.parent !== scene3) scene3.add(skyMesh);
    scene3.background = new THREE.Color(e.bottom);
  } else {
    if (skyMesh && skyMesh.parent) skyMesh.parent.remove(skyMesh);
    scene3.background = new THREE.Color(e.top);
  }
  scene3.fog = +e.fog > 0 ? new THREE.FogExp2(e.fogColor, +e.fog * 0.004) : null;
  if (hemi) hemi.intensity = +e.ambient;
  return e;
}

// ---------- terrain ----------
// Smooth seeded value noise, so a terrain looks the same every time it is built.
function hash(x, z, seed) { const s = Math.sin(x * 127.1 + z * 311.7 + seed * 74.7) * 43758.5453; return s - Math.floor(s); }
function vnoise(x, z, seed) {
  const xi = Math.floor(x), zi = Math.floor(z), xf = x - xi, zf = z - zi;
  const u = xf * xf * (3 - 2 * xf), v = zf * zf * (3 - 2 * zf);
  const a = hash(xi, zi, seed), b = hash(xi + 1, zi, seed), c = hash(xi, zi + 1, seed), d = hash(xi + 1, zi + 1, seed);
  return a + (b - a) * u + (c - a) * v + (a - b - c + d) * u * v;
}
export const TERRAIN_DEFAULT = { size: 60, height: 6, bumps: 4, seed: 1, flat: 0.3 };
export function terrainHeight(t, x, z) {
  const k = Object.assign({}, TERRAIN_DEFAULT, t), f = Math.max(0.5, +k.bumps) / k.size;
  let h = 0, amp = 1, fr = f, tot = 0;
  for (let o = 0; o < 4; o++) { h += vnoise(x * fr, z * fr, +k.seed + o * 17) * amp; tot += amp; amp *= 0.5; fr *= 2; }
  h = h / tot;                                   // 0..1
  h = Math.max(0, h - +k.flat) / (1 - Math.min(0.95, +k.flat));   // flat valleys
  return h * +k.height;
}
const SEG = 64;
export function buildTerrain(o) {
  const t = Object.assign({}, TERRAIN_DEFAULT, o.terrain), n = SEG, s = t.size / n;
  const g = new THREE.PlaneGeometry(t.size, t.size, n, n); g.rotateX(-Math.PI / 2);
  const p = g.attributes.position, col = new Float32Array(p.count * 3), c = new THREE.Color();
  const low = new THREE.Color(o.color || "#5f8f4e"), high = new THREE.Color("#8a7d6a"), snow = new THREE.Color("#f4f6f8");
  for (let i = 0; i < p.count; i++) {
    const h = terrainHeight(t, p.getX(i), p.getZ(i)); p.setY(i, h);
    const r = t.height ? h / t.height : 0;
    c.copy(low).lerp(high, Math.min(1, r * 1.6)); if (r > 0.75) c.lerp(snow, (r - 0.75) * 4);
    col.set([c.r, c.g, c.b], i * 3);
  }
  g.setAttribute("color", new THREE.BufferAttribute(col, 3)); g.computeVertexNormals();
  const m = new THREE.Mesh(g, new THREE.MeshStandardMaterial({ vertexColors: true, roughness: 0.95 }));
  m.receiveShadow = true; m.castShadow = true; m.userData.terrain = { t, s, n };
  return m;
}
// A physics heightfield that matches the mesh (the terrain ignores rotation and scale).
export function terrainBody(o, m) {
  const { t, s, n } = m.userData.terrain, half = t.size / 2, data = [];
  for (let i = 0; i <= n; i++) { const row = []; for (let j = 0; j <= n; j++) row.push(terrainHeight(t, -half + i * s, half - j * s)); data.push(row); }
  const body = new CANNON.Body({ mass: 0 });
  body.addShape(new CANNON.Heightfield(data, { elementSize: s }));
  body.quaternion.setFromEuler(-Math.PI / 2, 0, 0);
  body.position.set(m.position.x - half, m.position.y, m.position.z + half);
  return body;
}

// ---------- particles ----------
export const FX_DEFAULT = { rate: 40, life: 1.5, speed: 3, spread: 0.6, size: 0.25, gravity: -2, color: "#ffb347", color2: "#ff3b1f", max: 400 };
export const FX_PRESETS = {
  fire: { rate: 60, life: 1.1, speed: 2.2, spread: 0.35, size: 0.35, gravity: 1.5, color: "#ffd35a", color2: "#ff2a10" },
  smoke: { rate: 20, life: 3, speed: 1.2, spread: 0.4, size: 0.9, gravity: 0.6, color: "#9a9a9a", color2: "#3a3a3a" },
  sparks: { rate: 80, life: 0.8, speed: 6, spread: 1, size: 0.12, gravity: -9, color: "#fff3b0", color2: "#ff9d00" },
  rain: { rate: 300, life: 1.6, speed: 0.2, spread: 0.05, size: 0.08, gravity: -14, color: "#bcd4ff", color2: "#7fa7e8", area: 20 },
  magic: { rate: 50, life: 2, speed: 1.5, spread: 1, size: 0.2, gravity: 0.3, color: "#c38bff", color2: "#4fd6ff" }
};
let dotTex = null;
function dot() {
  if (dotTex) return dotTex;
  const c = document.createElement("canvas"); c.width = c.height = 64; const x = c.getContext("2d");
  const g = x.createRadialGradient(32, 32, 0, 32, 32, 32); g.addColorStop(0, "#fff"); g.addColorStop(0.4, "#fffa"); g.addColorStop(1, "#fff0");
  x.fillStyle = g; x.fillRect(0, 0, 64, 64); return dotTex = new THREE.CanvasTexture(c);
}
export function buildParticles(o) {
  const f = Object.assign({}, FX_DEFAULT, o.fx), max = Math.min(2000, +f.max || 400);
  const g = new THREE.BufferGeometry();
  g.setAttribute("position", new THREE.BufferAttribute(new Float32Array(max * 3), 3));
  g.setAttribute("color", new THREE.BufferAttribute(new Float32Array(max * 3), 3));
  const pts = new THREE.Points(g, new THREE.PointsMaterial({ size: +f.size, map: dot(), vertexColors: true, transparent: true, depthWrite: false, blending: THREE.AdditiveBlending }));
  pts.frustumCulled = false;
  const m = new THREE.Group(); m.add(pts);
  const icon = new THREE.Mesh(new THREE.OctahedronGeometry(0.15), new THREE.MeshBasicMaterial({ color: f.color, wireframe: true })); icon.userData.icon = true; m.add(icon);
  m.userData.fx = { f, pts, max, p: [], acc: 0, on: true };
  return m;
}
const _v = new THREE.Vector3(), _c = new THREE.Color(), _c2 = new THREE.Color();
export function tickParticles(m, dt) {
  const S = m.userData.fx; if (!S) return;
  const { f, pts, max } = S;
  if (S.on) {
    S.acc += dt * +f.rate;
    m.updateMatrixWorld();
    while (S.acc >= 1 && S.p.length < max) {
      S.acc -= 1;
      const a = Math.random() * Math.PI * 2, r = Math.random() * +f.spread, area = +f.area || 0;
      _v.set(area ? (Math.random() - 0.5) * area : 0, 0, area ? (Math.random() - 0.5) * area : 0).applyMatrix4(m.matrixWorld);
      S.p.push({ x: _v.x, y: _v.y, z: _v.z, vx: Math.cos(a) * r * +f.speed, vy: +f.speed, vz: Math.sin(a) * r * +f.speed, age: 0, life: +f.life * (0.7 + Math.random() * 0.6) });
    }
    if (S.acc > 1) S.acc = 1;
  }
  const pos = pts.geometry.attributes.position, col = pts.geometry.attributes.color;
  _c.set(f.color); _c2.set(f.color2);
  let k = 0;
  for (const q of S.p) {
    q.age += dt; if (q.age >= q.life) continue;
    q.vy += +f.gravity * dt; q.x += q.vx * dt; q.y += q.vy * dt; q.z += q.vz * dt;
    const r = q.age / q.life, fade = 1 - r;
    pos.setXYZ(k, q.x, q.y, q.z);
    col.setXYZ(k, (_c.r + (_c2.r - _c.r) * r) * fade, (_c.g + (_c2.g - _c.g) * r) * fade, (_c.b + (_c2.b - _c.b) * r) * fade);
    S.p[k++] = q;
  }
  S.p.length = k;
  pts.geometry.setDrawRange(0, k); pos.needsUpdate = true; col.needsUpdate = true;
  // the points live in world space, so undo the emitter's own transform
  pts.matrixAutoUpdate = false; pts.matrix.copy(m.matrixWorld).invert(); pts.matrixWorldNeedsUpdate = true;
}

// ---------- Blocks: visual scripting ----------
// o.blocks = [{ when, key?, do: [{ a, ...args }] }]
export const WHEN = { start: "Game starts", update: "Every frame", key: "Key is held", keydown: "Key is pressed", touch: "Player touches this", click: "This is clicked", timer: "Every N seconds" };
export const DO = {
  rotate: { label: "Spin", args: { axis: ["y", "x", "z"], speed: 90 } },
  move: { label: "Move", args: { axis: ["x", "y", "z"], speed: 2 } },
  bob: { label: "Float up and down", args: { height: 0.3, speed: 2 } },
  jump: { label: "Push up (jump)", args: { power: 6 } },
  show: { label: "Show", args: {} },
  hide: { label: "Hide", args: {} },
  destroy: { label: "Remove this", args: {} },
  color: { label: "Set colour", args: { color: "#ff4040" } },
  text: { label: "Set UI text", args: { ui: "", text: "" } },
  add: { label: "Add to UI number", args: { ui: "", amount: 1 } },
  sound: { label: "Play sound", args: { name: "" } },
  fx: { label: "Particles on/off", args: { name: "", on: ["on", "off"] } },
  anim: { label: "Play animation", args: { name: "" } },
  teleport: { label: "Teleport player", args: { x: 0, y: 2, z: 0 } },
  level: { label: "Load level", args: { name: "" } },
  log: { label: "Write to console", args: { text: "Hello" } }
};
const AX = a => (["x", "y", "z"].includes(a) ? a : "y");
function runAction(d, ctx, dt) {
  const { m, api, game } = ctx, n = x => +x || 0;
  switch (d.a) {
    case "rotate": m.rotation[AX(d.axis)] += n(d.speed) * Math.PI / 180 * dt; break;
    case "move": m.position[AX(d.axis)] += n(d.speed) * dt; break;
    case "bob": { ctx.base = ctx.base ?? m.position.y; m.position.y = ctx.base + Math.sin(game.t * n(d.speed)) * n(d.height); break; }
    case "jump": { const b = (game.player || {}).body; if (b) b.velocity.y = n(d.power) || 6; break; }
    case "show": m.visible = true; break;
    case "hide": m.visible = false; break;
    case "destroy": api.destroy(m); break;
    case "color": m.traverse(c => { if (c.isMesh && c.material && c.material.color && !c.userData.icon) c.material.color.set(d.color); }); break;
    case "text": api.ui(d.ui).text = String(d.text ?? ""); break;
    case "add": { const u = api.ui(d.ui); u.text = String((parseFloat(u.text) || 0) + n(d.amount)); break; }
    case "sound": api.sound(d.name || (ctx.o.sound && ctx.o.name)); break;
    case "fx": api.fx(d.name || ctx.o.name, d.on !== "off"); break;
    case "anim": api.anim(ctx.o.name, d.name); break;
    case "teleport": { const p = game.player; if (p) { p.body.position.set(n(d.x), n(d.y), n(d.z)); p.body.velocity.set(0, 0, 0); } break; }
    case "level": api.loadLevel(d.name); break;
    case "log": api.log(String(d.text ?? "")); break;
  }
}
export function runActions(list, ctx) { for (const d of list || []) runAction(d, ctx, 0); }
// Returns a runner for one object's blocks, or null.
export function compileBlocks(o, m, api, game) {
  const list = (o.blocks || []).filter(b => b && WHEN[b.when] && Array.isArray(b.do) && b.do.length);
  if (!list.length) return null;
  const ctx = { o, m, api, game }, timers = list.map(() => 0);
  const fire = (b, dt) => { for (const d of b.do) runAction(d, ctx, dt); };
  return {
    m,
    start() { list.forEach(b => b.when === "start" && fire(b, 0)); },
    update(dt, keys, pressed) {
      list.forEach((b, i) => {
        if (b.when === "update") fire(b, dt);
        else if (b.when === "key" && keys.has(String(b.key || " ").toLowerCase())) fire(b, dt);
        else if (b.when === "keydown" && pressed.has(String(b.key || " ").toLowerCase())) fire(b, dt);
        else if (b.when === "timer" && (timers[i] += dt) >= Math.max(0.05, +b.every || 1)) { timers[i] = 0; fire(b, dt); }
      });
    },
    touch() { list.forEach(b => b.when === "touch" && fire(b, 0)); },
    click() { list.forEach(b => b.when === "click" && fire(b, 0)); },
    has: w => list.some(b => b.when === w)
  };
}

// ---------- game UI (HUD) ----------
// scene.ui = [{ id, name, kind: text|button|bar|image, text, x, y (0-100 %), size, color, bg, value, max, onClick: blocks actions }]
export const UI_KINDS = { text: "Text", button: "Button", bar: "Bar (health, fuel…)", panel: "Panel" };
export class Hud {
  constructor(host) {
    this.el = document.createElement("div");
    this.el.className = "u-hud";
    this.el.style.cssText = "position:absolute;inset:0;pointer-events:none;overflow:hidden;font-family:system-ui,sans-serif";
    host.append(this.el); this.items = new Map(); this.onClick = null;
  }
  render(list, editing) {
    this.el.innerHTML = ""; this.items.clear();
    for (const u of list || []) {
      const d = document.createElement(u.kind === "button" ? "button" : "div");
      d.style.cssText = `position:absolute;left:${+u.x}%;top:${+u.y}%;transform:translate(-50%,-50%);color:${u.color || "#fff"};font-size:${+u.size || 18}px;font-weight:600;text-shadow:0 1px 3px #000a;white-space:pre;pointer-events:${u.kind === "button" || editing ? "auto" : "none"}`;
      if (u.kind === "button") d.style.cssText += `;background:${u.bg || "#4f8cff"};border:0;border-radius:10px;padding:8px 16px;cursor:pointer;text-shadow:none`;
      if (u.kind === "panel") d.style.cssText += `;background:${u.bg || "#0008"};border-radius:12px;padding:10px 14px;text-shadow:none`;
      if (u.kind === "bar") {
        d.style.cssText += `;width:${(+u.size || 18) * 10}px;height:${Math.max(8, (+u.size || 18) * 0.8)}px;background:#0007;border-radius:6px;overflow:hidden;text-shadow:none`;
        d.innerHTML = `<div style="height:100%;background:${u.color || "#3ddc84"};width:0"></div>`;
      }
      if (editing) { d.dataset.ui = u.id; d.style.outline = "1px dashed #ffffff66"; d.style.cursor = "move"; }
      const item = { u, d, get text() { return this._t; }, set text(v) { this._t = String(v); if (u.kind === "bar") d.firstChild.style.width = Math.max(0, Math.min(100, (parseFloat(v) || 0) / (+u.max || 100) * 100)) + "%"; else d.textContent = this._t; } };
      item.text = u.kind === "bar" ? (u.value ?? 100) : (u.text ?? "");
      if (u.kind === "button" && !editing) d.onclick = () => this.onClick && this.onClick(u);
      this.el.append(d); this.items.set(u.name, item);
    }
  }
  get(name) { return this.items.get(name) || { text: "" }; }
  dispose() { this.el.remove(); }
}

// ---------- sound ----------
export class Sounds {
  constructor(camera, getBytes) { this.camera = camera; this.getBytes = getBytes; this.buffers = new Map(); this.listener = null; }
  ensure() { if (!this.listener) { this.listener = new THREE.AudioListener(); this.camera.add(this.listener); } return this.listener; }
  async buffer(name) {
    if (!this.buffers.has(name)) this.buffers.set(name, (async () => {
      const b = await this.getBytes(name), ab = b instanceof ArrayBuffer ? b.slice(0) : b.buffer.slice(b.byteOffset, b.byteOffset + b.byteLength);
      return await this.ensure().context.decodeAudioData(ab);
    })());
    return this.buffers.get(name);
  }
  // attach a sound to object m from o.sound = { src, volume, loop, auto, spatial }
  async attach(o, m) {
    const s = o.sound; if (!s || !s.src) return null;
    const L = this.ensure(), a = s.spatial === false ? new THREE.Audio(L) : new THREE.PositionalAudio(L);
    try { a.setBuffer(await this.buffer(s.src)); } catch (e) { return null; }
    a.setLoop(!!s.loop); a.setVolume(s.volume == null ? 1 : +s.volume);
    if (a.setRefDistance) a.setRefDistance(4);
    m.add(a); m.userData.audio = a;
    if (s.auto) { try { a.play(); } catch (e) {} }
    return a;
  }
  stopAll(meshes) { for (const m of meshes.values()) { const a = m.userData.audio; if (a) { try { if (a.isPlaying) a.stop(); } catch (e) {} m.remove(a); delete m.userData.audio; } } }
}
