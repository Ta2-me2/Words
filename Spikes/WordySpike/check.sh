#!/bin/zsh
# Plays every change of Wordy's state frame by frame and fails on a jerk.
set -e
cd "$(dirname "$0")"
./preview.sh --check-transitions
