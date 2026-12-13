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
# An opaque white center is ink under alpha, but a hole under dark.
"$work/symbol" "$work/cutout.svg" cutout "$work/auto"
"$work/symbol" "$work/cutout.svg" frame "$work/frame" --ink dark --weights variable
test ! -e "$work/frame/ink-options.png"
test ! -e "$work/png/ink-options.png"
test ! -e "$work/jpeg/ink-options.png"
"$work/check" "$work/frame" | tee "$work/frame.log"
if grep -q 'faint strokes' "$work/frame.log"; then exit 1; fi

# All four compile. Only the wide gap should pass without an advisory.
for shape in narrow wide hairline hole; do
    "$work/symbol" "$work/$shape.svg" "$shape" "$work/$shape"
    "$work/check" "$work/$shape" | tee "$work/$shape.log"
done
grep -q 'Review 13 pt .*faint strokes.*Regular' "$work/hairline.log"
grep -q 'Review 13 pt .*fewer openings.*Regular' "$work/hole.log"
grep -q 'Review 13 pt .*fewer separate shapes.*Regular' "$work/narrow.log"
if grep -q 'Review ' "$work/wide.log"; then exit 1; fi

"$work/symbol" examples/pixel-heart.svg custom.heart "$work/pixel" --pixel-grid 15 --ink dark
"$work/check" "$work/pixel"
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
expect_failure "$work/symbol" "$work/missing.svg" layered "$work/bad" --weights three --layers accents
grep -q 'Accent layers' "$work/log"
expect_failure "$work/symbol" examples/beacon.svg wrong "$work/bad" --template 99
expect_failure "$work/symbol" examples/pixel-heart.svg x "$work/bad" --pixel-grid 7
expect_failure "$work/symbol" examples/pixel-heart.svg x "$work/bad" --pixel-grid 129
expect_failure "$work/symbol" examples/pixel-heart.svg x "$work/bad" --pixel-grid 15 --tolerance 1
test ! -e "$work/bad"

mkdir "$work/ios"
xcrun actool --compile "$work/ios" --platform iphoneos --target-device iphone \
  --minimum-deployment-target 16.0 --output-format human-readable-text \
  --warnings --errors "$work/with spaces/Assets.xcassets" "$work/variable/Assets.xcassets" "$work/pixel/Assets.xcassets"
test -s "$work/ios/Assets.car"
echo "All checks passed."
