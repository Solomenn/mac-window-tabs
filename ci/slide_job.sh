#!/bin/bash
# 要看标签滑动顺不顺时，把这个文件的内容放进 ci/job.sh（一直开着的测试机跑的是 ci/job.sh）
# 做什么：录一段拖标签换位置的录屏（真实速度），看滑动顺不顺；录屏和截图推到 ci-keep-macos-26 分支
cd "$(dirname "$0")/.."; B=build; S=shots; J=/tmp/windowtabs-state.json
pkill -f ci/clicks.sh; pkill -f ci/full.sh; pkill -x WindowTabs; pkill -f DummyWin; $B/WinCtl closeall com.apple.finder; sleep 1
defaults delete com.solomenn.windowtabs savedGroups; defaults delete com.solomenn.windowtabs pinnedApps; defaults delete com.solomenn.windowtabs testNotch
defaults write com.solomenn.windowtabs autoJoin -bool false
# 测试机默认开着"减弱动态效果"时标签会直接到位、不滑动；关掉它，录屏才是普通用户 Mac 上的样子
rm() { swift -e 'import Cocoa; print("reduceMotion =", NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)'; }
echo "before: $(rm)" > $S/result.txt
defaults write com.apple.universalaccess reduceMotion -bool false; killall -HUP cfprefsd universalaccessd 2>/dev/null; sleep 2
echo "after: $(rm)" >> $S/result.txt
unset -f rm
open $B/WindowTabs.app; sleep 3
tab() { python3 ci/state.py tab "$1"; }
i=0; for w in "Alpha 300 440 700 300 red" "Beta 300 60 700 250 blue" "Gamma 20 60 260 250 green" "Delta 20 400 260 250 gray"; do $B/DummyWin $w > /dev/null 2>&1 & sleep 2.5; done
for w in Beta Gamma Delta; do $B/WinCtl raise $w; sleep 1; $B/Mouse glide $(tab $w) $(tab Alpha); sleep 1.5; done
read AX AY < <(tab Alpha); read BX BY < <(tab Beta); read GX GY < <(tab Gamma); read DX DY < <(tab Delta)
rm -f $S/slide.mov; screencapture -v -V 14 -x $S/slide.mov > /dev/null 2>&1 & sleep 2
$B/Mouse glide $AX $AY $GX $((AY + 6)) $BX $((AY + 4)) $((DX + 60)) $((AY + 8))
sleep 0.8
$B/Mouse glide $GX $AY $((GX + 40)) $((AY + 120)) $AX $((AY + 10))
wait %5 2>/dev/null; sleep 4
python3 -c "import json;print([[t['title'] for t in g['tabs']] for g in json.load(open('$J'))['groups']])" >> $S/result.txt
ls -la $S >> $S/result.txt
pkill -f DummyWin
defaults delete com.solomenn.windowtabs autoJoin
