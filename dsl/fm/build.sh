#!/bin/sh
# Build fmrun (Mac) and build + install the FMRunner app on the iPhone.
set -e
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
cd "$(dirname "$0")"
swift build 2>&1 | grep -E 'error|Build complete'
[ "$1" = "mac" ] && exit 0
cd ios-runner
xcodegen generate -q
xcodebuild -project FMRunner.xcodeproj -scheme FMRunner -destination "id=${FM_DEVICE:-00008140-000205101ABB001C}" \
  -derivedDataPath build -allowProvisioningUpdates build 2>&1 | grep -E 'error|BUILD'
xcrun devicectl device install app --device "${FM_DEVICE:-00008140-000205101ABB001C}" \
  build/Build/Products/Debug-iphoneos/FMRunner.app 2>&1 | grep -E 'error|App installed'
