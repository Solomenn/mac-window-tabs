#!/bin/bash
# 要测调度中心时，把 ci/job.sh 写成运行这个文件（一直开着的测试机跑的是 ci/job.sh）
# 现在测：
#   1. Alpha、Beta、Gam 合成一组 → 打开调度中心 → 点其中一个缩略图回来 → 每个窗口的位置和大小都要和进去之前一样；每个窗口新版点 10 次、旧版点 3 次，每次先点一下窗口里面再进调度中心：旧版就是这样把组改成缩略图大小的
#      先用这次的新版跑，再用 Releases 里现在的旧版跑一遍（看能不能重现问题）
#   2. 一个单独成组的窗口被程序藏起来（不销毁）→ 空标签栏要收起来 → 窗口再出现，标签栏要回来
#   3. 拖标题栏、拖边角，整组照样跟着走
cd "$(dirname "$0")/.."
S=shots; B=build; mkdir -p $S; : > $S/result.txt
L=~/Library/Logs/WindowTabs.log
say() { echo "$*" | tee -a $S/result.txt; }
check() { if [ "$2" = "$3" ]; then say "PASS $1: $2"; else say "FAIL $1: got $2, want $3"; fi; }
tab() { python3 ci/state.py tab "$1"; }
drag() { $B/Mouse down $1 $2; for i in 1 2 3 4 5 6; do $B/Mouse move $(( $1 + ($3 - $1) * i / 6 )) $(( $2 + ($4 - $2) * i / 6 )); sleep 0.1; done; $B/Mouse up $3 $4; sleep 2; }
frames() { echo "$($B/WinCtl frame Alpha)|$($B/WinCtl frame Beta)|$($B/WinCtl frame Gam)"; }
bar() { python3 -c "import json;print([g['panel'] for g in json.load(open('/tmp/windowtabs-state.json'))['groups'] if any(t['title']=='$1' for t in g['tabs'])])"; }
SH=$($B/Bars screen)
round() {  # round 名字 程序路径 每个窗口点几次
  pkill -x WindowTabs; pkill -f DummyWin; sleep 1.5
  defaults delete com.solomenn.windowtabs savedGroups 2>/dev/null
  defaults write com.solomenn.windowtabs autoJoin -bool false
  rm -f $L /tmp/windowtabs-state.json
  $B/DummyWin Alpha 100 $((SH - 600)) 700 450 red & sleep 1
  $B/DummyWin Beta 300 $((SH - 640)) 600 400 blue & sleep 1
  $B/DummyWin Gam 360 $((SH - 680)) 500 350 green & sleep 2
  open "$2"; until grep -q Gam /tmp/windowtabs-state.json 2>/dev/null; do sleep 0.5; [ $((n++)) -gt 120 ] && break; done; sleep 2
  drag $(tab Gam) $(tab Alpha); $B/WinCtl raise Beta; sleep 1.5; drag $(tab Beta) $(tab Alpha); sleep 3
  check "$1 setup: one group" "$(python3 ci/state.py count Alpha)" 3
  F0=$(frames); P0=$(bar Alpha)
  say "== $1: grouped $(python3 ci/state.py count Alpha) tabs, frames $F0, bar $P0"
  for w in Alpha Beta Gam; do for k in $(seq 1 $3); do
    # 先点标签切到这个窗口、再点一下窗口里面：调度中心里的点击 WindowTabs 只收得到松开，它记着的"鼠标按在哪个窗口上"是进去之前的这一下
    $B/Mouse click $(tab $w); sleep 1.2; read X Y W H <<< "$($B/WinCtl frame $w)"
    $B/Mouse click $((X + W / 2)) $((Y + H / 2)); sleep 1.2
    open -a "Mission Control"; sleep 1.8
    D=$($B/WinCtl drawn $w)
    [ $k$w = 1Beta ] && screencapture -x $S/$1-mission.png
    read X Y W H <<< "$D"
    $B/Mouse click $((X + W / 2)) $((Y + H / 2)); sleep 2.5
    check "$1 $k click $w thumbnail (drawn at $D)" "$(frames)" "$F0"
    check "$1 $k bar after $w" "$(bar Alpha)" "$P0"
    [ "$(frames)" != "$F0" ] && screencapture -x $S/$1-bad-$k$w.png
  done; done
  screencapture -x $S/$1-end.png
  say "$1 taps: started $(grep -c 'tap started' $L), not created $(grep -c 'tap not created' $L)"
  cp $L $S/$1.log
}
rm -rf /tmp/old && mkdir -p /tmp/old && curl -fsSL -o /tmp/old/w.zip https://github.com/Solomenn/mac-window-tabs/releases/latest/download/WindowTabs.zip && ditto -x -k /tmp/old/w.zip /tmp/old
round new $B/WindowTabs.app 10

say "== drag and resize still move the group"
A=$(tab Gam); $B/Mouse click $A; sleep 1.5
read X Y W H <<< "$($B/WinCtl frame Gam)"
drag $((X + W - 60)) $((Y + 12)) $((X + W)) $((Y + 52))
G=$($B/WinCtl frame Gam); check "title bar drag: others follow Gam" "$(frames)" "$G|$G|$G"
[ "$G" = "$X $Y $W $H" ] && say "FAIL title bar drag did not move anything: $G"
read X Y W H <<< "$($B/WinCtl frame Gam)"
drag $((X + W - 2)) $((Y + H - 2)) $((X + W - 102)) $((Y + H - 72))
G=$($B/WinCtl frame Gam); check "corner drag: others follow Gam" "$(frames)" "$G|$G|$G"
[ "$G" = "$X $Y $W $H" ] && say "FAIL corner drag did not resize anything: $G"
screencapture -x $S/new-dragged.png

say "== window hidden by its own app"
pkill -f DummyWin; sleep 2
open -n $B/DummyApp.app --args Omi 200 300 400 300 blue hideandwait
sleep 1.7; say "bars with window: $($B/Bars)"
sleep 4; check "empty bar hidden" "$($B/Bars | cut -d: -f1)" 0
screencapture -x $S/zombie-hidden.png
open $B/DummyApp.app; sleep 2.5
check "bar back with the window" "$($B/Bars | cut -d: -f1)" 1
screencapture -x $S/zombie-back.png
cp $L $S/new-all.log
pkill -f DummyApp
round old /tmp/old/WindowTabs.app 3
pkill -f DummyWin; pkill -x WindowTabs
