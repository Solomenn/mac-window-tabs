#!/bin/bash
# 一直开着的测试机每次跑这个文件（ci/keep.sh 负责编译、开权限、开好桌面 2）
# 现在做：用真实软件测点标签上的 × 会不会退出程序
cd "$(dirname "$0")/.."
pkill -f ci/clicks.sh; pkill -f ci/full.sh; pkill -f ci/test.sh; pkill -f ci/space.sh; sleep 1; pkill -f DummyWin; pkill -x WindowTabs
bash ci/quit.sh
# 2
