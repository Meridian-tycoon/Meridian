// Meridian Code: admins open the game's code (index.html on GitHub), edit it, preview it on this computer,
// and send the change as a pull request; or ask Claude for a feature through a GitHub issue.
// Uses a GitHub token the admin pastes in once (kept in ~/.universa/config.json, mode 0600).
"use strict";
const http = require("http");
const path = require("path");
const cfg = require(path.join(__dirname, "..", "..", "src", "config"));

const REPO = "Meridian-tycoon/Meridian", FILE = "index.html", SITE = "https://meridian-tycoon.github.io/Meridian/";
const isAdmin = eng => { const u = eng.server && eng.server.user; return !!(u && (eng.game.admins || []).includes(u.uid)); };
const needAdmin = eng => { if (!isAdmin(eng)) throw new Error("Meridian Code is for admins only."); };
const token = () => (cfg.load().github || {}).token || "";

async function gh(method, url, body) {
  const t = token(); if (!t) throw new Error("Connect GitHub first");
  const r = await fetch("https://api.github.com" + url, {
    method, headers: { Authorization: "Bearer " + t, Accept: "application/vnd.github+json", "User-Agent": "universa-editor", "X-GitHub-Api-Version": "2022-11-28", ...(body ? { "Content-Type": "application/json" } : {}) },
    body: body ? JSON.stringify(body) : undefined
  });
  const j = r.status === 204 ? {} : await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(`GitHub: ${j.message || r.status}`);
  return j;
}

let previewSrv = null, previewHtml = "";
module.exports = {
  async codeStatus(eng) {
    needAdmin(eng);
    if (!token()) return { connected: false };
    const u = await gh("GET", "/user").catch(e => ({ error: e.message }));
    return u.error ? { connected: false, error: u.error } : { connected: true, login: u.login };
  },
  async codeToken(eng, { token: t }) {
    needAdmin(eng);
    const c = cfg.load();
    if (!t) { delete c.github; cfg.save(c); return "GitHub disconnected"; }
    if (!/^(gh[pousr]_|github_pat_)[A-Za-z0-9_]{20,}$/.test(String(t).trim())) throw new Error("That doesn't look like a GitHub token");
    c.github = { token: String(t).trim() }; cfg.save(c);
    const u = await gh("GET", "/user").catch(e => { const d = cfg.load(); delete d.github; cfg.save(d); throw e; });
    return "Connected to GitHub as " + u.login;
  },
  // The current game code on main.
  async codeLoad(eng) {
    needAdmin(eng);
    const main = await gh("GET", `/repos/${REPO}/git/ref/heads/main`);
    const sha = main.object.sha;
    const r = await fetch(`https://raw.githubusercontent.com/${REPO}/${sha}/${FILE}`);
    if (!r.ok) throw new Error("Couldn't download the game code");
    return { sha, text: await r.text() };
  },
  // Serve the edited game on this computer. Images and data still come from the live site.
  async codePreview(eng, { text }) {
    needAdmin(eng);
    previewHtml = String(text || "").replace(/<head([^>]*)>/i, `<head$1><base href="${SITE}">`);
    if (!previewSrv) {
      previewSrv = http.createServer((q, res) => { res.writeHead(200, { "Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store" }); res.end(previewHtml); });
      await new Promise(ok => previewSrv.listen(0, "127.0.0.1", ok));
    }
    const url = `http://localhost:${previewSrv.address().port}/?preview=${Date.now()}`;
    try { require("electron").shell.openExternal(url); } catch (e) {}
    return url;
  },
  // New branch + commit + pull request. Returns the PR's number and link.
  async codePR(eng, { text, base, title, body }) {
    needAdmin(eng);
    if (!text || text.length < 1000) throw new Error("The game code looks empty");
    const t = String(title || "Change from Universa").slice(0, 120);
    const branch = "universa/" + new Date().toISOString().slice(0, 16).replace(/[:T]/g, "-") + "-" + Math.random().toString(36).slice(2, 6);
    await gh("POST", `/repos/${REPO}/git/refs`, { ref: "refs/heads/" + branch, sha: base });
    const cur = await gh("GET", `/repos/${REPO}/contents/${FILE}?ref=${branch}`);
    await gh("PUT", `/repos/${REPO}/contents/${FILE}`, { message: t, content: Buffer.from(text, "utf8").toString("base64"), sha: cur.sha, branch });
    const pr = await gh("POST", `/repos/${REPO}/pulls`, { title: t, head: branch, base: "main", body: String(body || "Made in the Universa Editor (Meridian Code).").slice(0, 4000) });
    return { number: pr.number, url: pr.html_url };
  },
  async codeMerge(eng, { number }) {
    needAdmin(eng);
    await gh("PUT", `/repos/${REPO}/pulls/${+number}/merge`, { merge_method: "squash" });
    return `Merged PR #${+number}. The game updates in a few minutes.`;
  },
  // Ask Claude: files a GitHub issue that Claude picks up when Mark points it at the issue.
  async askClaude(eng, { title, body }) {
    needAdmin(eng);
    if (!String(title || "").trim()) throw new Error("Say what you want added");
    const i = await gh("POST", `/repos/${REPO}/issues`, { title: "[Universa] " + String(title).slice(0, 110), body: String(body || "").slice(0, 8000) + "\n\n_Sent from the Universa Editor._", labels: ["universa-request"] })
      .catch(async e => { if (/label/i.test(e.message)) return gh("POST", `/repos/${REPO}/issues`, { title: "[Universa] " + String(title).slice(0, 110), body: String(body || "").slice(0, 8000) }); throw e; });
    return { number: i.number, url: i.html_url };
  }
};
