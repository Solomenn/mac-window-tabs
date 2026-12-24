#!/bin/bash
# 走新加的东西和没走到的地方，每一步截图（检查操作逻辑用），不判断对错
cd "$(dirname "$0")/.."
B=$PWD/build; S=$PWD/shots; J=/tmp/windowtabs-state.json; R=$S/walk.txt; mkdir -p $S; : > $R
say() { echo "$@" | tee -a $R; }
shot() { screencapture -x "$S/w-$1.png"; }
tab() { python3 ci/state.py tab "$1"; }
btn() { python3 -c "import json;[print(int(t['x']+t['w']-$2),int(t['y']+t['h']/2)) for g in json.load(open('$J'))['groups'] for t in g['tabs'] if t['title']=='$1']" | head -1; }
grps() { python3 -c "import json;print([[t['title']+('*' if t['pinned'] else '') for t in g['tabs']] for g in json.load(open('$J'))['groups']])"; }
win() { $B/DummyWin "$@" > /dev/null 2>&1 & sleep 2.5; }
lim() { local s=$1; shift; perl -e 'alarm shift; exec @ARGV' "$s" "$@"; }
type_in() { lim 20 osascript -e "tell application \"System Events\" to keystroke \"$1\"" > /dev/null 2>&1; sleep 0.4; }
drag() { $B/Mouse down $1 $2; for i in 1 2 3 4 5 6; do $B/Mouse move $(( $1 + ($3 - $1) * i / 6 )) $(( $2 + ($4 - $2) * i / 6 )); sleep 0.05; done; [ -n "$5" ] && { sleep 0.4; shot "$5"; }; [ "$6" = esc ] && { $B/Mouse key 53 0 0; sleep 0.5; shot "$5-esc"; }; $B/Mouse up $3 $4; sleep 1.5; }
menu() { $B/Mouse rclick $(tab "$1"); sleep 0.8; [ -n "$3" ] && shot "$3"; local at=$(lim 20 $B/WinCtl menuitem "$2"); [ -z "$at" ] || [ "$at" = none ] && { say "no item $2"; $B/Mouse key 53 0 0; return; }; $B/Mouse click $at; sleep 1.2; }
pkill -f DummyWin; pkill -x WindowTabs; pkill -x TextEdit; sleep 1
for k in savedGroups pinnedWindows pinnedApps testPinAll tabNames testNotch noAutoJoin noTabDerived; do defaults delete com.solomenn.windowtabs $k 2>/dev/null; done
$B/WinCtl closeall com.apple.finder
$B/WinCtl closeall com.apple.finder; defaults write com.solomenn.windowtabs testNotch "452,572,38"
lim 15 osascript -e 'tell application "System Events" to tell dock preferences to set autohide menu bar to true'; sleep 3
rm -f ~/Library/Logs/WindowTabs.log; open $B/WindowTabs.app; sleep 3
run() { pgrep -x "$1" > /dev/null && echo RUNNING || echo QUIT; }
fr() { $B/WinCtl front x; }
key() { $B/Mouse key $1 0 0; sleep ${2:-1}; }
quitall() { pkill -f DummyWin; pkill -9 -x TextEdit; sleep 1.5; }
three() { win Alpha 300 440 700 300 red; win Beta 60 100 500 250 blue; drag $(tab Beta) $(tab Alpha); win Gam 60 100 500 250 green; drag $(tab Gam) $(tab Alpha); }
echo one > /tmp/one.txt; echo two > /tmp/two.txt
defaults write com.apple.TextEdit NSQuitAlwaysKeepsWindows -bool false; defaults write com.apple.TextEdit ApplePersistenceIgnoreState -bool true; rm -rf ~/Library/Saved\ Application\ State/com.apple.TextEdit.savedState ~/Library/Containers/com.apple.TextEdit/Data/Library/Saved\ Application\ State; defaults delete com.solomenn.windowtabs pinnedApps 2>/dev/null
doc() { $B/Mouse cmd 45 0 0; sleep 3; }
untitled() { python3 -c "import json;print(([t['title'] for g in json.load(open('$J'))['groups'] for t in g['tabs'] if t['title'].startswith('Untitled')] or ['none'])[0])"; }
defaults write com.apple.TextEdit ApplePersistenceIgnoreState -bool true; defaults write com.apple.universalaccess reduceMotion -bool false; sleep 1
own() { swift - <<'S'
import CoreGraphics
import Foundation
for d in CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]] where (d[kCGWindowOwnerName as String] as? String) == "WindowTabs" {
    let r = CGRect(dictionaryRepresentation: d[kCGWindowBounds as String] as! CFDictionary)!
    print("[\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width))x\(Int(r.height)) layer \(d[kCGWindowLayer as String]!) alpha \(d[kCGWindowAlpha as String]!)]", terminator: " ")
}
S
}
st() { say "$1: pref=$(defaults read -g _HIHideMenuBar 2>&1) $(lim 10 osascript -e 'tell application "System Events" to tell dock preferences to get autohide menu bar' 2>&1) | $(grep -E 'menu bar shown|menuBarOnScreen' ~/Library/Logs/WindowTabs.log | tail -2 | sed 's/.*_HIHide/_HIHide/' | tr '\n' '|')"; }
lim 15 osascript -e 'tell application "System Events" to tell dock preferences to set autohide menu bar to false'; sleep 1; defaults write -g _HIHideMenuBar -bool true; killall SystemUIServer ControlCenter Dock; sleep 5
lim 15 osascript -e 'tell application "System Events" to tell dock preferences to set autohide menu bar to true'; sleep 4; say "autohide pref: $(defaults read -g _HIHideMenuBar)"
say "== 3 屏幕最顶上有一块别的软件的面板（和“刘海”展开时一样：640x190、层级是菜单栏上面 3 层），点面板最上面一排"
cat > /tmp/panel.swift <<'S'
import AppKit
final class V: NSView {
    override func draw(_ r: NSRect) { NSColor.black.setFill(); bounds.fill(); NSColor.systemOrange.setFill(); for x in stride(from: 40, to: 640, by: 80) { NSRect(x: x, y: Int(bounds.height) - 34, width: 40, height: 24).fill() } }
    override func mouseDown(with e: NSEvent) { print("panel got click at \(Int(e.locationInWindow.x) + 192)"); fflush(stdout) }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
}
let app = NSApplication.shared; app.setActivationPolicy(.accessory)
let s = NSScreen.main!.frame
let w = NSPanel(contentRect: NSRect(x: 192, y: s.maxY - 190, width: 640, height: 190), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
w.level = .mainMenu + 3; w.contentView = V(frame: NSRect(x: 0, y: 0, width: 640, height: 190)); w.setFrameOrigin(NSPoint(x: 192, y: s.maxY - 190)); w.orderFrontRegardless()
app.run()
S
swiftc -o /tmp/panel /tmp/panel.swift 2>/dev/null
three; say "$(grps) front $(fr)"; $B/Mouse hover 60 600; sleep 1; shot 3a; /tmp/panel > /tmp/panel.txt & PP=$!; sleep 2; shot 3b
for x in 332 412 592 672 742; do f0=$(fr); n=$(grep -c "panel got" /tmp/panel.txt); $B/Mouse click $x 24; sleep 1; say "click $x,24: panel got it $(( $(grep -c 'panel got' /tmp/panel.txt) - n )) time(s), front $f0 -> $(fr)"; done
shot 3c; $B/Mouse click 742 120; sleep 0.5; say "click 742,120: $(tail -1 /tmp/panel.txt)"; kill $PP; quitall
say "== 4 放大的组里，右键“从组里拆出来”"
win Alpha 0 60 1020 680 red; win Beta 60 100 500 250 blue; drag $(tab Beta) $(tab Alpha); sleep 1; say "$(grps)"; menu Beta 从组里拆出来 4a; sleep 1.5; say "group $($B/WinCtl frame Alpha), detached $($B/WinCtl frame Beta)"; shot 4b
quitall
say "== 5 把第三个组的标签拖到两个标签中间"
three; win Del 60 60 400 250 gray; say "$(grps)"; menu Del 从组里拆出来; sleep 1; $B/WinCtl setframe Del 60 420 400 250; sleep 1; read X Y < <(tab Alpha); drag $(tab Del) $((X-60)) $Y 5a; say "dropped on the left part of Alpha: $(grps)"; shot 5b
quitall; pkill -x WindowTabs
defaults write com.apple.universalaccess reduceMotion -bool true; defaults delete com.solomenn.windowtabs testNotch; defaults delete com.solomenn.windowtabs savedGroups
lim 15 osascript -e 'tell application "System Events" to tell dock preferences to set autohide menu bar to false'
