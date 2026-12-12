#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
scripts=skills/image-to-sf-symbol/scripts
swiftc "$scripts/symbol.swift" -o "$work/symbol"
swiftc "$scripts/check.swift" -o "$work/check"
swift tests/images.swift make "$work"

expect_failure() {
    if "$@" > "$work/log" 2>&1; then
        echo "Unexpected success: $*" >&2
        exit 1
    fi
    grep '^error:' "$work/log"
}

"$work/symbol" examples/beacon.svg custom.beacon "$work/with spaces" --weights three
"$work/check" "$work/with spaces"
"$work/symbol" "$work/clear.png" ring "$work/png"
"$work/symbol" "$work/light.jpg" ring "$work/jpeg"
"$work/symbol" "$work/dark.jpg" ring "$work/dark"
"$work/check" "$work/png"
"$work/symbol" examples/beacon.svg custom.variable "$work/variable" --weights variable --layers accents
"$work/check" "$work/variable"
swift tests/images.swift check "$work"

# Xcode 26 introduced template v7. Retain coverage on older toolchains.
if [[ $(xcodebuild -version | awk '/^Xcode / {print int($2)}') -ge 26 ]]; then
    "$work/symbol" "$work/clear.png" custom.ring "$work/v7" --template 7 --weights variable --left-margin -2
    "$work/check" "$work/v7"
fi

expect_failure "$work/symbol" examples/beacon.svg ../outside "$work/bad"
expect_failure "$work/symbol" examples/beacon.svg custom.beacon "$work/png"
expect_failure "$work/symbol" examples/beacon.svg x "$work/bad" --threshold 999
expect_failure "$work/symbol" "$work/blank.png" blank "$work/bad"
expect_failure "$work/symbol" "$work/narrow.svg" narrow "$work/bad" --weights three
expect_failure "$work/symbol" "$work/narrow.svg" narrow "$work/bad" --weights variable
expect_failure "$work/symbol" examples/beacon.svg layered "$work/bad" --weights three --layers accents
expect_failure "$work/symbol" examples/beacon.svg wrong "$work/bad" --template 99
test ! -e "$work/bad"

mkdir "$work/ios"
xcrun actool --compile "$work/ios" --platform iphoneos --target-device iphone \
  --minimum-deployment-target 16.0 --output-format human-readable-text \
  --warnings --errors "$work/with spaces/Assets.xcassets" "$work/variable/Assets.xcassets"
test -s "$work/ios/Assets.car"
echo "All checks passed."
