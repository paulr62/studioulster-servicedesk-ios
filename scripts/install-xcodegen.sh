#!/bin/bash
# Installs a fixed XcodeGen release after checking its SHA-256, instead of whatever Homebrew has today.
set -euo pipefail
VERSION=2.49.0
SHA256=ae5598b33a19ad1e23e775d6648f97375c3529c970905f489358a21055b65e53
DIR="${RUNNER_TEMP:-/tmp}/xcodegen-$VERSION"
curl -fsSL -o "$DIR.zip" "https://github.com/yonaskolb/XcodeGen/releases/download/$VERSION/xcodegen.zip"
echo "$SHA256  $DIR.zip" | shasum -a 256 -c -
rm -rf "$DIR" && mkdir -p "$DIR" && unzip -q "$DIR.zip" -d "$DIR"
echo "$DIR/xcodegen/bin" >> "$GITHUB_PATH"
"$DIR/xcodegen/bin/xcodegen" --version
