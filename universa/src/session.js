// Opens a game with its saved sign-in, if any.
"use strict";
const cfg = require("./config");
const { Engine } = require("./engine");

function open(name, opts = {}) {
  const eng = new Engine(cfg.gameDir(name), opts);
  const l = (cfg.load().logins || {})[name];
  if (l && eng.server) eng.server.useRefreshToken(l.uid, l.refreshToken, l.email);
  return eng;
}
async function login(name, email, password) {
  const eng = new Engine(cfg.gameDir(name));
  if (!eng.server) throw new Error("This game has no server configured");
  const u = await eng.server.signIn(email, password);
  const c = cfg.load(); c.logins = c.logins || {};
  c.logins[name] = { uid: u.uid, email: u.email, refreshToken: u.refreshToken };
  cfg.save(c);
  return u;
}
function logout(name) { const c = cfg.load(); if (c.logins) delete c.logins[name]; cfg.save(c); }

module.exports = { open, login, logout };
