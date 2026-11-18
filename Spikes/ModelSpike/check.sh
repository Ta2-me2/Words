#!/bin/zsh
# Compiles SpikeCore on its own — with the app's Model, Scheduling and
# FoundationTool it links to — and runs the checks: no MLX, no models, no window.
set -e
cd "$(dirname "$0")"
BUILD=$(mktemp -d "${TMPDIR:-/tmp}/spikechecks.XXXXXX")
trap 'rm -rf "$BUILD"' EXIT
swiftc -swift-version 6 -default-isolation MainActor \
  Sources/SpikeCore/*.swift \
  Sources/SpikeCore/App/Model/*.swift Sources/SpikeCore/App/Scheduling/*.swift Sources/SpikeCore/App/TranscriptHistory.swift \
  checks/main.swift -o "$BUILD/spikechecks"
"$BUILD/spikechecks"
