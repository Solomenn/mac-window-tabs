#!/bin/bash
# 一直开着的测试机每次跑这个文件（ci/keep.sh 负责编译、开权限、开好桌面 2）
# 现在做：测以前的功能没被扰乱，再把操作走一遍截图
cd "$(dirname "$0")/.."
pkill -f ci/clicks; pkill -f ci/full.sh; pkill -f ci/test.sh; pkill -f ci/space.sh; sleep 1; pkill -f DummyWin; pkill -x WindowTabs; pkill -x Tips
defaults write com.apple.universalaccess reduceMotion -bool false; killall -HUP cfprefsd universalaccessd
ONLY="ux; slide; run; jump; edge; kids" bash ci/clicks.sh; cp shots/result.txt /tmp/r1.txt; bash ci/walk6.sh; cp /tmp/r1.txt shots/result.txt
