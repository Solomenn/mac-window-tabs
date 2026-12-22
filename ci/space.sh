#!/bin/bash
# 要单独测切换桌面时，把这个文件的内容放进 ci/job.sh（一直开着的测试机跑的是 ci/job.sh）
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
watch() {  # watch 方向(124 右/123 左) 名字 这个桌面的标签栏左边的 x 这个桌面上的窗口名
  local t0=$(python3 -c 'import time;print(time.time())')
  $B/Mouse ctrl $1 0 0
  local first=""; wfirst=""
  for i in $(seq 1 30); do
    local b=$($B/Bars); local n=${b%%:*}
    local t=$(python3 -c "import time;print(round(time.time()-$t0,2))")
    # 这个桌面上的窗口第一次出现的时间（桌面 1 是 Alpha，桌面 2 是 Ypsi）
    [ -z "$wfirst" ] && echo "$b" | grep -q "wins.*$4" && wfirst=$t
    echo "$2 t=$t bars $b" >> $S/samples.txt
    [ -z "$first" ] && echo "$b" | grep -q " $3," && first=$t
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
autohide() { perl -e 'alarm shift; exec @ARGV' 15 osascript -e "tell application \"System Events\" to tell dock preferences to set autohide menu bar to $1" 2>&1; }
autohide false
if defaults read -g _HIHideMenuBar >/dev/null 2>&1; then defaults delete -g _HIHideMenuBar; killall SystemUIServer ControlCenter Dock 2>/dev/null; sleep 6; fi
# 屏幕高度：DummyWin 的 y 从屏幕底边往上量，窗口要贴近顶边，y = 屏幕高 - 窗口高 - 45
SH=$($B/Bars screen)
rm -f /tmp/windowtabs-state.json
$B/DummyWin Alpha 300 $((SH - 445)) 700 400 red &
$B/DummyWin Beta 480 $((SH - 345)) 500 300 blue &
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
$B/DummyWin Ypsi 580 $((SH - 445)) 440 400 green &
sleep 3
say "desktop 2 bars: $($B/Bars)"
$B/Mouse ctrl 123 0 0
sleep 3

# 用系统设置那个开关打开"自动隐藏菜单栏"（只改 defaults 的话，菜单栏不会真的收回去）
say "autohide menu bar: $(autohide true)"
$B/Mouse hover 850 600
sleep 4
defaults write com.solomenn.windowtabs testNotch "452,572,38"
sleep 4
say "desktop 1 bars: $($B/Bars)"
X1=$($B/Bars | sed 's/^[0-9]*: \([0-9]*\),.*/\1/')   # 桌面 1 标签栏左边的 x
$B/Mouse ctrl 124 0 0; sleep 4; X2=$($B/Bars | sed 's/^[0-9]*: \([0-9]*\),.*/\1/'); say "desktop 2 bars: $($B/Bars)"
$B/Mouse ctrl 123 0 0; sleep 4

# 照用户录屏来一遍：模拟刘海 + 菜单栏自动隐藏，鼠标碰一下屏幕顶边（菜单栏弹出来）再移开，然后切桌面
#   want：窗口出现时标签栏就在（两个时间一样）；用 Releases 里现在的旧版跑一遍，再用这次的新版跑一遍
user_case() {  # user_case 名字
  defaults write com.solomenn.windowtabs testNotch "452,572,38"
  for k in 1 2 3; do
    $B/Mouse hover 850 0; sleep 0.8; $B/Mouse hover 850 600; sleep 1.5
    watch 124 $1-to2-$k "$X2" Ypsi
    $B/Mouse hover 850 0; sleep 0.8; $B/Mouse hover 850 600; sleep 1.5
    watch 123 $1-to1-$k "$X1" Alpha
  done
  # 两个桌面的标签栏叠在一起的地方：在桌面 1 点 Alpha、Beta 各一次，看亮着的是不是点到的
  for name in Alpha Beta Alpha Beta; do
    read X Y < <(python3 ci/state.py tab $name); $B/Mouse click $X $Y; sleep 1
    say "$1 click $name: active=$(python3 -c "import json;print([g['active'] for g in json.load(open('/tmp/windowtabs-state.json'))['groups'] if any(t['title']=='$name' for t in g['tabs'])])")"
  done
  # 桌面 2 上点 Ypsi 的标签（和桌面 1 的 Alpha 标签叠在同一位置）：点击不能被桌面 1 那排标签抢走（taken over 要是 0）
  local n0=$(grep -c "taken over" ~/Library/Logs/WindowTabs.log)
  $B/Mouse ctrl 124 0 0; sleep 2; $B/Mouse click 650 24; sleep 1; $B/Mouse ctrl 123 0 0; sleep 2
  say "$1 click Ypsi on desktop 2: clicks taken by another bar = $(( $(grep -c "taken over" ~/Library/Logs/WindowTabs.log) - n0 )) (want 0)"
  # Alpha 的程序卡住（暂停它的进程）时点 Alpha 的标签：0.3 秒后截图，Alpha 的标签要已经亮了
  local pid=$(pgrep -f 'DummyWin Alpha')
  read X Y < <(python3 ci/state.py tab Alpha)
  kill -STOP $pid; $B/Mouse click $X $Y; sleep 0.3; shot "$1-busy-click"; sleep 3; kill -CONT $pid; sleep 1
}
swap() {  # swap 程序路径：退出现在的 WindowTabs，打开这一个
  pkill -x WindowTabs; sleep 1; open "$1"; sleep 5
}
say "== new version"
user_case new
cp ~/Library/Logs/WindowTabs.log $S/new.log
say "log new: menu bar hides itself $(grep -c "menu bar shown=false" $S/new.log) times, sliding $(grep -c "desktop sliding" $S/new.log), pushed off $(grep -c "pushed off" $S/new.log), bring here $(grep -c "bring it here" $S/new.log), clicks taken $(grep -c "taken over" $S/new.log)"
rm -rf /tmp/old && mkdir -p /tmp/old && gh release download latest --repo Solomenn/mac-window-tabs -p WindowTabs.zip -D /tmp/old && ditto -x -k /tmp/old/WindowTabs.zip /tmp/old
say "== old version (what the user has now)"
swap /tmp/old/WindowTabs.app
user_case old
pkill -x WindowTabs
