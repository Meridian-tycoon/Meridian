// The game-agnostic core: a game is a folder with game.json (+ optional systems.js).
// The engine runs each system on a fixed tick, gives it the server (Firebase) and an event bus,
// and can post updates to the game's server.
"use strict";
const fs = require("fs");
const path = require("path");
const { EventEmitter } = require("events");
const { Firebase } = require("./firebase");

const KINDS = ["update", "news", "event", "patch"];

class Engine extends EventEmitter {
  constructor(gameDir, opts = {}) {
    super();
    this.dir = path.resolve(gameDir);
    this.game = JSON.parse(fs.readFileSync(path.join(this.dir, "game.json"), "utf8"));
    if (!this.game.name) throw new Error("game.json needs a name");
    this.server = opts.server || (this.game.firebase ? new Firebase(this.game.firebase, opts) : null);
    this.systems = [];
    this.state = {};
    this.tickMs = opts.tickMs || this.game.tickMs || 60000;
    this.ticks = 0;
    this.timer = null;
    this.log = opts.log || (m => console.log(`[${this.game.name}] ${m}`));
    const sys = path.join(this.dir, "systems.js");
    if (fs.existsSync(sys)) for (const s of require(sys)) this.use(s);
  }
  use(system) {
    if (!system || !system.name || typeof system.tick !== "function") throw new Error("A system needs a name and a tick(ctx) function");
    this.systems.push(system);
    return this;
  }
  ctx() { return { engine: this, game: this.game, server: this.server, state: this.state, post: (t, b, k) => this.post(t, b, k), emit: (e, d) => this.emit(e, d), log: this.log }; }
  async tick() {
    this.ticks++;
    const out = {};
    for (const s of this.systems) {
      try { out[s.name] = await s.tick(this.ctx()); }
      catch (e) { out[s.name] = { error: e.message }; this.emit("error", { system: s.name, error: e }); this.log(`${s.name} failed: ${e.message}`); }
    }
    this.emit("tick", { n: this.ticks, out });
    return out;
  }
  start() {
    if (this.timer) return;
    this.log(`running ${this.systems.length} system(s) every ${Math.round(this.tickMs / 1000)}s`);
    const loop = async () => { await this.tick(); this.timer = setTimeout(loop, this.tickMs); };
    this.timer = setTimeout(loop, 0);
  }
  stop() { clearTimeout(this.timer); this.timer = null; }
  // Post an update to the game's server, in the collection named by game.json "posts" (default "universapost").
  async post(title, body = "", kind = "update") {
    if (!this.server) throw new Error("This game has no server configured");
    if (!this.server.user) throw new Error("Sign in first (universa login)");
    const doc = {
      game: String(this.game.name).slice(0, 40), kind: String(kind).slice(0, 20),
      title: String(title).slice(0, 120), body: String(body).slice(0, 2000),
      uid: this.server.user.uid, at: "__serverTime__"
    };
    if (!doc.title) throw new Error("A post needs a title");
    if (!KINDS.includes(doc.kind)) throw new Error("Kind must be one of: " + KINDS.join(", "));
    const id = await this.server.add(this.game.posts || "universapost", doc);
    this.emit("post", { id, ...doc });
    return id;
  }
}

module.exports = { Engine };
