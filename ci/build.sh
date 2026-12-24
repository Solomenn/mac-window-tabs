#!/bin/bash
# 编译 WindowTabs.app（Apple 芯片和 Intel 芯片的 Mac 都能运行），再编译测试工具
set -euo pipefail
cd "$(dirname "$0")/.."
rm -rf build && mkdir -p build

for ARCH in arm64 x86_64; do
  swiftc -O -parse-as-library -target "$ARCH-apple-macos13" Sources/WindowTabs.swift -o "build/arch-$ARCH"
done

APP=build/WindowTabs.app
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create -output "$APP/Contents/MacOS/WindowTabs" build/arch-arm64 build/arch-x86_64
cp Info.plist "$APP/Contents/Info.plist"
cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"   # 图标
codesign --force --deep -s - --identifier com.solomenn.windowtabs "$APP"

swiftc -O -parse-as-library ci/DummyWin.swift -o build/DummyWin
swiftc -O -parse-as-library ci/Mouse.swift -o build/Mouse
swiftc -O -parse-as-library ci/DockPos.swift -o build/DockPos
swiftc -O -parse-as-library ci/WinCtl.swift -o build/WinCtl
swiftc -O -parse-as-library ci/HotKeyHog.swift -o build/HotKeyHog
swiftc -O ci/SpaceAdd.swift -o build/SpaceAdd
swiftc -O ci/Bars.swift -o build/Bars

# 测试用：把 DummyWin 包成一个正经的 .app（模拟微信这类程序，系统会给它发"重新打开"的通知）
mkdir -p build/DummyApp.app/Contents/MacOS
cp build/DummyWin build/DummyApp.app/Contents/MacOS/DummyApp
cat > build/DummyApp.app/Contents/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>DummyApp</string>
<key>CFBundleIdentifier</key><string>com.solomenn.dummyapp</string>
<key>CFBundleName</key><string>DummyApp</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PLIST
codesign --force -s - build/DummyApp.app

# 测试用：再包一个 DummyPsi.app（程序坞里单独一个图标，点它时不会点到 DummyApp 别的进程）
mkdir -p build/DummyPsi.app/Contents/MacOS
cp build/DummyWin build/DummyPsi.app/Contents/MacOS/DummyPsi
sed -e 's/DummyApp/DummyPsi/g' -e 's/com.solomenn.dummyapp/com.solomenn.dummypsi/' build/DummyApp.app/Contents/Info.plist > build/DummyPsi.app/Contents/Info.plist
codesign --force -s - build/DummyPsi.app
