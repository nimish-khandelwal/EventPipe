#!/bin/bash
# Builds EventPipe.xcframework (iOS device + simulator) for attaching to a
# GitHub release. Requires full Xcode (not just Command Line Tools):
#   sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
set -euo pipefail

cd "$(dirname "$0")/.."
OUT=build/xcframework
rm -rf "$OUT"
mkdir -p "$OUT"

for DEST in "generic/platform=iOS" "generic/platform=iOS Simulator"; do
  case "$DEST" in
    *Simulator*) NAME=iphonesimulator ;;
    *)           NAME=iphoneos ;;
  esac
  xcodebuild archive \
    -scheme EventPipe \
    -destination "$DEST" \
    -archivePath "$OUT/$NAME.xcarchive" \
    SKIP_INSTALL=NO \
    BUILD_LIBRARY_FOR_DISTRIBUTION=YES
done

xcodebuild -create-xcframework \
  -archive "$OUT/iphoneos.xcarchive" -framework EventPipe.framework \
  -archive "$OUT/iphonesimulator.xcarchive" -framework EventPipe.framework \
  -output "$OUT/EventPipe.xcframework"

(cd "$OUT" && zip -r -q EventPipe.xcframework.zip EventPipe.xcframework)
echo "Done: $OUT/EventPipe.xcframework.zip"
echo "Attach it to the GitHub release, e.g.:"
echo "  gh release upload v0.1.0 $OUT/EventPipe.xcframework.zip"
