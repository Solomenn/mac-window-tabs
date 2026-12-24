#!/bin/bash
# 一直开着的测试机每次跑这个文件（ci/keep.sh 负责编译、开权限、开好桌面 2）
# 现在做：测少见的几种情况，再录一段动画
cd "$(dirname "$0")/.."
pkill -f ci/clicks; pkill -f ci/full.sh; sleep 1; pkill -f DummyWin; pkill -x WindowTabs; pkill -x Tips
ONLY="rare" bash ci/clicks.sh
bash ci/motion.sh
