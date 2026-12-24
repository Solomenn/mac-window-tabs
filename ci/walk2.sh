#!/bin/bash
# 走平时不常见的情况，每一步截图（检查操作逻辑用），不判断对错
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
say "== A 没保存的文档在组里：点 ×，取消，之后标签还在不在、程序会不会又来问"
open -a TextEdit; sleep 4; [ "$(untitled)" = none ] && { key 53 1; doc; }; win Alpha 300 440 700 300 red; drag $(tab Alpha) $(tab "$(untitled)"); $B/Mouse click $(tab "$(untitled)"); sleep 1; $B/Mouse click 600 250; type_in "hello there"; sleep 1; say "$(grps)"
menu "$(untitled)" 固定成图标; menu "$(untitled)" 取消固定
$B/Mouse click $(btn "$(untitled)" 16); sleep 2; shot A1; key 53 0.6; shot A2; sleep 2.5; shot A3; say "x then esc: TextEdit $(run TextEdit) $(grps)"; key 53 1.5; shot A4; say "esc again: TextEdit $(run TextEdit) $(grps)"
U=$(untitled); if [ "$U" != none ]; then $B/WinCtl minimize "$U"; sleep 2; say "minimized: $(grps)"; $B/WinCtl restore "$U"; sleep 2.5; say "restored within 1 minute: $(grps)"; fi
quitall
say "== C 两个 200 宽的标签，双击第一个的 ×"
win Alpha 300 440 700 300 red; win Beta 60 100 500 250 blue; drag $(tab Beta) $(tab Alpha); say "$(grps)"; F=$(python3 -c "import json;print(json.load(open('$J'))['groups'][0]['tabs'][0]['title'])"); $B/WinCtl raise $F; sleep 1; read X Y < <(btn $F 16); $B/Mouse clicks $X $Y $X $Y 250; sleep 3; say "double click x (250 ms): $(grps)"
quitall
win Alpha 300 440 700 300 red; win Beta 60 100 500 250 blue; drag $(tab Beta) $(tab Alpha); $B/WinCtl raise $F; sleep 1; read X Y < <(btn $F 16); $B/Mouse clicks $X $Y $X $Y 450; sleep 3; say "double click x (450 ms): $(grps)"
quitall
say "== B 有一组时打开“文本编辑”，它先弹出打开文件的对话框"
win Alpha 300 440 700 300 red; win Beta 60 100 500 250 blue; drag $(tab Beta) $(tab Alpha); say "$(grps)"; open -a TextEdit; sleep 4; shot B1; say "TextEdit opened: $(grps)"; $B/Mouse cmd 31 0 0; sleep 3; shot B2; say "cmd-O: $(grps)"
quitall
say "== P 桌面 2 上的一组：回到桌面 1，重开 WindowTabs，再去桌面 2"
$B/WinCtl closeall com.apple.finder; $B/Mouse ctrl 124 0 0; sleep 3; win Alpha 300 440 700 300 red; win Beta 60 100 500 250 blue; drag $(tab Beta) $(tab Alpha); say "desktop 2: $(grps)"; shot P1; $B/Mouse ctrl 123 0 0; sleep 3; say "desktop 1: $(grps)"; pkill -x WindowTabs; sleep 1; open $B/WindowTabs.app; sleep 3.5; say "restarted: $(grps)"; $B/Mouse ctrl 124 0 0; sleep 3.5; say "back on desktop 2: $(grps)"; shot P2; $B/Mouse ctrl 123 0 0; sleep 2
say "== A 没保存的文档点 ×，再点取消（esc）"
open -a TextEdit /tmp/one.txt; sleep 4; $B/WinCtl setframe one.txt 300 38 700 400; sleep 1; $B/Mouse click 600 300; type_in "xx"; $B/Mouse cmd 45 0 0; sleep 2.5; $B/WinCtl setframe one.txt 300 38 700 400; say "$(grps)"
T=$(python3 -c "import json;print([t['title'] for g in json.load(open('$J'))['groups'] for t in g['tabs'] if t['title']!='one.txt'][0])"); type_in "not saved"; sleep 1; shot A0
$B/Mouse click $(btn "$T" 16); sleep 2; shot A1; key 53 2; shot A2; say "after x + esc: TextEdit $(run TextEdit) $(grps)"; sleep 2; shot A3
$B/WinCtl raise "$T"; sleep 1; $B/WinCtl minimize "$T"; sleep 2; say "minimized: $(grps)"; $B/WinCtl restore "$T"; sleep 2; say "restored: $(grps)"
say "== A' 只剩一个没保存的文档：点 × 再取消"
quitall; open -a TextEdit; sleep 3; [ "$(grps)" = "[]" ] && { $B/Mouse cmd 45 0 0; sleep 3; }; $B/Mouse click 500 400; type_in "abc"; sleep 1; T=$(python3 -c "import json;print(json.load(open('$J'))['groups'][0]['tabs'][0]['title'])")
$B/Mouse click $(btn "$T" 16); sleep 2; shot A4; key 53 1; shot A5; sleep 2; say "single: TextEdit $(run TextEdit) $(grps)"; key 53 1; shot A6
say "== B 打开文件的对话框"; $B/Mouse cmd 31 0 0; sleep 3; say "open panel: $(grps)"; shot B1; key 53 1
quitall
say "== C 双击 ×"; three; say "$(grps) front $(fr)"; $B/WinCtl raise Alpha; sleep 1; read X Y < <(btn Alpha 16); $B/Mouse clicks $X $Y $X $Y 160; sleep 3; say "double click x on Alpha: $(grps)"; shot C1
quitall
say "== E 改名改到一半"; three; $B/Mouse cmdclick $(tab Alpha); sleep 0.6; type_in "Half"; $B/Mouse chord 124 0 0; sleep 1.5; shot E1; say "ctrl-opt-right while renaming: $(grps) front $(fr)"; key 53
$B/Mouse cmdclick $(tab Beta); sleep 0.6; type_in "Bee"; $B/Mouse cmd 13 0 0; sleep 1.5; shot E2; say "cmd-W while renaming: $(grps) front $(fr)"; for w in Alpha Beta Gam; do $B/WinCtl unhide $w; done; sleep 2; say "unhidden: $(grps)"
W=$(python3 -c "import json;print(json.load(open('$J'))['groups'][0]['tabs'][-1]['title'])"); $B/Mouse cmdclick $(tab "$W"); sleep 0.6; type_in "A very very long name for one tab that does not fit"; key 36 1.5; shot E3; say "$(grps)"
quitall
say "== F 收起一个窗口后点程序坞图标"
open -n $B/DummyApp.app --args Kim 300 300 500 300 green second; sleep 7; $B/WinCtl setframe Kim 60 420 480 260; $B/WinCtl setframe Kim2 500 120 480 260; sleep 1; $B/WinCtl raise Kim2; sleep 1; $B/Mouse click $(btn Kim2 34); sleep 2.5; say "minus Kim2: $(grps)"; shot F1
read X Y < <($B/DockPos DummyApp last); $B/Mouse click $X $Y; sleep 2; say "dock click 1: $(grps) hidden=$($B/WinCtl hidden Kim) mini=$($B/WinCtl minimized Kim2)"; shot F2; $B/Mouse click $X $Y; sleep 2; say "dock click 2: $(grps) hidden=$($B/WinCtl hidden Kim) mini=$($B/WinCtl minimized Kim2)"; shot F3
pkill -x DummyApp; sleep 1
say "== G 拖到一半窗口没了"; three; read X Y < <(tab Gam); $B/Mouse down $X $Y; $B/Mouse move $X $((Y+60)); $B/Mouse move $X $((Y+200)); sleep 0.3; pkill -f "DummyWin Gam"; sleep 1.5; shot G1; $B/Mouse up $X $((Y+200)); sleep 1; shot G2; say "killed while dragging: $(grps)"; $B/Mouse click $(tab Alpha); sleep 1; say "then click Alpha: front $(fr)"
say "== I 有窗口收起时重开 WindowTabs"; win Gam 60 100 500 250 green; drag $(tab Gam) $(tab Alpha); say "$(grps)"; $B/WinCtl minimize Beta; sleep 1.5; $B/WinCtl hide Gam; sleep 1.5; say "away: $(grps)"; pkill -x WindowTabs; sleep 1; open $B/WindowTabs.app; sleep 3; $B/WinCtl restore Beta; sleep 1.5; $B/WinCtl unhide Gam; sleep 2; say "after restart and back: $(grps)"; shot I1
quitall
say "== K 14 个标签"; win T1 300 440 500 300 blue; win T2 60 60 400 250 blue; drag $(tab T2) $(tab T1); for i in 3 4 5 6 7 8 9 10 11 12 13 14; do win T$i 60 60 400 250 blue; done; say "$(grps)"; $B/Mouse hover 60 650; sleep 1; shot K1; python3 -c "import json;[print([(t['title'],int(t['x']),int(t['w'])) for t in g['tabs']]) for g in json.load(open('$J'))['groups']]" >> $R; $B/Mouse click $(tab T14); sleep 1; say "click T14: front $(fr)"
quitall
say "== M 全屏再退出"; open -a TextEdit /tmp/one.txt; sleep 3; win Alpha 300 440 700 300 red; drag $(tab Alpha) $(tab one.txt); say "$(grps)"; $B/WinCtl fullscreen one.txt; sleep 4; shot M1; say "fullscreen: $(grps)"; $B/WinCtl unfullscreen one.txt; sleep 4; shot M2; say "back: $(grps) $($B/WinCtl frame one.txt) $($B/WinCtl frame Alpha)"
quitall
say "== D 顶上那排里图标的名字；右键菜单开着时点别的标签"; three; menu Beta 固定成图标; $B/Mouse hover 60 600; sleep 0.5; $B/Mouse hover $(tab Beta); sleep 1.2; shot D1; $B/Mouse rclick $(tab Alpha); sleep 0.8; shot D2; $B/Mouse click $(tab Gam); sleep 1; shot D3; say "menu open, click Gam: front $(fr)"; $B/Mouse click $(tab Gam); sleep 1; say "again: front $(fr)"
say "== N 长按不动再松开"; $B/Mouse down $(tab Alpha); sleep 1.2; $B/Mouse up $(tab Alpha); sleep 1; say "long press Alpha: front $(fr)"
say "== O 程序卡住时点它的标签、点 ×"; P=$(pgrep -f "DummyWin Beta"); kill -STOP $P; $B/Mouse click $(tab Beta); sleep 1; $B/Mouse click $(tab Gam); sleep 1.5; say "stuck Beta, then Gam: front $(fr)"; kill -CONT $P; sleep 2; say "Beta wakes up: front $(fr)"
quitall; pkill -x WindowTabs
defaults delete com.solomenn.windowtabs testNotch; defaults delete com.solomenn.windowtabs savedGroups; defaults delete com.solomenn.windowtabs pinnedApps; lim 15 osascript -e 'tell application "System Events" to tell dock preferences to set autohide menu bar to false'
