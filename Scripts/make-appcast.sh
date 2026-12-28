#!/bin/zsh
# The update feed for the disk image Scripts/make-dmg.sh has just made.
#
#   Scripts/make-appcast.sh 2.1.0
#
# Reads dist/Words-<version>.dmg and dist/RELEASE-NOTES-<version>.md, writes
# dist/appcast.xml. The image and the feed both go on the release page: without
# the feed, nobody's Words finds out about the release.
set -e
cd "$(dirname "$0")/.."
[[ -n $1 ]] || { echo "usage: Scripts/make-appcast.sh VERSION" >&2; exit 64; }
Packages/AppUpdates/Scripts/make-appcast.sh "dist/Words-$1.dmg" "dist/RELEASE-NOTES-$1.md" Ta2-me2/Words
