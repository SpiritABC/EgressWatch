#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
build_dir="${BUILD_DIR:-$PWD/build}"
mkdir -p "$build_dir/cache"
xcrun swiftc -parse-as-library -swift-version 5 -module-cache-path "$build_dir/cache" Core/*.swift App/{ClashProbe,ClaudeProcesses,Dashboard,DashboardWindow,Monitor,WiFi,Updates,WindowVisibility}.swift Widget/WidgetReadings.swift Tests/*.swift -o "$build_dir/checks"
"$build_dir/checks" "$@"
