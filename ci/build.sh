#!/bin/bash
# 编译 WindowTabs.app（Apple 芯片和 Intel 芯片的 Mac 都能运行），再编译两个测试工具
set -euo pipefail
cd "$(dirname "$0")/.."
rm -rf build && mkdir -p build

for ARCH in arm64 x86_64; do
  swiftc -O -parse-as-library -target "$ARCH-apple-macos13" Sources/WindowTabs.swift -o "build/arch-$ARCH"
done

APP=build/WindowTabs.app
mkdir -p "$APP/Contents/MacOS"
lipo -create -output "$APP/Contents/MacOS/WindowTabs" build/arch-arm64 build/arch-x86_64
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --deep -s - --identifier com.solomenn.windowtabs "$APP"

swiftc -O -parse-as-library ci/DummyWin.swift -o build/DummyWin
swiftc -O -parse-as-library ci/Mouse.swift -o build/Mouse
swiftc -O -parse-as-library ci/DockPos.swift -o build/DockPos
swiftc -O -parse-as-library ci/WinCtl.swift -o build/WinCtl
