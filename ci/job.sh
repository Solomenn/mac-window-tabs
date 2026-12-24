#!/bin/bash
# 一直开着的测试机每次跑这个文件（ci/keep.sh 负责编译、开权限、开好桌面 2）
# 现在做：录下"标签拖进另一排时旁边的标签让位置"的动画
cd "$(dirname "$0")/.."; B=build; S=shots; J=/tmp/windowtabs-state.json; mkdir -p $S
pkill -f ci/clicks; pkill -x WindowTabs; pkill -f DummyWin; $B/WinCtl closeall com.apple.finder; sleep 1
for k in savedGroups pinnedApps pinnedWindows tabNames testNotch; do defaults delete com.solomenn.windowtabs $k 2>/dev/null; done
defaults write com.solomenn.windowtabs autoJoin -bool false
defaults write com.apple.universalaccess reduceMotion -bool false; killall -HUP cfprefsd universalaccessd 2>/dev/null; sleep 2
open $B/WindowTabs.app; sleep 3
tab() { python3 ci/state.py tab "$1"; }
mark() { echo "$(python3 -c 'import time;print(round(time.time()-'$T0',2))') $1" >> $S/marks.txt; }
$B/DummyWin Alpha 200 420 760 300 red > /dev/null 2>&1 & sleep 2.5
for t in Beta Gamma; do $B/DummyWin $t 60 60 400 250 blue > /dev/null 2>&1 & sleep 2.5; $B/Mouse glide $(tab $t) $(tab Alpha); sleep 1.5; done
$B/DummyWin Del 60 100 400 250 green > /dev/null 2>&1 & sleep 2.5
cp $J $S/before.json
read x y < <(tab Del); read bx by < <(tab Beta); read gx gy < <(tab Gamma)
rm -f $S/motion.mov $S/marks.txt; screencapture -v -V 14 -x $S/motion.mov > /dev/null 2>&1 & T0=$(python3 -c 'import time;print(time.time())'); sleep 2.5
mark glide; $B/Mouse glide $x $y $((bx-20)) $by; mark dropped; sleep 1.5
cp $J $S/after.json; mark end; sleep 10
mkdir -p /tmp/mv; cp shots/motion.mov shots/marks.txt shots/before.json shots/after.json /tmp/mv/; ONLY=top bash ci/clicks.sh; cp /tmp/mv/* shots/
