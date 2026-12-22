#!/bin/sh
# Builds Hark, then swaps the open copy for the new one. If the build fails, the
# open copy keeps running. Closing Hark deletes its unsaved sound.
cd "$(dirname "$0")/.." || exit 1
log=$(mktemp) && trap 'rm -f "$log"' EXIT
echo "Building…"
if ! xcodebuild -project Hark.xcodeproj -scheme Hark -configuration Release -derivedDataPath build \
  -skipPackageUpdates -quiet build >"$log" 2>&1; then
  cat "$log"
  echo "Build failed. Hark was not restarted."
  exit 1
fi
grep -E "\.swift.*warning:" "$log" | sort -u

# Every worktree's Hark shares one sound folder, so only one may be open. Debug
# copies are left alone: those are test runs.
open_copy='/(Release|Applications)/Hark\.app/Contents/MacOS/Hark$'
pkill -f "$open_copy"
tries=0
while pgrep -f "$open_copy" >/dev/null; do
  tries=$((tries + 1))
  [ "$tries" -gt 50 ] && echo "The old Hark did not close." && exit 1
  sleep 0.1
done
open build/Build/Products/Release/Hark.app && echo "Hark is open from $(pwd)"
