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
defaults write com.apple.TextEdit ApplePersistenceIgnoreState -bool true; defaults write com.apple.universalaccess reduceMotion -bool false; killall -HUP cfprefsd universalaccessd; sleep 2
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
say "== 1 菜单栏自动隐藏时，会不会一直挡着标签"
win Alpha 300 440 600 300 red; echo m > /tmp/m.txt; open -a TextEdit /tmp/m.txt; sleep 4; drag $(tab m.txt) $(tab Alpha); $B/Mouse hover 60 600; sleep 2; shot 1a; st "after drag, mouse away"
$B/Mouse click $(tab Alpha); sleep 1; shot 1b; st "click tab, mouse stays"; $B/Mouse hover 60 600; sleep 2; shot 1c; st "mouse away"
quitall
say "== 2 关闭一组：两个没保存的文档，取消第一个以后第二个在哪问"
open -a TextEdit; sleep 4; [ "$(grps)" = "[]" ] && { $B/Mouse cmd 45 0 0; sleep 2; }; type_in "first"; $B/Mouse cmd 45 0 0; sleep 2.5; type_in "second"; sleep 1
$B/WinCtl setframe "Untitled 2" 60 400 500 250; sleep 1; drag $(tab "Untitled 2") $(tab Untitled); $B/Mouse rclick $(tab Untitled); sleep 0.8; $B/Mouse click $(lim 20 $B/WinCtl menuitem 关闭这一组); sleep 2.5; shot 2a; key 53 2; shot 2b; $B/Mouse click $(tab "Untitled 2"); sleep 1.5; shot 2c; say "$(grps) $(run TextEdit)"
quitall
say "== 3 用户的“刘海”软件展开时，点它面板最上面一排"
cd /tmp; rm -rf lh; mkdir lh; cd lh; curl -fsSL -o l.zip https://github.com/Solomenn/liuhai-mac/releases/download/latest/LiuHai.zip && ditto -x -k l.zip .; cd - >/dev/null; ls /tmp/lh | tee -a $R; xattr -dr com.apple.quarantine /tmp/lh/LiuHai.app
three; $B/Mouse hover 60 600; open /tmp/lh/LiuHai.app; sleep 8; shot 3a
ow() { swift - <<'S'
import CoreGraphics
import Foundation
for d in CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]] { let o = d[kCGWindowOwnerName as String] as? String ?? ""; if ["WindowTabs", "LiuHai", "boringNotch", "刘海"].contains(o) {
    let r = CGRect(dictionaryRepresentation: d[kCGWindowBounds as String] as! CFDictionary)!
    print("[\(o) \(Int(r.minX)),\(Int(r.minY)),\(Int(r.width))x\(Int(r.height)) layer \(d[kCGWindowLayer as String]!)]", terminator: " ") } }
S
}
say "windows: $(ow)"
lim 6 osascript -e 'tell application "System Events" to keystroke return' >/dev/null 2>&1; sleep 1
$B/Mouse hover 512 60; $B/Mouse hover 512 12; sleep 0.4; $B/Mouse hover 514 10; sleep 2.5; shot 3b; say "opened: $(ow)"
$B/WinCtl raise Alpha; sleep 0.5; $B/Mouse hover 512 12; sleep 2; f0=$(fr)
for x in 330 380 620 700 780; do $B/Mouse hover 512 12; sleep 0.3; $B/Mouse hover 512 80; sleep 0.8; $B/Mouse hover $x 60; sleep 0.2; n=$(grep -c "strip tap" ~/Library/Logs/WindowTabs.log); $B/Mouse hover $x 24; sleep 0.3; shot 3c-$x; $B/Mouse here 0 0; sleep 1.2; say "click at $x,24 on the open panel: taken by WindowTabs $(( $(grep -c 'strip tap' ~/Library/Logs/WindowTabs.log) - n )) time(s), front $(fr)"; done
shot 3d; pkill -x LiuHai; pkill -f LiuHai.app
quitall
say "== 4 放大的组里，右键“从组里拆出来”"
win Alpha 0 60 1020 680 red; win Beta 60 100 500 250 blue; drag $(tab Beta) $(tab Alpha); menu Beta 从组里拆出来 4a; sleep 1; say "group $($B/WinCtl frame Alpha) detached $($B/WinCtl frame Beta)"; shot 4b
quitall; pkill -x WindowTabs
defaults write com.apple.universalaccess reduceMotion -bool true; killall -HUP cfprefsd universalaccessd; defaults delete com.solomenn.windowtabs testNotch; defaults delete com.solomenn.windowtabs savedGroups
lim 15 osascript -e 'tell application "System Events" to tell dock preferences to set autohide menu bar to false'
