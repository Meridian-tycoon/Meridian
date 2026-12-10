// Firebase over plain REST (no SDK, no npm install): email/password sign-in + Firestore read/write.
// Any game that has a Firebase web config can use this; rules on the server still decide what is allowed.
"use strict";

function enc(v) {
  if (v === null || v === undefined) return { nullValue: null };
  if (v instanceof Date) return { timestampValue: v.toISOString() };
  if (typeof v === "boolean") return { booleanValue: v };
  if (typeof v === "number") return Number.isInteger(v) ? { integerValue: String(v) } : { doubleValue: v };
  if (typeof v === "string") return v === "__serverTime__" ? { timestampValue: new Date().toISOString() } : { stringValue: v };
  if (Array.isArray(v)) return { arrayValue: { values: v.map(enc) } };
  if (typeof v === "object") return { mapValue: { fields: encFields(v) } };
  throw new Error("Can't store value of type " + typeof v);
}
function encFields(o) { const f = {}; for (const k of Object.keys(o)) f[k] = enc(o[k]); return f; }

function dec(v) {
  if (!v || typeof v !== "object") return v;
  if ("nullValue" in v) return null;
  if ("booleanValue" in v) return v.booleanValue;
  if ("integerValue" in v) return Number(v.integerValue);
  if ("doubleValue" in v) return v.doubleValue;
  if ("stringValue" in v) return v.stringValue;
  if ("timestampValue" in v) return v.timestampValue;
  if ("referenceValue" in v) return v.referenceValue;
  if ("geoPointValue" in v) return v.geoPointValue;
  if ("arrayValue" in v) return (v.arrayValue.values || []).map(dec);
  if ("mapValue" in v) return decFields(v.mapValue.fields || {});
  return v;
}
function decFields(f) { const o = {}; for (const k of Object.keys(f || {})) o[k] = dec(f[k]); return o; }

class Firebase {
  constructor(cfg, opts = {}) {
    if (!cfg || !cfg.apiKey || !cfg.projectId) throw new Error("Firebase config needs apiKey and projectId");
    this.cfg = cfg;
    this.fetch = opts.fetch || globalThis.fetch;
    this.referer = opts.referer || (cfg.authDomain ? "https://" + cfg.authDomain + "/" : undefined);
    this.user = null;
  }
  get base() { return `https://firestore.googleapis.com/v1/projects/${this.cfg.projectId}/databases/(default)/documents`; }
  headers(json) {
    const h = {};
    if (json) h["Content-Type"] = "application/json";
    if (this.referer) h.Referer = this.referer;
    if (this.user && this.user.idToken) h.Authorization = "Bearer " + this.user.idToken;
    return h;
  }
  async signIn(email, password) {
    const r = await this.fetch(`https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=${this.cfg.apiKey}`, {
      method: "POST", headers: this.headers(true), body: JSON.stringify({ email, password, returnSecureToken: true })
    });
    const j = await r.json();
    if (!r.ok) throw new Error("Sign-in failed: " + ((j.error && j.error.message) || r.status));
    this.user = { uid: j.localId, email: j.email, idToken: j.idToken, refreshToken: j.refreshToken, exp: Date.now() + (+j.expiresIn || 3600) * 1000 };
    return this.user;
  }
  // Google (or other provider) sign-in from a provider token, e.g. one handed back by the game's sign-in page.
  async signInWithIdp(providerId, idToken, accessToken) {
    const post = new URLSearchParams({ providerId });
    if (idToken) post.set("id_token", idToken);
    if (accessToken) post.set("access_token", accessToken);
    const r = await this.fetch(`https://identitytoolkit.googleapis.com/v1/accounts:signInWithIdp?key=${this.cfg.apiKey}`, {
      method: "POST", headers: this.headers(true),
      body: JSON.stringify({ postBody: post.toString(), requestUri: "http://localhost", returnSecureToken: true, returnIdpCredential: true })
    });
    const j = await r.json();
    if (!r.ok) throw new Error("Google sign-in failed: " + ((j.error && j.error.message) || r.status));
    this.user = { uid: j.localId, email: j.email, idToken: j.idToken, refreshToken: j.refreshToken, exp: Date.now() + (+j.expiresIn || 3600) * 1000 };
    return this.user;
  }
  // Resume a saved sign-in without the password (universa keeps only the refresh token).
  useRefreshToken(uid, refreshToken, email) { this.user = { uid, email, refreshToken, idToken: null, exp: 0 }; return this.user; }
  async refresh() {
    if (!this.user || Date.now() < this.user.exp - 60000) return;
    const r = await this.fetch(`https://securetoken.googleapis.com/v1/token?key=${this.cfg.apiKey}`, {
      method: "POST", headers: Object.assign({ "Content-Type": "application/x-www-form-urlencoded" }, this.referer ? { Referer: this.referer } : {}),
      body: "grant_type=refresh_token&refresh_token=" + encodeURIComponent(this.user.refreshToken)
    });
    const j = await r.json();
    if (!r.ok) throw new Error("Token refresh failed: " + ((j.error && j.error.message) || r.status));
    Object.assign(this.user, { idToken: j.id_token, refreshToken: j.refresh_token, exp: Date.now() + (+j.expires_in || 3600) * 1000 });
  }
  async call(method, path, body) {
    await this.refresh();
    const r = await this.fetch(this.base + path, { method, headers: this.headers(!!body), body: body ? JSON.stringify(body) : undefined });
    if (r.status === 404 && method === "GET") return null;
    const j = await r.json().catch(() => ({}));
    if (!r.ok) throw new Error(`${method} ${path} failed: ${(j.error && (j.error.status || j.error.message)) || r.status}`);
    return j;
  }
  // get("world/gdp") -> plain object or null
  async get(path) { const j = await this.call("GET", "/" + path); return j ? decFields(j.fields) : null; }
  async list(collection, pageSize = 50) {
    const j = await this.call("GET", `/${collection}?pageSize=${pageSize}`);
    return ((j && j.documents) || []).map(d => ({ id: d.name.split("/").pop(), ...decFields(d.fields) }));
  }
  // Newest n docs by a field, e.g. listOrdered("strikes", "at desc", 40): reads only n docs.
  async listOrdered(collection, orderBy, n = 40) {
    const j = await this.call("GET", `/${collection}?pageSize=${n}&orderBy=${encodeURIComponent(orderBy)}`);
    return ((j && j.documents) || []).map(d => ({ id: d.name.split("/").pop(), ...decFields(d.fields) }));
  }
  // Every doc of a collection (follows pages).
  async listAll(collection, max = 5000) {
    const out = []; let tok = "";
    do {
      const j = await this.call("GET", `/${collection}?pageSize=300${tok ? "&pageToken=" + encodeURIComponent(tok) : ""}`);
      for (const d of (j && j.documents) || []) out.push({ id: d.name.split("/").pop(), _updated: d.updateTime, ...decFields(d.fields) });
      tok = j && j.nextPageToken;
    } while (tok && out.length < max);
    return out;
  }
  get docRoot() { return `projects/${this.cfg.projectId}/databases/(default)/documents`; }
  // Atomic writes with server-side transforms. w: {path, data, mask?, serverTime?: [fields], increment?: {field: n}, exists?: bool, del?: true}
  async commit(writes) {
    await this.refresh();
    const body = { writes: writes.map(w => {
      const name = `${this.docRoot}/${w.path}`;
      if (w.del) return { delete: name };
      const x = { update: { name, fields: encFields(w.data || {}) } };
      if (w.mask) x.updateMask = { fieldPaths: w.mask };
      const tr = [];
      for (const f of w.serverTime || []) tr.push({ fieldPath: f, setToServerValue: "REQUEST_TIME" });
      for (const [f, n] of Object.entries(w.increment || {})) tr.push({ fieldPath: f, increment: enc(n) });
      if (tr.length) x.updateTransforms = tr;
      if (w.exists !== undefined) x.currentDocument = { exists: w.exists };
      return x;
    }) };
    const r = await this.fetch(`https://firestore.googleapis.com/v1/${this.docRoot}:commit`, { method: "POST", headers: this.headers(true), body: JSON.stringify(body) });
    const j = await r.json().catch(() => ({}));
    if (!r.ok) throw new Error(`Server refused: ${(j.error && (j.error.status || j.error.message)) || r.status}`);
    return j;
  }
  newId() { const a = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"; let s = ""; for (let i = 0; i < 20; i++) s += a[Math.floor(Math.random() * a.length)]; return s; }
  // set("col/id", data) overwrites the whole doc
  async set(path, data) { return this.call("PATCH", "/" + path, { fields: encFields(data) }); }
  // add("col", data) -> new id; the server picks the id
  async add(collection, data) { const j = await this.call("POST", "/" + collection, { fields: encFields(data) }); return j.name.split("/").pop(); }
}

module.exports = { Firebase, enc, dec, encFields, decFields };
