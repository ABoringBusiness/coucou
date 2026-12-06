#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/coucou-heyapex-pill.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
swiftc -parse-as-library NotchBuddy/Sources/App/ApexSttClient.swift \
    NotchBuddy/Sources/App/FlowText.swift \
    tests/HeyApexPillTests.swift -o "$TEST_DIR/heyapex-pill-tests"
"$TEST_DIR/heyapex-pill-tests"
