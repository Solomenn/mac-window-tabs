#!/bin/bash
# 一直开着的测试机：只排一次队，拿到机器后最多开 5 小时 45 分
#   每 5 秒看一次 WATCH_BRANCH 分支（开测试机时选的分支，默认 main）上的 ci/job.sh、Sources、ci 里的测试工具有没有变化：
#     变了 → 拉下来；程序或测试工具变了就重新编译、重新开权限 → 跑 ci/job.sh → 结果推到 ci-keep-测试机标签 分支（例如 ci-keep-macos-26）
#     没变 → 接着等
#   每做完一步，就把当前进度（shots/status.txt）推一次，卡在哪一步从分支上就看得到
#   每一步都有时间上限，超时就杀掉接着往下走，不会一直卡住
# 这个脚本先被复制到 /tmp 再运行（循环里会重置仓库，不能边改边跑），所以仓库目录由工作流传进来
cd "${1:?要传仓库目录}"
REPO=$PWD
BR=${KEEP_BRANCH:-ci-keep}
WATCH=${WATCH_BRANCH:-main}
# 跑一条命令，最多跑 $1 秒（macOS 没有 timeout 命令，用 perl 的闹钟）
lim() { local s=$1; shift; perl -e 'alarm shift; exec @ARGV' "$s" "$@"; }
push() {
  ( cd shots && rm -rf .git && git init -q -b "$BR" && git add -A \
    && git -c user.name="github-actions[bot]" -c user.email="github-actions[bot]@users.noreply.github.com" commit -qm "keep $sha: $1" \
    && git push -qf "https://x-access-token:$GH_TOKEN@github.com/Solomenn/mac-window-tabs" "$BR" ) || echo "push failed"
}
step() { echo "$(date -u +%H:%M:%S) $1" | tee -a shots/status.txt; push "$1"; }
end=$(( $(date +%s) + 345 * 60 ))
sha=$(git rev-parse --short HEAD)
rm -rf shots; mkdir -p shots
step "machine up ($(sw_vers -productVersion) $(uname -m))"
lim 60 build/SpaceAdd > shots/spaceadd.txt 2>&1
step "add desktop 2: $(cat shots/spaceadd.txt | tail -1)"
lastJob=""
lastBuild=$(git rev-parse HEAD:Sources)$(git ls-tree HEAD ci/ | grep -E '\.swift|build.sh|grant.py' | md5)
while [ "$(date +%s)" -lt "$end" ]; do
  lim 30 git fetch -q origin "+refs/heads/$WATCH:refs/remotes/origin/$WATCH" || { sleep 5; continue; }
  job=$(git rev-parse origin/$WATCH:ci/job.sh 2>/dev/null)
  bld=$(git rev-parse origin/$WATCH:Sources)$(git ls-tree origin/$WATCH ci/ | grep -E '\.swift|build.sh|grant.py' | md5)
  if [ -n "$job" ] && { [ "$job" != "$lastJob" ] || [ "$bld" != "$lastBuild" ]; }; then
    git reset -q --hard origin/$WATCH
    sha=$(git rev-parse --short HEAD)
    rm -rf shots; mkdir -p shots
    pkill -x WindowTabs; pkill -f DummyWin; pkill -x DummyApp; pkill -x DummyPsi; sleep 1
    step "start $sha"
    if [ "$bld" != "$lastBuild" ]; then
      { lim 600 bash ci/build.sh && sudo python3 ci/grant.py "$REPO"; } > shots/build.txt 2>&1
      step "built: $(tail -1 shots/build.txt)"
    fi
    lastJob=$job; lastBuild=$bld
    rm -f ~/Library/Logs/WindowTabs.log
    lim 1500 bash ci/job.sh > shots/trace.txt 2>&1
    cp ~/Library/Logs/WindowTabs.log shots/ 2>/dev/null
    step "done $sha"
  fi
  sleep 5
done
