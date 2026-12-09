// Meridian Code (admins only): edit the game's code, preview it, send it as a pull request, or ask Claude.
const U = window.universa, GAME = "meridian";
const $ = id => document.getElementById(id);
const esc = s => String(s).replace(/[&<>"']/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
const clean = e => String(e && e.message || e).replace(/^Error invoking remote method '[^']+': (Error: )?/, "");
const act = (p, a) => U.world.act(GAME, p, a || {});
const WIN = 400;   // lines shown at once

const C = { L: null, orig: "", base: null, a: 0, b: 0, prs: [] };
function log(m, bad) { const d = document.createElement("div"); d.textContent = new Date().toLocaleTimeString() + "  " + m; if (bad) d.style.color = "#ff8b8b"; $("c-log").prepend(d); }

// ---------- editing a window of lines ----------
function commit() {   // put the textarea back into the full file
  if (!C.L || (C.b === C.a && !$("c-ta").value)) return;   // nothing open yet
  const lines = $("c-ta").value.split("\n");
  C.L.splice(C.a, C.b - C.a, ...lines); C.b = C.a + lines.length;
  changed();
}
const text = () => { commit(); return C.L.join("\n"); };
function changed() {
  const now = C.L.join("\n");
  if (now === C.orig) { $("c-changed").textContent = "No changes"; return 0; }
  const a = C.origL || (C.origL = C.orig.split("\n")), b = C.L;   // lines changed between the same start and end
  let p = 0; while (p < a.length && p < b.length && a[p] === b[p]) p++;
  let q = 0; while (q < a.length - p && q < b.length - p && a[a.length - 1 - q] === b[b.length - 1 - q]) q++;
  const d = Math.max(a.length, b.length) - p - q;
  $("c-changed").textContent = `✎ ${d} line${d === 1 ? "" : "s"} changed`; return d;
}
function show(at) {
  commit();
  C.a = Math.max(0, Math.min(at, C.L.length - 1)); C.b = Math.min(C.L.length, C.a + WIN);
  $("c-ta").value = C.L.slice(C.a, C.b).join("\n"); $("c-ta").scrollTop = 0;
  gutter(); $("c-range").textContent = `Lines ${C.a + 1}–${C.b} of ${C.L.length.toLocaleString()}`;
}
function gutter() { const n = $("c-ta").value.split("\n").length; let g = ""; for (let i = 0; i < n; i++) g += (C.a + i + 1) + "\n"; $("c-gutter").textContent = g; }
$("c-ta").addEventListener("scroll", () => { $("c-gutter").scrollTop = $("c-ta").scrollTop; });
$("c-ta").addEventListener("input", () => { if ($("c-ta").value.split("\n").length !== C.b - C.a) gutter(); });
$("c-ta").addEventListener("keydown", e => { if (e.key === "Tab") { e.preventDefault(); document.execCommand("insertText", false, "  "); } });
$("c-ta").addEventListener("blur", commit);
$("c-up").onclick = () => show(C.a - WIN + 50);
$("c-down").onclick = () => show(C.b - 50);
$("c-line").onchange = e => { const n = +e.target.value; if (n > 0) jump(n - 1); };
function jump(line) {   // open a window around a line and put the cursor on it
  show(line - 60);
  const ta = $("c-ta"), before = C.L.slice(C.a, line).join("\n").length + (line > C.a ? 1 : 0);
  ta.focus(); ta.setSelectionRange(before, before + (C.L[line] || "").length);
  ta.scrollTop = Math.max(0, (line - C.a - 8) * 18);
}

// ---------- find ----------
function find() {
  commit();
  const q = $("c-q").value.trim().toLowerCase(); if (!q || !C.L) return;
  const hits = [];
  for (let i = 0; i < C.L.length && hits.length < 300; i++) { const k = C.L[i].toLowerCase().indexOf(q); if (k >= 0) hits.push([i, k]); }
  $("c-results").innerHTML = hits.map(([i, k]) => { const s = C.L[i], from = Math.max(0, k - 30); return `<div class="hit" data-l="${i}"><span class="mut">${i + 1}</span> ${esc(s.slice(from, k))}<b>${esc(s.substr(k, q.length))}</b>${esc(s.slice(k + q.length, k + q.length + 60))}</div>`; }).join("")
    || '<div class="empty">Nothing found.</div>';
  if (hits.length === 300) $("c-results").insertAdjacentHTML("beforeend", '<div class="empty">Showing the first 300. Search for something more specific.</div>');
}
$("c-find").onclick = find; $("c-q").onkeydown = e => { if (e.key === "Enter") find(); };
$("c-results").onclick = e => { const h = e.target.closest(".hit"); if (h) jump(+h.dataset.l); };

// ---------- modal ----------
function modal(html, wire) { $("c-mbox").innerHTML = html; $("c-modal").classList.remove("hidden"); wire && wire(); }
const close = () => $("c-modal").classList.add("hidden");

// ---------- GitHub ----------
async function status() {
  const s = await act("codeStatus").catch(e => ({ connected: false, error: clean(e) }));
  $("c-gh").innerHTML = s.connected ? `GitHub: ${esc(s.login)} <button id="c-ghx" class="linkbtn">change</button>` : `<button id="c-ghc" class="primary">Connect GitHub</button>`;
  if ($("c-ghc")) $("c-ghc").onclick = connect; if ($("c-ghx")) $("c-ghx").onclick = connect;
  return s.connected;
}
function connect() {
  modal(`<h3>Connect GitHub</h3><p>Universa needs a GitHub token to read the game code and send your changes.</p>
    <ol style="padding-left:18px;line-height:1.6"><li>Open <a href="https://github.com/settings/personal-access-tokens/new" target="_blank">GitHub → new fine-grained token</a>.</li>
    <li>Resource owner: <b>Meridian-tycoon</b>. Repository access: <b>Only Meridian</b>.</li>
    <li>Permissions: <b>Contents</b>, <b>Pull requests</b> and <b>Issues</b>: Read and write.</li><li>Generate it, copy it and paste it here.</li></ol>
    <input id="c-tok" type="password" placeholder="github_pat_…"><div class="row" style="justify-content:flex-end;margin-top:12px"><button id="c-no">Cancel</button><button id="c-ok" class="primary">Connect</button></div>`, () => {
    $("c-no").onclick = close;
    $("c-ok").onclick = async () => { try { log(await act("codeToken", { token: $("c-tok").value })); close(); await status(); if (!C.L) load(); } catch (e) { log(clean(e), 1); alert(clean(e)); } };
  });
}
async function load() {
  if (C.L && changed() && !confirm("Throw away your changes and download the latest code?")) return;
  log("Downloading the game code…");
  try { const r = await act("codeLoad"); C.base = r.sha; C.orig = r.text; C.origL = null; C.L = r.text.split("\n"); C.a = C.b = 0; $("c-ta").value = ""; show(0); changed(); log(`Loaded index.html (${C.L.length.toLocaleString()} lines, ${r.sha.slice(0, 7)})`); }
  catch (e) { log(clean(e), 1); }
}
$("c-reload").onclick = load;
$("c-preview").onclick = async () => { if (!C.L) return; try { log("Preview opened in your browser: " + await act("codePreview", { text: text() }) + ". Sign-in may not work in previews."); } catch (e) { log(clean(e), 1); } };
$("c-pr").onclick = () => {
  if (!C.L) return; const n = (commit(), changed()); if (!n) return log("You haven't changed anything yet", 1);
  modal(`<h3>Send your change as a pull request</h3><label>What did you change?</label><input id="c-pt" maxlength="120" placeholder="e.g. Oil rigs earn 10% more">
    <label>Notes (optional)</label><textarea id="c-pb" maxlength="4000"></textarea><p class="mut">${n} line${n === 1 ? "" : "s"} changed. Nothing reaches players until you merge it.</p>
    <div class="row" style="justify-content:flex-end"><button id="c-no">Cancel</button><button id="c-ok" class="primary">Send PR</button></div>`, () => {
    $("c-no").onclick = close;
    $("c-ok").onclick = async () => {
      $("c-ok").disabled = true;
      try { const pr = await act("codePR", { text: text(), base: C.base, title: $("c-pt").value || "Change from Universa", body: $("c-pb").value }); C.prs.unshift(pr); renderPrs(); close(); log(`Opened PR #${pr.number}`); }
      catch (e) { $("c-ok").disabled = false; log(clean(e), 1); alert(clean(e)); }
    };
  });
};
function renderPrs() {
  $("c-prs").innerHTML = C.prs.map(p => `<div class="hit" style="cursor:default;display:flex;gap:6px;align-items:center"><a href="${esc(p.url)}" target="_blank">PR #${p.number}</a>${p.merged ? '<span class="mut">merged</span>' : `<button data-m="${p.number}">Merge</button>`}</div>`).join("") || '<div class="empty">None yet.</div>';
}
$("c-prs").onclick = async e => {
  const b = e.target.closest("[data-m]"); if (!b) return;
  if (!confirm(`Merge PR #${b.dataset.m}? It goes live for every player in a few minutes.`)) return;
  try { log(await act("codeMerge", { number: +b.dataset.m })); C.prs.find(p => p.number === +b.dataset.m).merged = true; renderPrs(); C.L = null; load(); }
  catch (e) { log(clean(e), 1); }
};
$("a-send").onclick = async () => {
  try { const i = await act("askClaude", { title: $("a-title").value, body: $("a-body").value }); log(`Sent request #${i.number}. Tell Claude "build request #${i.number}".`); $("a-title").value = ""; $("a-body").value = ""; }
  catch (e) { log(clean(e), 1); }
};

// ---------- open / close ----------
async function open() {
  if (!(await U.world.admin(GAME).catch(() => false))) return;
  for (const id of ["home", "editor", "world"]) $(id).classList.add("hidden");
  $("code").classList.remove("hidden"); renderPrs();
  if (await status()) { if (!C.L) load(); } else connect();
}
$("home-code").onclick = open;
$("c-back").onclick = () => { commit(); $("code").classList.add("hidden"); $("home").classList.remove("hidden"); };
async function checkAdmin() { $("home-code").classList.toggle("hidden", !(await U.world.admin(GAME).catch(() => false))); }
U.onFocus(checkAdmin); checkAdmin();
window.__universaCode = { C, open, find, jump, text, load };
