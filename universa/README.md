# Universa

A small game engine for Meridian and future games. It runs a game's **systems** on a tick, talks to the
game's **Firebase server** (sign-in + Firestore), and **posts updates** to that server, from a local app
or the command line. No `npm install` needed: plain Node 18+.

## Install (one click)

- **Mac:** download `install/Install Universa.command` and double-click it (right-click › Open the first time).
- **Windows:** download `install/Install Universa.bat` and double-click it.

It puts Universa in `~/Universa` (Windows: `%LOCALAPPDATA%\Universa`), downloads its own Node if yours is
missing or old, adds a **Universa** icon to the Desktop and opens the app at http://localhost:4747.
No admin password. Running it again updates Universa and keeps your own games.

## Using it

The app lets you pick a game, sign in, run a tick, read a server doc and post an update.
Same from a terminal (`~/Universa/universa`):

```
universa app | games | new <name> | login <game> | logout <game>
universa post <game> "<title>" ["<message>"] [--kind update|news|event|patch]
universa read <game> world/gdp | tick <game> | run <game>
```

Sign in with Google (through the game's own sign-in page, `googleSignIn` in game.json) or email + password. Only the refresh token is kept, in `~/.universa/config.json`.

## Games

A game is a folder in `games/` with `game.json` (name, title, Firebase web config, tick, `posts` collection,
`watch` paths) and optional `systems.js`, a list of `{ name, tick(ctx) }`. `ctx` has `server`
(`get/set/add/list`), `state`, `post(title, body, kind)`, `emit` and `log`. `universa new <name>` copies `template/`.

Meridian ships in `games/meridian`; its `world-watch` system reads `world/gdp`, `world/wars` and `world/mkt`.
Posts go to Firestore `universapost/{id}` (`game, kind, title, body, uid, at`); see `firestore.rules`.

## Tests

`node --test test/*.test.js`
