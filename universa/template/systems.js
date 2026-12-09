// Add your game's systems here. Each needs a name and tick(ctx).
// ctx.server: get/set/add/list on the game's Firestore; ctx.state: memory between ticks;
// ctx.post(title, body, kind): post an update to the game's server.
"use strict";
module.exports = [
  {
    name: "heartbeat",
    async tick(ctx) { ctx.state.beats = (ctx.state.beats || 0) + 1; return { beats: ctx.state.beats }; }
  }
];
