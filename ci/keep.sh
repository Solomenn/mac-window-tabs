#!/bin/bash
# 一直开着的测试机：只排一次队，拿到机器后最多开 5 小时 45 分
#   每 5 秒看一次 main 上的 ci/job.sh、Sources、ci 里的测试工具有没有变化：
#     变了 → 拉下来；程序或测试工具变了就重新编译、重新开权限 → 跑 ci/job.sh → 结果推到 ci-keep-测试机标签 分支（例如 ci-keep-macos-26）（提交说明里写着测的是哪个提交）
#     没变 → 接着等
#   开机时先新建一个桌面 2，之后每次测试都从桌面 1 开始
cd "$(dirname "$0")/.."
REPO=$PWD
end=$(( $(date +%s) + 345 * 60 ))
# 工作流里已经编译好、开好权限：记下这时的程序版本，同一版本不再编译；新建桌面 2
lastJob=""
lastBuild=$(git rev-parse HEAD:Sources)$(git ls-tree HEAD ci | grep -E '\.swift|build.sh|grant.py' | md5)
build/SpaceAdd
while [ "$(date +%s)" -lt "$end" ]; do
  git fetch -q origin main || { sleep 5; continue; }
  job=$(git rev-parse origin/main:ci/job.sh 2>/dev/null)
  bld=$(git rev-parse origin/main:Sources)$(git ls-tree origin/main ci | grep -E '\.swift|build.sh|grant.py' | md5)
  if [ -n "$job" ] && { [ "$job" != "$lastJob" ] || [ "$bld" != "$lastBuild" ]; }; then
    git reset -q --hard origin/main
    sha=$(git rev-parse --short HEAD)
    rm -rf shots; mkdir -p shots
    pkill -x WindowTabs; pkill -f DummyWin; pkill -x DummyApp; pkill -x DummyPsi; sleep 1
    if [ "$bld" != "$lastBuild" ]; then
      { bash ci/build.sh && sudo python3 ci/grant.py "$REPO"; } > shots/build.txt 2>&1
    fi
    lastJob=$job; lastBuild=$bld
    rm -f ~/Library/Logs/WindowTabs.log
    timeout 900 bash ci/job.sh > shots/trace.txt 2>&1
    cp ~/Library/Logs/WindowTabs.log shots/ 2>/dev/null
    ( cd shots && rm -rf .git && git init -q -b "${KEEP_BRANCH:-ci-keep}" && git add -A \
      && git -c user.name="github-actions[bot]" -c user.email="github-actions[bot]@users.noreply.github.com" commit -qm "keep $sha" \
      && git push -qf "https://x-access-token:$GH_TOKEN@github.com/Solomenn/mac-window-tabs" "${KEEP_BRANCH:-ci-keep}" )
    echo "done $sha $(date)"
  fi
  sleep 5
done
