#!/bin/zsh
# Wordy preview (stage 8b spike): the body picture with eyes and motion drawn by code.
#   ./preview.sh                  opens the window
#   ./preview.sh --snapshot DIR   writes contact sheets instead
set -e
cd "$(dirname "$0")"
mkdir -p build
if [[ ! -x build/wordy-preview || WordyPreview.swift -nt build/wordy-preview ]]; then
  xcrun swiftc -swift-version 6 -parse-as-library -O WordyPreview.swift -o build/wordy-preview
fi
build/wordy-preview --body ../../docs/wordy/wordy-body.png "$@"
