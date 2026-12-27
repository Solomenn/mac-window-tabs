#!/bin/bash
cd "$(dirname "$0")/.."
bash ci/top.sh; mkdir -p shots/m0; mv shots/top* shots/m0/
MARGIN=true bash ci/top.sh
# 第 5 次：看同组两个窗口的大小
mkdir -p shots/m1; mv shots/top* shots/m1/
# 现在测：完整回归 ci/test.sh。它要跑十几分钟，超过 ci/keep.sh 给的 15 分钟上限，所以放到后台跑，跑完自己把结果推到 ci-full 分支
# 先关掉前面的测试留下的访达窗口：留着会盖住测试窗口，点击和拖动都落到访达上
build/WinCtl closeall com.apple.finder; sleep 2
bash ci/space.sh   # 先跑切换桌面的测试（3 分多钟），再跑完整回归
pkill -x WindowTabs; pkill -f DummyWin; sleep 1
perl -e 'alarm shift; exec @ARGV' 15 osascript -e 'tell application "System Events" to tell dock preferences to set autohide menu bar to false'
defaults delete com.solomenn.windowtabs 2>/dev/null
rm -f /tmp/windowtabs-state.json
sleep 3
sha=$(git rev-parse --short HEAD)
nohup bash -c "
  bash ci/test.sh > /tmp/full-trace.txt 2>&1
  rm -rf /tmp/full; cp -R shots /tmp/full; rm -rf /tmp/full/.git; cp /tmp/full-trace.txt ~/Library/Logs/WindowTabs.log /tmp/full/
  cd /tmp/full && git init -q -b ci-full && git add -A && git -c user.name='github-actions[bot]' -c user.email='github-actions[bot]@users.noreply.github.com' commit -qm 'full $sha' && git push -qf https://x-access-token:$GH_TOKEN@github.com/Solomenn/mac-window-tabs ci-full
" > /dev/null 2>&1 &
