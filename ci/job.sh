#!/bin/bash
# 一直开着的测试机每次跑这个文件（ci/keep.sh 负责编译、开权限、开好桌面 2）
# 现在做：Nu 有两个窗口、Nu2 在 Nu 下面一点 → 点 Nu2 标签上的 ×，看这一下点击送去了哪里
cd "$(dirname "$0")/.."; B=build; S=shots
pkill -x WindowTabs; pkill -f DummyWin; $B/WinCtl closeall com.apple.finder; sleep 1
defaults delete com.solomenn.windowtabs savedGroups; defaults write com.solomenn.windowtabs autoJoin -bool false
open $B/WindowTabs.app; sleep 3
at() { python3 - "$1" "$2" <<'P'
import subprocess,sys
P
cat > /tmp/at.swift <<'W'
import Cocoa
let x = Double(CommandLine.arguments[1])!, y = Double(CommandLine.arguments[2])!
let l = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]
for w in l { let r = CGRect(dictionaryRepresentation: w[kCGWindowBounds as String] as! CFDictionary)!
 if r.insetBy(dx: -12, dy: -12).contains(CGPoint(x: x, y: y)) { print("   ", w[kCGWindowOwnerName as String] ?? "", w[kCGWindowName as String] ?? "", "layer", w[kCGWindowLayer as String]!, r, "id", w[kCGWindowNumber as String]!) } }
let h = NSScreen.screens[0].frame.height
print("    hit window id", NSWindow.windowNumber(at: NSPoint(x: x, y: h - y), belowWindowWithWindowNumber: 0))
W
[ -x /tmp/at ] || swiftc /tmp/at.swift -o /tmp/at; /tmp/at $1 $2; }
{
for y in 336 330 300; do
  $B/DummyWin Nu 300 436 700 243 green second & sleep 5
  $B/WinCtl setframe Nu 300 57 700 275; $B/WinCtl setframe Nu2 210 346 400 332; sleep 1
  $B/WinCtl raise Nu2; sleep 0.8
  G=$(python3 -c "import json;[print(int(t['x']+t['w']-16),int(t['y']+t['h']/2)) for g in json.load(open('/tmp/windowtabs-state.json'))['groups'] for t in g['tabs'] if t['title']=='Nu2']")
  echo "== round $y: click $G, front window $($B/WinCtl front x)"; at $G
  screencapture -x $S/nu-$y.png
  $B/Mouse hover $G; sleep 0.5; $B/Mouse click $G; sleep 2
  echo "   Nu2 tabs after click: $(python3 ci/state.py count Nu2), front $($B/WinCtl front x)"
  pkill -f DummyWin; sleep 1.5
done; } > $S/result.txt 2>&1
cp ~/Library/Logs/WindowTabs.log $S/
