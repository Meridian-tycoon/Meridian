// Meridian systems. Each runs once per tick with ctx = {server, state, post, log, ...}.
// They only read the world; nothing posts on its own, so players never get spammed.
"use strict";
module.exports = [
  {
    name: "world-watch",
    async tick(ctx) {
      const out = {};
      for (const p of ctx.game.watch || []) {
        const d = await ctx.server.get(p);
        out[p] = d ? Object.keys(d).length + " fields" : "missing";
        ctx.state[p] = d;
      }
      const gdp = ctx.state["world/gdp"];
      if (gdp && gdp.g && typeof gdp.g === "object") out.countries = Object.keys(gdp.g).length;
      return out;
    }
  }
];
