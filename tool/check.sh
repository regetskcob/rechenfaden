#!/bin/sh
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob
# Tests the calculation core and builds the app for iOS and the Mac, all at the same time.
cd "$(dirname "$0")/.." || exit 1
build=$(mktemp -d "${TMPDIR:-/tmp}/rechenfaden-check.XXXXXX")
trap 'rm -rf "$build"' EXIT
xcodegen generate --quiet || exit 1

app() {
  xcodebuild -project Rechenfaden.xcodeproj -scheme Rechenfaden -destination "$2" -derivedDataPath "$build/$1" \
    -quiet CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=YES ARCHS=arm64 build >"$build/$1.log" 2>&1
}
swift test --package-path RechenfadenKit >"$build/tests.log" 2>&1 & tests=$!
app ios "generic/platform=iOS Simulator" & ios=$!
app mac "platform=macOS,variant=Mac Catalyst,arch=arm64" & mac=$!

failed=0
wait $tests || { failed=1; cat "$build/tests.log"; }
wait $ios || { failed=1; cat "$build/ios.log"; }
wait $mac || { failed=1; cat "$build/mac.log"; }
tail -1 "$build/tests.log"
[ $failed = 0 ] && echo "Alles in Ordnung" || echo "Fehler, siehe oben"
exit $failed
