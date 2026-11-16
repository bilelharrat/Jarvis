#!/bin/bash
# Runs Eden Code's whole suite (EdenCodeTests and EdenCodeUITests) on an iPhone simulator,
# then on an iPad one: the iPad-only UI tests (its split, its terminal pane, the Changes
# layout, Usage in Settings) skip themselves on an iPhone, so a release is checked on both.
# Builds once, unsigned, then tests on each in turn and shuts each simulator down after.
#
#   companion/scripts/test-edencode.sh             iPhone, then iPad
#   companion/scripts/test-edencode.sh iphone      only the iPhone
#   companion/scripts/test-edencode.sh ipad        only the iPad
#
# EDEN_TEST_IPHONE and EDEN_TEST_IPAD name other simulators (as `xcrun simctl list devices`
# names them); EDEN_TEST_DERIVED is the build folder (/tmp/edencode-tests). Result bundles go
# beside it, iphone.xcresult and ipad.xcresult. Exits non-zero when either run fails.
set -uo pipefail

cd "$(dirname "$0")/.."
iphone="${EDEN_TEST_IPHONE:-iPhone 17 Pro}"
ipad="${EDEN_TEST_IPAD:-iPad Pro 13-inch (M5)}"
derived="${EDEN_TEST_DERIVED:-/tmp/edencode-tests}"

case "${1:-both}" in
  iphone) runs=("iphone|$iphone") ;;
  ipad) runs=("ipad|$ipad") ;;
  both) runs=("iphone|$iphone" "ipad|$ipad") ;;
  -h | --help) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  *) echo "usage: $0 [iphone|ipad]" >&2; exit 2 ;;
esac

xcodebuild -project JarvisCompanion.xcodeproj -scheme EdenCode \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath "$derived" \
  CODE_SIGNING_ALLOWED=NO build-for-testing || exit 1

failed=0
for run in "${runs[@]}"; do
  kind="${run%%|*}"
  name="${run#*|}"
  rm -rf "$derived/$kind.xcresult"
  echo "== Eden Code tests on $name =="
  xcodebuild -project JarvisCompanion.xcodeproj -scheme EdenCode \
    -destination "platform=iOS Simulator,name=$name" -derivedDataPath "$derived" \
    -resultBundlePath "$derived/$kind.xcresult" CODE_SIGNING_ALLOWED=NO test-without-building || failed=1
  xcrun simctl shutdown "$name" 2>/dev/null || true
done
exit "$failed"
