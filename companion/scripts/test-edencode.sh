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
# names them); a Mac without one by that name gets it made, from the device type of the same
# name and the newest iOS runtime, so the iPad run happens on any Mac. EDEN_TEST_DERIVED is
# the build folder (/tmp/edencode-tests). Result bundles go beside it, iphone.xcresult and
# ipad.xcresult, and each run ends with the number of tests that ran and skipped. A test
# that runs past 10 minutes is stopped (a wedged simulator). Exits
# non-zero when either run fails. On a Mac where other suites run, take the shared lock:
# `lockf /tmp/eden-heavy.lock companion/scripts/test-edencode.sh`.
set -uo pipefail

# The simulator called $1, made when this Mac has none by that name.
ensure_simulator() {
  local name="$1" type runtime
  xcrun simctl list devices available | grep -qF "    $name (" && return 0
  type=$(xcrun simctl list devicetypes | grep -F "$name (com.apple" | head -1 | sed -E 's/.*\((com\.apple[^)]*)\).*/\1/')
  runtime=$(xcrun simctl list runtimes available | awk '/^iOS /{r=$NF} END{print r}')
  if [ -z "$type" ] || [ -z "$runtime" ]; then
    echo "No simulator called \"$name\", and no device type or iOS runtime to make one." >&2
    return 1
  fi
  echo "== making the $name simulator ($runtime) =="
  xcrun simctl create "$name" "$type" "$runtime" >/dev/null
}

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
  ensure_simulator "$name" || { failed=1; continue; }
  echo "== Eden Code tests on $name =="
  xcodebuild -project JarvisCompanion.xcodeproj -scheme EdenCode \
    -destination "platform=iOS Simulator,name=$name" -derivedDataPath "$derived" \
    -resultBundlePath "$derived/$kind.xcresult" CODE_SIGNING_ALLOWED=NO \
    -test-timeouts-enabled YES -maximum-test-execution-time-allowance 600 \
    test-without-building || failed=1
  xcrun simctl shutdown "$name" 2>/dev/null || true
  # (What ran there: the iPad's own tests skip on an iPhone and the iPhone's on an iPad.)
  xcrun xcresulttool get test-results summary --path "$derived/$kind.xcresult" 2>/dev/null |
    sed -nE 's/^ *"(totalTestCount|passedTests|failedTests|skippedTests)" : ([0-9]+).*/  \1 \2/p' | awk '!seen[$1]++'
done
exit "$failed"
