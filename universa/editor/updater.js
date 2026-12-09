// Live updates: when the editor opens, it downloads the newest editor screens and Universa core from the
// main branch on GitHub into ~/.universa/live/<commit>, so most updates need no reinstall.
// Only main.js, preload.js and the libraries stay as installed. A change to those bumps package.json
// "version", and the updater then skips the update until a new installer is installed.
"use strict";
const fs = require("fs");
const path = require("path");
const os = require("os");
const crypto = require("crypto");
const { pathToFileURL } = require("url");

const REPO = "Meridian-tycoon/Meridian";
const ROOT = path.join(process.env.UNIVERSA_HOME || path.join(os.homedir(), ".universa"), "live");
const STATE = path.join(ROOT, "state.json");
// repo path prefix -> folder in the live copy
const MAP = [["universa/src/", "core/src/"], ["universa/games/", "core/games/"], ["universa/template/", "core/template/"], ["universa/editor/renderer/", "renderer/"]];
const HEAD = { "User-Agent": "universa-editor", Accept: "application/vnd.github+json" };

const readState = () => { try { return JSON.parse(fs.readFileSync(STATE, "utf8")); } catch (e) { return {}; } };

async function get(url, json) {
  const r = await fetch(url, { headers: HEAD });
  if (!r.ok) throw new Error(`${r.status} ${url}`);
  return json ? r.json() : Buffer.from(await r.arrayBuffer());
}

// The live copy's index.html loads three.js and cannon-es from the installed app, so rewrite its import map
// to absolute file URLs and update the CSP hash of the import map to match.
function patchHtml(html, appDir) {
  const m = html.match(/<script type="importmap">([\s\S]*?)<\/script>/); if (!m) return html;
  const map = JSON.parse(m[1]);
  const abs = p => pathToFileURL(path.join(appDir, "renderer", p)).href + (p.endsWith("/") ? "/" : "");
  for (const k of Object.keys(map.imports)) map.imports[k] = abs(map.imports[k]);
  const text = JSON.stringify(map);
  const oldHash = crypto.createHash("sha256").update(m[1]).digest("base64");
  const newHash = crypto.createHash("sha256").update(text).digest("base64");
  return html.replace(m[1], text).replace(`'sha256-${oldHash}'`, `'sha256-${newHash}'`);
}

// Returns the folder to run from: the newest downloaded copy that fits this installed version, or null.
function current(version) {
  const s = readState();
  if (!s.sha || s.version !== version) return null;
  const d = path.join(ROOT, s.sha);
  return fs.existsSync(path.join(d, "renderer", "index.html")) && fs.existsSync(path.join(d, "core", "src", "config.js")) ? d : null;
}

// Downloads the newest copy if there is one. Returns { status, sha }.
async function check(version, appDir, log) {
  const commits = await get(`https://api.github.com/repos/${REPO}/commits?path=universa&per_page=1&sha=main`, true);
  const sha = commits[0] && commits[0].sha; if (!sha) return { status: "none" };
  const s = readState();
  if (s.sha === sha && current(version)) return { status: "current", sha };
  const pkg = JSON.parse((await get(`https://raw.githubusercontent.com/${REPO}/${sha}/universa/editor/package.json`)).toString());
  if (pkg.version !== version) return { status: "installer", sha, version: pkg.version };   // needs a new installer
  const tree = await get(`https://api.github.com/repos/${REPO}/git/trees/${sha}?recursive=1`, true);
  const files = tree.tree.filter(t => t.type === "blob").map(t => { const m = MAP.find(([p]) => t.path.startsWith(p)); return m && { from: t.path, to: m[1] + t.path.slice(m[0].length) }; }).filter(Boolean);
  if (!files.length || tree.truncated) throw new Error("Couldn't list the update's files");
  const tmp = path.join(ROOT, sha + ".tmp");
  fs.rmSync(tmp, { recursive: true, force: true });
  for (let i = 0; i < files.length; i += 8) {   // 8 at a time
    await Promise.all(files.slice(i, i + 8).map(async f => {
      const out = path.join(tmp, f.to);
      if (!out.startsWith(tmp + path.sep)) return;
      let b = await get(`https://raw.githubusercontent.com/${REPO}/${sha}/${f.from}`);
      if (f.to === "renderer/index.html") b = Buffer.from(patchHtml(b.toString(), appDir));
      fs.mkdirSync(path.dirname(out), { recursive: true }); fs.writeFileSync(out, b);
    }));
  }
  const dir = path.join(ROOT, sha);
  fs.rmSync(dir, { recursive: true, force: true }); fs.renameSync(tmp, dir);
  fs.writeFileSync(STATE, JSON.stringify({ sha, version, at: Date.now() }));
  for (const n of fs.readdirSync(ROOT)) if (n !== sha && n !== "state.json") fs.rmSync(path.join(ROOT, n), { recursive: true, force: true });   // old copies
  if (log) log(`Updated to ${sha.slice(0, 7)} (${files.length} files)`);
  return { status: "updated", sha };
}

module.exports = { check, current, patchHtml, ROOT };
