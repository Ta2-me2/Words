#!/bin/zsh
# Puts the browser bridge into a built Words.app and tells browsers where it is.
#
#   Scripts/install-bridge.sh [--app PATH] [--hosts-dir DIR]...
#
# --app        the Words.app to put words-bridge into; default is the Debug
#              build from the xcodebuild line in CLAUDE.md.
# --hosts-dir  a NativeMessagingHosts folder to write com.words.bridge.json
#              into; repeatable. Default is Chrome's. Dia keeps hers somewhere
#              this script does not know yet — pass it here once found.
#
# 1. Builds words-bridge (Bridge/main.swift and the Foundation-only code it
#    shares with the app) into Words.app/Contents/MacOS/.
# 2. Signs the whole app again, ad hoc: adding a file to a signed bundle
#    breaks its seal, and an app with a broken seal does not open.
# 3. Writes the permission file. `path` is where this copy's bridge is, so run
#    it again after moving the app.
set -e
cd "$(dirname "$0")/.."
ROOT=$PWD

APP="$ROOT/build/Build/Products/Debug/Words.app"
HOSTS=()
while (( $# )); do
  case $1 in
    --app) APP=${2:?--app needs a path}; shift 2 ;;
    --hosts-dir) HOSTS+=(${2:?--hosts-dir needs a path}); shift 2 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done
(( ${#HOSTS} )) || HOSTS=("$HOME/Library/Application Support/Google/Chrome/NativeMessagingHosts")

[[ -d $APP/Contents/MacOS ]] || { echo "no app at $APP — build it first (xcodebuild line in CLAUDE.md)" >&2; exit 1; }
APP=${APP:A}
BRIDGE="$APP/Contents/MacOS/words-bridge"

swiftc -swift-version 6 -default-isolation MainActor -O -target arm64-apple-macos26.0 \
  "$ROOT/Bridge/main.swift" \
  "$ROOT"/Words/Bridge/*.swift \
  "$ROOT/Words/Exchange/ZipArchive.swift" \
  "$ROOT/Words/Persistence/LibraryLocation.swift" \
  -o "$BRIDGE"

codesign --force --sign - --deep "$APP" 2>&1 | grep -v "replacing existing signature" || true
codesign --verify --deep --strict "$APP"

for DIR in "${HOSTS[@]}"; do
  mkdir -p "$DIR"
  cat > "$DIR/com.words.bridge.json" <<JSON
{
  "name": "com.words.bridge",
  "description": "Words ↔ Words EX",
  "path": "$BRIDGE",
  "type": "stdio",
  "allowed_origins": ["chrome-extension://lmnfdianmjjpnibeccgjmfamhmhgeedj/"]
}
JSON
  echo "permission file: $DIR/com.words.bridge.json"
done
echo "bridge: $BRIDGE"
