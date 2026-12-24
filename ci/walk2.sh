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
win Alpha 60 420 460 250 red; win Beta 480 330 460 250 blue; drag $(tab Beta) $(tab Alpha)
key_focus() { osascript -e 'tell application "System Events" to get name of first process whose frontmost is true' 2>&1; }
# 改名弹窗：esc 关不关得掉；关掉以后，原来的窗口还是不是正在用的
say "frontmost before dialog: $(lim 10 osascript -e 'tell application "System Events" to get name of first process whose frontmost is true' 2>&1)"
menu Alpha 重命名标签…; type_in Zed; $B/Mouse key 53 0 0; sleep 1.5; shot 30-dialog-esc; say "after esc: $(grps)"
$B/Mouse key 36 0 0; sleep 1.5; shot 31-dialog-return
say "after return: $(grps), frontmost: $(lim 10 osascript -e 'tell application "System Events" to get name of first process whose frontmost is true' 2>&1)"
# 菜单栏图标的菜单
$B/Mouse click 778 15; sleep 1; shot 32-status-menu
$B/Mouse hover 850 150; sleep 1.5; shot 33-submenu1; $B/Mouse hover 850 172; sleep 1.5; shot 34-submenu2
$B/Mouse key 53 0 0; sleep 0.3; $B/Mouse key 53 0 0; sleep 0.5
pkill -f DummyWin; sleep 1
# 没保存的文档点 ×（只有一个文档）
open -a TextEdit; sleep 3; [ "$(grps)" = "[]" ] && { $B/Mouse cmd 45 0 0; sleep 3; }
$B/Mouse click 400 400; type_in "not saved yet"; sleep 1; say "textedit: $(grps)"; shot 35-doc
T=$(python3 -c "import json;print(json.load(open('$J'))['groups'][0]['tabs'][0]['title'])"); $B/Mouse click $(btn "$T" 16); sleep 3; shot 36-doc-x; say "x on unsaved: TextEdit $(pgrep -x TextEdit >/dev/null && echo RUNNING || echo QUIT) $(grps)"
pkill -9 -x TextEdit; sleep 1
# 没有权限时第一次打开
pkill -x WindowTabs; sleep 1
for db in "/Library/Application Support/com.apple.TCC/TCC.db" "$HOME/Library/Application Support/com.apple.TCC/TCC.db"; do sudo sqlite3 "$db" "select service,client,auth_value from access where client like '%indowTabs%' or client like '%windowtabs%'" >> $R 2>&1; sudo sqlite3 "$db" "delete from access where service='kTCCServiceAccessibility' and (client like '%indowTabs%' or client like '%windowtabs%')" >> $R 2>&1; done
sudo pkill -x tccd; sleep 2
win Alpha 60 420 460 250 red
open $B/WindowTabs.app; sleep 6; shot 37-first-run; $B/Mouse click 778 15; sleep 1; shot 38-first-menu; $B/Mouse key 53 0 0
tail -8 ~/Library/Logs/WindowTabs.log >> $R
pkill -f DummyWin; pkill -x WindowTabs; sudo python3 ci/grant.py "$PWD" > /dev/null 2>&1
