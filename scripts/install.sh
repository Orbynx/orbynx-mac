#!/usr/bin/env bash
# Build Orbynx (Debug), install it on your phone and on this Mac, and open it.
#
# Usage:
#   scripts/install.sh                        # phone and Mac: by cable if one is plugged in, otherwise wireless
#   scripts/install.sh --usb                  # phone and Mac, by cable
#   scripts/install.sh --wireless             # phone and Mac, over wireless debugging
#   scripts/install.sh --android              # only the phone: by cable if plugged in, otherwise wireless
#   scripts/install.sh --android --usb        # only the phone, by cable
#   scripts/install.sh --android --wireless   # only the phone, over wireless debugging
#   scripts/install.sh --mac                  # only this Mac
#
# Wireless debugging only, also with --android:
#   scripts/install.sh --pair                 # the first time: pair with the phone, then install
#   scripts/install.sh 192.168.1.5:37123      # if it isn't found: the address that the phone shows
#
# Installs nothing, also with --usb, --wireless or an address:
#   scripts/install.sh --call-audio           # let Orbynx mute the phone's calls, and choose their microphone
#
# Android has no switch for that in its settings. The option gives the app the
# right to manage ongoing calls (the app-op MANAGE_ONGOING_CALLS). To take it back:
#   adb shell appops set com.orbynx.orbynx_android MANAGE_ONGOING_CALLS default
#
# On the phone, open Settings > Developer options and turn on USB debugging or
# Wireless debugging. Wireless needs the phone and this Mac on the same Wi-Fi
# network. Emulators are left alone. To pick one device (`adb devices` lists them):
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

only_android=false
only_mac=false
usb=false
wireless=false
pair=false
call_audio=false
address=""
for arg in "$@"; do
  case "$arg" in
    --android) only_android=true ;;
    --mac) only_mac=true ;;
    --usb) usb=true ;;
    --wireless) wireless=true ;;
    --pair) pair=true; wireless=true ;;
    --call-audio) call_audio=true ;;
    -h|--help) awk 'NR > 1 && !/^#/ { exit } NR > 1 { sub(/^# ?/, ""); print }' "$0"; exit 0 ;;
    *:*) address="$arg"; wireless=true ;;
    *) echo "error: unknown option '$arg' (see --help)" >&2; exit 2 ;;
  esac
done

usage_error() { echo "error: $1 (see --help)" >&2; exit 2; }
if $only_android && $only_mac; then usage_error "leave out both --android and --mac to install on both"; fi
if $usb && $wireless; then usage_error "--usb can't be used with --wireless, --pair or an address"; fi
if $only_mac && { $usb || $wireless; }; then usage_error "--mac installs nothing on the phone, so it takes no other option"; fi
if $call_audio && { $only_android || $only_mac; }; then usage_error "--call-audio installs nothing, so leave out --android and --mac"; fi

fail() { echo "error: $1" >&2; exit 1; }

# The addresses of phones that announce this mDNS service.
announced() {
  "$adb" mdns services 2>/dev/null | awk -v type="$1" '{ for (i = 1; i < NF; i++) if (index($i, type) == 1) print $(i + 1) }' || true
}

# The serials of phones connected by cable, one line each.
# Its argument is their state: "device", or "unauthorized" before the phone allowed it.
usb_phones() {
  "$adb" devices -l | awk -v state="$1" '$2 == state && / usb:/ { print $1 }'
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
  local phones try found
  if ! $wireless; then
    phones=$(usb_phones device)
    if [[ -n "$phones" ]]; then echo "$phones"; return; fi
    # Without a cable, look on the network. With one, the user has to allow it first.
    if $usb || [[ -n "$(usb_phones unauthorized)" ]]; then return 1; fi
  fi
  # adb connects to paired phones by itself, but not always.
  for try in {1..10}; do
    phones=$(wireless_phones)
    if [[ -n "$phones" ]]; then echo "$phones"; return; fi
    for found in $(announced _adb-tls-connect._tcp); do "$adb" connect "$found" > /dev/null 2>&1 || true; done
    sleep 1
  done
  return 1
}

phone_not_found() {
  if [[ -n "${ANDROID_SERIAL:-}" ]]; then fail "can't reach $ANDROID_SERIAL; 'adb devices' lists what is connected"; fi
  if ! $wireless && [[ -n "$(usb_phones unauthorized)" ]]; then
    fail "the phone doesn't allow USB debugging from this Mac yet
  - Unlock the phone and tap Allow. If it doesn't ask, plug the cable in again."
  fi
  local by_cable="
  - By cable: turn on Settings > Developer options > USB debugging on the phone, and use a cable that carries data."
  if $usb; then fail "no phone is connected by cable$by_cable"; fi
  if $wireless; then by_cable=""; fi
  fail "can't reach ${address:-a phone}$by_cable
  - Wireless: turn on Settings > Developer options > Wireless debugging on the phone, on the same Wi-Fi network as this Mac.
  - The first time, run: scripts/install.sh --pair
  - If that doesn't help, add the address that the phone shows: scripts/install.sh <ip>:<port>"
}

install_android() {
  [[ -x "$project/gradlew" ]] || fail "orbynx-android is not next to this repository"
  [[ -x "$adb" ]] || fail "no adb at $adb; install the Android SDK or set ANDROID_HOME"
  # Gradle needs Java. Android Studio brings its own.
  export JAVA_HOME="${JAVA_HOME:-/Applications/Android Studio.app/Contents/jbr/Contents/Home}"

  if $pair; then pair_phone; fi
  echo "Looking for the phone…"
  local phones
  phones=$(find_phones) || phone_not_found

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
    # Anew: a settings page that Orbynx had opened would only come back, without Orbynx.
    "$adb" -s "$serial" shell am start --activity-clear-task -n "$package/.app.MainActivity" < /dev/null > /dev/null 2>&1 ||
      echo "Installed, but it could not be opened. Open Orbynx on the phone yourself."
  done <<< "$phones"
}

allow_call_audio() {
  [[ -x "$adb" ]] || fail "no adb at $adb; install the Android SDK or set ANDROID_HOME"
  if $pair; then pair_phone; fi
  echo "Looking for the phone…"
  local phones serial output
  phones=$(find_phones) || phone_not_found
  while read -r serial; do
    output=$("$adb" -s "$serial" shell appops set "$package" MANAGE_ONGOING_CALLS allow < /dev/null 2>&1) || {
      if [[ "$output" == *MANAGE_APP_OPS_MODES* ]]; then
        fail "$serial doesn't let adb change permissions
  - OPPO, OnePlus and realme: on the phone, open Settings > Developer options, and turn on \"Disable permission monitoring\" at the very bottom.
    Until it is off again, any computer that the phone allows for debugging can change permissions of its apps.
  - Then run this again. After that, turn it off again."
      fi
      head -3 <<< "$output" >&2
      fail "$serial refused it. Is Orbynx installed there?"
    }
    # Some phones ignore it without an error.
    "$adb" -s "$serial" shell appops get "$package" MANAGE_ONGOING_CALLS < /dev/null | grep -q allow ||
      fail "$serial did not keep the setting"
    echo "Orbynx on ${serial} may handle the sound of calls now. It starts with the next call."
  done <<< "$phones"
}

if $call_audio; then
  allow_call_audio
  exit 0
fi
if ! $only_mac; then install_android; fi
if ! $only_android; then scripts/run.sh --no-log; fi
echo "Done."
