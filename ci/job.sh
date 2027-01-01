#!/bin/bash
# 一直开着的测试机每次跑这个文件（ci/keep.sh 负责编译、开权限、开好桌面 2）
# 现在做：测调度中心，再跑完整回归（结果推到 ci-full 分支）
cd "$(dirname "$0")/.."
bash ci/expose.sh
# 键盘和鼠标监听建不成，是这次改的，还是测试机的权限问题：main 上的源码用同样的办法编译、签名，轮流打开看
rm -rf /tmp/ctl && mkdir -p /tmp/ctl && cp -R build/WindowTabs.app /tmp/ctl/
git fetch -q origin main && git show FETCH_HEAD:Sources/WindowTabs.swift > /tmp/ctl/main.swift
swiftc -O -parse-as-library /tmp/ctl/main.swift -o /tmp/ctl/WindowTabs.app/Contents/MacOS/WindowTabs && codesign --force --deep -s - --identifier com.solomenn.windowtabs /tmp/ctl/WindowTabs.app
for a in /tmp/ctl build /tmp/ctl build; do
  pkill -x WindowTabs; sleep 1; rm -f ~/Library/Logs/WindowTabs.log; open $a/WindowTabs.app; sleep 5
  echo "tap control $a: started $(grep -c 'tap started' ~/Library/Logs/WindowTabs.log), not created $(grep -c 'tap not created' ~/Library/Logs/WindowTabs.log)" >> shots/result.txt
done
pkill -x WindowTabs
cp shots/result.txt /tmp/expose-result.txt
bash ci/full.sh
cp /tmp/expose-result.txt shots/expose-result.txt
