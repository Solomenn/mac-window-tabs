#!/bin/bash
# 窗口贴到屏幕顶边以后，标签栏在不在：用各种方式把窗口贴到顶边，每次记下窗口位置、看得见的标签栏，并截图
cd "$(dirname "$0")/.."
B=$PWD/build; S=$PWD/shots; J=/tmp/windowtabs-state.json; R=$S/top.txt; L=~/Library/Logs/WindowTabs.log; mkdir -p $S; : > $R
say() { echo "$@" | tee -a $R; }
tab() { python3 ci/state.py tab "$1"; }
win() { $B/DummyWin "$@" > /dev/null 2>&1 & sleep 2.5; }
lim() { local s=$1; shift; perl -e 'alarm shift; exec @ARGV' "$s" "$@"; }
drag() { $B/Mouse down $1 $2; for i in 1 2 3 4 5 6 7 8; do $B/Mouse move $(( $1 + ($3 - $1) * i / 8 )) $(( $2 + ($4 - $2) * i / 8 )); sleep 0.06; done; sleep ${5:-0.2}; $B/Mouse up $3 $4; }
# 记一步：st 名字 → 窗口位置、标签栏位置、这一步里日志新写的行；标签栏一个都看不见就写 MISSING
N=0
st() {
  sleep ${2:-2}
  local b=$($B/Bars); local miss=""; for w in Alpha Gam; do
    local f=$($B/WinCtl frame $w); [ "$f" = "not found" ] && continue
    python3 - "$w" "$f" "$b" <<'P' || miss="$miss $w"
import sys,re
f=[int(float(v)) for v in re.findall(r'-?\d+\.?\d*',sys.argv[2])]
bars=[tuple(map(int,x)) for x in re.findall(r'(-?\d+),(-?\d+),(\d+),(\d+)',sys.argv[3])]
sys.exit(0 if any(abs(y+h-f[1])<=2 and x<f[0]+f[2] and x+w>f[0] for x,y,w,h in bars) else 1)
P
  done
  say "[$1] Alpha $($B/WinCtl frame Alpha) | Beta $($B/WinCtl frame Beta) | Gam $($B/WinCtl frame Gam) | bars $b${miss:+  <<<<< MISSING:$miss}"
  tail -n +$((N+1)) $L | grep -vE "mouseDown|finish dragging|screen frame" | cut -c21- | tail -8 | sed 's/^/      /' >> $R
  N=$(wc -l < $L); screencapture -x "$S/top-$1.png"
}
title() { [ "$($B/WinCtl frame $1)" = "not found" ] && { echo 300 740; return; }; local f=($($B/WinCtl frame $1)); echo $((${f[0]%.*}+${f[2]%.*}/2)) $((${f[1]%.*}+14)); }
pkill -f DummyWin; pkill -x WindowTabs; sleep 1
for k in savedGroups pinnedWindows pinnedApps tabNames testNotch noAutoJoin; do defaults delete com.solomenn.windowtabs $k 2>/dev/null; done
$B/WinCtl closeall com.apple.finder
defaults write com.apple.WindowManager EnableTilingByEdgeDrag -bool true; defaults write com.apple.WindowManager EnableTopTilingByEdgeDrag -bool true; defaults write com.apple.WindowManager EnableTiledWindowMargins -bool ${MARGIN:-false}; killall WindowManager; sleep 2
lim 15 osascript -e 'tell application "System Events" to tell dock preferences to set autohide menu bar to true'; sleep 3
defaults write com.solomenn.windowtabs testNotch "452,572,38"
rm -f $L; open $B/WindowTabs.app; sleep 3
win Alpha 100 300 500 300 red; win Beta 60 100 400 250 blue; drag $(tab Beta) $(tab Alpha); sleep 1.5
win Gam 560 200 400 260 green
drag $(tab Gam) 760 500; sleep 1
st start
say "== 1 拖标题栏到顶边附近（离顶边 30）"; drag $(title Alpha) 400 45; $B/Mouse hover 300 600; st 1-near-top
drag $(title Alpha) 400 300; $B/Mouse hover 300 700; st 1-back
say "== 2 拖标题栏一直推到屏幕顶边，马上松手"; drag $(title Alpha) 400 0 0; $B/Mouse hover 300 600; st 2-top-quick
drag $(title Alpha) 400 300; $B/Mouse hover 300 700; st 2-back
say "== 3 推到顶边停 1.5 秒（系统自动铺满），松手"; drag $(title Alpha) 400 0 1.5; st 3-tile-mouse-at-top 1.5; $B/Mouse hover 300 600; st 3-tile
st 3-tile-later 4
say "   直接改大小试试：Beta 现在 $($B/WinCtl frame Beta)"; $B/WinCtl setframe Beta 0 38 1024 673; sleep 0.5; say "   改成高 673 → $($B/WinCtl frame Beta)"; $B/WinCtl setframe Beta 0 38 1000 600; sleep 0.5; say "   改成 1000x600 → $($B/WinCtl frame Beta)"
drag $(title Alpha) 400 350; $B/Mouse hover 300 700; st 3-back
say "== 4 再来 3 遍铺满"; for k in 1 2 3; do drag $(title Alpha) 400 0 1.5; $B/Mouse hover 300 600; st 4-tile-$k; drag $(title Alpha) 400 350; $B/Mouse hover 300 700; sleep 1; done
say "== 5 推到左边、右边（系统自动占左半、右半）"; drag $(title Alpha) 0 300 0.15; $B/Mouse hover 300 600; st 5-left
drag $(title Gam) 1023 300 0.15; $B/Mouse hover 300 600; st 5-right
say "== 6 左上角"; drag $(title Alpha) 0 0 0.15; $B/Mouse hover 300 600; st 6-topleft
say "== 7 双击标题栏放大"; drag $(title Alpha) 400 300; sleep 1; $B/Mouse dclick $(title Alpha); $B/Mouse hover 300 600; st 7-zoom
say "== 8 程序自己把窗口摆到 y=0、20、32、38、46"; for y in 0 20 32 38 46; do $B/WinCtl raise Alpha; $B/WinCtl setframe Alpha 100 $y 400 300; $B/WinCtl setframe Gam 560 $y 400 260; st 8-y$y 2.5; done
say "== 9 鼠标碰顶边叫出菜单栏，再移开"; $B/Mouse hover 1000 0; st 9-menu 1.5; $B/Mouse hover 300 600; st 9-after 2.5
say "== 10 拖到右边缘停 2.5 秒：窗口被带到桌面 2，标签栏要跟过去"; $B/WinCtl setframe Gam 400 300 400 260; sleep 1; drag $(title Gam) 1023 400 2.5; $B/Mouse hover 300 700; st 10-other-desktop 4
$B/Mouse ctrl 123 0 0; st 10-back-to-1 2.5
pkill -x WindowTabs; pkill -f DummyWin
