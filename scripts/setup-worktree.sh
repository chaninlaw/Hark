#!/bin/sh
# Gets a new worktree ready: fetches packages and does the first build.
# Nothing is copied or linked from the main checkout. Hark has no .env, packages
# come from SwiftPM's shared cache, and two builds must not share one build folder.
cd "$(dirname "$0")/.." || exit 1
log=$(mktemp) && trap 'rm -f "$log"' EXIT
echo "Fetching packages and building…"
if xcodebuild -project Hark.xcodeproj -scheme Hark -destination platform=macOS -derivedDataPath build \
  -onlyUsePackageVersionsFromResolvedFile -quiet build-for-testing >"$log" 2>&1; then
  echo "Ready: $(pwd)"
else
  cat "$log"
  echo "Setup failed."
  exit 1
fi
