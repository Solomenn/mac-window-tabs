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
pic() { screencapture -x "$S/try-$1.png"; say "$1: $(n)"; }
$B/Mouse hover 850 600; sleep 1; $B/Mouse hover 850 0; sleep 0.8; pic 1; $B/Mouse hover 850 600; sleep 1.5
$B/Mouse ctrl 124 0 0; sleep 3; $B/Mouse hover 850 0; sleep 0.8; pic 2; $B/Mouse hover 850 600; sleep 1.5
$B/Mouse ctrl 123 0 0; sleep 3; $B/Mouse hover 850 0; sleep 0.8; pic 3; $B/Mouse hover 850 600; sleep 1.5
$B/Mouse hover 850 0; sleep 0.8; pic 4; $B/Mouse hover 850 600; sleep 1.5
pkill -f DummyWin; $B/WinCtl closeall com.apple.finder; sleep 1
$B/DummyWin Alpha 300 323 700 400 red > /dev/null 2>&1 & sleep 3
$B/Mouse hover 850 0; sleep 0.8; pic 5; $B/Mouse hover 850 600; sleep 1.5
open -a TextEdit; sleep 4; $B/Mouse hover 850 0; sleep 0.8; pic 6; $B/Mouse hover 850 600; sleep 1.5; pkill -x TextEdit
grep "menu bar\|make way" ~/Library/Logs/WindowTabs.log >> $R
defaults delete com.solomenn.windowtabs testNoEdge
