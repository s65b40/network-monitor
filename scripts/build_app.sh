#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="$ROOT_DIR/Network Monitor.app"
EXECUTABLE="$ROOT_DIR/.build/release/NetworkMonitor"
ICNS_PATH="$ROOT_DIR/Resources/AppIcon.icns"
BUILD_HOME="$ROOT_DIR/.build/home"
CLANG_CACHE="$ROOT_DIR/.build/clang-module-cache"
DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

cd "$ROOT_DIR"

mkdir -p "$ROOT_DIR/.build/release" "$BUILD_HOME" "$CLANG_CACHE"

if [[ ! -d "$DEVELOPER_DIR" ]]; then
  DEVELOPER_DIR="$(xcode-select -p)"
fi

export DEVELOPER_DIR
export HOME="$BUILD_HOME"
export CLANG_MODULE_CACHE_PATH="$CLANG_CACHE"

SDK_PATH="$(xcrun --show-sdk-path)"
ARCH="$(uname -m)"

xcrun swiftc \
  -O \
  -parse-as-library \
  -sdk "$SDK_PATH" \
  -target "$ARCH-apple-macos13.0" \
  -framework AppKit \
  -framework ServiceManagement \
  "$ROOT_DIR/Sources/NetworkMonitor/main.swift" \
  -o "$EXECUTABLE"

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$EXECUTABLE" "$APP_DIR/Contents/MacOS/NetworkMonitor"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"
cp "$ICNS_PATH" "$APP_DIR/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$APP_DIR/Contents/PkgInfo"

chmod +x "$APP_DIR/Contents/MacOS/NetworkMonitor"
codesign --force --deep --sign - "$APP_DIR"

echo "Built: $APP_DIR"
echo "Run: open \"$APP_DIR\""
