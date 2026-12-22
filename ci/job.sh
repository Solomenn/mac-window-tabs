#!/bin/bash
# 一直开着的测试机每次跑这个文件（ci/keep.sh 负责编译、开权限、开好桌面 2）
# 现在测：只测切换桌面：桌面 1 上 Alpha、Beta 合成一组，桌面 2 上开着 Ypsi；用 ⌃→ ⌃← 来回切，每 0.1 秒记一次屏幕上看得到的标签栏
#   第一轮：标签栏在菜单栏下面（普通）；第二轮：模拟刘海 + 菜单栏自动隐藏，标签栏在最顶上那一条里（和用户一样）
set -x
cd "$(dirname "$0")/.."
S=shots; mkdir -p $S; B=build
# 测试工具 Bars 每次重新编译（一直开着的测试机只在程序变了时才重新编译，测试工具改了它看不出来）
swiftc -O ci/Bars.swift -o $B/Bars
shot() { screencapture -x "$S/$1.png"; }
say() { echo "$*" | tee -a $S/result.txt; }
drag() {
  $B/Mouse down "$1" "$2"
  for i in 1 2 3 4 5 6; do $B/Mouse move $(( $1 + ($3 - $1) * i / 6 )) $(( $2 + ($4 - $2) * i / 6 )); sleep 0.25; done
  $B/Mouse up "$3" "$4"
}
# 切一次桌面，切完后每 0.1 秒记一次标签栏，共 3 秒；第一次看到 want 个标签栏的时间就是延迟
watch() {  # watch 方向(124 右/123 左) 名字 想要几个标签栏 这个桌面上的窗口名
  local t0=$(python3 -c 'import time;print(time.time())')
  $B/Mouse ctrl $1 0 0
  local first=""; wfirst=""
  for i in $(seq 1 30); do
    local b=$($B/Bars); local n=${b%%:*}
    local t=$(python3 -c "import time;print(round(time.time()-$t0,2))")
    # 这个桌面上的窗口第一次出现的时间（桌面 1 是 Alpha，桌面 2 是 Ypsi）
    [ -z "$wfirst" ] && echo "$b" | grep -q "wins.*$4" && wfirst=$t
    echo "$2 t=$t bars $b" >> $S/samples.txt
    [ -z "$first" ] && [ "$n" = "$3" ] && first=$t
    [ $i = 3 ] && shot "$2-early"
    sleep 0.1
  done
  shot "$2-late"
  say "$2: window $4 visible at ${wfirst:-never} s, tab bar visible at ${first:-never} s (tab bar delay = bar time - window time)"
}

defaults delete com.solomenn.windowtabs testNotch 2>/dev/null
defaults delete com.solomenn.windowtabs savedGroups 2>/dev/null
defaults write com.solomenn.windowtabs autoJoin -bool false
# 上一次测试把菜单栏设成了自动隐藏 → 改回来，重启菜单栏和程序坞；没设过就不重启（重启后几秒内读窗口会很慢）
if defaults read -g _HIHideMenuBar >/dev/null 2>&1; then defaults delete -g _HIHideMenuBar; killall SystemUIServer ControlCenter Dock 2>/dev/null; sleep 6; fi
# 屏幕高度：DummyWin 的 y 从屏幕底边往上量，窗口要贴近顶边，y = 屏幕高 - 窗口高 - 45
SH=$($B/Bars screen)
rm -f /tmp/windowtabs-state.json
$B/DummyWin Alpha 300 $((SH - 445)) 700 400 red &
$B/DummyWin Beta 900 $((SH - 345)) 500 300 blue &
sleep 3
open $B/WindowTabs.app
# 等 WindowTabs 第一次把各组情况写进 /tmp/windowtabs-state.json，并且里面有 Alpha 和 Beta（最多等 90 秒），记下等了多久
t0=$(date +%s)
until grep -q Beta /tmp/windowtabs-state.json 2>/dev/null && grep -q Alpha /tmp/windowtabs-state.json; do sleep 0.5; [ $(( $(date +%s) - t0 )) -gt 90 ] && break; done
say "diag: screen height $SH, WindowTabs ready after $(( $(date +%s) - t0 )) s"
say "diag: WindowTabs pid=$(pgrep -x WindowTabs) arch=$(uname -m) state=$(ls -la /tmp/windowtabs-state.json 2>&1)"
say "diag: crash reports: $(ls ~/Library/Logs/DiagnosticReports/ 2>&1 | grep -i -E 'windowtabs|dummy|mouse' | tr '\n' ' ')"
say "diag: spaces: $(defaults read com.apple.spaces 2>/dev/null | grep -c ManagedSpaceID)"
read AX AY < <(python3 ci/state.py tab Alpha)
read BX BY < <(python3 ci/state.py tab Beta)
drag $BX $BY $AX $AY
sleep 2
say "desktop 1 bars: $($B/Bars)"
$B/Mouse ctrl 124 0 0
sleep 2
$B/DummyWin Ypsi 200 $((SH - 445)) 600 400 green &
sleep 3
say "desktop 2 bars: $($B/Bars)"
$B/Mouse ctrl 123 0 0
sleep 3

say "== round 1: bars below the menu bar"
for k in 1 2 3; do
  sleep 2; watch 124 r1-to2-$k 1 Ypsi
  sleep 2; watch 123 r1-to1-$k 1 Alpha
done

say "== round 2: notch + auto-hide menu bar (bars in the top strip, like the user's Mac)"
defaults write -g _HIHideMenuBar -bool true
killall SystemUIServer ControlCenter Dock 2>/dev/null
sleep 4
defaults write com.solomenn.windowtabs testNotch "452,572,38"
sleep 4
say "desktop 1 bars: $($B/Bars)"
$B/Mouse ctrl 124 0 0; sleep 4; say "desktop 2 bars: $($B/Bars)"
$B/Mouse ctrl 123 0 0; sleep 4
for k in 1 2 3; do
  sleep 2; watch 124 r2-to2-$k 1 Ypsi
  sleep 2; watch 123 r2-to1-$k 1 Alpha
done
cp ~/Library/Logs/WindowTabs.log $S/ 2>/dev/null
say "log: desktop sliding detected $(grep -c "desktop sliding" ~/Library/Logs/WindowTabs.log) times, pushed off $(grep -c "pushed off" ~/Library/Logs/WindowTabs.log) times, desktop switched $(grep -c "desktop switched" ~/Library/Logs/WindowTabs.log) times"
# 把这次编出来的 WindowTabs 换到 Releases 里（用户用 install.sh 装的就是它）
( cd $B && rm -f WindowTabs.zip && ditto -c -k --keepParent WindowTabs.app WindowTabs.zip && gh release upload latest WindowTabs.zip --clobber --repo Solomenn/mac-window-tabs ) && say "release: uploaded $(git rev-parse --short HEAD)" || say "release: upload failed"
