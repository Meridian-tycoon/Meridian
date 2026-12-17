# Playtest this PR

Every pull request gets a playable copy of the game, so you can try a change before you press Merge.

- Link: `https://meridian-tycoon.github.io/Meridian-previews/pr-<PR number>/` (also posted as a comment on the PR when it opens).
- It updates on every push to the PR, about a minute after the "Playtest this PR" check finishes.
- It is deleted when the PR is merged or closed.
- A yellow bar at the bottom says which PR and commit you are playing.
- **Saves:** the preview's local save is kept apart from the real game's. Cloud saves are **not** separate (same Firebase project), so sign in with a test account, not your dev account.
- The `meridian-playtester` agent can be pointed at the link.

## One-time setup (Mark)
1. Create a **public** repo `Meridian-tycoon/Meridian-previews` (empty, with a README is fine).
2. In that repo: Settings → Pages → Source "Deploy from a branch", branch `main`, folder `/ (root)`.
3. Make a fine-grained token: GitHub → Settings → Developer settings → Fine-grained tokens → Generate. Resource owner `Meridian-tycoon`, only repo `Meridian-previews`, permission **Contents: Read and write**.
4. In `Meridian-tycoon/Meridian`: Settings → Secrets and variables → Actions → New repository secret, name `PREVIEW_TOKEN`, paste the token.

Until the secret exists the workflow skips itself and passes. Sign-in works on the preview because it is on the same `meridian-tycoon.github.io` domain the game already uses.
