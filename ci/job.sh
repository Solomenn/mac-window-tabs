#!/bin/bash
# 一直开着的测试机每次跑这个文件（ci/keep.sh 负责编译、开权限、开好桌面 2）
# 现在做：只测点标签会不会乱跳、菜单栏会不会被拉下来
cd "$(dirname "$0")/.."
pkill -f ci/quit.sh; pkill -f ci/clicks; pkill -f ci/full.sh; pkill -f ci/test.sh; pkill -f ci/space.sh; sleep 1; pkill -f DummyWin; pkill -x WindowTabs; pkill -x Tips
ONLY="jump; edge" bash ci/clicks.sh
