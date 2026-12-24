#!/bin/bash
# 测点标签上的 × 会不会退出程序，用测试机上装着的真实软件
#   每个软件：打开 → 点它标签上的 × → 5 秒后看它还在不在运行
cd "$(dirname "$0")/.."
B=$PWD/build; S=$PWD/shots; J=/tmp/windowtabs-state.json; R=$S/quit.txt; mkdir -p $S; : > $R
say() { echo "$@" | tee -a $R; }
ids() { python3 -c "import json;print('|'.join(t['title'] for g in json.load(open('$J'))['groups'] for t in g['tabs']))"; }
xat() { python3 - "$1" <<P
import json,sys
old=set(sys.argv[1].split('|'))
for g in json.load(open('$J'))['groups']:
    for t in g['tabs']:
        if t['title'] not in old: print(int(t['x']+t['w']-16),int(t['y']+t['h']/2),t['title'].replace(' ','_'),'shown=%s'%t['shown'],'pinned=%s'%t['pinned']); sys.exit()
P
}
run() { pgrep -x "$1" > /dev/null && echo RUNNING || echo QUIT; }
pkill -f DummyWin; pkill -x WindowTabs; sleep 1
for k in savedGroups pinnedWindows pinnedApps testPinAll tabNames testNotch; do defaults delete com.solomenn.windowtabs $k 2>/dev/null; done
$B/WinCtl closeall com.apple.finder
rm -f ~/Library/Logs/WindowTabs.log
open $B/WindowTabs.app; sleep 3
python3 -c "import json;print(json.load(open('$J'))['groups'][:1])" | head -c 600 >> $R
ls /Applications >> $R
one() {  # one 软件名 进程名 [打开什么]
  local old=$(ids)
  if [ -n "$3" ]; then open -a "$1" "$3"; else open -a "$1"; fi
  [ $? = 0 ] || { say "$1: not installed"; return; }
  sleep 9
  [ -n "$4" ] && { osascript -e "tell application \"$1\" to activate" >/dev/null 2>&1; $B/Mouse cmd $4 0 0; sleep 3; }
  local x=$(xat "$old")
  screencapture -x "$S/quit-$2-1.png"
  if [ -z "$x" ]; then say "$1: no new tab, process $(run "$2")"; pkill -x "$2"; return; fi
  $B/Mouse hover $(echo $x | cut -d" " -f1,2); sleep 0.4
  $B/Mouse click $(echo $x | cut -d' ' -f1,2); sleep 5
  screencapture -x "$S/quit-$2-2.png"
  say "$1: x at $x -> $(run "$2") $(tail -4 ~/Library/Logs/WindowTabs.log | cut -c27- | tr '\n' '|')"
  pkill -x "$2"; sleep 1.5
}
echo hello > /tmp/a.txt
echo "<html><title>hello</title>hi" > /tmp/a.html
for a in "Google Chrome" "Microsoft Edge" Firefox "Visual Studio Code"; do sudo xattr -dr com.apple.quarantine "/Applications/$a.app" 2>/dev/null; done
# 一个软件两个窗口（DummyApp 开 Kim，3 秒后再开 Kim2）
two() {
  open -n $B/DummyApp.app --args Kim 300 300 500 300 green second; sleep 7
  $B/WinCtl setframe Kim 60 420 480 260; $B/WinCtl setframe Kim2 480 120 480 260; sleep 1.5; $B/WinCtl raise Kim; sleep 1
  local x=$(python3 -c "import json;[print(int(t['x']+t['w']-16),int(t['y']+t['h']/2)) for g in json.load(open('$J'))['groups'] for t in g['tabs'] if t['title']=='Kim']" | head -1)
  say "$1: tabs $(ids)"
  $B/Mouse hover $x; sleep 0.4; $B/Mouse click $x; sleep 4
  say "$1: after x on Kim -> $(run DummyApp) (want $2), Kim2 tabs=$(python3 ci/state.py count Kim2)"
}
two "two tabs" RUNNING
x=$(python3 -c "import json;[print(int(t['x']+t['w']-16),int(t['y']+t['h']/2)) for g in json.load(open('$J'))['groups'] for t in g['tabs'] if t['title']=='Kim2']" | head -1)
$B/WinCtl raise Kim2; sleep 1; $B/Mouse hover $x; $B/Mouse click $x; sleep 4
say "two tabs: after x on Kim2 -> $(run DummyApp) (want QUIT)"
pkill -x DummyApp; sleep 1
defaults write com.solomenn.windowtabs noTabDerived -array com.solomenn.dummyapp; sleep 1
two "derived window without tab" QUIT
defaults delete com.solomenn.windowtabs noTabDerived; pkill -x DummyApp; sleep 1
for round in 1; do
say "== round $round"
one TextEdit TextEdit /tmp/a.txt
one Calculator Calculator
one Notes Notes
one Calendar Calendar
one Reminders Reminders
one Stickies Stickies
one Dictionary Dictionary
one Safari Safari /tmp/a.html
for q in 1 2; do one "Google Chrome" "Google Chrome" /tmp/a.html
one "Microsoft Edge" "Microsoft Edge" /tmp/a.html
one Firefox firefox /tmp/a.html; done
one "Visual Studio Code" "Electron"
one Terminal Terminal
done
cp ~/Library/Logs/WindowTabs.log $S/quit.log
