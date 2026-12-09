#!/bin/bash
# Universa one-click installer for Mac (and Linux). Installs to ~/Universa, needs no admin password.
set -euo pipefail
REF="${UNIVERSA_REF:-main}"
DEST="${UNIVERSA_DIR:-$HOME/Universa}"
REPO="https://codeload.github.com/Meridian-tycoon/Meridian/tar.gz/$REF"
echo "◎ Installing Universa into $DEST"
mkdir -p "$DEST"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

# 1. Node.js 18+ (uses yours if you have it, else a private copy inside ~/Universa/node)
NODE="$(command -v node || true)"
if [ -n "$NODE" ] && [ "$("$NODE" -p 'process.versions.node.split(".")[0]')" -ge 18 ]; then
  echo "✓ Using Node $("$NODE" -v)"
elif [ -x "$DEST/node/bin/node" ]; then
  NODE="$DEST/node/bin/node"; echo "✓ Using Universa's Node"
else
  case "$(uname -s)-$(uname -m)" in
    Darwin-arm64) P=darwin-arm64;; Darwin-x86_64) P=darwin-x64;;
    Linux-x86_64) P=linux-x64;; Linux-aarch64) P=linux-arm64;; *) echo "Unsupported computer: $(uname -sm)"; exit 1;;
  esac
  BASE="https://nodejs.org/dist/latest-v22.x"
  F="$(curl -fsSL "$BASE/SHASUMS256.txt" | awk -v p="$P.tar.gz" '$2 ~ p"$" {print $2; exit}')"
  SUM="$(curl -fsSL "$BASE/SHASUMS256.txt" | awk -v f="$F" '$2==f {print $1}')"
  echo "↓ Downloading $F"
  curl -fL --progress-bar "$BASE/$F" -o "$TMP/node.tgz"
  GOT="$( (shasum -a 256 "$TMP/node.tgz" 2>/dev/null || sha256sum "$TMP/node.tgz") | awk '{print $1}')"
  [ "$GOT" = "$SUM" ] || { echo "Node download failed its checksum"; exit 1; }
  rm -rf "$DEST/node"; mkdir -p "$DEST/node"
  tar -xzf "$TMP/node.tgz" -C "$DEST/node" --strip-components=1
  NODE="$DEST/node/bin/node"; echo "✓ Node $("$NODE" -v) installed"
fi

# 2. Universa itself (your own games in games/ are kept)
echo "↓ Downloading Universa ($REF)"
curl -fsSL "$REPO" -o "$TMP/src.tgz"
mkdir -p "$TMP/src"; tar -xzf "$TMP/src.tgz" -C "$TMP/src" --strip-components=1
[ -f "$TMP/src/universa/bin/universa.js" ] || { echo "Universa isn't on branch $REF yet"; exit 1; }
mkdir -p "$DEST/app"
for d in bin src template install test package.json README.md; do rm -rf "$DEST/app/$d"; cp -R "$TMP/src/universa/$d" "$DEST/app/" 2>/dev/null || true; done
mkdir -p "$DEST/app/games"; cp -Rn "$TMP/src/universa/games/." "$DEST/app/games/" 2>/dev/null || true
for g in "$TMP/src/universa/games/"*/; do n="$(basename "$g")"; cp -f "$g/game.json" "$DEST/app/games/$n/game.json"; done

# 3. Launchers: "universa" command and a Universa icon on the Desktop
cat > "$DEST/universa" <<L
#!/bin/bash
exec "$NODE" "$DEST/app/bin/universa.js" "\$@"
L
chmod +x "$DEST/universa"
L="$HOME/Desktop/Universa.command"
[ "$(uname -s)" = "Linux" ] && L="$HOME/Desktop/universa.sh"
mkdir -p "$(dirname "$L")"
printf '#!/bin/bash\nexec "%s" app\n' "$DEST/universa" > "$L"; chmod +x "$L"
echo "✓ Installed. Double-click Universa on your Desktop to open it."
[ -z "${UNIVERSA_NO_START:-}" ] && exec "$DEST/universa" app || true
