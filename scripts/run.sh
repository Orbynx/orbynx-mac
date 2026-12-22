#!/usr/bin/env bash
# Build and run the orbynx-mac app (Debug).
#
# Usage:
#   scripts/run.sh             # build, launch, and follow the app's log (Ctrl-C stops the log, not the app)
#   scripts/run.sh --no-log    # build and launch only
#   scripts/run.sh --no-build  # launch the last build
#   scripts/run.sh -v          # full xcodebuild output
#
# A copy started earlier from the same build is quit first, also one that Xcode
# is running. Copies built elsewhere are left alone.
set -euo pipefail

cd "$(dirname "$0")/.."

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

build=true
follow_log=true
verbose=false
for arg in "$@"; do
  case "$arg" in
    --no-build) build=false ;;
    --no-log) follow_log=false ;;
    -v|--verbose) verbose=true ;;
    -h|--help) sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "error: unknown option '$arg' (see --help)" >&2; exit 2 ;;
  esac
done

xcode=(xcodebuild -scheme orbynx-mac -configuration Debug -destination 'platform=macOS')

if $build; then
  echo "Building…"
  if $verbose; then
    "${xcode[@]}" -allowProvisioningUpdates build
  else
    output=$("${xcode[@]}" -allowProvisioningUpdates build 2>&1) || {
      grep -E 'error:|\*\* BUILD' <<< "$output" >&2 || tail -20 <<< "$output" >&2
      exit 1
    }
  fi
fi

# Ask Xcode where the product is, so an old DerivedData copy is never run.
settings=$("${xcode[@]}" -showBuildSettings 2>/dev/null)
products=$(awk -F ' = ' '$1 ~ /^ *BUILT_PRODUCTS_DIR$/ { print $2; exit }' <<< "$settings")
app="$products/orbynx-mac.app"
binary="$app/Contents/MacOS/orbynx-mac"
if [[ -z "$products" || ! -x "$binary" ]]; then
  echo "error: no build found; run without --no-build" >&2
  exit 1
fi

# PIDs of the copies running from this build (exact path match).
running_pids() {
  ps -axo pid=,comm= | awk -v bin="$binary" '{ pid = $1; sub(/^ *[0-9]+ /, ""); if ($0 == bin) print pid }'
}

old=$(running_pids)
if [[ -n "$old" ]]; then
  echo "Quitting the running copy…"
  for pid in $old; do
    # Xcode's debugger catches signals and pauses the app instead of letting it
    # quit. Its helper, the app's parent, must end too, as with Stop in Xcode.
    parent=$(ps -o ppid= -p "$pid" | tr -d ' ' || true)
    if [[ -n "$parent" && "$(ps -o comm= -p "$parent" || true)" == */debugserver ]]; then
      kill -KILL "$pid" "$parent" 2>/dev/null || true
    else
      kill "$pid" 2>/dev/null || true
    fi
  done
  for _ in {1..50}; do
    [[ -z "$(running_pids)" ]] && break
    sleep 0.1
  done
  if [[ -n "$(running_pids)" ]]; then
    echo "error: the running copy did not quit" >&2
    exit 1
  fi
fi

# -n: start this build even if a copy built elsewhere is running.
open -n "$app"
echo "Launched $app"

if $follow_log; then
  echo "Following the log (Ctrl-C to stop)…"
  exec /usr/bin/log stream --style compact --predicate 'subsystem == "com.orbynx"'
fi
