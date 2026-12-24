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
say "== 1 拖到第一个标签的左半边松手，排在哪"
three; say "$(grps)"; win Delta 60 100 500 250 gray 
F=$(python3 -c "import json;g=max(json.load(open('$J'))['groups'],key=lambda g:len(g['tabs']));t=g['tabs'][0];print(int(t['x']+12),int(t['y']+13))"); say "after open: $(grps)"
menu Delta 从组里拆出来; sleep 1; say "detached: $(grps) $($B/WinCtl frame Delta) group $($B/WinCtl frame Alpha)"; shot 1a
F=$(python3 -c "import json;g=max(json.load(open('$J'))['groups'],key=lambda g:len(g['tabs']));t=g['tabs'][0];print(int(t['x']+12),int(t['y']+13))"); $B/WinCtl setframe Delta 60 420 500 250; sleep 1; drag $(tab Delta) $F 1b; say "dropped on the left edge of the first tab: $(grps)"; shot 1c
say "own windows: $(own)"
say "== 2 很快地连着做：合并、换位置、关、切换；之后有没有残留"
for k in 1 2 3; do A=$(python3 -c "import json;g=max(json.load(open('$J'))['groups'],key=lambda g:len(g['tabs']));print(' '.join(f\"{int(t['x']+t['w']/2)} {int(t['y']+13)}\" for t in g['tabs'][:4]))"); $B/Mouse clicks $A 90; $B/Mouse fastdrag $(tab Alpha) $(tab Gam); done; menu Gam 关闭标签; $B/Mouse clicks $(tab Alpha) $(tab Beta) 90; sleep 2; shot 2a; say "$(grps) front $(fr)"; say "own windows: $(own)"
say "== 3 ⌘⇧D 藏起整组，再叫回来"
$B/Mouse cmdshift 2 0 0; sleep 2; shot 3a; say "hidden: $(grps)"; $B/Mouse cmdshift 2 0 0; sleep 2.5; say "back: $(grps)"; shot 3b
quitall
say "== 4 关闭这一组，里面有两个没保存的文档"
open -a TextEdit; sleep 4; [ "$(grps)" = "[]" ] && { $B/Mouse cmd 45 0 0; sleep 2; }; type_in "first"; $B/Mouse cmd 45 0 0; sleep 2.5; type_in "second"; sleep 1; say "$(grps)"
read U V < <(python3 -c "import json;t=[t for g in json.load(open('$J'))['groups'] for t in g['tabs']];print(t[0]['title'].replace(' ','_'),t[1]['title'].replace(' ','_'))"); U=${U//_/ }; V=${V//_/ }
$B/WinCtl setframe "$V" 60 400 500 250; sleep 1; drag $(tab "$V") $(tab "$U"); say "$(grps)"; $B/Mouse rclick $(tab "$U"); sleep 0.8; $B/Mouse click $(lim 20 $B/WinCtl menuitem 关闭这一组); sleep 2.5; shot 4a; key 53 1.5; shot 4b; key 53 1.5; shot 4c; say "after two esc: TextEdit $(run TextEdit) $(grps)"
quitall
say "== 5 菜单里把一个软件加进“不挂标签的程序”，再去掉"
open -n $B/DummyApp.app --args Kim 300 440 600 300 green; sleep 4; say "$(grps)"
bar() { $B/Mouse hover 850 300; $B/Mouse hover 850 0; sleep 1; $B/Mouse click 778 14; sleep 1; }
bar; shot 5a; at=$(lim 20 $B/WinCtl menuitem 不挂标签的程序); say "item: $at"; [ -n "$at" ] && [ "$at" != none ] && { $B/Mouse hover $at; sleep 1.5; shot 5b; a2=$(lim 20 $B/WinCtl menuitem DummyApp); say "app item: $a2"; [ "$a2" != none ] && [ -n "$a2" ] && $B/Mouse click $a2; sleep 2; shot 5c; say "added: $(grps)"; }
$B/Mouse key 53 0 0; $B/Mouse key 53 0 0; pkill -x DummyApp; defaults delete com.solomenn.windowtabs noAutoJoin 2>/dev/null; sleep 1
say "== 6 有存储面板（从标题栏拉下来的）时，点别的标签再回来"
echo z > /tmp/z.txt; open -a TextEdit /tmp/z.txt; sleep 4; win Alpha 300 440 600 300 red; drag $(tab Alpha) $(tab z.txt); $B/Mouse click $(tab z.txt); sleep 1; $B/Mouse cmdshift 1 0 0; sleep 2.5; shot 6a; say "$(grps)"; $B/Mouse click $(tab Alpha); sleep 1.5; $B/Mouse click $(tab z.txt); sleep 1.5; shot 6b; say "front $(fr) $(grps)"
quitall
say "== 7 切换时旧窗口的位置；组里拖大窗口时标签跟不跟"
three; $B/WinCtl raise Alpha; sleep 1; read a b c d < <($B/WinCtl frame Alpha); $B/Mouse down $((a+c-1)) $((b+d-1)); for i in 1 2 3 4; do $B/Mouse move $((a+c-1-40*i)) $((b+d-1+20*i)); sleep 0.08; done; shot 7a; $B/Mouse up $((a+c-161)) $((b+d+79)); sleep 1.5; shot 7b; say "$($B/WinCtl frame Alpha) $($B/WinCtl frame Beta) $($B/WinCtl frame Gam)"
$B/Mouse hover $(tab Beta); sleep 0.5; $B/Mouse dclick $(tab Beta); sleep 1.5; shot 7c; say "double click on tab Beta: front $(fr) $(grps)"
quitall; pkill -x WindowTabs; sleep 1
say "== 8 没有权限时第一次打开（换一个系统没见过的程序编号）"
rm -rf /tmp/First; mkdir /tmp/First; cp -R $B/WindowTabs.app /tmp/First/; /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier com.test.first$RANDOM" /tmp/First/WindowTabs.app/Contents/Info.plist; codesign --force --deep -s - /tmp/First/WindowTabs.app
lim 15 osascript -e 'tell application "System Events" to tell dock preferences to set autohide menu bar to false'; defaults delete com.solomenn.windowtabs testNotch; sleep 3
win Alpha 300 380 600 300 red; rm -f ~/Library/Logs/WindowTabs.log; open /tmp/First/WindowTabs.app; sleep 6; shot 8a; $B/Mouse click 778 14; sleep 1; shot 8b; key 53; tail -5 ~/Library/Logs/WindowTabs.log >> $R
quitall; pkill -x WindowTabs; pkill -x UserNotificationCenter; pkill -x universalAccessAuthWarn
defaults write com.apple.universalaccess reduceMotion -bool true; killall -HUP cfprefsd universalaccessd
defaults delete com.solomenn.windowtabs savedGroups
