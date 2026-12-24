#!/bin/bash
# 一直开着的测试机每次跑这个文件（ci/keep.sh 负责编译、开权限、开好桌面 2）
# 现在做：测别的软件的面板压在标签上时点击归谁、拖进一排放哪插哪、拆出来的窗口不出屏幕
cd "$(dirname "$0")/.."
pkill -f ci/clicks; pkill -f ci/full.sh; sleep 1; pkill -f DummyWin; pkill -x WindowTabs; pkill -x Tips
ONLY="top" bash ci/clicks.sh
# 2
