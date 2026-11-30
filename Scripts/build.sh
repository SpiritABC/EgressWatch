#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
build_dir="${BUILD_DIR:-$PWD/build}"
app="$build_dir/EgressWatch.app"
widget="$app/Contents/PlugIns/EgressWatchWidget.appex"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
identity="${SIGN_IDENTITY:--}"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$widget/Contents/MacOS" "$build_dir/cache"
cp Bundle/App.plist "$app/Contents/Info.plist"
cp Bundle/Widget.plist "$widget/Contents/Info.plist"
xcrun swift -module-cache-path "$build_dir/cache" Scripts/Icon.swift "$app/Contents/Resources/EgressWatch.icns"
common=(-parse-as-library -O -swift-version 5 -target arm64-apple-macos14.0 -sdk "$sdk" -module-cache-path "$build_dir/cache")
xcrun swiftc "${common[@]}" Core/*.swift App/*.swift -o "$app/Contents/MacOS/EgressWatch"
# WidgetKit starts this process as an XPC extension. Foundation sets up its
# extension context before dispatching to the Swift @main widget.
xcrun swiftc "${common[@]}" -application-extension -framework Foundation \
    -Xlinker -e -Xlinker _NSExtensionMain \
    Core/Egress.swift Core/CardDesign.swift Core/GlobeLand.swift Core/StatusDesign.swift Core/WidgetFeed.swift Widget/*.swift -o "$widget/Contents/MacOS/EgressWatchWidget"
codesign --force --options runtime --sign "$identity" --entitlements Bundle/Widget.entitlements "$widget"
codesign --force --options runtime --sign "$identity" "$app"
codesign --verify --deep --strict "$app"
ditto -c -k --sequesterRsrc --keepParent "$app" "$build_dir/EgressWatch-arm64.zip"
echo "$build_dir/EgressWatch-arm64.zip"
