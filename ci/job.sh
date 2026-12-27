#!/bin/bash
# 一直开着的测试机每次跑这个文件（ci/keep.sh 负责编译、开权限、开好桌面 2）
# 现在做：开着菜单栏管理软件时，标签给菜单栏让路以后回不回得来
cd "$(dirname "$0")/.."
pkill -f ci/clicks; pkill -f ci/top.sh; sleep 1; pkill -f DummyWin; pkill -x WindowTabs
ONLY="bartool; edge; top; jump; run" bash ci/clicks.sh
