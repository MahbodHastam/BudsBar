#!/bin/bash
# Builds "dist/CMF Buds Bar.app". Needs only the Xcode Command Line Tools.
#
#   ARCHS="arm64 x86_64"  architectures to include (default: this Mac's)
#   VERSION=1.2.3         version to put in the app (default: the one in Info.plist)
set -euo pipefail
cd "$(dirname "$0")/.."

binaries=()
for arch in ${ARCHS:-$(uname -m)}; do
    # Set the target explicitly: some toolchains default to a newer macOS than the one installed.
    triple="$arch-apple-macosx14.0"
    swift build -c release --product CMFBudsBar --triple "$triple"
    binaries+=("$(swift build -c release --triple "$triple" --show-bin-path)/CMFBudsBar")
done

app="dist/CMF Buds Bar.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
lipo -create "${binaries[@]}" -output "$app/Contents/MacOS/CMFBudsBar"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp Resources/Info.plist "$app/Contents/Info.plist"
if [ -n "${VERSION:-}" ]; then
    plutil -replace CFBundleShortVersionString -string "$VERSION" "$app/Contents/Info.plist"
    plutil -replace CFBundleVersion -string "$VERSION" "$app/Contents/Info.plist"
fi
codesign --force --sign - "$app"
echo "Built $app"
