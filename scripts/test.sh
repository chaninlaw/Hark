#!/bin/sh
# Runs the tests and writes pictures of each page to build/renders.
cd "$(dirname "$0")/.." || exit 1
rm -rf build/test.xcresult build/renders
xcodebuild -project Hark.xcodeproj -scheme Hark -destination platform=macOS -derivedDataPath build \
  -resultBundlePath build/test.xcresult -skipPackageUpdates -quiet test 2>&1 |
  grep -E "\.swift.*(error|warning):" | sort -u
xcrun xcresulttool export attachments --path build/test.xcresult --output-path build/renders >/dev/null
xcrun xcresulttool get test-results summary --path build/test.xcresult | python3 -c "
import json, sys
s = json.load(sys.stdin)
for f in s['testFailures']: print('FAIL', f['testName'], f['failureText'])
print(s['result'], s['passedTests'], 'passed', s['failedTests'], 'failed')"
