#!/usr/bin/env bash
# Run the orbynx-mac test suite.
#
# Usage:
#   scripts/test.sh                              # run all tests
#   scripts/test.sh Security                     # run a module (folder under orbynx-macTests)
#   scripts/test.sh Pairing                      # module by folder name (searched recursively)
#   scripts/test.sh Features/Pairing             # module by path
#   scripts/test.sh Features                     # parent folder → all modules inside it
#   scripts/test.sh KeychainStoreTests           # one test suite (type name)
#   scripts/test.sh KeychainStoreTests/someTest  # one test
#   scripts/test.sh Security PairingStateTests   # mix modules and suites
#   scripts/test.sh --list                       # list modules and their suites
#   scripts/test.sh -v ...                       # full xcodebuild output
set -euo pipefail

cd "$(dirname "$0")/.."

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

TEST_ROOT="orbynx-macTests"
TEST_TARGET="orbynx-macTests"

# Print test suite type names declared in the given folder (recursively).
# A suite is any top-level struct/class whose name ends in "Tests".
suites_in_dir() {
  grep -rhoE '^(@[A-Za-z]+[^ ]* )*((final|nonisolated|public|internal) )*(struct|class) [A-Za-z0-9_]+Tests\b' \
    --include='*.swift' "$1" \
    | sed -E 's/.*(struct|class) //' | sort -u || true
}

# Resolve a module name to folder(s): exact path first, then folder name anywhere.
module_dirs() {
  local name="${1%/}"
  if [[ -d "$TEST_ROOT/$name" ]]; then
    echo "$TEST_ROOT/$name"
  else
    find "$TEST_ROOT" -type d -name "$name" 2>/dev/null || true
  fi
}

list_modules() {
  find "$TEST_ROOT" -type d | sort | while read -r dir; do
    local suites
    suites=$(suites_in_dir "$dir" | tr '\n' ' ')
    [[ -z "$suites" || "$dir" == "$TEST_ROOT" ]] && continue
    echo "${dir#"$TEST_ROOT"/}: $suites"
  done
  return 0
}

verbose=false
args=()
for arg in "$@"; do
  case "$arg" in
    -v|--verbose) verbose=true ;;
    -l|--list) list_modules; exit 0 ;;
    -h|--help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *)
      dirs=$(module_dirs "$arg")
      if [[ -n "$dirs" ]]; then
        suites=$(while read -r d; do suites_in_dir "$d"; done <<< "$dirs" | sort -u)
        if [[ -z "$suites" ]]; then
          echo "error: module '$arg' contains no test suites" >&2
          exit 1
        fi
        echo "Module '$arg' → $(echo $suites)"
        for s in $suites; do args+=("-only-testing:$TEST_TARGET/$s"); done
      else
        # Swift Testing identifies functions as `name()`; add it if omitted.
        if [[ "$arg" == */* && "$arg" != *"("* ]]; then arg="$arg()"; fi
        args+=("-only-testing:$TEST_TARGET/$arg")
      fi
      ;;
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
