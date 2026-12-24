#!/bin/bash
# 一直开着的测试机每次跑这个文件（ci/keep.sh 负责编译、开权限、开好桌面 2）
# 现在做：给 WindowTabs 加了图标（程序本身没改）→ 装上，看系统显示的图标对不对、程序能不能正常打开 → 都对就换到 Releases 里
cd "$(dirname "$0")/.."; S=$PWD/shots
pkill -x WindowTabs; pkill -f DummyWin
codesign --verify --deep --strict build/WindowTabs.app || { echo "bad signature" > $S/result.txt; exit 1; }
( cd build && rm -f WindowTabs.zip && ditto -c -k --keepParent WindowTabs.app WindowTabs.zip )
WT_ZIP=$PWD/build/WindowTabs.zip WT_NOOPEN=1 bash install.sh > $S/install.txt 2>&1
cat > /tmp/icon.swift <<'W'
import Cocoa
let i = NSWorkspace.shared.icon(forFile: CommandLine.arguments[1]); i.size = NSSize(width: 256, height: 256)
try! NSBitmapImageRep(data: i.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
W
swift /tmp/icon.swift /Applications/WindowTabs.app $S/icon-shown.png
open build/WindowTabs.app; build/DummyWin Alpha 300 440 700 300 red > /dev/null 2>&1 & sleep 7
n=$(python3 ci/state.py count Alpha); screencapture -x $S/run.png; pkill -f DummyWin
echo "Alpha tabs: $n (want 1)" > $S/result.txt
[ "$n" = 1 ] && [ -s build/WindowTabs.app/Contents/Resources/AppIcon.icns ] \
  && gh release upload latest build/WindowTabs.zip --clobber --repo Solomenn/mac-window-tabs && echo "release: uploaded" >> $S/result.txt || echo "release: failed" >> $S/result.txt
