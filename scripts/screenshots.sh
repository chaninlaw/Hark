#!/bin/sh
# Draws the App Store pictures into build/app-store: 2880x1800, no alpha.
cd "$(dirname "$0")/.." || exit 1
rm -rf build/app-store build/shots build/shots.xcresult
TEST_RUNNER_HARK_SCREENSHOTS=1 xcodebuild -project Hark.xcodeproj -scheme Hark -destination platform=macOS \
  -derivedDataPath build -resultBundlePath build/shots.xcresult -skipPackageUpdates -quiet \
  -only-testing:HarkTests/ScreenshotTests test 2>&1 | grep -E "\.swift.*(error|warning):" | sort -u
xcrun xcresulttool export attachments --path build/shots.xcresult --output-path build/shots >/dev/null || exit 1
mkdir -p build/app-store
python3 - <<'EOF'
import json, shutil, struct
count = 0
for test in json.load(open("build/shots/manifest.json")):
    for item in test["attachments"]:
        name = item["suggestedHumanReadableName"].split("_0_")[0] + ".png"
        path = "build/app-store/" + name
        shutil.copy("build/shots/" + item["exportedFileName"], path)
        width, height, _, colour = struct.unpack(">IIBB", open(path, "rb").read(26)[16:])
        assert (width, height, colour) == (2880, 1800, 2), f"{name}: {width}x{height}, PNG colour type {colour}"
        count += 1
assert count == 5, f"expected 5 pictures, got {count}"
print(count, "pictures in build/app-store")
EOF
