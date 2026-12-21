#!/usr/bin/env bash
# Run the orbynx-mac test suite.
#
# Usage:
#   scripts/test.sh                        # run all tests
#   scripts/test.sh KeychainStoreTests     # run one test suite
#   scripts/test.sh -v                     # full xcodebuild output
set -euo pipefail

cd "$(dirname "$0")/.."

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

verbose=false
args=()
for arg in "$@"; do
  case "$arg" in
    -v|--verbose) verbose=true ;;
    *) args+=("-only-testing:orbynx-macTests/$arg") ;;
  esac
done

cmd=(xcodebuild test -scheme orbynx-mac -destination 'platform=macOS' -allowProvisioningUpdates ${args[@]+"${args[@]}"})

if $verbose; then
  "${cmd[@]}"
else
  # Show only build errors, test output ([orbynx-test] lines) and results.
  set +e
  "${cmd[@]}" 2>&1 | grep -E '\.swift:[0-9]+:[0-9]+: error:|^xcodebuild: error:|\[orbynx-test\]|✔|✘|\*\* TEST'
  status=${PIPESTATUS[0]}
  exit "$status"
fi
