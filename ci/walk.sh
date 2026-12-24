#!/bin/bash
# 照用户的做法把 WindowTabs 走一遍，每一步截图（检查操作逻辑用），不判断对错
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
open $B/WindowTabs.app; sleep 3
win Alpha 60 420 460 250 red; win Beta 480 330 460 250 blue
shot 01-two
drag $(tab Beta) $(tab Alpha) 02-merge-over; say "merged: $(grps)"; shot 03-merged
# 反悔：拖出去的途中按 esc
read X Y < <(tab Beta); drag $X $Y $((X+80)) $((Y+260)) 04-pull esc; say "after esc then release: $(grps)"; shot 05-after-esc
drag $(tab Beta) $(tab Alpha); say "again: $(grps)"
# 停在后面那个标签上
$B/Mouse hover $(tab Alpha); sleep 1.5; shot 06-hover-back
menu Alpha 重命名标签… 07-menu; shot 08-rename-dialog; $B/Mouse key 53 0 0; sleep 1; shot 08b-dialog-esc
$B/Mouse cmdclick $(tab Alpha); sleep 0.8; shot 09-rename-inline; type_in Work; $B/Mouse key 36 0 0; sleep 1.2; say "renamed: $(grps)"
menu Work 固定成图标; menu Beta 固定成图标; $B/Mouse hover 700 650; sleep 1; shot 10-two-pinned
read X Y < <(tab Beta); $B/Mouse hover $X $Y; sleep 2.5; shot 11-pinned-hover
$B/Mouse cmdclick $X $Y; sleep 0.8; shot 12-rename-pinned; type_in Mail; $B/Mouse key 36 0 0; sleep 1.2; shot 13-renamed-pinned; say "renamed pinned: $(grps)"
menu Mail 取消固定; menu Work 取消固定
# 右键"关闭标签"和标签上的 × 比一比：程序还在不在
pgrep -f "DummyWin Beta" >/dev/null && say "Beta running before menu close"
menu Mail 关闭标签; sleep 2; say "menu close tab: Beta process $(pgrep -f 'DummyWin Beta' >/dev/null && echo RUNNING || echo QUIT)"
win Gamma 480 330 460 250 green; $B/WinCtl raise Gamma; sleep 1
$B/Mouse click $(btn Gamma 16); sleep 2; say "x: Gamma process $(pgrep -f 'DummyWin Gamma' >/dev/null && echo RUNNING || echo QUIT)"
# 没保存的文档点 ×
pkill -f DummyWin; sleep 1
open -a TextEdit; sleep 3; $B/Mouse cmd 45 0 0; sleep 3; type_in "not saved yet"; sleep 1; say "textedit: $(grps)"; shot 14-textedit
T=$(python3 -c "import json;print(json.load(open('$J'))['groups'][0]['tabs'][0]['title'])"); $B/Mouse click $(btn "$T" 16); sleep 3; shot 15-x-unsaved; say "x unsaved: TextEdit $(pgrep -x TextEdit >/dev/null && echo RUNNING || echo QUIT) $(grps)"
pkill -9 -x TextEdit; sleep 1
# 一组 8 个标签
W=(One Two Three Four Five Six Seven Eight)
for w in ${W[@]}; do win $w 100 300 620 320 blue; $B/WinCtl raise $w; [ $w != One ] && { $B/WinCtl setframe $w 300 420 500 250; sleep 0.8; drag $(tab $w) $(tab One); }; done
say "eight: $(grps)"; $B/Mouse hover $(tab Three); sleep 1; shot 16-eight
# 访达：默认在"不自动加入组的程序"名单里
pkill -f DummyWin; sleep 1; open /Applications; sleep 3; shot 17-finder; say "finder: $(grps)"
# 菜单栏图标的菜单
P=$(lim 20 osascript -e 'tell application "System Events" to tell process "WindowTabs" to get position of menu bar item 1 of menu bar 2' 2>&1 | tr -d ','); say "status item at $P"
set -- $P; $B/Mouse click $(($1+12)) $(($2+10)); sleep 1; shot 18-status-menu
at=$(lim 20 $B/WinCtl menuitem 不自动加入组的程序); say "item $at"; $B/Mouse hover $at; sleep 1.5; shot 19-submenu
$B/Mouse key 53 0 0; sleep 0.3; $B/Mouse key 53 0 0; sleep 0.5; $B/WinCtl closeall com.apple.finder
# 深色外观
win Alpha 60 420 460 250 red; win Beta 480 330 460 250 blue
lim 15 osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to true' >> $R 2>&1; sleep 2; shot 20-dark
lim 15 osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to false' >/dev/null 2>&1
# 第一次打开：还没有辅助功能权限
pkill -x WindowTabs; sleep 1; sudo tccutil reset Accessibility com.solomenn.windowtabs >> $R 2>&1; tccutil reset Accessibility com.solomenn.windowtabs >> $R 2>&1
open $B/WindowTabs.app; sleep 5; shot 21-first-run
P=$(python3 -c "print('')"); sudo python3 ci/grant.py "$PWD" > /dev/null 2>&1; sleep 6; shot 22-granted; say "granted: $(grps)"
pkill -f DummyWin; pkill -x WindowTabs
