#!/bin/zsh
# Writes the permission file that lets a browser start words-bridge — by hand,
# for a browser Settings → General → Connect Browser does not know (Chromium
# under Playwright, say). words-bridge itself is built with the app.
#
#   Scripts/install-bridge.sh [--app PATH] [--hosts-dir DIR]...
#
# --app        the Words.app whose bridge to point at; default is the Debug
#              build from the xcodebuild line in CLAUDE.md.
# --hosts-dir  a NativeMessagingHosts folder; repeatable. Default is Chrome's.
set -e
cd "$(dirname "$0")/.."
APP="$PWD/build/Build/Products/Debug/Words.app"
HOSTS=()
while (( $# )); do
  case $1 in
    --app) APP=${2:?--app needs a path}; shift 2 ;;
    --hosts-dir) HOSTS+=(${2:?--hosts-dir needs a path}); shift 2 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done
(( ${#HOSTS} )) || HOSTS=("$HOME/Library/Application Support/Google/Chrome/NativeMessagingHosts")
BRIDGE="${APP:A}/Contents/MacOS/words-bridge"
[[ -x $BRIDGE ]] || { echo "no bridge at $BRIDGE — build the app first (xcodebuild line in CLAUDE.md)" >&2; exit 1; }

for DIR in "${HOSTS[@]}"; do
  mkdir -p "$DIR"
  cat > "$DIR/com.words.bridge.json" <<JSON
{
  "allowed_origins" : [
    "chrome-extension://lmnfdianmjjpnibeccgjmfamhmhgeedj/"
  ],
  "description" : "Words ↔ Words EX",
  "name" : "com.words.bridge",
  "path" : "$BRIDGE",
  "type" : "stdio"
}
JSON
  echo "permission file: $DIR/com.words.bridge.json"
done
