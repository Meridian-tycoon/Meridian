// Where Universa keeps games and sign-ins. Only the refresh token is saved, never a password.
"use strict";
const fs = require("fs");
const path = require("path");
const os = require("os");

const ROOT = path.resolve(__dirname, "..");
const HOME = process.env.UNIVERSA_HOME || path.join(os.homedir(), ".universa");
const GAMES = process.env.UNIVERSA_GAMES || path.join(ROOT, "games");
const TEMPLATE = path.join(ROOT, "template");
const FILE = path.join(HOME, "config.json");

function load() { try { return JSON.parse(fs.readFileSync(FILE, "utf8")); } catch (e) { return { logins: {} }; } }
function save(c) {
  fs.mkdirSync(HOME, { recursive: true, mode: 0o700 });
  fs.writeFileSync(FILE, JSON.stringify(c, null, 2), { mode: 0o600 });
}
function games() {
  if (!fs.existsSync(GAMES)) return [];
  return fs.readdirSync(GAMES).filter(n => fs.existsSync(path.join(GAMES, n, "game.json")));
}
function gameDir(name) {
  const d = path.join(GAMES, String(name || ""));
  if (!name || !/^[a-z0-9][a-z0-9_-]{0,39}$/i.test(name) || !fs.existsSync(path.join(d, "game.json"))) {
    throw new Error(`No game called "${name}". Games: ${games().join(", ") || "none yet"}`);
  }
  return d;
}

module.exports = { TEMPLATE, ROOT, HOME, GAMES, FILE, load, save, games, gameDir };
