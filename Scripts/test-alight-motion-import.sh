#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "xcodegen is required to generate FlowEditor.xcodeproj." >&2
  exit 2
fi
if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "xcodebuild is required to run the iOS Simulator test suite." >&2
  exit 2
fi

xcodegen generate
DESTINATION="${DESTINATION:-platform=iOS Simulator,name=iPhone 16}"
xcodebuild test \
  -project FlowEditor.xcodeproj \
  -scheme FlowEditor \
  -destination "$DESTINATION" \
  -only-testing:FlowEditorTests/AlightMotionXMLImporterTests \
  CODE_SIGNING_ALLOWED=NO
