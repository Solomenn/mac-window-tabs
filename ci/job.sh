#!/bin/bash
# 一直开着的测试机每次跑这个文件（ci/keep.sh 负责编译、开权限、开好桌面 2）
# 现在测：只测切换桌面：桌面 1 上 Alpha、Beta 合成一组，桌面 2 上开着 Ypsi；用 ⌃→ ⌃← 来回切，每 0.1 秒记一次屏幕上看得到的标签栏
#   第一轮：标签栏在菜单栏下面（普通）；第二轮：模拟刘海 + 菜单栏自动隐藏，标签栏在最顶上那一条里（和用户一样）
set -x
cd "$(dirname "$0")/.."
S=shots; mkdir -p $S; B=build
shot() { screencapture -x "$S/$1.png"; }
say() { echo "$*" | tee -a $S/result.txt; }
drag() {
  $B/Mouse down "$1" "$2"
  for i in 1 2 3 4 5 6; do $B/Mouse move $(( $1 + ($3 - $1) * i / 6 )) $(( $2 + ($4 - $2) * i / 6 )); sleep 0.25; done
  $B/Mouse up "$3" "$4"
}
# 切一次桌面，切完后每 0.1 秒记一次标签栏，共 3 秒；第一次看到 want 个标签栏的时间就是延迟
watch() {  # watch 方向(124 右/123 左) 名字 想要几个标签栏
  local t0=$(python3 -c 'import time;print(time.time())')
  $B/Mouse ctrl $1 0 0
  local first=""
  for i in $(seq 1 30); do
    local b=$($B/Bars); local n=${b%%:*}
    local t=$(python3 -c "import time;print(round(time.time()-$t0,2))")
    echo "$2 t=$t bars $b" >> $S/samples.txt
    [ -z "$first" ] && [ "$n" = "$3" ] && first=$t
    [ $i = 3 ] && shot "$2-early"
    sleep 0.1
  done
  shot "$2-late"
  say "$2: first time with $3 bars = ${first:-never} s after the key (the desktop animation itself takes about 0.5-1 s)"
}

defaults delete com.solomenn.windowtabs testNotch 2>/dev/null
defaults delete com.solomenn.windowtabs savedGroups 2>/dev/null
defaults write com.solomenn.windowtabs autoJoin -bool false
defaults delete -g _HIHideMenuBar 2>/dev/null; killall SystemUIServer ControlCenter Dock 2>/dev/null; sleep 4
$B/DummyWin Alpha 300 45 700 400 red &
$B/DummyWin Beta 900 45 500 300 blue &
sleep 3
open $B/WindowTabs.app
sleep 4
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
$B/DummyWin Ypsi 200 45 600 400 green &
sleep 3
say "desktop 2 bars: $($B/Bars)"
$B/Mouse ctrl 123 0 0
sleep 3

say "== round 1: bars below the menu bar"
for k in 1 2 3; do
  sleep 2; watch 124 r1-to2-$k 1
  sleep 2; watch 123 r1-to1-$k 1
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
  sleep 2; watch 124 r2-to2-$k 1
  sleep 2; watch 123 r2-to1-$k 1
done
cp ~/Library/Logs/WindowTabs.log $S/ 2>/dev/null
