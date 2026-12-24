#!/bin/bash
# 录一段录屏看动画顺不顺：新标签展开、切换、关掉、合并时的蓝色、拉出去、图标的名字（先关掉测试机的"减弱动态效果"）
cd "$(dirname "$0")/.."; B=build; S=shots; J=/tmp/windowtabs-state.json; mkdir -p $S
pkill -x WindowTabs; pkill -f DummyWin; $B/WinCtl closeall com.apple.finder; sleep 1
for k in savedGroups pinnedApps pinnedWindows tabNames testNotch; do defaults delete com.solomenn.windowtabs $k 2>/dev/null; done
defaults write com.solomenn.windowtabs autoJoin -bool true
defaults write com.apple.universalaccess reduceMotion -bool false; killall -HUP cfprefsd universalaccessd 2>/dev/null; sleep 2
open $B/WindowTabs.app; sleep 3
tab() { python3 ci/state.py tab "$1"; }
btn() { python3 -c "import json;[print(int(t['x']+t['w']-$2),int(t['y']+t['h']/2)) for g in json.load(open('$J'))['groups'] for t in g['tabs'] if t['title']=='$1']" | head -1; }
mark() { echo "$(python3 -c 'import time;print(round(time.time()-'$T0',2))') $1" >> $S/marks.txt; }
$B/DummyWin Alpha 200 420 760 300 red > /dev/null 2>&1 & sleep 2.5; $B/DummyWin Beta 60 60 400 250 blue > /dev/null 2>&1 & sleep 2.5
rm -f $S/motion.mov $S/marks.txt; screencapture -v -V 24 -x $S/motion.mov > /dev/null 2>&1 & T0=$(python3 -c 'import time;print(time.time())'); sleep 2.5
mark merge; $B/Mouse glide $(tab Beta) $(tab Alpha); sleep 1
mark open; $B/DummyWin Gamma 60 60 400 250 green > /dev/null 2>&1 & sleep 3
mark switch; $B/Mouse click $(tab Alpha); sleep 1
mark hover; $B/Mouse hover $(tab Beta); sleep 1
mark close; $B/Mouse click $(btn Beta 16); sleep 1.5
mark pull; read X Y < <(tab Gamma); $B/Mouse glide $X $Y $((X-40)) $((Y+220)); sleep 1.2
mark end; sleep 8
pkill -f DummyWin; defaults write com.apple.universalaccess reduceMotion -bool true; killall -HUP cfprefsd universalaccessd 2>/dev/null
