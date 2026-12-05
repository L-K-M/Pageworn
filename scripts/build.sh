#!/usr/bin/env bash
# Build Pageworn from any directory inside the checkout.
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: scripts/build.sh
       scripts/build.sh [--debug | --release X.Y.Z] [--clean] [--install] [--check]

The default (also --debug) builds the debug APK and runs JVM tests.
  --clean     Clear Gradle build output before building.
  --install   Install and launch the APK on a connected device or emulator.
              Set ANDROID_SERIAL to choose a device when several are attached.
  --check     Print the Gradle command and APK path without building.

A release build needs PAGEWORN_KEYSTORE_FILE, PAGEWORN_KEYSTORE_PASSWORD,
PAGEWORN_KEY_ALIAS and PAGEWORN_KEY_PASSWORD. See CICD.md.
USAGE
}

usage_error() {
  usage >&2
  exit 2
}

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

debug=false
clean=false
install=false
check=false
release_version=''
while [[ $# -gt 0 ]]; do
  case "$1" in
    --debug) debug=true ;;
    --clean) clean=true ;;
    --install) install=true ;;
    --check) check=true ;;
    --release)
      [[ $# -ge 2 && -z "$release_version" ]] || usage_error
      release_version="$2"
      scripts/release-version.sh "$release_version" >/dev/null
      shift
      ;;
    --help|-h) usage; exit 0 ;;
    *) usage_error ;;
  esac
  shift
done
if $debug && [[ -n "$release_version" ]]; then
  usage_error
fi

if [[ ! -x ./gradlew || ! -f app/build.gradle.kts ]]; then
  echo "error: the Android Gradle project is missing from this checkout. See the M0 baseline in docs/06-delivery-and-tests.md." >&2
  exit 1
fi

gradle=(./gradlew --console=plain)
if $clean; then
  gradle+=(clean)
fi
if [[ -n "$release_version" ]]; then
  # Signing inputs must stay out of Gradle's persistent configuration cache.
  gradle+=(--no-daemon --no-configuration-cache "-Ppageworn.versionName=$release_version" :app:assembleRelease)
  apk=app/build/outputs/apk/release/app-release.apk
else
  gradle+=(:app:assembleDebug :app:testDebugUnitTest)
  apk=app/build/outputs/apk/debug/app-debug.apk
fi

if $check; then
  printf '%s' 'Gradle:'
  printf ' %q' "${gradle[@]}"
  printf '\nAPK: %s\nInstall and launch: %s\n' "$apk" "$install"
  exit 0
fi

if ! $install; then
  exec "${gradle[@]}"
fi

android_adb() {
  local sdk_dir='' sdk
  if [[ -f local.properties ]]; then
    sdk_dir="$(sed -n 's/^[[:space:]]*sdk\.dir[[:space:]]*[=:][[:space:]]*//p' local.properties \
      | tail -n 1 | tr -d '\r' | sed 's/\\\(.\)/\1/g')"
  fi
  for sdk in "$sdk_dir" "${ANDROID_HOME:-}" "${ANDROID_SDK_ROOT:-}"; do
    if [[ -n "$sdk" && -x "$sdk/platform-tools/adb" ]]; then
      printf '%s\n' "$sdk/platform-tools/adb"
      return
    fi
  done
  command -v adb
}

if ! adb="$(android_adb)"; then
  echo 'error: adb not found. Install Android SDK platform-tools and set ANDROID_HOME or add adb to PATH.' >&2
  exit 1
fi

# Enumerate devices ourselves: adb get-serialno only reports that there are
# several, without naming them.
device_listing="$("$adb" devices -l | sed -e '1d' -e '/^[[:space:]]*$/d')"
ready_serials="$(printf '%s\n' "$device_listing" | awk '$2 == "device" {print $1}')"
ready_count="$(printf '%s\n' "$ready_serials" | awk 'NF {n++} END {print n + 0}')"

if [[ -n "${ANDROID_SERIAL:-}" ]]; then
  if ! printf '%s\n' "$ready_serials" | grep -qxF -- "$ANDROID_SERIAL"; then
    echo "error: ANDROID_SERIAL=$ANDROID_SERIAL is not an attached, authorized device or emulator." >&2
    if [[ -n "$device_listing" ]]; then
      echo 'adb devices -l reports:' >&2
      printf '%s\n' "$device_listing" | sed 's/^/  /' >&2
    fi
    exit 1
  fi
  serial="$ANDROID_SERIAL"
elif [[ "$ready_count" -eq 0 ]]; then
  echo 'error: connect an authorized device or emulator.' >&2
  if [[ -n "$device_listing" ]]; then
    echo 'Attached but not ready:' >&2
    printf '%s\n' "$device_listing" | sed 's/^/  /' >&2
  fi
  exit 1
elif [[ "$ready_count" -gt 1 ]]; then
  echo 'error: more than one device or emulator is attached:' >&2
  printf '%s\n' "$device_listing" | sed 's/^/  /' >&2
  echo 'Set ANDROID_SERIAL to choose one, for example:' >&2
  echo "  ANDROID_SERIAL=$(printf '%s\n' "$ready_serials" | awk 'NR == 1') scripts/build.sh --install" >&2
  exit 1
else
  serial="$ready_serials"
fi

"${gradle[@]}"
"$adb" -s "$serial" install -r "$apk"
"$adb" -s "$serial" shell am start -W -n ch.lkmc.pageworn/.MainActivity
