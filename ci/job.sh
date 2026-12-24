#!/bin/bash
# 一直开着的测试机每次跑这个文件（ci/keep.sh 负责编译、开权限、开好桌面 2）
# 现在做：测同一个软件的衍生窗口能不能单独固定、单独改名
cd "$(dirname "$0")/.."
pkill -f ci/clicks; pkill -f ci/full.sh; sleep 1; pkill -f DummyWin; pkill -x WindowTabs; pkill -x Tips
ONLY="kids" bash ci/clicks.sh
