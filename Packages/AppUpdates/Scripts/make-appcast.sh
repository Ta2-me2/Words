#!/bin/zsh
# Writes the feed that tells installed copies about a new version.
#
#   make-appcast.sh APP.dmg NOTES.md OWNER/REPO
#
# The result is appcast.xml beside the disk image. Both go on the release page,
# and the tag of the release has to be the version exactly: 2.1.0, not v2.1.0.
#
# The feed and the image are signed with the private key in this Mac's Keychain
# (Sparkle's generate_keys made it). SPARKLE_KEY_FILE names a key file to use
# instead, for a rehearsal with a throwaway key.
#
# REPLACE_IMAGE=1 signs the published version again, for a new image around the
# same app: the window it opens in, say. A changed app needs a new version, since
# nobody who has this one would be offered it.
set -euo pipefail

[[ $# -eq 3 ]] || { sed -n '2,16p' "$0"; exit 64 }
DMG=${1:A}; NOTES=${2:A}; REPO=$3
HERE=${0:A:h}
fail() { print -u2 "make-appcast: $1"; exit 1 }
[[ -f $DMG ]] || fail "no such image: $DMG"
[[ -f $NOTES ]] || fail "no release notes: $NOTES"

# Sparkle's tools come with the package; whichever build fetched it will do.
BIN=${SPARKLE_BIN:-}
for folder in "$HERE"/../.build "$HERE"/../../../build/SourcePackages; do
  [[ -z $BIN && -x $folder/artifacts/sparkle/Sparkle/bin/generate_appcast ]] && BIN=$folder/artifacts/sparkle/Sparkle/bin
done
[[ -n $BIN ]] || fail "Sparkle's tools are not here yet; run: swift package --package-path '${HERE:h}' resolve"

WORK=$(mktemp -d)
MOUNT=$WORK/mount
trap 'hdiutil detach -quiet "$MOUNT" 2>/dev/null || true; rm -rf "$WORK"' EXIT

# What is really in the image, rather than what its name says.
mkdir "$MOUNT"
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$MOUNT" "$DMG"
APP=$(print -l "$MOUNT"/*.app(N) | head -1)
[[ -d $APP ]] || fail "no app in the image"
read_key() { /usr/libexec/PlistBuddy -c "Print :$1" "$APP/Contents/Info.plist" 2>/dev/null || true }
VERSION=$(read_key CFBundleShortVersionString)
BUILD=$(read_key CFBundleVersion)
KEY=$(read_key SUPublicEDKey)
[[ -n $KEY ]] || fail "the app has no SUPublicEDKey: it could never be updated"
codesign --verify --deep --strict "$APP" || fail "the app's signature is broken"
hdiutil detach -quiet "$MOUNT"

SIGN=()
if [[ -n ${SPARKLE_KEY_FILE:-} ]]; then
  SIGN=(--ed-key-file "$SPARKLE_KEY_FILE")
else
  # Signed with another key, the update would be refused by every copy.
  [[ $("$BIN/generate_keys" -p) == "$KEY" ]] || fail "SUPublicEDKey is not the pair of the key in this Keychain"
fi

# A build number that did not grow is an update nobody is offered.
FEED=$(curl -sfL --max-time 20 "https://github.com/$REPO/releases/latest/download/appcast.xml" || true)
published() { print -r -- "$FEED" | sed -n "s:.*<sparkle\:$1>\(.*\)</sparkle\:$1>.*:\1:p" | head -1 }
LIVE=$(published version)
if [[ -n ${REPLACE_IMAGE:-} ]]; then
  [[ $BUILD == "$LIVE" && $VERSION == "$(published shortVersionString)" ]] \
    || fail "REPLACE_IMAGE is for the published version only: $(published shortVersionString), build $LIVE"
elif [[ -n $LIVE ]]; then
  newest=$(print -l "$LIVE" "$BUILD" | sort -V | tail -1)
  [[ $BUILD != "$LIVE" && $newest == "$BUILD" ]] || fail "CFBundleVersion is $BUILD and the published one is $LIVE; raise it"
fi

# The notes as the update window shows them: how to install by hand is for the
# release page, not for somebody whose app is about to do it. Neither is HTML:
# a banner or a download button.
mkdir "$WORK/feed"
cp "$DMG" "$WORK/feed/"
awk '/^## (Install|Updating|Requirements)/ { exit } /^ *</ { next } NF { started = 1 } started { print }' "$NOTES" > "$WORK/feed/${DMG:t:r}.md"
[[ -s $WORK/feed/${DMG:t:r}.md ]] || fail "nothing is left of the notes before their Install section"

"$BIN/generate_appcast" "${SIGN[@]}" --embed-release-notes --maximum-deltas 0 \
  --download-url-prefix "https://github.com/$REPO/releases/download/$VERSION/" \
  --link "https://github.com/$REPO/releases/tag/$VERSION" \
  -o "$WORK/appcast.xml" "$WORK/feed"

grep -q "sparkle:edSignature=" "$WORK/appcast.xml" || fail "the update was not signed"
"$BIN/sign_update" "${SIGN[@]}" --verify "$WORK/appcast.xml" || fail "the feed was not signed"
cp "$WORK/appcast.xml" "${DMG:h}/appcast.xml"

print "${DMG:h}/appcast.xml — version $VERSION, build $BUILD"
print "Release tag: $VERSION. Attach both: ${DMG:t} and appcast.xml"
