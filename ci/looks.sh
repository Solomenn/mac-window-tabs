#!/bin/bash
# 截图看样子：一组 8 个标签（窄标签）、固定成图标的名字、改名输入框，浅色和深色各一遍
cd "$(dirname "$0")/.."
B=$PWD/build; S=$PWD/shots; J=/tmp/windowtabs-state.json; mkdir -p $S
tab() { python3 ci/state.py tab "$1"; }
lim() { local s=$1; shift; perl -e 'alarm shift; exec @ARGV' "$s" "$@"; }
dark() { lim 15 osascript -e "tell application \"System Events\" to tell appearance preferences to set dark mode to $1" > /dev/null 2>&1; sleep 2; }
pkill -f DummyWin; pkill -x WindowTabs; sleep 1
for k in savedGroups pinnedWindows pinnedApps tabNames testNotch; do defaults delete com.solomenn.windowtabs $k 2>/dev/null; done
open $B/WindowTabs.app; sleep 3
for w in One Two; do $B/DummyWin $w 300 100 500 300 blue > /dev/null 2>&1 & sleep 2.5; $B/WinCtl setframe $w $([ $w = One ] && echo "300 400 500 250" || echo "60 100 500 250"); sleep 0.6; done
read X Y < <(tab Two); read A C < <(tab One); $B/Mouse down $X $Y; $B/Mouse move $(((X+A)/2)) $(((Y+C)/2)); sleep 0.1; $B/Mouse move $A $C; sleep 0.2; $B/Mouse up $A $C; sleep 1.5
for w in Three Four Five Six Seven Eight; do $B/DummyWin $w 300 100 500 300 blue > /dev/null 2>&1 & sleep 3; done
for m in light dark; do
  [ $m = dark ] && dark true
  $B/Mouse hover 60 650; sleep 0.6; screencapture -x $S/look-$m-1.png
  $B/Mouse hover $(tab Eight); sleep 0.6; screencapture -x $S/look-$m-2.png
  $B/Mouse cmdclick $(tab Three); sleep 0.6; screencapture -x $S/look-$m-3.png; $B/Mouse key 53 0 0; sleep 0.4
  $B/Mouse rclick $(tab Four); sleep 0.6; $B/Mouse click $(lim 20 $B/WinCtl menuitem 固定成图标); sleep 1; $B/Mouse hover 60 650; sleep 0.4; $B/Mouse hover $(tab Four); sleep 1; screencapture -x $S/look-$m-4.png
  $B/Mouse rclick $(tab Four); sleep 0.6; $B/Mouse click $(lim 20 $B/WinCtl menuitem 取消固定); sleep 1
done
dark false
pkill -f DummyWin; pkill -x WindowTabs
