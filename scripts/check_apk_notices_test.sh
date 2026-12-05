#!/usr/bin/env bash
# Exercise scripts/check_apk_notices.sh against fixture APKs.
#
# Usage: scripts/check_apk_notices_test.sh
set -euo pipefail

script=$(cd "$(dirname "$0")" && pwd)/check_apk_notices.sh
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

failures=0
status=0
output=

# Build a fixture archive. Each spec is an entry name, or a name and a repeat
# count as name*count, so one fixture can hold a long listing.
make_apk() {
  python3 - "$@" <<'PY'
import sys, warnings, zipfile

path, specs = sys.argv[1], sys.argv[2:]
with warnings.catch_warnings():
    warnings.simplefilter("ignore")  # Repeated names are deliberate here.
    with zipfile.ZipFile(path, "w", zipfile.ZIP_STORED) as apk:
        for spec in specs:
            name, _, count = spec.partition("*")
            for _ in range(int(count) if count else 1):
                apk.writestr(name, b"x")
PY
}

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  printf '%s\n' "$output" | sed 's/^/  /' >&2
  failures=$((failures + 1))
}

# Run the check over a fixture and compare its status, and the text it reports.
expect() {
  local name=$1 want=$2 text=${3:-}
  shift 3

  status=0
  output=$("$@" 2>&1) || status=$?

  if [[ $status -ne $want ]]; then
    fail "$name" "exit $status, wanted $want"
    return 0
  fi
  if [[ -n $text && $output != *"$text"* ]]; then
    fail "$name" "no \"$text\" in what it reported"
  fi
}

printf 'not a zip' > "$work/notzip.apk"

make_apk "$work/complete.apk" classes.dex res/raw/aboutlibraries.json res/raw/spectral_ofl.txt res/raw/pw_sound_credits.txt
expect "a complete APK passes" 0 "" "$script" "$work/complete.apk"

make_apk "$work/missing.apk" classes.dex res/raw/aboutlibraries.json res/raw/spectral_ofl.txt
expect "a missing notice fails" 1 "pw_sound_credits.txt missing from the debug APK" \
  "$script" "$work/missing.apk" "the debug APK"

expect "an absent APK fails" 1 "not found" "$script" "$work/absent.apk"
expect "a file that is not an archive fails" 1 "" "$script" "$work/notzip.apk"
expect "no argument is a usage error" 2 "usage:" "$script"
expect "--help explains the check" 0 "Usage:" "$script" --help

# A long listing must still pass. Reading a filtered listing through grep -q ends
# the pipe as soon as grep matches, and unzip then dies of SIGPIPE, which pipefail
# reports as a missing notice.
make_apk "$work/long.apk" "res/raw/aboutlibraries.json*6000" res/raw/spectral_ofl.txt res/raw/pw_sound_credits.txt
expect "a long listing passes" 0 "" "$script" "$work/long.apk"

if [[ $failures -ne 0 ]]; then
  printf '%s check(s) failed\n' "$failures" >&2
  exit 1
fi
printf 'The notice check behaves.\n'
