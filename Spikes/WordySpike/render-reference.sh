#!/bin/zsh
# Renders the intro companion from the app's sources into docs/wordy:
# the Kling reference frames and the 20–300 pt readability sheets.
set -e
cd "$(dirname "$0")"
mkdir -p build ../../docs/wordy
xcrun swiftc -swift-version 6 -parse-as-library -O \
  RenderReference.swift \
  ../../Words/Features/Intro/Companion/CompanionBody.swift \
  ../../Words/Features/Intro/Companion/CompanionMood.swift \
  ../../Words/Features/Intro/Companion/CompanionView.swift \
  -o build/render-reference
build/render-reference ../../docs/wordy
