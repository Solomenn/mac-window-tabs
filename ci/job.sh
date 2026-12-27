#!/bin/bash
# 试 diag.sh：开一个贴在顶上的窗口，跑一遍，看每一项都打印得出来
cd "$(dirname "$0")/.."; B=$PWD/build
pkill -f DummyWin; pkill -x WindowTabs; sleep 1; defaults write com.solomenn.windowtabs testNotch "452,572,38"
rm -rf /Applications/WindowTabs.app; cp -R $B/WindowTabs.app /Applications/
open $B/WindowTabs.app; sleep 3; $B/DummyWin Alpha 100 300 500 300 red > /dev/null 2>&1 & sleep 7
perl -e 'alarm shift; exec @ARGV' 60 bash diag.sh > shots/diag.txt 2>&1
pkill -f DummyWin; pkill -x WindowTabs; defaults delete com.solomenn.windowtabs testNotch; rm -rf /Applications/WindowTabs.app
