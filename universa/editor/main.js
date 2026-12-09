// Universa Editor: desktop shell. The window is the editor; the Universa core (server sign-in, posts, ticks)
// runs here in the main process and the window talks to it through preload.js.
"use strict";
const { app, BrowserWindow, ipcMain, shell, Menu, dialog } = require("electron");
const http = require("http");
const path = require("path");
const fs = require("fs");

const projects = require("./projects");
const updater = require("./updater");

// The core lives in ./core when packaged (copied by "npm run core") and in .. while developing.
// A live update (see updater.js) replaces both the core and the editor screens with a newer download.
const BUNDLED_CORE = fs.existsSync(path.join(__dirname, "core", "src")) ? path.join(__dirname, "core") : path.join(__dirname, "..");
let CORE = BUNDLED_CORE, RENDERER = path.join(__dirname, "renderer"), LIVE = null;
let cfg, session, coreApp;
function loadCore() {
  LIVE = app.isPackaged && !process.env.UNIVERSA_NO_UPDATE ? updater.current(app.getVersion()) : null;
  try {
    if (LIVE) { CORE = path.join(LIVE, "core"); RENDERER = path.join(LIVE, "renderer"); }
    process.env.UNIVERSA_GAMES = path.join(CORE, "games");
    cfg = require(path.join(CORE, "src", "config")); session = require(path.join(CORE, "src", "session")); coreApp = require(path.join(CORE, "src", "app"));
  } catch (e) {   // a broken download never stops the editor: fall back to the installed copy
    LIVE = null; CORE = BUNDLED_CORE; RENDERER = path.join(__dirname, "renderer");
    process.env.UNIVERSA_GAMES = path.join(CORE, "games");
    cfg = require(path.join(CORE, "src", "config")); session = require(path.join(CORE, "src", "session")); coreApp = require(path.join(CORE, "src", "app"));
  }
}

let updateResult = null;
let win, server, lastExport, previewSrv, previewDir;

// Serves an exported game on localhost so the browser can play it (modules don't load from file://).
const MIME = { ".html": "text/html", ".js": "text/javascript", ".json": "application/json", ".png": "image/png", ".jpg": "image/jpeg", ".jpeg": "image/jpeg", ".webp": "image/webp", ".glb": "model/gltf-binary", ".gltf": "model/gltf+json" };
function preview(dir) {
  previewDir = dir;
  if (previewSrv) return Promise.resolve(`http://localhost:${previewSrv.address().port}/index.html`);
  previewSrv = http.createServer((req, res) => {
    const f = path.normalize(path.join(previewDir, decodeURIComponent(new URL(req.url, "http://x").pathname)));
    if (!f.startsWith(previewDir) || !fs.existsSync(f) || !fs.statSync(f).isFile()) { res.writeHead(404); return res.end(); }
    res.writeHead(200, { "Content-Type": MIME[path.extname(f).toLowerCase()] || "application/octet-stream", "Cache-Control": "no-store" });
    fs.createReadStream(f).pipe(res);
  });
  return new Promise(ok => previewSrv.listen(0, "127.0.0.1", () => ok(`http://localhost:${previewSrv.address().port}/index.html`)));
}

function godFor(game) {
  const f = path.join(cfg.gameDir(game), "god.js");
  return fs.existsSync(f) ? require(f) : null;
}
function need(g) { if (!g) throw new Error("This game has no World Control"); return g; }

function gameInfo() {
  const logins = cfg.load().logins || {};
  return cfg.games().map(n => {
    const g = JSON.parse(fs.readFileSync(path.join(cfg.gameDir(n), "game.json"), "utf8"));
    return { name: n, title: g.title || n, google: !!g.googleSignIn, signedIn: logins[n] ? logins[n].email || "signed in" : null };
  });
}

const api = {
  "projects:list": () => projects.list(),
  "projects:create": (name, game) => projects.create(name, game),
  "projects:load": name => projects.load(name),
  "projects:save": (name, p) => projects.save(name, p),
  "projects:folder": name => shell.openPath(path.join(projects.DIR, name || "")),
  "assets:list": name => projects.listAssets(name),
  "assets:read": (name, a) => projects.readAsset(name, a),
  "assets:import": async name => {
    const r = await dialog.showOpenDialog(win, { title: "Import models or textures", properties: ["openFile", "multiSelections"],
      filters: [{ name: "Models, images and sounds", extensions: ["glb", "gltf", "png", "jpg", "jpeg", "webp", "mp3", "wav", "ogg"] }] });
    return r.canceled ? [] : r.filePaths.map(f => projects.importAsset(name, f));
  },
  "export:web": async name => {
    const r = await dialog.showOpenDialog(win, { title: "Choose where to put the game", properties: ["openDirectory", "createDirectory"] });
    if (r.canceled) return null;
    const dest = path.join(r.filePaths[0], name.replace(/\s+/g, "-") + "-web");
    projects.exportWeb(name, dest, __dirname, RENDERER);
    lastExport = dest;
    return dest;
  },
  "export:preview": async name => {   // export to a temp folder and open it in the browser
    const dest = path.join(app.getPath("temp"), "universa-preview", name.replace(/\s+/g, "-"));
    fs.rmSync(dest, { recursive: true, force: true });
    projects.exportWeb(name, dest, __dirname, RENDERER);
    const url = await preview(dest);
    await shell.openExternal(url);
    return url;
  },
  "export:reveal": () => lastExport && shell.openPath(lastExport),
  "games:list": () => gameInfo(),
  // World Control (admins only): the game folder's god.js, if it has one.
  "world:admin": game => { const g = godFor(game); return !!(g && g.isAdmin(session.open(game))); },
  "world:snapshot": game => need(godFor(game)).snapshot(session.open(game)),
  "world:act": (game, power, args) => {
    const g = need(godFor(game)), fn = g.powers[power];
    if (!fn) throw new Error("Unknown power");
    return fn(session.open(game), args || {});
  },
  "server:google": async game => {
    const port = server.address().port;
    const r = await fetch(`http://localhost:${port}/api/google?game=${encodeURIComponent(game)}`);
    const j = await r.json();
    if (!r.ok) throw new Error(j.error);
    await shell.openExternal(j.url);
    return true;
  },
  "server:login": (game, email, pw) => session.login(game, email, pw).then(u => u.email),
  "server:logout": game => session.logout(game),
  "server:post": (game, title, body, kind) => session.open(game).post(title, body, kind),
  "server:tick": game => session.open(game).tick(),
  "server:read": (game, p) => session.open(game).server.get(p),
  "app:version": () => ({ version: app.getVersion(), live: LIVE ? path.basename(LIVE).slice(0, 7) : null, update: updateResult })
};

function createWindow() {
  win = new BrowserWindow({
    width: 1440, height: 900, minWidth: 980, minHeight: 620, title: "Universa Editor", backgroundColor: "#15171c",
    webPreferences: { preload: path.join(__dirname, "preload.js"), contextIsolation: true, nodeIntegration: false, sandbox: true }
  });
  win.loadFile(path.join(RENDERER, "index.html"));
  if (LIVE) win.webContents.once("did-fail-load", () => { RENDERER = path.join(__dirname, "renderer"); win.loadFile(path.join(RENDERER, "index.html")); });
  // Links open in the normal browser, never inside the editor.
  win.webContents.setWindowOpenHandler(({ url }) => { if (/^https:\/\//.test(url)) shell.openExternal(url); return { action: "deny" }; });
  win.webContents.on("will-navigate", e => e.preventDefault());
  // Coming back from the browser after Google sign-in: tell the editor to refresh.
  win.on("focus", () => win.webContents.send("app:focus"));
}

app.whenReady().then(async () => {
  // Get the newest version before opening (at most 6 seconds; otherwise it is used next time).
  if (app.isPackaged && !process.env.UNIVERSA_NO_UPDATE) {
    const job = updater.check(app.getVersion(), __dirname).catch(e => ({ status: "error", error: e.message }));
    updateResult = await Promise.race([job, new Promise(ok => setTimeout(() => ok({ status: "later" }), 6000))]);
  }
  loadCore();
  server = await coreApp.start(4747, { fallback: true });
  for (const [k, fn] of Object.entries(api)) ipcMain.handle(k, (_e, ...a) => fn(...a));
  if (process.platform === "darwin") Menu.setApplicationMenu(Menu.buildFromTemplate([
    { role: "appMenu" }, { role: "editMenu" }, { role: "viewMenu" }, { role: "windowMenu" }
  ]));
  createWindow();
  app.on("activate", () => { if (!BrowserWindow.getAllWindows().length) createWindow(); });
});
app.on("window-all-closed", () => { if (process.platform !== "darwin") app.quit(); });
app.on("will-quit", () => { try { server.close(); } catch (e) {} });
