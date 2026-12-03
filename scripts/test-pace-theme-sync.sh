#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/coucou-pace-theme.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
swiftc NotchBuddy/Sources/CoucouKit/ColorHex.swift \
    NotchBuddy/Sources/CoucouKit/Pace.swift \
    tests/PaceThemeSyncTests.swift -o "$TEST_DIR/pace-theme-tests"
"$TEST_DIR/pace-theme-tests"
