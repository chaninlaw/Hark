#!/bin/sh
# Builds Hark and opens it in the menu bar.
cd "$(dirname "$0")/.." || exit 1
xcodebuild -project Hark.xcodeproj -scheme Hark -configuration Release -derivedDataPath build \
  -skipPackageUpdates -quiet build 2>&1 | grep -E "\.swift.*(error|warning):|BUILD FAILED"
pkill -x Hark; sleep 0.5
open build/Build/Products/Release/Hark.app
