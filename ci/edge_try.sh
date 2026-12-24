#!/bin/bash
# 试哪种移鼠标的办法能把自动隐藏的菜单栏拉下来（先关掉"不让碰顶边"）
cd "$(dirname "$0")/.."
B=$PWD/build; S=$PWD/shots; R=$S/try.txt; : > $R
lim() { local s=$1; shift; perl -e 'alarm shift; exec @ARGV' "$s" "$@"; }
n() { grep -c "menu bar shown=true" ~/Library/Logs/WindowTabs.log; }
say() { echo "$@" | tee -a $R; }
pkill -f DummyWin; pkill -x WindowTabs; sleep 1; rm -f ~/Library/Logs/WindowTabs.log
defaults write com.solomenn.windowtabs testNotch "452,572,38"; defaults write com.solomenn.windowtabs testNoEdge -bool true
say "set: $(lim 15 osascript -e 'tell application "System Events" to tell dock preferences to set autohide menu bar to true' 2>&1) $(defaults read -g _HIHideMenuBar 2>&1)"
sleep 3; $B/DummyWin Alpha 300 440 700 300 red > /dev/null 2>&1 & sleep 3; open $B/WindowTabs.app; sleep 4
go() { local a=$(n); shift; "$@"; sleep 1; screencapture -x "$S/try-$T.png"; local b=$(n); $B/Mouse hover 60 500; sleep 2; say "$T: $((b-a))"; }
T=a; go x $B/Mouse hover 850 0
T=b; go x eval '$B/Mouse hover 850 600; $B/Mouse hover 850 0; sleep 0.8'
T=c; go x eval 'for i in 1 2 3 4 5; do $B/Mouse hover $((850+i)) 0; done'
T=d; go x $B/Mouse path 850 300 850 0
T=e; go x $B/Mouse path 850 300 850 -5
if [ "$1" = restart ]; then :; fi
killall SystemUIServer ControlCenter Dock; sleep 8
T=f; go x $B/Mouse hover 850 0
T=g; go x $B/Mouse path 850 300 850 0
T=h; go x eval '$B/Mouse hover 850 200; sleep 0.2; $B/Mouse hover 850 30; $B/Mouse hover 850 0; sleep 0.3; $B/Mouse hover 853 0; sleep 0.8'
read X Y < <(python3 ci/state.py tab Alpha); T=i; go x $B/Mouse hover $X 0
grep "menu bar\|make way" ~/Library/Logs/WindowTabs.log >> $R
defaults delete com.solomenn.windowtabs testNoEdge
