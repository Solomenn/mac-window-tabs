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
say "== 1 几个标签时，点标签正中间会点到 ×"; win T1 300 440 600 300 blue; for i in 2 3 4 5 6 7 8 9; do win T$i 60 60 400 250 blue; drag $(tab T$i) $(tab T1); [ $i -ge 7 ] && { say "$i tabs: $(geo)"; read X Y < <(tab T1); $B/Mouse hover $X $Y; sleep 0.8; shot 1-$i; }; done
$B/Mouse click $(tab T4); sleep 2; say "after clicking the middle of T4: front $(fr) $(geo)"; quitall
say "== 2 拖计算器的标题栏（放进组 5 秒以后）"; three; open -a Calculator; sleep 4; $B/WinCtl setframe Calculator 40 300 230 400; sleep 1; drag $(tab Calculator) $(after Beta); sleep 5; read a b c d < <($B/WinCtl frame Calculator); say "before calc $a $b Alpha $($B/WinCtl frame Alpha)"; $B/Mouse glide $((a+165)) $((b+12)) $((a+65)) $((b+212)); sleep 2; say "moved: calc $($B/WinCtl frame Calculator) Alpha $($B/WinCtl frame Alpha)"
say "== 3 同样的拖法，刚放进组就拖"; menu Calculator 从组里拆出来; $B/WinCtl setframe Calculator 40 300 230 400; sleep 1; drag $(tab Calculator) $(after Beta); read a b c d < <($B/WinCtl frame Calculator); say "before calc $a $b Alpha $($B/WinCtl frame Alpha)"; $B/Mouse glide $((a+165)) $((b+12)) $((a+125)) $((b+62)); sleep 2; say "moved: calc $($B/WinCtl frame Calculator) Alpha $($B/WinCtl frame Alpha)"; killall Calculator; quitall
