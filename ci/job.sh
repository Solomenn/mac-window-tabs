#!/bin/bash
# 试：双击放大后的窗口，高度怎样才改得成 673（不开 WindowTabs，只看系统）
cd "$(dirname "$0")/.."; B=$PWD/build; R=$PWD/shots/probe.txt; : > $R
defaults write com.apple.WindowManager EnableTiledWindowMargins -bool false; killall WindowManager; sleep 2
pkill -x WindowTabs; pkill -f DummyWin; sleep 1
$B/DummyWin Zed 200 300 500 300 red > /dev/null 2>&1 & sleep 3
z() { $B/WinCtl setframe Zed 200 300 500 300; sleep 0.8; $B/Mouse dclick 450 314; $B/Mouse hover 300 650; sleep 1.5; echo "放大后 $($B/WinCtl frame Zed)" >> $R; }
s() { $B/WinCtl setframe Zed $1 $2 $3 $4; sleep ${5:-0.4}; echo "  要 $* → $($B/WinCtl frame Zed)" >> $R; }
z; s 0 38 1024 673; s 0 38 1024 673
z; s 0 38 1024 672; z; s 0 38 1024 670; z; s 0 38 1024 660; z; s 0 38 1024 640
z; s 0 38 1023 673; z; s 0 38 1020 673; z; s 1 38 1022 673
z; s 0 38 1024 600; s 0 38 1024 673
z; s 0 38 1000 600; s 0 38 1024 673
z; s 0 38 1024 600 1.5; s 0 38 1024 673
z; s 100 100 500 300; s 0 38 1024 673
pkill -f DummyWin
