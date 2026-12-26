#!/bin/bash
# 一直开着的测试机每次跑这个文件（ci/keep.sh 负责编译、开权限、开好桌面 2）
# 现在做：测标签很窄时点中间、固定的标签不被一起关、刚放进组就拖
cd "$(dirname "$0")/.."
pkill -f ci/clicks; pkill -f ci/full.sh; pkill -f ci/test.sh; pkill -f ci/space.sh; sleep 1; pkill -f DummyWin; pkill -x WindowTabs; pkill -x Tips
defaults write com.apple.universalaccess reduceMotion -bool false; killall -HUP cfprefsd universalaccessd
ONLY="keep; names" bash ci/clicks.sh
