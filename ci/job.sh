#!/bin/bash
# 一直开着的测试机每次跑这个文件（ci/keep.sh 负责编译、开权限、开好桌面 2）
# 现在做：跑完整回归（结果推到 ci-full 分支），跑完再测调度中心（结果推到 ci-expose 分支）
#   先打开这次新编的程序、后打开 Releases 里的旧版：刚开完权限时先打开的是哪个，键盘和鼠标监听就只认哪个
cd "$(dirname "$0")/.."
sha=$(git rev-parse --short HEAD)
open build/WindowTabs.app; sleep 5; grep "tap" ~/Library/Logs/WindowTabs.log > shots/taps.txt; pkill -x WindowTabs; sleep 1
nohup bash -c "
  bash ci/test.sh > /tmp/full-trace.txt 2>&1
  rm -rf /tmp/full; cp -R shots /tmp/full; rm -rf /tmp/full/.git; cp ~/Library/Logs/WindowTabs.log /tmp/full/
  (cd /tmp/full && git init -q -b ci-full && git add -A && git -c user.name='github-actions[bot]' -c user.email='github-actions[bot]@users.noreply.github.com' commit -qm 'full $sha' && git push -qf https://x-access-token:$GH_TOKEN@github.com/Solomenn/mac-window-tabs ci-full)
  rm -rf shots; bash ci/expose.sh > /tmp/expose-trace.txt 2>&1
  rm -rf /tmp/expose; cp -R shots /tmp/expose
  cd /tmp/expose && git init -q -b ci-expose && git add -A && git -c user.name='github-actions[bot]' -c user.email='github-actions[bot]@users.noreply.github.com' commit -qm 'expose $sha' && git push -qf https://x-access-token:$GH_TOKEN@github.com/Solomenn/mac-window-tabs ci-expose
" > /dev/null 2>&1 &
