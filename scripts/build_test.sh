#!/usr/bin/env bash
# Exercise the device selection of scripts/build.sh --install with a fake adb.
#
# Usage: scripts/build_test.sh
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

adb_log="$work/adb.log"
gradle_log="$work/gradle.log"

# build.sh needs a Gradle project and an SDK with platform-tools next to it.
mkdir -p "$work/scripts" "$work/app" "$work/sdk/platform-tools"
cp "$here/build.sh" "$work/scripts/build.sh"
: > "$work/app/build.gradle.kts"

cat > "$work/gradlew" <<'GRADLEW'
#!/usr/bin/env bash
echo gradle >> "$FAKE_GRADLE_LOG"
GRADLEW

cat > "$work/sdk/platform-tools/adb" <<'ADB'
#!/usr/bin/env bash
# A fake adb: prints $FAKE_DEVICES under the usual header and records calls.
set -euo pipefail
printf '%s\n' "$*" >> "$FAKE_ADB_LOG"
case "${1:-}" in
  devices)
    printf 'List of devices attached\n%s\n' "$FAKE_DEVICES"
    ;;
  get-serialno)
    if [[ -n "${ANDROID_SERIAL:-}" ]] &&
      printf '%s\n' "$FAKE_DEVICES" | awk -v s="$ANDROID_SERIAL" '$1 == s {found = 1} END {exit !found}'; then
      printf '%s\n' "$ANDROID_SERIAL"
      exit 0
    fi
    if [[ "$(printf '%s\n' "$FAKE_DEVICES" | awk 'NF {n++} END {print n + 0}')" -gt 1 ]]; then
      echo 'error: more than one device/emulator' >&2
      exit 1
    fi
    printf '%s\n' "$FAKE_DEVICES" | awk 'NF {print $1; exit}'
    ;;
  -s)
    if [[ "${3:-}" == get-state ]]; then
      state="$(printf '%s\n' "$FAKE_DEVICES" | awk -v s="$2" '$1 == s {print $2; exit}')"
      if [[ -z "$state" ]]; then
        echo 'error: device not found' >&2
        exit 1
      fi
      printf '%s\n' "$state"
    fi
    ;;
esac
ADB
chmod +x "$work/gradlew" "$work/sdk/platform-tools/adb"

two_devices='emulator-5554 device product:sdk_gphone64_arm64 model:Pixel_7_API_33 device:emu64xa transport_id:1
RFCN30ZXXXX device product:o1sxeea model:SM_G991B device:o1s transport_id:2'
one_device='emulator-5554 device product:sdk_gphone64_arm64 model:Pixel_7_API_33 device:emu64xa transport_id:1'
unauthorized='RFCN30ZXXXX unauthorized product:o1sxeea model:SM_G991B device:o1s transport_id:2'

failures=0
status=0
output=

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  printf '%s\n' "$output" | sed 's/^/  /' >&2
  failures=$((failures + 1))
}

# Run the copied build.sh against a fake device list and an optional serial.
run_install() {
  : > "$adb_log"
  : > "$gradle_log"
  status=0
  output=$(ANDROID_HOME="$work/sdk" FAKE_DEVICES="$1" ANDROID_SERIAL="${2:-}" \
    FAKE_ADB_LOG="$adb_log" FAKE_GRADLE_LOG="$gradle_log" \
    "$work/scripts/build.sh" --install 2>&1) || status=$?
}

# Check the last run's exit status and, when given, a snippet of its report.
check() {
  local name=$1 want=$2 text=${3:-}
  if [[ $status -ne $want ]]; then
    fail "$name" "exit $status, wanted $want"
    return 0
  fi
  if [[ -n $text && $output != *"$text"* ]]; then
    fail "$name" "no \"$text\" in what it reported"
  fi
}

run_install "$two_devices"
check "several devices fail" 1 'error: more than one device or emulator is attached:'
check "several devices are listed" 1 'RFCN30ZXXXX device product:o1sxeea model:SM_G991B'
check "a command is suggested" 1 'ANDROID_SERIAL=emulator-5554 scripts/build.sh --install'
if [[ $output == *'more than one device/emulator'* ]]; then
  fail "several devices fail" "adb's own error leaked into the report"
fi
if grep -q . "$gradle_log"; then
  fail "several devices fail" "built without a chosen device"
fi

run_install "$two_devices" RFCN30ZXXXX
check "ANDROID_SERIAL picks a device" 0
grep -q -- '-s RFCN30ZXXXX install -r' "$adb_log" ||
  fail "ANDROID_SERIAL picks a device" "did not install to the chosen serial"
grep -q -- '-s RFCN30ZXXXX shell am start' "$adb_log" ||
  fail "ANDROID_SERIAL picks a device" "did not launch on the chosen serial"
grep -q gradle "$gradle_log" ||
  fail "ANDROID_SERIAL picks a device" "did not build"

run_install "$two_devices" missing-serial
check "an unknown ANDROID_SERIAL fails" 1 \
  'ANDROID_SERIAL=missing-serial is not an attached, authorized device or emulator.'
check "an unknown ANDROID_SERIAL lists devices" 1 'emulator-5554'

run_install "$one_device"
check "one ready device is used" 0
grep -q -- '-s emulator-5554 install -r' "$adb_log" ||
  fail "one ready device is used" "did not install to the only device"

run_install "$unauthorized"
check "an unauthorized device fails" 1 'error: connect an authorized device or emulator.'
check "an unauthorized device is listed" 1 'RFCN30ZXXXX unauthorized'

run_install ''
check "no devices fails" 1 'error: connect an authorized device or emulator.'
if [[ $output == *'not ready'* ]]; then
  fail "no devices fails" "claimed a device is attached"
fi

if [[ $failures -ne 0 ]]; then
  printf '%s check(s) failed\n' "$failures" >&2
  exit 1
fi
printf 'The install device selection behaves.\n'
