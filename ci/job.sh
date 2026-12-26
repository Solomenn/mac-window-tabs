#!/bin/bash
# 一直开着的测试机每次跑这个文件（ci/keep.sh 负责编译、开权限、开好桌面 2）
# 现在做：测固定的标签改名后显示图标和新名字，以及固定、换位置、拖进一排
cd "$(dirname "$0")/.."
pkill -f ci/clicks; pkill -f ci/full.sh; pkill -f ci/test.sh; pkill -f ci/space.sh; sleep 1; pkill -f DummyWin; pkill -x WindowTabs; pkill -x Tips
defaults write com.apple.universalaccess reduceMotion -bool false; killall -HUP cfprefsd universalaccessd
ONLY="names; pinone; slide pin; top" bash ci/clicks.sh
