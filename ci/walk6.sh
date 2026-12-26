#!/bin/bash
# 走固定后改名、长名字、拖进一排后反悔、大小固定的窗口、程序重开后的名字，每一步截图（检查操作逻辑用），不判断对错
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
for k in pinnedNames savedGroups pinnedWindows pinnedApps testPinAll tabNames testNotch noAutoJoin noTabDerived; do defaults delete com.solomenn.windowtabs $k 2>/dev/null; done
$B/WinCtl closeall com.apple.finder
$B/WinCtl closeall com.apple.finder; defaults write com.solomenn.windowtabs testNotch "452,572,38"
lim 15 osascript -e 'tell application "System Events" to tell dock preferences to set autohide menu bar to true'; sleep 3
rm -f ~/Library/Logs/WindowTabs.log; open $B/WindowTabs.app; sleep 3
run() { pgrep -x "$1" > /dev/null && echo RUNNING || echo QUIT; }
fr() { $B/WinCtl front x; }
key() { $B/Mouse key $1 0 0; sleep ${2:-1}; }
quitall() { pkill -f DummyWin; pkill -9 -x TextEdit; pkill -x WindowTabs; sleep 1.5; for k in pinnedNames pinnedWindows pinnedApps savedGroups tabNames; do defaults delete com.solomenn.windowtabs $k 2>/dev/null; done; open $B/WindowTabs.app; sleep 3; }
after() { python3 -c "import json;[print(int(min(t['x']+t['w']*1.6,985)),int(t['y']+t['h']/2)) for g in json.load(open('$J'))['groups'] for t in g['tabs'] if t['title']=='$1']" | head -1; }
three() { win Alpha 300 440 700 300 red; win Beta 60 100 500 250 blue; drag $(tab Beta) $(tab Alpha); win Gam 60 100 500 250 green; drag $(tab Gam) $(tab Alpha); }
echo one > /tmp/one.txt; echo two > /tmp/two.txt
defaults write com.apple.TextEdit NSQuitAlwaysKeepsWindows -bool false; defaults write com.apple.TextEdit ApplePersistenceIgnoreState -bool true; rm -rf ~/Library/Saved\ Application\ State/com.apple.TextEdit.savedState ~/Library/Containers/com.apple.TextEdit/Data/Library/Saved\ Application\ State; defaults delete com.solomenn.windowtabs pinnedApps 2>/dev/null
doc() { $B/Mouse cmd 45 0 0; sleep 3; }
untitled() { python3 -c "import json;print(([t['title'] for g in json.load(open('$J'))['groups'] for t in g['tabs'] if t['title'].startswith('Untitled')] or ['none'])[0])"; }
defaults write com.apple.TextEdit ApplePersistenceIgnoreState -bool true; defaults write com.apple.universalaccess reduceMotion -bool false; sleep 1
geo() { python3 -c "import json;print([[(t['title'][:14]+('*' if t['pinned'] else ''),int(t['x']),int(t['w'])) for t in g['tabs']] for g in json.load(open('$J'))['groups']])"; }
rename() { $B/Mouse cmdclick $(tab "$1"); sleep 0.8; type_in "$2"; key 36 1.2; }
away() { $B/Mouse hover 60 650; sleep 0.8; }
say "== 1 改成长名字，鼠标不动"; three; rename Alpha "Quarterly report draft for Monday meeting"; sleep 1; shot 1a; $B/Mouse hover $(tab Beta); sleep 1; shot 1b; $B/Mouse hover $(tab "Quarterly report draft for Monday meeting"); sleep 1; shot 1c
$B/Mouse click $(tab "Quarterly report draft for Monday meeting"); sleep 0.2; shot 1d; sleep 1; shot 1e; $B/Mouse cmdclick $(tab "Quarterly report draft for Monday meeting"); sleep 1; shot 1f; key 53; quitall
say "== 2 九个标签，鼠标从一个移到另一个"; win T1 300 440 600 300 blue; for i in 2 3 4 5 6 7 8 9; do win T$i 60 60 400 250 blue; drag $(tab T$i) $(tab T1); done; say "$(geo)"; $B/Mouse hover $(tab T3); sleep 1; shot 2a; $B/Mouse hover $(tab T4); sleep 0.15; shot 2b; sleep 1; shot 2c; $B/Mouse scroll $(tab T4) -3; sleep 1; shot 2d
say "== 3 有固定标签时：关闭其他标签、关闭右侧标签"; menu T5 固定成图标; say "$(geo)"; menu T1 关闭其他标签 3a; sleep 1.5; say "after close others: $(geo)"; shot 3b; quitall
three; menu Beta 固定成图标; say "$(geo)"; menu Gam 关闭右侧标签; sleep 1.5; say "after close right: $(geo)"; quitall
say "== 4 计算器在最前面时拖它的标题栏、双击标题栏"; three; open -a Calculator; sleep 4; $B/WinCtl setframe Calculator 40 300 230 400; sleep 1; drag $(tab Calculator) $(after Beta); read a b c d < <($B/WinCtl frame Calculator); drag $((a+165)) $((b+12)) $((a+65)) $((b+112)); say "moved: $(geo) calc $($B/WinCtl frame Calculator) Alpha $($B/WinCtl frame Alpha)"; shot 4a; $B/Mouse click $(tab Alpha); sleep 1; shot 4b; say "alpha: $(geo) $($B/WinCtl frame Alpha)"
menu Calculator 从组里拆出来; say "detached: $(geo) $($B/WinCtl frame Calculator)"; shot 4c; killall Calculator; quitall
say "== 5 固定又改过名的标签：最小化再还原、隐藏再显示、⌘⇧D"; three; menu Beta 固定成图标; rename Beta Mail; $B/WinCtl minimize Beta; sleep 2; say "mini: $(geo)"; $B/WinCtl restore Beta 2>/dev/null; sleep 2; say "back: $(geo)"; $B/Mouse cmdshift 2 0 0; sleep 2; say "hidden: $(geo)"; $B/Mouse cmdshift 2 0 0; sleep 2.5; say "shown: $(geo)"; away; shot 5a; quitall
