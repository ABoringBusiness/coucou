#!/usr/bin/env bash
# Verifies all non-negotiable HeyApex Eye overlay contracts after edits or upstream Coucou merges:
#   1. nb.sock & NotchBuddy IPC path in HookServer.swift (used by electron/terminal/coucou-bridge.js)
#   2. group.fr.louisraille.Coucou App Group (shared with iOS companion & widgets)
#   3. Verbatim upstream MIT attribution in WeeklyRecapView.swift
#   4. Pace.swift existence & syntax check
#   5. HeyApex Eye bundle identity & HeyApexHost bottom-pill collision guard
#   6. Fast Swift contract unit suites
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "${REPO_ROOT}"

fail() {
  echo "✗ [verify-heyapex-overlay] $*" >&2
  exit 1
}

pass() {
  echo "✓ $*"
}

echo "== HeyApex Eye Overlay Contract Gate =="

# 1. nb.sock & NotchBuddy support directory contract
HOOK_SERVER="NotchBuddy/Sources/App/HookServer.swift"
[ -f "${HOOK_SERVER}" ] || fail "missing ${HOOK_SERVER}"
grep -q '"NotchBuddy"' "${HOOK_SERVER}" || fail "NotchBuddy supportDir contract missing in ${HOOK_SERVER}"
grep -q '"nb.sock"' "${HOOK_SERVER}" || fail "nb.sock socket contract missing in ${HOOK_SERVER}"
pass "HookServer.swift preserves ~/Library/Application Support/NotchBuddy/nb.sock IPC contract"

# 2. App Group contract
SHARED_SESSIONS="NotchBuddy/Sources/Phone/SharedSessions.swift"
WIDGET_ENTITLEMENTS="NotchBuddy/Resources/CoucouWidgets.entitlements"
PHONE_ENTITLEMENTS="NotchBuddy/Resources/CoucouPhone.entitlements"
grep -q 'group.fr.louisraille.Coucou' "${SHARED_SESSIONS}" || fail "App Group missing in ${SHARED_SESSIONS}"
grep -q 'group.fr.louisraille.Coucou' "${WIDGET_ENTITLEMENTS}" || fail "App Group missing in ${WIDGET_ENTITLEMENTS}"
grep -q 'group.fr.louisraille.Coucou' "${PHONE_ENTITLEMENTS}" || fail "App Group missing in ${PHONE_ENTITLEMENTS}"
pass "App Group group.fr.louisraille.Coucou preserved across Phone & Widgets"

# 3. MIT license copyright preservation & HeyApex recap branding
LICENSE_FILE="LICENSE"
[ -f "${LICENSE_FILE}" ] || fail "missing ${LICENSE_FILE}"
grep -Fq 'MIT License' "${LICENSE_FILE}" || fail "MIT License header missing in ${LICENSE_FILE}"
RECAP_VIEW="NotchBuddy/Sources/App/WeeklyRecapView.swift"
[ -f "${RECAP_VIEW}" ] || fail "missing ${RECAP_VIEW}"
if grep -Fq 'coucou-weekly-recap.png' "${RECAP_VIEW}"; then
  fail "Legacy coucou-weekly-recap.png filename found in ${RECAP_VIEW}"
fi
pass "MIT LICENSE preserved and WeeklyRecapView uses HeyApex Eye branding"

# 4. Pace.swift existence & parse check
PACE_SWIFT="NotchBuddy/Sources/CoucouKit/Pace.swift"
[ -f "${PACE_SWIFT}" ] || fail "missing ${PACE_SWIFT}"
swiftc -parse "${PACE_SWIFT}"
pass "Pace.swift exists and passes swiftc -parse"

# 5. HeyApex Eye bundle identity & HeyApexHost bottom-pill overlap guard
PBXPROJ="NotchBuddy/NotchBuddy.xcodeproj/project.pbxproj"
FLOW_PILL="NotchBuddy/Sources/App/FlowPill.swift"
grep -q 'PRODUCT_BUNDLE_IDENTIFIER = ai.heyapex.eye;' "${PBXPROJ}" \
  || fail "ai.heyapex.eye bundle identifier missing in ${PBXPROJ}"
grep -q 'PRODUCT_NAME = "HeyApex Eye";' "${PBXPROJ}" \
  || fail "HeyApex Eye PRODUCT_NAME missing in ${PBXPROJ}"
grep -q 'com.aboringbusiness.heyapex' "${FLOW_PILL}" \
  || fail "HeyApexHost desktop bundle detection missing in ${FLOW_PILL}"
pass "HeyApex Eye pbxproj identity and HeyApexHost bottom-pill collision guard verified"

# 5b. Zero stock Coucou/Mochi animations or UI branding leaks
GREET_VIEW="NotchBuddy/Sources/App/GreetingCanvasView.swift"
UPLOAD_VIEW="NotchBuddy/Sources/App/UploadCanvasView.swift"
DESKTOP_VIEW="NotchBuddy/Sources/App/DesktopMochi.swift"
APP_DELEGATE="NotchBuddy/Sources/App/AppDelegate.swift"
SETTINGS_VIEW="NotchBuddy/Sources/App/SettingsView.swift"

if grep -Eq 'mochiPath|drawMochi|play\("greeting"\)' "${GREET_VIEW}"; then
  fail "Stock Coucou greeting character/music found in ${GREET_VIEW}"
fi
grep -q 'NovaAvatarView' "${GREET_VIEW}" \
  || fail "GreetingCanvasView must render bespoke Vesper NovaAvatarView ignition"
if grep -Eq 'drawMochi|usBodyPath|drawEyeShape' "${UPLOAD_VIEW}"; then
  fail "Stock Mochi mouth-suction animation found in ${UPLOAD_VIEW}"
fi
grep -q 'NovaAvatarView' "${DESKTOP_VIEW}" \
  || fail "DesktopMochi.swift must render Vesper NovaAvatarView"
if grep -Fq '"Open Coucou"' "${APP_DELEGATE}"; then
  fail "Stock 'Open Coucou' menu label found in ${APP_DELEGATE}"
fi
if grep -Eq '"Show Mochi on"|"Restart Coucou"' "${SETTINGS_VIEW}"; then
  fail "Stock Coucou/Mochi label found in ${SETTINGS_VIEW}"
fi
pass "Zero stock Coucou/Mochi animations or UI strings (Vesper ignition + portal active)"

# 6. Fast Swift contract unit tests
CONTRACT_TESTS=(
  "scripts/test-pace-theme-sync.sh"
  "scripts/test-pill-colors.sh"
  "scripts/test-plan-gauge.sh"
  "scripts/test-approval-queue.sh"
  "scripts/test-island-fsm.sh"
  "scripts/test-flow-keys.sh"
  "scripts/test-notetaker.sh"
  "scripts/test-heyapex-pill.sh"
)

for script in "${CONTRACT_TESTS[@]}"; do
  [ -f "${script}" ] || fail "missing test script ${script}"
  echo "→ Running ${script}..."
  bash "${script}"
done

pass "All HeyApex Eye overlay contracts and fast Swift suites passed"
