#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
target="${1:-build/启动台.app}"
if [[ -e "$target" && ! -f "$target/Contents/MacOS/ClassicLaunchpad" ]]; then
    echo "目标已存在，未覆盖 $target" >&2
    exit 1
fi
xcrun swift Packaging/Artwork.swift
iconutil -c icns build/Artwork/AppIcon.iconset -o build/Artwork/AppIcon.icns
mkdir -p "$target/Contents/MacOS" "$target/Contents/Resources/zh-Hans.lproj" "$target/Contents/Resources/en.lproj"
cp Info.plist "$target/Contents/"
cp build/Artwork/AppIcon.icns LICENSE "$target/Contents/Resources/"
flags=()
if [[ "${TEST_BUILD:-0}" == 1 ]]; then
   flags+=(-DTEST_BUILD Tests/*.swift)
   plutil -replace CFBundleIdentifier -string local.cyq.LaunchpadTests "$target/Contents/Info.plist"
fi
xcrun swiftc -target arm64-apple-macosx26.0 -swift-version 5 -O -whole-module-optimization Sources/*.swift ${flags[@]+"${flags[@]}"} -o "$target/Contents/MacOS/ClassicLaunchpad"
codesign --force -s - --timestamp=none "$target"
codesign --verify --strict --deep "$target"
