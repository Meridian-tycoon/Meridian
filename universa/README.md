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

## Universa Editor (desktop app)

`editor/` is the Universa Editor, a desktop app for Mac and PC built with Electron and three.js.
- **Projects screen:** make or open projects. They are saved in `~/Universa/Projects/<name>/project.json`.
- **Editor:** 3D viewport with orbit camera, Scene tree, Inspector (name, position, rotation, scale, colour, script), Add (cube, sphere, cylinder, cone, plane, light), Move/Rotate/Scale gizmo (W/E/R), Undo/Redo, duplicate (Ctrl/Cmd+D), delete, and Save (Ctrl/Cmd+S).
- **Play** (Ctrl/Cmd+P, Esc stops): runs each object's script every frame as `(obj, dt, t, keys, scene)`. Stop puts the scene back exactly as it was. Script errors show in the Console and don't crash the editor.
- **Server tab:** Google sign-in, post updates, run a server tick and read docs for the project's server game. It runs the Universa core in the app.

Develop: `cd universa/editor && npm install && npm start`. The installers are built by the "Universa Editor build" workflow (DMG and EXE artifacts).

### Stage 2
- **Assets tab:** import `.glb`/`.gltf` models (for example from Blender) and `.png`/`.jpg`/`.webp` textures into `<project>/assets`. Click a model to add it, or a texture to put it on the selected shape.
- **Physics** (cannon-es): each object has Physics set to None, Static or Dynamic (with mass). Dynamic objects fall, stack and get pushed.
- **Player:** tick Player on one object. In Play, WASD or the arrow keys move it, Space jumps, dragging the mouse looks around, and the camera follows.
- **Export / Preview:** Export writes a folder (`index.html`, runtime, libraries, used assets, `game.json`) that plays in any browser from a web host such as GitHub Pages. Preview opens the same build in your browser.
- `renderer/runtime.js` is shared by Play mode and exported games, so a game plays the same in both.
