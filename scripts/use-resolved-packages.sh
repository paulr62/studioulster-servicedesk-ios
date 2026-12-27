#!/bin/bash
# Puts the committed Package.resolved into the generated project so every build uses exactly
# the reviewed package versions (with -onlyUsePackageVersionsFromResolvedFile).
set -euo pipefail
DEST=ServiceDesk.xcodeproj/project.xcworkspace/xcshareddata/swiftpm
mkdir -p "$DEST"
cp Package.resolved "$DEST/Package.resolved"
