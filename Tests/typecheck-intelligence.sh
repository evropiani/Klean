#!/bin/bash
# Type-checks the part of Klean that shows pictures to Apple Intelligence.
#
# That code needs the iOS 27 SDK. When the app is built with Xcode 26 it is
# skipped, so a mistake in it would go unnoticed until someone builds with
# Xcode 27. This script compiles it against stand-in declarations of Apple's
# API (Tests/IntelligenceStubs) instead. It runs anywhere Swift runs.
set -euo pipefail
cd "$(dirname "$0")/.."

modules=$(mktemp -d)
trap 'rm -rf "$modules"' EXIT

for module in CoreGraphics ImageIO CoreAI FoundationModels; do
  swiftc -parse-as-library -emit-module -module-name "$module" -I "$modules" \
    -emit-module-path "$modules/$module.swiftmodule" "Tests/IntelligenceStubs/$module.swift"
done

swiftc -typecheck -swift-version 5 -I "$modules" \
  Klean/Services/IntelligenceAnalyzer.swift Klean/Core/*.swift

echo "The Apple Intelligence code type-checks."
