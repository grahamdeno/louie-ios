#!/bin/bash
# Checks that the app's code compiles, for tests and for release, in about a minute and without a simulator, so a mistake shows up first.
set -uo pipefail
cd "$(dirname "$0")/.."
D=$(mktemp -d); SDK=$(xcrun --sdk iphonesimulator --show-sdk-path); T="$(uname -m)-apple-ios18.0-simulator"
xcrun swiftc -emit-module -parse-as-library -swift-version 5 -module-name LouieEngine -sdk "$SDK" -target "$T" -emit-module-path "$D/LouieEngine.swiftmodule" Sources/LouieEngine/*.swift || exit 1
# once as in tests and once as in a release
for M in "-D DEBUG" ""; do
find App/Louie -name '*.swift' -print0 | xargs -0 xcrun swiftc -typecheck -wmo -parse-as-library -swift-version 5 $M -module-name Louie -sdk "$SDK" -target "$T" -I "$D" > "$D/log" 2>&1 && continue
grep -E "error:" "$D/log" | sort -u | head -40 | while IFS= read -r l; do echo "::error::${l#$PWD/}"; done
exit 1
done
