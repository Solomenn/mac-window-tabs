#!/bin/bash
# 一直开着的测试机每次跑这个文件（ci/keep.sh 负责编译、开权限、开好桌面 2）
# 现在做：走平时不常见的情况，每一步截图
cd "$(dirname "$0")/.."
bash ci/walk2.sh
