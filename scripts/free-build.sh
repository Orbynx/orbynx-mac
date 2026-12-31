#!/usr/bin/env bash
# Build Orbynx for other Macs without a paid Apple account, as a DMG.
#
# Usage:
#   scripts/free-build.sh      # writes build/Orbynx-<version>-free.dmg
#   scripts/free-build.sh -v   # full xcodebuild output
#
# The app is signed "ad hoc", without any account, so there is nothing personal in
# its signature and it doesn't expire. Apple has not checked it: whoever downloads
# it has to allow it once, under System Settings > Privacy & Security > Open Anyway.
# It keeps its key in the login keychain (KeychainStore), because the better one
# needs an account. It has an id of its own, so it shares nothing with your own build.
set -euo pipefail

cd "$(dirname "$0")/.."

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

verbose=false
for arg in "$@"; do
  case "$arg" in
    -v|--verbose) verbose=true ;;
    -h|--help) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "error: unknown option '$arg' (see --help)" >&2; exit 2 ;;
  esac
done

fail() { echo "error: $1" >&2; exit 1; }

derived="build/free"
xcode=(xcodebuild -scheme orbynx-mac -configuration Release -destination 'generic/platform=macOS'
  -derivedDataPath "$derived" -xcconfig Free.xcconfig build)

echo "Building…"
if $verbose; then
  "${xcode[@]}"
else
  output=$("${xcode[@]}" 2>&1) || {
    grep -E 'error:|\*\* BUILD' <<< "$output" >&2 || tail -20 <<< "$output" >&2
    exit 1
  }
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
app="$work/dmg/Orbynx.app"
mkdir "$work/dmg"
ditto "$derived/Build/Products/Release/orbynx-mac.app" "$app"

# What must hold before anybody gets it.
codesign --verify --deep --strict "$app" || fail "the signature is broken"
for code in "$app" "$app/Contents/PlugIns/ShareExtension.appex"; do
  signature=$(codesign -dvv "$code" 2>&1)
  grep -q '^Signature=adhoc$' <<< "$signature" || fail "$code is not signed ad hoc"
  grep -q 'flags=.*runtime' <<< "$signature" || fail "$code has no hardened runtime"
  entitlements=$(codesign -d --entitlements - --xml "$code" 2>/dev/null)
  grep -q 'com.apple.security.app-sandbox' <<< "$entitlements" || fail "$code is not sandboxed"
  if grep -q 'keychain-access-groups\|get-task-allow\|application-identifier' <<< "$entitlements"; then
    fail "$code has an entitlement that needs an account, or is for debugging"
  fi
done
[[ -z "$(find "$app" -name '*.provisionprofile')" ]] || fail "the app has a provisioning profile"

version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
dmg="build/Orbynx-$version-free.dmg"
ln -s /Applications "$work/dmg/Applications"
hdiutil create -quiet -ov -format UDZO -volname Orbynx -srcfolder "$work/dmg" "$dmg"

echo "Made $dmg"
shasum -a 256 "$dmg"
