"use strict";
const { contextBridge, ipcRenderer } = require("electron");
const call = k => (...a) => ipcRenderer.invoke(k, ...a);
contextBridge.exposeInMainWorld("universa", {
  projects: { list: call("projects:list"), create: call("projects:create"), load: call("projects:load"), save: call("projects:save"), folder: call("projects:folder") },
  assets: { list: call("assets:list"), read: call("assets:read"), import: call("assets:import") },
  exporter: { web: call("export:web"), preview: call("export:preview"), reveal: call("export:reveal") },
  games: call("games:list"),
  world: { admin: call("world:admin"), snapshot: call("world:snapshot"), act: call("world:act") },
  server: { google: call("server:google"), login: call("server:login"), logout: call("server:logout"), post: call("server:post"), tick: call("server:tick"), read: call("server:read") },
  version: call("app:version"),
  onFocus: fn => ipcRenderer.on("app:focus", () => fn())
});
