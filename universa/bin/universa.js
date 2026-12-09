#!/usr/bin/env node
// Universa command line. Run "universa help" for the list.
"use strict";
const fs = require("fs");
const path = require("path");
const readline = require("readline");
const cfg = require("../src/config");
const session = require("../src/session");

const HELP = `Universa game engine

  universa app                    open the Universa app in your browser
  universa games                  list games
  universa new <name>             make a new game from the template
  universa login <game>           sign in to a game's server (email + password)
  universa logout <game>          forget the sign-in
  universa post <game> "<title>" ["<message>"] [--kind news]
                                  post an update to the game's server
  universa read <game> <path>     read one server doc, e.g. world/gdp
  universa tick <game>            run every system once
  universa run <game>             keep running the systems on the game's tick
`;

function ask(q, hide) {
  return new Promise(ok => {
    const rl = readline.createInterface({ input: process.stdin, output: process.stdout, terminal: true });
    if (hide) rl._writeToOutput = s => { if (s.includes(q)) rl.output.write(s); };
    rl.question(q, a => { rl.close(); if (hide) process.stdout.write("\n"); ok(a.trim()); });
  });
}
function flag(args, name) { const i = args.indexOf("--" + name); if (i < 0) return undefined; const v = args[i + 1]; args.splice(i, 2); return v; }
function openBrowser(url) {
  const { spawn } = require("child_process");
  const cmd = process.platform === "darwin" ? ["open", [url]] : process.platform === "win32" ? ["cmd", ["/c", "start", "", url]] : ["xdg-open", [url]];
  try { spawn(cmd[0], cmd[1], { stdio: "ignore", detached: true }).unref(); } catch (e) {}
}

async function main(argv) {
  const args = argv.slice();
  const cmd = args.shift() || "app";
  if (cmd === "help" || cmd === "--help" || cmd === "-h") return console.log(HELP);
  if (cmd === "app") {
    const srv = await require("../src/app").start();
    const url = `http://localhost:${srv.address().port}`;
    console.log(`Universa is running at ${url}  (close this window to stop it)`);
    if (!process.env.UNIVERSA_NO_BROWSER) openBrowser(url);
    return;
  }
  if (cmd === "games") { const g = cfg.games(); return console.log(g.length ? g.join("\n") : "No games yet. Try: universa new mygame"); }
  if (cmd === "new") {
    const name = args[0];
    if (!/^[a-z0-9][a-z0-9_-]{0,39}$/i.test(name || "")) throw new Error("Pick a name with letters, numbers, - or _");
    const d = path.join(cfg.GAMES, name);
    if (fs.existsSync(d)) throw new Error(`${name} already exists`);
    fs.mkdirSync(d, { recursive: true });
    for (const f of fs.readdirSync(cfg.TEMPLATE)) {
      fs.writeFileSync(path.join(d, f), fs.readFileSync(path.join(cfg.TEMPLATE, f), "utf8").replace(/NAME/g, name).replace(/TITLE/g, name));
    }
    return console.log(`Made ${d}\nPut your Firebase web config in game.json, then add systems in systems.js.`);
  }
  const game = args.shift();
  if (cmd === "login") {
    cfg.gameDir(game);
    const email = await ask("Email: "), pw = await ask("Password: ", true);
    const u = await session.login(game, email, pw);
    return console.log(`Signed in to ${game} as ${u.email}`);
  }
  if (cmd === "logout") { session.logout(game); return console.log("Signed out"); }
  const eng = session.open(game);
  if (cmd === "post") {
    const kind = flag(args, "kind") || "update";
    const id = await eng.post(args[0] || "", args[1] || "", kind);
    return console.log(`Posted to ${game} (${id})`);
  }
  if (cmd === "read") return console.log(JSON.stringify(await eng.server.get(args[0] || ""), null, 2));
  if (cmd === "tick") return console.log(JSON.stringify(await eng.tick(), null, 2));
  if (cmd === "run") { eng.on("tick", t => console.log(new Date().toISOString(), JSON.stringify(t.out))); return eng.start(); }
  throw new Error(`Unknown command "${cmd}". Run: universa help`);
}

if (require.main === module) main(process.argv.slice(2)).catch(e => { console.error("Error: " + e.message); process.exit(1); });
module.exports = { main };
