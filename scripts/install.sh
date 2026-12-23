#!/usr/bin/env bash
# Build Orbynx (Debug) and install it on your phone, over wireless debugging,
# and on this Mac. Then open it on both.
#
# Usage:
#   scripts/install.sh --pair          # the first time: pair with the phone, then install
#   scripts/install.sh                 # find the phone on the Wi-Fi network and install
#   scripts/install.sh 192.168.1.5:37123   # if it isn't found: the address that the phone shows
#   scripts/install.sh --android       # only the phone
#   scripts/install.sh --mac           # only this Mac
#
# On the phone, turn on Settings > Developer options > Wireless debugging. Both
# devices must be on the same Wi-Fi network. Phones connected by cable and
# emulators are left alone. To use one anyway (`adb devices` lists them):
#   ANDROID_SERIAL=<serial> scripts/install.sh
#
# The phone goes first: a new Mac app can need messages that an old phone app
# refuses. If it fails, the Mac app is left as it is. Pairings and settings are
# kept on both.
set -euo pipefail

cd "$(dirname "$0")/.."

project=../orbynx-android
package=com.orbynx.orbynx_android
adb="${ANDROID_HOME:-$HOME/Library/Android/sdk}/platform-tools/adb"

android=true
mac=true
pair=false
address=""
for arg in "$@"; do
  case "$arg" in
    --android) mac=false ;;
    --mac) android=false ;;
    --pair) pair=true ;;
    -h|--help) sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *:*) address="$arg" ;;
    *) echo "error: unknown option '$arg' (see --help)" >&2; exit 2 ;;
  esac
done

fail() { echo "error: $1" >&2; exit 1; }

# The addresses of phones that announce this mDNS service.
announced() {
  "$adb" mdns services 2>/dev/null | awk -v type="$1" '{ for (i = 1; i < NF; i++) if (index($i, type) == 1) print $(i + 1) }' || true
}

# The serials of phones connected over Wi-Fi, one line each. The same phone can
# be listed under its address and under its mDNS name. Only the first counts.
wireless_phones() {
  local serial state id seen=" "
  while IFS=$'\t' read -r serial state; do
    [[ "$state" == device ]] || continue
    [[ "$serial" == *._adb-tls-connect._tcp* || "$serial" == *:* ]] || continue
    id=$("$adb" -s "$serial" shell getprop ro.serialno < /dev/null | tr -d '\r') || continue
    [[ "$seen" == *" $id "* ]] && continue
    seen="$seen$id "
    echo "$serial"
  done < <("$adb" devices)
}

pair_phone() {
  echo "On the phone: Wireless debugging > Pair device with pairing code. Keep that window open."
  local found="" try
  for try in {1..20}; do
    found=$(announced _adb-tls-pairing._tcp | head -1)
    [[ -n "$found" ]] && break
    sleep 1
  done
  if [[ -z "$found" ]]; then
    read -r -p "Enter the address and port from that window: " found
  fi
  # adb asks for the six digits itself.
  "$adb" pair "$found" || fail "pairing failed; open the window on the phone again for a new code"
}

# Prints the serials to install on.
find_phones() {
  if [[ -n "${ANDROID_SERIAL:-}" ]]; then
    [[ "$("$adb" -s "$ANDROID_SERIAL" get-state 2>/dev/null)" == device ]] || return 1
    echo "$ANDROID_SERIAL"
    return
  fi
  if [[ -n "$address" ]]; then
    "$adb" connect "$address" > /dev/null || true
    [[ "$("$adb" -s "$address" get-state 2>/dev/null)" == device ]] || return 1
    echo "$address"
    return
  fi
  # adb connects to paired phones by itself, but not always.
  local phones try found
  for try in {1..10}; do
    phones=$(wireless_phones)
    if [[ -n "$phones" ]]; then echo "$phones"; return; fi
    for found in $(announced _adb-tls-connect._tcp); do "$adb" connect "$found" > /dev/null 2>&1 || true; done
    sleep 1
  done
  return 1
}

install_android() {
  [[ -x "$project/gradlew" ]] || fail "orbynx-android is not next to this repository"
  [[ -x "$adb" ]] || fail "no adb at $adb; install the Android SDK or set ANDROID_HOME"
  # Gradle needs Java. Android Studio brings its own.
  export JAVA_HOME="${JAVA_HOME:-/Applications/Android Studio.app/Contents/jbr/Contents/Home}"

  if $pair; then pair_phone; fi
  echo "Looking for the phone…"
  local phones
  phones=$(find_phones) || fail "can't reach ${ANDROID_SERIAL:-${address:-a phone over wireless debugging}}
  - Turn on Settings > Developer options > Wireless debugging on the phone.
  - Connect the phone and this Mac to the same Wi-Fi network.
  - The first time, run: scripts/install.sh --pair
  - If that doesn't help, add the address that the phone shows: scripts/install.sh <ip>:<port>"

  echo "Building the Android app…"
  local output
  output=$(cd "$project" && ./gradlew :app:assembleDebug --console=plain 2>&1) || {
    grep -E '^e: |^\* What went wrong|^> |FAILED' <<< "$output" >&2 || tail -20 <<< "$output" >&2
    fail "the Android app could not be built"
  }

  local serial
  while read -r serial; do
    echo "Installing on ${serial}…"
    # -r keeps the app's data, so its identity and its linked Macs. adb must not
    # read the list of phones, which is this loop's input.
    "$adb" -s "$serial" install -r "$project/app/build/outputs/apk/debug/app-debug.apk" < /dev/null > /dev/null ||
      fail "could not install on $serial"
    "$adb" -s "$serial" shell am start -n "$package/.app.MainActivity" < /dev/null > /dev/null 2>&1 ||
      echo "Installed, but it could not be opened. Open Orbynx on the phone yourself."
  done <<< "$phones"
}

if $android; then install_android; fi
if $mac; then scripts/run.sh --no-log; fi
echo "Done."
