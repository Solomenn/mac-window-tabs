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
three() { win Alpha 300 440 700 300 red; win Beta 60 100 500 250 blue; drag $(tab Beta) $(tab Alpha); win Gam 60 100 500 250 green; drag $(tab Gam) $(tab Alpha); }
echo one > /tmp/one.txt; echo two > /tmp/two.txt
defaults write com.apple.TextEdit NSQuitAlwaysKeepsWindows -bool false; defaults write com.apple.TextEdit ApplePersistenceIgnoreState -bool true; rm -rf ~/Library/Saved\ Application\ State/com.apple.TextEdit.savedState ~/Library/Containers/com.apple.TextEdit/Data/Library/Saved\ Application\ State; defaults delete com.solomenn.windowtabs pinnedApps 2>/dev/null
doc() { $B/Mouse cmd 45 0 0; sleep 3; }
untitled() { python3 -c "import json;print(([t['title'] for g in json.load(open('$J'))['groups'] for t in g['tabs'] if t['title'].startswith('Untitled')] or ['none'])[0])"; }
defaults write com.apple.TextEdit ApplePersistenceIgnoreState -bool true; defaults write com.apple.universalaccess reduceMotion -bool false; sleep 1
geo() { python3 -c "import json;print([[(t['title'][:14]+('*' if t['pinned'] else ''),int(t['x']),int(t['w'])) for t in g['tabs']] for g in json.load(open('$J'))['groups']])"; }
rename() { $B/Mouse cmdclick $(tab "$1"); sleep 0.8; type_in "$2"; key 36 1.2; }
away() { $B/Mouse hover 60 650; sleep 0.8; }
say "== 1 固定标签改名：输入框在哪"; three; say "$(geo)"; menu Beta 固定成图标; away; shot 1a; say "$(geo)"
$B/Mouse cmdclick $(tab Beta); sleep 0.8; shot 1b; type_in Mail; shot 1c; key 36 1.2; shot 1d; away; shot 1e; say "$(geo)"
$B/Mouse hover $(tab Mail); sleep 1; shot 1f
menu Mail 重命名标签; shot 1g; key 53; $B/Mouse rclick $(tab Mail); sleep 0.8; shot 1h; key 53
say "== 2 拖固定又改过名的标签：换位置、拉出去、拖回来"
drag $(tab Mail) $(tab Alpha) 2a; say "reorder: $(geo)"; read X Y < <(tab Mail); drag $X $Y $((X-150)) $((Y+400)) 2b; say "pulled: $(geo)"; away; shot 2c
drag $(tab Mail) $(tab Gam) 2d; say "back: $(geo)"; away; shot 2e
say "== 3 拖进一排后按 esc"; win Del 20 420 300 250 gray; read X Y < <(tab Del); drag $X $Y $(tab Gam) 3a esc; say "esc: $(geo)"; shot 3b; quitall
say "== 4 普通标签的长名字，停在上面看不看得到全名"; three; rename Alpha "Quarterly report draft for Monday meeting"; $B/Mouse hover $(tab "Quarterly report draft for Monday meeting"); sleep 1.5; shot 4a; say "$(geo)"; quitall
say "== 5 大小固定的窗口拖进组"; three; open -a Calculator; sleep 4; say "$(geo)"; C=$(python3 -c "import json;print(([t['title'] for g in json.load(open('$J'))['groups'] for t in g['tabs'] if 'alc' in t['title']] or ['none'])[0])"); $B/WinCtl setframe "$C" 40 300 230 400; sleep 1; say "calc $C $($B/WinCtl frame "$C")"; drag $(tab "$C") $(tab Gam) 5a; say "$(geo) calc $($B/WinCtl frame "$C") Alpha $($B/WinCtl frame Alpha)"; shot 5b; $B/Mouse click $(tab Alpha); sleep 1; shot 5c; $B/Mouse click $(tab "$C"); sleep 1; shot 5d; killall Calculator; quitall
say "== 6 固定又改过名的程序退出再打开"; echo m > /tmp/mail.txt; open -a TextEdit /tmp/mail.txt; sleep 4; menu mail.txt 固定成图标; rename mail.txt Work; away; shot 6a; say "$(geo)"; osascript -e 'tell application "TextEdit" to quit'; sleep 3; open -a TextEdit /tmp/mail.txt; sleep 5; away; shot 6b; say "$(geo)"; quitall
say "== 7 很多标签时固定又改过名的"; win T1 300 440 600 300 blue; for i in 2 3 4 5 6 7 8 9; do win T$i 60 60 400 250 blue; drag $(tab T$i) $(tab T1); done; menu T1 固定成图标; rename T1 "Main window"; away; shot 7a; say "$(geo)"; for i in 10 11 12 13 14; do win T$i 60 60 400 250 blue; drag $(tab T$i) $(tab T9); done; away; shot 7b; say "$(geo)"; quitall
say "== 8 深色"; lim 15 osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to true'; three; menu Gam 固定成图标; rename Gam Mail; away; shot 8a; $B/Mouse cmdclick $(tab Mail); sleep 0.8; shot 8b; key 53; lim 15 osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to false'; quitall
say "== 9 刘海左边的固定标签改名"; three; menu Gam 固定成图标; menu Alpha 固定成图标; away; shot 9a; say "$(geo)"; $B/Mouse cmdclick $(tab Gam); sleep 0.8; shot 9b; key 53; sleep 0.5; $B/Mouse cmdclick $(tab Alpha); sleep 0.8; shot 9c; type_in Notes; key 36; away; shot 9d; quitall
say "== 10 大小固定的窗口在最前面时拖标题栏、拖别的标签"; three; open -a Calculator; sleep 4; $B/WinCtl setframe Calculator 40 300 230 400; sleep 1; drag $(tab Calculator) $(tab Beta); say "$(geo)"; shot 10a; read a b c d < <($B/WinCtl frame Calculator); drag $((a+120)) $((b+12)) $((a+20)) $((b+92)); say "moved: $(geo) calc $($B/WinCtl frame Calculator) Alpha $($B/WinCtl frame Alpha)"; shot 10b; $B/Mouse click $(tab Alpha); sleep 1; shot 10c; say "$(geo)"; read X Y < <(tab Calculator); drag $X $Y $((X-200)) $((Y+300)); say "out: $(geo) calc $($B/WinCtl frame Calculator)"; shot 10d; killall Calculator; quitall
say "== 11 空桌面：没有任何窗口时点菜单栏图标"; pkill -x Calculator; away; shot 11a; P=$(python3 -c "print()"); shot 11b
