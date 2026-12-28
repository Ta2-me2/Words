#!/bin/zsh
# Writes Scripts/dmg/DS_Store: how the window of the disk image looks. Only needed
# after a change to window.applescript or background.tiff; make-dmg.sh copies the
# saved file, so that a release does not depend on Finder opening windows.
#
#   Scripts/dmg/layout.sh
#
# macOS asks once whether the terminal may control Finder.
set -e
cd "$(dirname "$0")"

# The volume has the name make-dmg.sh gives it: the picture is found through it.
VOLUME="Words"
[[ ! -e "/Volumes/$VOLUME" ]] || { echo "Eject the disk \"$VOLUME\" first."; exit 1; }

# The path of this image stays in the file, and the file is public: hence a plain one.
IMAGE="/private/tmp/words-layout.dmg"
STAGE=$(mktemp -d)
trap 'diskutil quiet eject "/Volumes/$VOLUME" 2>/dev/null || true; rm -rf "$STAGE" "$IMAGE"' EXIT

# Finder remembers places by name, so an empty folder stands in for the app.
mkdir -p "$STAGE/Words.app" "$STAGE/.background"
ln -s /Applications "$STAGE/Applications"
cp background.tiff "$STAGE/.background/"

hdiutil create -volname "$VOLUME" -srcfolder "$STAGE" -ov -format UDRW -quiet "$IMAGE"
hdiutil attach -quiet -noautoopen "$IMAGE"
osascript window.applescript "$VOLUME"
sync
sleep 1
cp "/Volumes/$VOLUME/.DS_Store" DS_Store
echo "Scripts/dmg/DS_Store"
