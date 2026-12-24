#!/bin/bash
# Makes Louie.xcodeproj with XcodeGen's published 2.45.4, checked against its known fingerprint.
set -euo pipefail
cd "$(dirname "$0")/.."
D=$(mktemp -d)
curl -fsSL --retry 3 -o "$D/x.zip" https://github.com/yonaskolb/XcodeGen/releases/download/2.45.4/xcodegen.zip
echo "090ec29491aad50aec10631bf6e62253fed733c50f3aab0f5ffc86bc170bdbef  $D/x.zip" | shasum -a 256 -c -
unzip -q "$D/x.zip" -d "$D"
"$D/xcodegen/bin/xcodegen" generate
