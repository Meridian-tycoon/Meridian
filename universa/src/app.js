// Universa app: a small page on this computer only (http://localhost:4747) to sign in,
// check a game's server, run a tick and post updates.
"use strict";
const http = require("http");
const fs = require("fs");
const path = require("path");
const cfg = require("./config");
const session = require("./session");

const PAGE = path.join(__dirname, "app.html");
const crypto = require("crypto");
const pending = new Map(); // state -> game, for Google sign-ins started from this app

function send(res, code, body, type = "application/json") {
  res.writeHead(code, { "Content-Type": type, "Cache-Control": "no-store", "X-Frame-Options": "DENY" });
  res.end(type === "application/json" ? JSON.stringify(body) : body);
}
function readJson(req) {
  return new Promise((ok, bad) => {
    let s = ""; req.on("data", c => { s += c; if (s.length > 1e5) req.destroy(); });
    req.on("end", () => { try { ok(JSON.parse(s || "{}")); } catch (e) { bad(new Error("Bad JSON")); } });
  });
}

function handler(port) {
  const okHosts = new Set([`localhost:${port}`, `127.0.0.1:${port}`]);
  return async (req, res) => {
    // Only this computer's own browser: refuse other host names, and only accept JSON posts (blocks other sites' forms).
    if (!okHosts.has(req.headers.host)) return send(res, 403, { error: "Forbidden" });
    const u = new URL(req.url, "http://localhost");
    try {
      if (req.method === "GET" && u.pathname === "/") return send(res, 200, fs.readFileSync(PAGE, "utf8"), "text/html; charset=utf-8");
      if (req.method === "GET" && u.pathname === "/api/games") {
        const logins = cfg.load().logins || {};
        return send(res, 200, cfg.games().map(n => {
          const g = JSON.parse(fs.readFileSync(path.join(cfg.gameDir(n), "game.json"), "utf8"));
          return { name: n, title: g.title || n, url: g.url || "", signedIn: logins[n] ? logins[n].email : null };
        }));
      }
      // Google: the game's own sign-in page (game.json "googleSignIn") does the Google popup, then sends the tokens back to /auth.
      if (req.method === "GET" && u.pathname === "/api/google") {
        const game = u.searchParams.get("game");
        const g = JSON.parse(fs.readFileSync(path.join(cfg.gameDir(game), "game.json"), "utf8"));
        if (!g.googleSignIn) throw new Error("This game has no Google sign-in page");
        const state = crypto.randomBytes(16).toString("hex"); pending.set(state, game);
        const q = new URLSearchParams({ to: "universa", port: String(port), state, game });
        return send(res, 200, { url: g.googleSignIn + "?" + q.toString() });
      }
      if (req.method === "GET" && u.pathname === "/auth") {
        const state = u.searchParams.get("state") || "", game = pending.get(state);
        if (!game) return send(res, 400, "<p>This sign-in link has expired. Start again from Universa.</p>", "text/html; charset=utf-8");
        pending.delete(state);
        try {
          const x = await session.loginGoogle(game, u.searchParams.get("id"), u.searchParams.get("at"));
          return send(res, 200, `<meta http-equiv="refresh" content="1;url=/"><p style="font:16px system-ui">Signed in as ${String(x.email || "").replace(/[<>&"]/g, "")}. Back to Universa...</p>`, "text/html; charset=utf-8");
        } catch (e) { return send(res, 400, `<p style="font:16px system-ui">${String(e.message).replace(/[<>&"]/g, "")}</p><p><a href="/">Back</a></p>`, "text/html; charset=utf-8"); }
      }
      if (req.method === "GET" && u.pathname === "/api/read") {
        const eng = session.open(u.searchParams.get("game"));
        return send(res, 200, { doc: await eng.server.get(String(u.searchParams.get("path") || "")) });
      }
      if (req.method !== "POST" || !String(req.headers["content-type"] || "").startsWith("application/json")) return send(res, 404, { error: "Not found" });
      const b = await readJson(req);
      if (u.pathname === "/api/login") { const x = await session.login(b.game, b.email, b.password); return send(res, 200, { email: x.email }); }
      if (u.pathname === "/api/logout") { session.logout(b.game); return send(res, 200, { ok: true }); }
      if (u.pathname === "/api/tick") { const eng = session.open(b.game); return send(res, 200, { out: await eng.tick() }); }
      if (u.pathname === "/api/post") { const eng = session.open(b.game); return send(res, 200, { id: await eng.post(b.title, b.body, b.kind) }); }
      return send(res, 404, { error: "Not found" });
    } catch (e) { return send(res, 400, { error: e.message }); }
  };
}

// Listens on the port (default 4747); with fallback, a busy port moves to a free one.
function start(port = +process.env.UNIVERSA_PORT || 4747, opts = {}) {
  const srv = http.createServer();
  return new Promise((ok, bad) => {
    srv.once("error", e => {
      if (e.code === "EADDRINUSE" && opts.fallback && port !== 0) return ok(start(0, opts));
      bad(e);
    });
    srv.listen(port, "127.0.0.1", () => { srv.on("request", handler(srv.address().port)); ok(srv); });
  });
}

module.exports = { start, handler };
