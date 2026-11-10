#!/bin/zsh
# Cuts Wordy's eyeless body out of docs/wordy/master_without_eyes.png into
# docs/wordy/wordy-body.png and prints where the eyes are on master.png.
set -e
cd "$(dirname "$0")"
mkdir -p build
xcrun swiftc -swift-version 6 -parse-as-library -O MakeBody.swift -o build/make-body
build/make-body ../../docs/wordy
