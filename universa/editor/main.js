// Universa Editor: desktop shell. The window is the editor; the Universa core (server sign-in, posts, ticks)
// runs here in the main process and the window talks to it through preload.js.
"use strict";
const { app, BrowserWindow, ipcMain, shell, Menu } = require("electron");
const path = require("path");
const fs = require("fs");

// The core lives in ./core when packaged (copied by "npm run core") and in .. while developing.
const CORE = fs.existsSync(path.join(__dirname, "core", "src")) ? path.join(__dirname, "core") : path.join(__dirname, "..");
process.env.UNIVERSA_GAMES = process.env.UNIVERSA_GAMES || path.join(CORE, "games");
const cfg = require(path.join(CORE, "src", "config"));
const session = require(path.join(CORE, "src", "session"));
const coreApp = require(path.join(CORE, "src", "app"));
const projects = require("./projects");

let win, server;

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
  "games:list": () => gameInfo(),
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
  "server:read": (game, p) => session.open(game).server.get(p)
};

function createWindow() {
  win = new BrowserWindow({
    width: 1440, height: 900, minWidth: 980, minHeight: 620, title: "Universa Editor", backgroundColor: "#15171c",
    webPreferences: { preload: path.join(__dirname, "preload.js"), contextIsolation: true, nodeIntegration: false, sandbox: true }
  });
  win.loadFile(path.join(__dirname, "renderer", "index.html"));
  // Links open in the normal browser, never inside the editor.
  win.webContents.setWindowOpenHandler(({ url }) => { if (/^https:\/\//.test(url)) shell.openExternal(url); return { action: "deny" }; });
  win.webContents.on("will-navigate", e => e.preventDefault());
  // Coming back from the browser after Google sign-in: tell the editor to refresh.
  win.on("focus", () => win.webContents.send("app:focus"));
}

app.whenReady().then(async () => {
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
