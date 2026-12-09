"use strict";
const { contextBridge, ipcRenderer } = require("electron");
const call = k => (...a) => ipcRenderer.invoke(k, ...a);
contextBridge.exposeInMainWorld("universa", {
  projects: { list: call("projects:list"), create: call("projects:create"), load: call("projects:load"), save: call("projects:save"), folder: call("projects:folder") },
  games: call("games:list"),
  server: { google: call("server:google"), login: call("server:login"), logout: call("server:logout"), post: call("server:post"), tick: call("server:tick"), read: call("server:read") },
  onFocus: fn => ipcRenderer.on("app:focus", () => fn())
});
