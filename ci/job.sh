#!/bin/bash
# 要测标签上的鼠标操作时，把这个文件的内容放进 ci/job.sh（一直开着的测试机跑的是 ci/job.sh）
# 现在做：测标签上的鼠标操作（×、–、右键菜单、拖标签合并），约 15 分钟，放到后台跑，跑完把结果推到 ci-clicks 分支；接着跑完整回归 ci/full.sh，结果推到 ci-full 分支
cd "$(dirname "$0")/.."
sha=$(git rev-parse --short HEAD)
pkill -f ci/quit.sh; pkill -f ci/clicks.sh; pkill -f ci/full.sh; pkill -f ci/test.sh; pkill -f ci/space.sh; sleep 1; pkill -f DummyWin; pkill -x WindowTabs   # 停掉上一次还没跑完的测试
nohup bash -c "
  bash ci/quit.sh > /tmp/quit-trace.txt 2>&1
  rm -rf /tmp/quit; mkdir /tmp/quit; cp shots/quit* /tmp/quit-trace.txt /tmp/quit/
  (cd /tmp/quit && git init -q -b ci-quit && git add -A && git -c user.name='github-actions[bot]' -c user.email='github-actions[bot]@users.noreply.github.com' commit -qm 'quit $sha' && git push -qf https://x-access-token:$GH_TOKEN@github.com/Solomenn/mac-window-tabs ci-quit)
  bash ci/clicks.sh > /tmp/clicks-trace.txt 2>&1
  rm -rf /tmp/clicks; cp -R shots /tmp/clicks; rm -rf /tmp/clicks/.git; cp /tmp/clicks-trace.txt /tmp/clicks/
  cd /tmp/clicks && git init -q -b ci-clicks && git add -A && git -c user.name='github-actions[bot]' -c user.email='github-actions[bot]@users.noreply.github.com' commit -qm 'clicks $sha' && git push -qf https://x-access-token:$GH_TOKEN@github.com/Solomenn/mac-window-tabs ci-clicks
  cd '$PWD' && rm -f shots/result.txt && bash ci/full.sh
" > /dev/null 2>&1 &
# 3
