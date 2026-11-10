#!/bin/zsh
# Compiles SpikeCore on its own and runs the checks: no MLX, no models, no window.
set -e
cd "$(dirname "$0")"
BUILD=$(mktemp -d "${TMPDIR:-/tmp}/spikechecks.XXXXXX")
trap 'rm -rf "$BUILD"' EXIT
swiftc -swift-version 6 Sources/SpikeCore/*.swift checks/main.swift -o "$BUILD/spikechecks"
"$BUILD/spikechecks"
