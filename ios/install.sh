#!/bin/bash
# Build and install only on the paired device the caller selected.
set -euo pipefail
cd "$(dirname "$0")"
: "${DEVICE:?Set DEVICE to the paired iPhone UDID from xcrun devicectl list devices}"
BUNDLE_ID=ch.lkmc.pageworn
scratch=/Volumes/lexar-2tb-2026/Scratch
if [[ -z "${DERIVED_DATA:-}" ]]; then
  if [[ ! -w "$scratch" ]] || ! mount | grep -q ' on /Volumes/lexar-2tb-2026 ('; then
    echo 'Mount the Scratch volume or specify an absolute DERIVED_DATA directory.' >&2
    exit 1
  fi
  DERIVED_DATA=$(mktemp -d "$scratch/tmp/pageworn-device.XXXXXXXX")
fi
[[ "$DERIVED_DATA" = /* ]] || { echo 'DERIVED_DATA must be absolute.' >&2; exit 1; }
echo "Building in $DERIVED_DATA"
xcodebuild -project Pageworn.xcodeproj -scheme Pageworn -configuration Debug \
  -derivedDataPath "$DERIVED_DATA" -destination "platform=iOS,id=$DEVICE" \
  -allowProvisioningUpdates -allowProvisioningDeviceRegistration build
APP_PATH="$DERIVED_DATA/Build/Products/Debug-iphoneos/Pageworn.app"
codesign --verify --deep --strict "$APP_PATH"
xcrun devicectl device install app --device "$DEVICE" "$APP_PATH"
xcrun devicectl device info apps --device "$DEVICE" --bundle-id "$BUNDLE_ID"
xcrun devicectl device process launch --device "$DEVICE" "$BUNDLE_ID"
