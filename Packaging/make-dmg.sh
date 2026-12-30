#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version="$(plutil -extract CFBundleShortVersionString raw Info.plist)"
out="build/ClassicLaunchpad-$version-arm64.dmg"
if ! command -v dmgbuild >/dev/null; then
    echo 'Install dmgbuild using the steps in README.md.' >&2
    exit 1
fi
TEST_BUILD=0 ./build.sh
# Package only the clean build, never a Finder-customized installation.
app='build/启动台.app'
codesign --verify --deep --strict "$app"
cmp build/Artwork/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
if [[ -e "$app/"$'Icon\r' || -e "$app/Contents/Resources/Assets.car" ]]; then
    echo 'Unexpected icon resources in the bundle. Use a clean build directory.' >&2
    exit 1
fi
dmgbuild -s Packaging/dmg.py ClassicLaunchpad "$out"
hdiutil verify "$out"
(cd build && shasum -a 256 "$(basename "$out")" > "$(basename "$out").sha256")
