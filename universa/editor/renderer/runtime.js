// Universa runtime: builds scene objects and runs a game (scripts, physics, player). Shared by the
// editor's Play mode and by exported games, so a game plays the same in both.
import * as THREE from "three";
import * as CANNON from "cannon-es";
import { GLTFLoader } from "three/addons/loaders/GLTFLoader.js";
import { clone as skClone } from "three/addons/utils/SkeletonUtils.js";
import { buildTerrain, terrainBody, buildParticles, tickParticles, compileBlocks, runActions } from "./features.js";
export * from "./features.js";

export const D2R = Math.PI / 180;
export const TYPES = { box: "Cube", sphere: "Sphere", cylinder: "Cylinder", cone: "Cone", plane: "Plane", light: "Light", model: "Model", terrain: "Terrain", particles: "Particles" };

// ---------- assets ----------
// getBytes(name) -> Promise<ArrayBuffer|Uint8Array>: the editor reads from the project folder, an exported game fetches.
export class Assets {
  constructor(getBytes) { this.getBytes = getBytes; this.models = new Map(); this.textures = new Map(); this.clips = new Map(); this.loader = new GLTFLoader(); }
  async model(name) {
    if (!this.models.has(name)) this.models.set(name, (async () => {
      const b = await this.getBytes(name);
      const buf = b instanceof ArrayBuffer ? b : b.buffer.slice(b.byteOffset, b.byteOffset + b.byteLength);
      const g = await this.loader.parseAsync(buf, "");
      g.scene.traverse(c => { if (c.isMesh) { c.castShadow = true; c.receiveShadow = true; } });
      this.clips.set(name, g.animations || []);
      return g.scene;
    })());
    return this.models.get(name);
  }
  async texture(name) {
    if (!this.textures.has(name)) this.textures.set(name, (async () => {
      const b = await this.getBytes(name);
      const type = /\.png$/i.test(name) ? "image/png" : /\.webp$/i.test(name) ? "image/webp" : "image/jpeg";
      const url = URL.createObjectURL(new Blob([b], { type }));
      const t = await new THREE.TextureLoader().loadAsync(url);
      t.colorSpace = THREE.SRGBColorSpace; t.wrapS = t.wrapT = THREE.RepeatWrapping;
      return t;
    })());
    return this.textures.get(name);
  }
  // Load everything a scene needs before building it.
  async preload(objects, log) {
    await Promise.all(objects.flatMap(o => [
      o.type === "model" && o.src ? this.model(o.src).catch(e => log && log(`${o.name}: couldn't load ${o.src} (${e.message})`, 1)) : null,
      o.texture ? this.texture(o.texture).catch(e => log && log(`${o.name}: couldn't load ${o.texture} (${e.message})`, 1)) : null
    ]));
  }
  ready(kind, name) { const p = this[kind === "model" ? "models" : "textures"].get(name); return p && p.__v; }
}
// Promise -> value, once settled (so building stays synchronous after preload).
async function settle(map) { for (const [k, p] of map) { try { p.__v = await p; } catch (e) { p.__v = null; } } }

function geom(t) {
  if (t === "sphere") return new THREE.SphereGeometry(0.5, 32, 16);
  if (t === "cylinder") return new THREE.CylinderGeometry(0.5, 0.5, 1, 32);
  if (t === "cone") return new THREE.ConeGeometry(0.5, 1, 32);
  if (t === "plane") return new THREE.PlaneGeometry(1, 1);
  return new THREE.BoxGeometry(1, 1, 1);
}

export async function prepare(assets, objects, log) { await assets.preload(objects, log); await settle(assets.models); await settle(assets.textures); }

export function buildObject(o, assets) {
  let m;
  if (o.type === "light") {
    m = new THREE.Group();
    const l = new THREE.DirectionalLight(o.color, 2.2);
    l.castShadow = true; l.shadow.mapSize.set(2048, 2048);
    Object.assign(l.shadow.camera, { left: -25, right: 25, top: 25, bottom: -25, far: 120 });
    m.add(l); m.add(l.target); l.target.position.set(0, -1, 0);
    m.userData.light = l;
    const icon = new THREE.Mesh(new THREE.SphereGeometry(0.25, 16, 8), new THREE.MeshBasicMaterial({ color: o.color }));
    icon.userData.icon = true; m.add(icon);
  } else if (o.type === "terrain") {
    m = buildTerrain(o);
  } else if (o.type === "particles") {
    m = buildParticles(o);
  } else if (o.type === "model") {
    const src = o.src && assets && assets.ready("model", o.src);
    m = new THREE.Group();
    if (src) m.add(skClone(src));
    else m.add(new THREE.Mesh(new THREE.BoxGeometry(1, 1, 1), new THREE.MeshBasicMaterial({ color: 0xff00ff, wireframe: true })));
  } else {
    m = new THREE.Mesh(geom(o.type), new THREE.MeshStandardMaterial({ color: o.color, roughness: 0.7, side: o.type === "plane" ? THREE.DoubleSide : THREE.FrontSide }));
    m.castShadow = o.type !== "plane"; m.receiveShadow = true;
  }
  m.userData.id = o.id;
  applyObject(m, o, assets);
  return m;
}

export function applyObject(m, o, assets) {
  m.position.fromArray(o.pos);
  if (o.type === "terrain") return;
  if (o.type === "particles") { m.rotation.set(o.rot[0] * D2R, o.rot[1] * D2R, o.rot[2] * D2R); return; }
  m.rotation.set(o.rot[0] * D2R, o.rot[1] * D2R, o.rot[2] * D2R);
  m.scale.fromArray(o.scale);
  if (m.userData.light) { m.userData.light.color.set(o.color); m.children.find(c => c.userData.icon).material.color.set(o.color); return; }
  if (m.isMesh) {
    m.material.color.set(o.texture ? "#ffffff" : o.color);
    const t = o.texture && assets && assets.ready("texture", o.texture);
    if (t) {
      const tt = t.clone(); tt.needsUpdate = true;
      const rep = o.type === "plane" ? [o.scale[0] / 2, o.scale[1] / 2] : [1, 1];
      tt.repeat.set(Math.max(1, rep[0]), Math.max(1, rep[1]));
      if (m.material.map) m.material.map.dispose();
      m.material.map = tt;
    } else if (m.material.map) { m.material.map.dispose(); m.material.map = null; }
    m.material.needsUpdate = true;
  }
}

// ---------- physics ----------
function shapeFor(o, m) {
  const s = o.scale.map(Math.abs);
  if (o.type === "sphere") return new CANNON.Sphere(0.5 * Math.max(s[0], s[1], s[2]));
  if (o.type === "plane") return new CANNON.Box(new CANNON.Vec3(s[0] / 2, s[1] / 2, 0.05));
  if (o.type === "box") return new CANNON.Box(new CANNON.Vec3(s[0] / 2, s[1] / 2, s[2] / 2));
  if (o.type === "cylinder" || o.type === "cone") return new CANNON.Cylinder(0.5 * s[0], 0.5 * s[0], s[1], 12);
  // models: a box around the model, in its own (unrotated) space
  const q = m.quaternion.clone(); m.quaternion.identity(); m.updateMatrixWorld(true);
  const b = new THREE.Box3().setFromObject(m); m.quaternion.copy(q); m.updateMatrixWorld(true);
  const size = b.getSize(new THREE.Vector3()), c = b.getCenter(new THREE.Vector3()).sub(m.position);
  const shape = new CANNON.Box(new CANNON.Vec3(Math.max(size.x, 0.05) / 2, Math.max(size.y, 0.05) / 2, Math.max(size.z, 0.05) / 2));
  shape.__offset = new CANNON.Vec3(c.x, c.y, c.z);
  return shape;
}

// ---------- the game loop ----------
export class Game {
  // objects: scene data; meshes: Map id -> Object3D (already built); camera: THREE camera; dom: element for mouse look
  constructor({ objects, meshes, camera, dom, keys, log, hud, ui, sounds, assets, onLevel, root }) {
    Object.assign(this, { objects, meshes, camera, dom, keys, hud, uiList: ui || [], sounds, assets, onLevel, root, log: log || (() => {}) });
    this.t = 0; this.runners = []; this.mixers = new Map(); this.prev = new Set(); this.scripts = []; this.bodies = []; this.player = null; this.yaw = 0; this.pitch = 0.35;
  }
  start() {
    const W = this.world = new CANNON.World({ gravity: new CANNON.Vec3(0, -9.82, 0) });
    W.defaultContactMaterial.friction = 0.4;
    W.defaultContactMaterial.restitution = 0.1;
    // The player slides without friction (it sets its own speed); everything else uses the default material.
    const playerMat = new CANNON.Material("player");
    W.addContactMaterial(new CANNON.ContactMaterial(playerMat, W.defaultMaterial, { friction: 0, restitution: 0 }));
    const byName = name => { const o = this.objects.find(x => x.name === name); return o ? this.meshes.get(o.id) : null; };
    const api = {
      find: byName, log: m => this.log(m), THREE, CANNON, world: W,
      destroy: m => { if (!m) return; m.visible = false; m.userData.dead = true; if (m.userData.body) { W.removeBody(m.userData.body); } },
      ui: name => this.hud ? this.hud.get(name) : { text: "" },
      sound: name => { const m = byName(name), a = m && m.userData.audio; if (a) { try { if (a.isPlaying) a.stop(); a.play(); } catch (e) {} } },
      fx: (name, on) => { const m = byName(name); if (m && m.userData.fx) m.userData.fx.on = on !== false; },
      anim: (name, clip) => this.playAnim(byName(name), clip),
      loadLevel: name => { if (name && this.onLevel) setTimeout(() => this.onLevel(name), 0); }
    };
    this.api = api;
    if (this.hud) { this.hud.render(this.uiList); this.hud.onClick = u => runActions(u.do, { o: { name: u.name }, m: new THREE.Group(), api, game: this }); }
    for (const o of this.objects) {
      const m = this.meshes.get(o.id); if (!m) continue;
      const kind = o.player ? "dynamic" : o.physics;
      if (o.type === "terrain") { if (o.physics !== "none") { const body = terrainBody(o, m); W.addBody(body); m.userData.body = body; } }
      else if ((kind === "static" || kind === "dynamic") && o.type !== "light" && o.type !== "particles") {
        const shape = shapeFor(o, m);
        const body = new CANNON.Body({ mass: kind === "dynamic" ? Math.max(0.01, +o.mass || 1) : 0, material: o.player ? playerMat : W.defaultMaterial });
        body.addShape(shape, shape.__offset);
        body.position.set(m.position.x, m.position.y, m.position.z);
        body.quaternion.set(m.quaternion.x, m.quaternion.y, m.quaternion.z, m.quaternion.w);
        if (o.player) { body.fixedRotation = true; body.updateMassProperties(); body.linearDamping = 0.1; }
        W.addBody(body); m.userData.body = body;
        if (kind === "dynamic") this.bodies.push({ m, body });
        if (o.player && !this.player) { this.player = { m, body, o }; this.yaw = m.rotation.y; }
      }
      if (o.type === "model" && o.anim) this.playAnim(m, o.anim);
      const r = compileBlocks(o, m, api, this); if (r) this.runners.push(r);
      if (o.sound && this.sounds) this.sounds.attach(o, m);
      if (o.script && o.script.trim()) {
        try { this.scripts.push({ o, m, fn: new Function("obj", "dt", "t", "keys", "scene", '"use strict";\n' + o.script) }); }
        catch (e) { this.log(`${o.name}: script error: ${e.message}`, 1); }
      }
    }
    for (const m of this.meshes.values()) m.traverse(c => { if (c.userData.icon) c.visible = false; });
    for (const r of this.runners) r.start();
    if (this.dom) {   // click an object: run its "This is clicked" blocks
      let at = null;
      this.onCDown = e => { at = [e.clientX, e.clientY]; };
      this.onCUp = e => {
        if (!at || Math.hypot(e.clientX - at[0], e.clientY - at[1]) > 5) return;
        const rc = this.dom.getBoundingClientRect(), ray = new THREE.Raycaster();
        ray.setFromCamera(new THREE.Vector2((e.clientX - rc.left) / rc.width * 2 - 1, -(e.clientY - rc.top) / rc.height * 2 + 1), this.camera);
        const hit = ray.intersectObjects([...this.meshes.values()].filter(m => m.visible), true)[0];
        let n = hit && hit.object; while (n && !n.userData.id) n = n.parent;
        const r = n && this.runners.find(x => x.m === n); if (r) r.click();
      };
      this.dom.addEventListener("pointerdown", this.onCDown); this.dom.addEventListener("pointerup", this.onCUp);
    }
    if (this.player && this.dom) {   // drag the mouse to look around the player
      let last = null;
      this.onDown = e => { last = [e.clientX, e.clientY]; };
      this.onMove = e => { if (!last || !(e.buttons & 1)) return; this.yaw -= (e.clientX - last[0]) * 0.005; this.pitch = Math.min(1.2, Math.max(-0.1, this.pitch + (e.clientY - last[1]) * 0.004)); last = [e.clientX, e.clientY]; };
      this.dom.addEventListener("pointerdown", this.onDown); addEventListener("pointermove", this.onMove);
    }
    return this;
  }
  playAnim(m, clip) {
    if (!m || !this.assets) return;
    const o = this.objects.find(x => x.id === m.userData.id), clips = (o && this.assets.clips.get(o.src)) || [];
    const c = clips.find(x => x.name === clip) || (clip === "*" ? clips[0] : null); if (!c) return;
    let mx = this.mixers.get(m); if (!mx) { mx = new THREE.AnimationMixer(m); this.mixers.set(m, mx); }
    mx.stopAllAction(); mx.clipAction(c).play();
  }
  stop() {
    if (this.onCDown) { this.dom.removeEventListener("pointerdown", this.onCDown); this.dom.removeEventListener("pointerup", this.onCUp); }
    if (this.sounds) this.sounds.stopAll(this.meshes);
    for (const mx of this.mixers.values()) mx.stopAllAction();
    if (this.hud) this.hud.render([]);
    for (const m of this.meshes.values()) m.traverse(c => { if (c.userData.icon) c.visible = true; });
    for (const m of this.meshes.values()) if (m.userData.fx) m.userData.fx.on = true;
    if (this.onDown) { this.dom.removeEventListener("pointerdown", this.onDown); removeEventListener("pointermove", this.onMove); } }
  update(dt) {
    this.t += dt;
    const k = this.keys;
    if (this.player) {
      const { body, o } = this.player, sp = +o.speed || 5;
      let f = 0, s = 0;
      if (k.has("w") || k.has("arrowup")) f += 1; if (k.has("s") || k.has("arrowdown")) f -= 1;
      if (k.has("a") || k.has("arrowleft")) s -= 1; if (k.has("d") || k.has("arrowright")) s += 1;
      const fx = -Math.sin(this.yaw), fz = -Math.cos(this.yaw), rx = Math.cos(this.yaw), rz = -Math.sin(this.yaw);
      let vx = f * fx + s * rx, vz = f * fz + s * rz; const n = Math.hypot(vx, vz) || 1;
      body.velocity.x = vx / n * sp * (f || s ? 1 : 0); body.velocity.z = vz / n * sp * (f || s ? 1 : 0);
      if (k.has(" ") && this.grounded()) body.velocity.y = +o.jump || 5;
      if (f || s) this.player.m.rotation.y = Math.atan2(vx, vz);
    }
    this.world.step(1 / 60, dt, 5);
    for (const { m, body } of this.bodies) {
      m.position.set(body.position.x, body.position.y, body.position.z);
      if (!(this.player && body === this.player.body)) m.quaternion.set(body.quaternion.x, body.quaternion.y, body.quaternion.z, body.quaternion.w);
    }
    const pressed = new Set([...k].filter(x => !this.prev.has(x))); this.prev = new Set(k);
    for (const r of this.runners) if (!r.m.userData.dead) r.update(dt, k, pressed);
    if (this.player) {   // "Player touches this": fires once each time the player comes into contact
      const pp = this.player.m.position, box = new THREE.Box3();
      for (const r of this.runners) {
        if (!r.has("touch") || r.m === this.player.m || r.m.userData.dead) continue;
        box.setFromObject(r.m).expandByScalar(0.6);
        const inside = box.containsPoint(pp);
        if (inside && !r.inside) r.touch(); r.inside = inside;
      }
    }
    for (const mx of this.mixers.values()) mx.update(dt);
    for (const m of this.meshes.values()) if (m.userData.fx) tickParticles(m, dt);
    for (const s of this.scripts) {
      if (s.dead) continue;
      try { s.fn(s.m, dt, this.t, k, this.api); }
      catch (e) { s.dead = true; this.log(`${s.o.name}: ${e.message} (script stopped)`, 1); }
      const b = s.m.userData.body;   // a script moved a physics object: move its body too
      if (b && b.mass === 0 && s.o.type !== "terrain") { b.position.set(s.m.position.x, s.m.position.y, s.m.position.z); b.quaternion.set(s.m.quaternion.x, s.m.quaternion.y, s.m.quaternion.z, s.m.quaternion.w); }
    }
    if (this.player) {   // follow camera
      const p = this.player.m.position, d = 7;
      const want = new THREE.Vector3(p.x + Math.sin(this.yaw) * d * Math.cos(this.pitch), p.y + 1.5 + Math.sin(this.pitch) * d, p.z + Math.cos(this.yaw) * d * Math.cos(this.pitch));
      this.camera.position.lerp(want, 1 - Math.pow(0.001, dt));
      this.camera.lookAt(p.x, p.y + 1, p.z);
    }
  }
  grounded() {
    const b = this.player.body;
    if (Math.abs(b.velocity.y) > 0.5) return false;
    return this.world.contacts.some(c => (c.bi === b && c.ni.y < -0.5) || (c.bj === b && c.ni.y > 0.5));
  }
}
