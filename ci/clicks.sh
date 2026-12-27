#!/bin/bash
# 测试标签上的鼠标操作：点 ×、点 –、右键菜单里的每一项、拖标签合并
#   重点测两组窗口的标签栏叠在一起时：操作要落在看得见的、最上面那排标签上
# 每一项打印 PASS 或 FAIL，写进 shots/result.txt
cd "$(dirname "$0")/.."
S=shots; B=build; mkdir -p $S; : > $S/result.txt
say() { echo "$*" | tee -a $S/result.txt; }
check() { if [ "$2" = "$3" ]; then say "PASS $1: $2"; else say "FAIL $1: got $2, want $3"; screencapture -x "$S/fail-$(echo "$1" | cut -c1-40 | tr ' /' '__').png"; fi; }
J=/tmp/windowtabs-state.json
tab() { python3 ci/state.py tab "$1"; }
count() { python3 ci/state.py count "$1"; }
# btn 标题 离标签右边多远：× 是 16，– 是 34
btn() { python3 -c "import json;[print(int(t['x']+t['w']-$2),int(t['y']+t['h']/2)) for g in json.load(open('$J'))['groups'] for t in g['tabs'] if t['title']=='$1']" | head -1; }
grp() { python3 -c "import json;print(','.join(sorted(t['title'] for g in json.load(open('$J'))['groups'] if any(t['title']=='$1' for t in g['tabs']) for t in g['tabs'])))"; }
hid() { $B/WinCtl hidden "$1"; }
alive() { pgrep -f "DummyWin $1 " > /dev/null && echo yes || echo no; }
lim() { local s=$1; shift; perl -e 'alarm shift; exec @ARGV' "$s" "$@"; }
drag() { $B/Mouse down $1 $2; for i in 1 2 3 4 5 6; do $B/Mouse move $(( $1 + ($3 - $1) * i / 6 )) $(( $2 + ($4 - $2) * i / 6 )); sleep 0.05; done; $B/Mouse up $3 $4; sleep 1.5; }
front() { $B/WinCtl raise "$1"; sleep 1.2; }
menu() {  # menu 标签 菜单项：右键点标签，再点菜单里的这一项
  $B/Mouse rclick $(tab "$1"); sleep 0.8
  local at=$(lim 20 $B/WinCtl menuitem "$2")
  screencapture -x "$S/menu-$MODE-$1-$2.png"
  if [ "$at" = none ] || [ -z "$at" ]; then say "FAIL $MODE menu on $1: item $2 not found"; $B/Mouse click 60 650; sleep 1; return; fi
  $B/Mouse click $at; sleep 1.5
}
after() { python3 -c "import json;[print(int(min(t['x']+t['w']*1.6,985)),int(t['y']+t['h']/2)) for g in json.load(open('$J'))['groups'] for t in g['tabs'] if t['title']=='$1']" | head -1; }   # 标签右边再过去一点：放在这里会排在它后面
open_win() { $B/DummyWin "$@" > /dev/null 2>&1 & sleep 2.5; }
fresh() {  # 关掉上次的窗口，重新打开 WindowTabs；开 Alpha、Beta（合成一组），再开 Sigma 盖在上面
  pkill -f DummyWin; pkill -x WindowTabs; sleep 1.5
  defaults delete com.solomenn.windowtabs savedGroups 2>/dev/null; defaults delete com.solomenn.windowtabs pinnedWindows 2>/dev/null; defaults delete com.solomenn.windowtabs tabNames 2>/dev/null; defaults delete com.solomenn.windowtabs pinnedNames 2>/dev/null; defaults delete com.solomenn.windowtabs pinnedApps 2>/dev/null
  open $B/WindowTabs.app; sleep 3
  open_win Alpha 300 440 700 300 red; open_win Beta 300 60 700 250 blue
  $B/Mouse hover 60 500
  drag $(tab Beta) $(tab Alpha)
  check "$MODE setup: Alpha and Beta grouped" "$(grp Alpha)" "Alpha,Beta"
  open_win Sigma 300 440 700 300 green
  front Sigma
}

run() {
  # ---- 两排标签叠在一起，Sigma 在最上面 ----
  fresh
  say "info $MODE: tab bar layers $($B/Bars layers)"
  screencapture -x $S/$MODE-overlap.png; cp $J $S/$MODE-overlap.json
  $B/Mouse click $(btn Sigma 34); sleep 1.5
  check "$MODE overlap: minus on Sigma hides Sigma" "$(hid Sigma) $(hid Alpha) $(hid Beta)" "true false false"
  for w in Alpha Beta Sigma; do $B/WinCtl unhide $w; done; sleep 1; front Sigma
  $B/Mouse click $(tab Sigma); sleep 1.2
  check "$MODE overlap: click Sigma keeps Sigma in front" "$($B/WinCtl front x)" "Sigma"
  menu Sigma 关闭标签
  check "$MODE overlap: menu close on Sigma quits it too" "$(count Sigma) $(count Alpha) $(alive Sigma)" "0 2 no"
  pkill -f "DummyWin Sigma"; sleep 1; open_win Sigma 300 440 700 300 green; front Sigma
  $B/Mouse click $(btn Sigma 16); sleep 2
  check "$MODE overlap: x on Sigma quits Sigma only" "$(alive Sigma) $(alive Alpha) $(alive Beta)" "no yes yes"
  pkill -f "DummyWin Sigma"; sleep 1; open_win Sigma 300 440 700 300 green; front Sigma
  drag $(tab Sigma) $(tab Beta)
  check "$MODE overlap: drag Sigma onto Beta" "$(grp Sigma)" "Alpha,Beta,Sigma"
  # ---- 一组三个标签：右键菜单每一项 ----
  menu Sigma 从组里拆出来
  check "$MODE menu detach" "$(grp Sigma) $(grp Alpha)" "Sigma Alpha,Beta"
  front Alpha
  menu Alpha 固定成图标
  check "$MODE menu pin" "$(python3 -c "import json;print([int(t['w']) for g in json.load(open('$J'))['groups'] for t in g['tabs'] if t['title']=='Alpha'][0])")" "36"
  menu Alpha 取消固定
  check "$MODE menu unpin" "$(python3 -c "import json;print([t['pinned'] for g in json.load(open('$J'))['groups'] for t in g['tabs'] if t['title']=='Alpha'][0])")" "False"
  defaults delete com.solomenn.windowtabs pinnedApps 2>/dev/null
  menu Alpha 关闭其他标签
  check "$MODE menu close others" "$(count Alpha) $(count Beta)" "1 0"
  # 剩下的菜单项：关闭右侧标签、关闭这一组、重命名标签
  fresh
  front Alpha
  menu Alpha 关闭右侧标签
  check "$MODE menu close right" "$(count Alpha) $(count Beta) $(count Sigma)" "1 0 1"
  front Sigma
  menu Sigma 重命名标签
  osascript -e 'tell application "System Events" to keystroke "Renamed"' -e 'tell application "System Events" to key code 36' > /dev/null 2>&1 & sleep 3
  check "$MODE menu rename" "$(count Renamed) $(count Sigma)" "1 0"
  menu Renamed 恢复原名
  check "$MODE menu restore name" "$(count Renamed) $(count Sigma)" "0 1"
  menu Sigma 关闭这一组
  check "$MODE menu close group" "$(count Sigma) $(count Alpha)" "0 1"
  # ---- 手很快：点完马上移走、很快地拖 ----
  fresh
  $B/Mouse flick $(btn Sigma 34); sleep 1.5
  check "$MODE fast minus" "$(hid Sigma)" "true"
  $B/WinCtl unhide Sigma; sleep 1; front Sigma
  $B/Mouse fastdrag $(tab Sigma) $(tab Beta); sleep 1.5
  check "$MODE fast drag Sigma onto Beta" "$(grp Sigma)" "Alpha,Beta,Sigma"
  $B/Mouse flick $(btn Sigma 16); sleep 2
  check "$MODE fast x" "$(alive Sigma)" "no"
  # ---- 最前面的程序正在卡 ----
  fresh
  open_win Busy 20 60 220 200 gray busy; sleep 2
  $B/WinCtl raise Beta; sleep 1.5
  open -a Finder; $B/Mouse click 100 620; sleep 1.5
  $B/Mouse flick $(btn Beta 34); sleep 2.5
  check "$MODE busy app: minus on Beta" "$(hid Beta)" "true"
  $B/WinCtl unhide Beta; sleep 1.5; front Sigma
  $B/Mouse fastdrag $(tab Sigma) $(tab Beta); sleep 2.5
  check "$MODE busy app: fast drag Sigma" "$(grp Sigma)" "Alpha,Beta,Sigma"
  pkill -9 -f "DummyWin Busy"
}

# 被别的窗口整个盖住的标签栏，点它上面那个窗口的内容时，不能点到它；菜单弹在它上面时也不能
covered() {
  fresh
  open_win Under 420 300 300 200 gray
  local at=$(tab Under)
  front Sigma; $B/WinCtl setframe Sigma 300 38 700 500; sleep 1
  $B/Mouse click $at; sleep 1.2
  check "$MODE covered bar: click in Sigma stays in Sigma" "$($B/WinCtl front x)" "Sigma"
  # 同一个程序的两个窗口 Nu、Nu2：提到 Nu2 时，系统会把 Nu 也提上来 → Nu2 的标签栏不能被 Nu 压住，点 Nu2 标签上的 × 关掉 Nu2
  pkill -f DummyWin; sleep 1.5
  open_win Nu 300 436 700 243 green second; sleep 3
  $B/WinCtl setframe Nu 300 57 700 275; $B/WinCtl setframe Nu2 210 346 400 332; sleep 1
  $B/WinCtl raise Nu2; sleep 0.8
  $B/Mouse click $(btn Nu2 16); sleep 2
  check "$MODE two windows of one app: x on Nu2 closes Nu2 only" "$(count Nu2) $(count Nu) $(alive Nu)" "0 1 yes"
}

# 标签固定成图标（一个才 34 像素宽）：拖到图标右边的空白处也能合并；拖到标题栏上、在自己窗口头顶上拖，都不合并
row() {
  defaults write com.solomenn.windowtabs testPinAll -bool true; defaults write com.solomenn.windowtabs pinnedApps -array "$PWD/$B/DummyWin"
  fresh
  $B/WinCtl setframe Sigma 20 420 400 250; sleep 1
  local y=$(tab Alpha | cut -d' ' -f2)
  drag $(tab Sigma) 960 $y
  check "$MODE row: drop right of the icons joins" "$(grp Sigma)" "Alpha,Beta,Sigma"
  $B/Mouse hover 60 700
  drag $(tab Sigma) 500 600
  check "$MODE row: drag Sigma out" "$(grp Sigma)" "Sigma"
  $B/WinCtl setframe Sigma 20 420 400 250; sleep 1
  read SX SY < <(tab Sigma)
  $B/Mouse down $SX $SY; for x in 200 400 600 800 960; do $B/Mouse move $x $y; sleep 0.1; done; sleep 0.4
  screencapture -x $S/$MODE-row-ghost.png
  $B/Mouse move 960 $((y + 30)); sleep 0.2; $B/Mouse up 960 $((y + 30)); sleep 1.5
  check "$MODE row: drop on title bar does not join" "$(grp Sigma)" "Sigma"
  $B/WinCtl setframe Sigma 340 $((y + 13)) 600 250; front Sigma
  drag $(tab Sigma) 800 $(tab Sigma | cut -d' ' -f2)
  check "$MODE row: drag along own row does not join" "$(grp Sigma)" "Sigma"
  $B/WinCtl setframe Sigma 20 420 400 250; sleep 1
  $B/Mouse fastdrag $(tab Sigma) 700 $y; sleep 1.5
  check "$MODE row: fast drop right of the icons joins" "$(grp Sigma)" "Alpha,Beta,Sigma"
  defaults delete com.solomenn.windowtabs pinnedApps; defaults delete com.solomenn.windowtabs testPinAll
}

# 在一排里拖标签换位置：横着拖不脱离组，往下拉才脱离；$1 为 pin 时标签固定成图标
ord() { python3 -c "import json;print(','.join(t['title'] for g in json.load(open('$J'))['groups'] if any(t['title']=='$1' for t in g['tabs']) for t in g['tabs']))"; }
path() { local a=("$@"); local n=${#a[@]}; $B/Mouse down ${a[0]} ${a[1]}; for ((i=2;i<n;i+=2)); do $B/Mouse move ${a[i]} ${a[i+1]}; sleep 0.12; done; }
slide() {
  local P="$MODE slide ${1:-wide}"
  if [ "${1:-}" = pin ]; then defaults write com.solomenn.windowtabs testPinAll -bool true; defaults write com.solomenn.windowtabs pinnedApps -array "$PWD/$B/DummyWin"; fi
  fresh
  drag $(tab Sigma) $(after Beta)
  check "$P: three tabs" "$(ord Sigma)" "Alpha,Beta,Sigma"
  read AX AY < <(tab Alpha); read BX BY < <(tab Beta); read SX SY < <(tab Sigma)
  # 第一个标签往右拖过头、上下晃 20 点，松手时停在标签右边的空白处
  path $AX $AY $((AX + 20)) $AY $BX $((AY + 20)) $BX $((AY + 20))
  for i in 1 2 3; do screencapture -x "$S/$MODE-slide-${1:-wide}-$i.png"; sleep 0.05; done
  path_end=$((SX + 30)); $B/Mouse move $SX $((AY + 18)); sleep 0.1; $B/Mouse move $path_end $((AY + 20)); sleep 0.4
  $B/Mouse up $path_end $((AY + 20)); sleep 1.2
  check "$P: drag first tab past the end" "$(ord Alpha)" "Beta,Sigma,Alpha"
  # 很快地拖回最前面
  $B/Mouse fastdrag $(tab Alpha) $(tab Beta); sleep 1.2
  check "$P: fast drag back to front" "$(ord Alpha)" "Alpha,Beta,Sigma"
  # 往下拉出去，再拖回来：还在组里
  path $AX $AY $AX $((AY + 60)) $BX $((AY + 90)); sleep 0.3; screencapture -x "$S/$MODE-slide-${1:-wide}-out.png"
  $B/Mouse move $SX $((AY + 40)); sleep 0.1; $B/Mouse move $SX $((AY + 5)); sleep 0.3; $B/Mouse up $SX $((AY + 5)); sleep 1.2
  check "$P: pull out and back in" "$(ord Alpha)" "Beta,Sigma,Alpha"
  # 手抖 6 点：算点击
  read BX BY < <(tab Beta)
  $B/Mouse down $BX $BY; $B/Mouse move $((BX + 4)) $((BY + 1)); $B/Mouse move $((BX + 6)) $((BY + 2)); $B/Mouse up $((BX + 6)) $((BY + 2)); sleep 1.2
  check "$P: shaky click switches to Beta" "$($B/WinCtl front x) $(ord Beta)" "Beta Beta,Sigma,Alpha"
  # 往下拉出 60 点以上松手：脱离组
  drag $(tab Sigma) 200 $((AY + 400))
  check "$P: pull down detaches" "$(grp Sigma) $(grp Alpha)" "Sigma Alpha,Beta"
  if [ "${1:-}" = pin ]; then defaults delete com.solomenn.windowtabs pinnedApps; defaults delete com.solomenn.windowtabs testPinAll; fi
}

# 按住 ⌘ 点标签改名
type_in() { lim 20 osascript -e "tell application \"System Events\" to keystroke \"$1\"" > /dev/null 2>&1; sleep 0.3; }
key() { $B/Mouse key $1 0 0; sleep 1.5; }     # 36 回车，53 esc，51 删除
names() {
  fresh
  front Beta
  local f0=$($B/WinCtl front x)
  # 改后面那个标签的名字：不切换窗口
  $B/Mouse cmdclick $(tab Alpha); sleep 0.8; screencapture -x $S/$MODE-name-box.png; type_in One; screencapture -x $S/$MODE-name-typed.png; key 36
  check "$MODE name: cmd-click Alpha, type, return" "$(count One) $(count Alpha) $(count Beta)" "2 0 2"
  check "$MODE name: front window unchanged" "$($B/WinCtl front x)" "$f0"
  $B/Mouse cmdclick $(tab One); sleep 0.8; type_in Nope; key 53
  check "$MODE name: esc keeps the name" "$(count One) $(count Nope)" "2 0"
  # 点在 × 上也只是改名；点别的地方算完成
  $B/Mouse cmdclick $(btn Beta 16); sleep 0.8; type_in Two; $B/Mouse click 60 650; sleep 1.5
  check "$MODE name: cmd-click on x of Beta, click elsewhere" "$(count Two) $(alive Beta)" "2 yes"
  # 点在输入框里：不结束，接着打字
  front Beta
  $B/Mouse cmdclick $(tab Two); sleep 0.8; $B/Mouse click $(tab Two); sleep 0.5; $B/Mouse cmd 0 0 0; sleep 0.3; type_in Three; key 36
  check "$MODE name: click inside the box, select all, type" "$(count Three) $(count Two)" "2 0"
  # 改着一个名字时点另一个标签：名字改好，并切到那个标签
  $B/Mouse cmdclick $(tab Three); sleep 0.8; type_in Four; $B/Mouse click $(tab One); sleep 1.5
  check "$MODE name: click another tab while typing" "$(count Four) $($B/WinCtl front x)" "2 Alpha"
  pkill -x WindowTabs; sleep 1; open $B/WindowTabs.app; sleep 3.5
  check "$MODE name: after WindowTabs restarts" "$(count One) $(count Four)" "2 2"
  # 清空 → 恢复原名
  $B/Mouse cmdclick $(tab Four); sleep 0.8; $B/Mouse key 51 0 0; sleep 0.2; key 36
  check "$MODE name: empty restores Beta" "$(count Beta) $(count Four)" "2 0"
  # 固定成图标的标签改名：输入框里也有图标
  menu One 固定成图标; $B/Mouse cmdclick $(tab One); sleep 0.8; screencapture -x $S/$MODE-name-pinned.png; type_in Uno; key 36
  check "$MODE name: rename a pinned tab" "$(count Uno) $(count One)" "2 0"
  wid() { python3 -c "import json;[print(int(t['w'])) for g in json.load(open('$J'))['groups'] for t in g['tabs'] if t['title']=='$1']" | head -1; }
  $B/Mouse hover 60 650; sleep 0.8; screencapture -x $S/$MODE-name-pinned-done.png
  check "$MODE name: a renamed pinned tab is as wide as icon + name" "$(python3 -c "print(48 <= $(wid Uno) < 90)")" True
  $B/Mouse click $(tab Beta); sleep 1.2; $B/Mouse click $(tab Uno); sleep 1.2
  check "$MODE name: clicking it switches to it" "$($B/WinCtl front x)" "Alpha"
  $B/Mouse cmdclick $(tab Uno); sleep 0.8; type_in "Avery long name that never ends and ends and ends"; key 36; $B/Mouse hover 60 650; sleep 0.8; screencapture -x $S/$MODE-name-pinned-long.png
  check "$MODE name: long name stops at 200" "$(python3 -c "import json;print(max(int(t['w']) for g in json.load(open('$J'))['groups'] for t in g['tabs'] if t['pinned']) <= 200)")" True
  local lg="Avery long name that never ends and ends and ends"; pkill -x WindowTabs; sleep 1; open $B/WindowTabs.app; sleep 3.5
  check "$MODE name: pinned with a name after WindowTabs restarts" "$(pins)" "$lg"
  menu "$lg" 恢复原名; $B/Mouse hover 60 650; sleep 0.8; screencapture -x $S/$MODE-name-pinned-back.png
  check "$MODE name: original name back, icon only" "$(wid Alpha)" 36
  menu Alpha 取消固定
  # 按着 ⌘ 之后，普通点击照样切换
  $B/Mouse click $(tab Beta); sleep 1.2
  check "$MODE name: plain click still switches" "$($B/WinCtl front x)" "Beta"
  defaults delete com.solomenn.windowtabs tabNames 2>/dev/null
}

# 拖到一半按 esc、右键改名按 esc、"–"只收起一个窗口、图标的名字、窄标签
esc_drag() {  # esc_drag 从哪拖 到哪：按下、拖过去、按 esc、再松开
  $B/Mouse down $1 $2; for i in 1 2 3 4 5 6; do $B/Mouse move $(( $1 + ($3 - $1) * i / 6 )) $(( $2 + ($4 - $2) * i / 6 )); sleep 0.05; done
  sleep 0.3; $B/Mouse key 53 0 0; screencapture -x "$S/$MODE-esc-$5.png"; sleep 0.6; $B/Mouse up $3 $4; sleep 1.2
}
row_of() { python3 -c "import json;print(','.join(t['title'] for g in json.load(open('$J'))['groups'] if any(t['title']=='$1' for t in g['tabs']) for t in g['tabs']))"; }
mini() { $B/WinCtl minimized "$1"; }
ux() {
  fresh
  front Beta
  local r0=$(row_of Alpha) p0=$($B/WinCtl frame Beta); read X Y < <(tab Beta)
  esc_drag $X $Y $((X-60)) $((Y+240)) out
  check "$MODE esc: pulled out, esc, release" "$(row_of Alpha) $($B/WinCtl frame Beta)" "$r0 $p0"
  read AX AY < <(tab Alpha); esc_drag $AX $AY $((X+20)) $Y row
  check "$MODE esc: moved in the row, esc, release" "$(row_of Alpha)" "$r0"
  esc_drag $(tab Sigma) $(tab Beta) join
  check "$MODE esc: over another group, esc, release" "$(grp Sigma)" "Sigma"
  drag $(tab Beta) $(tab Alpha) > /dev/null; front Beta
  check "$MODE esc: dragging still works afterwards" "$(grp Alpha)" "Alpha,Beta"
  # 右键改名：输入框在标签上，esc 不改，前面的窗口不变
  menu Alpha 重命名标签; sleep 0.3; screencapture -x "$S/$MODE-menu-rename.png"; type_in Nope; key 53
  check "$MODE menu rename: esc keeps the name" "$(count Alpha) $(count Nope) $($B/WinCtl front x)" "2 0 Beta"
  # 右键关闭其他标签：和 × 一样，Alpha 的程序也退出
  menu Beta 关闭其他标签; sleep 1
  check "$MODE menu close others quits Alpha" "$(alive Alpha) $(alive Beta)" "no yes"
  # 同一个程序两个窗口：点 Nu2 的"–"只收起 Nu2；只剩 Nu 时点它的"–"，程序隐藏
  pkill -f DummyWin; sleep 1.5; open_win Nu 300 436 700 243 green second; sleep 3
  $B/WinCtl setframe Nu 300 57 700 275; $B/WinCtl setframe Nu2 210 400 400 280; sleep 1; front Nu2
  $B/Mouse click $(btn Nu2 34); sleep 2.5
  check "$MODE minus: only Nu2 is put away" "$(count Nu2) $(count Nu) $(hid Nu)" "0 1 false"
  $B/WinCtl restore Nu2; sleep 2
  check "$MODE minus: Nu2 comes back" "$(count Nu2) $(count Nu)" "1 1"
  # 固定成图标：鼠标停上去显示名字
  menu Nu2 固定成图标; $B/Mouse hover 60 650; sleep 0.5; $B/Mouse hover $(tab Nu2); sleep 1.2; screencapture -x "$S/$MODE-pin-name.png"
  $B/Mouse hover 60 650; sleep 0.8; screencapture -x "$S/$MODE-pin-name-gone.png"; menu Nu2 取消固定
}

# 点标签不乱跳：连着点得很快、手抖、同一个程序的几个窗口
sees() { $B/WinCtl front x; }
jump() {
  fresh; pkill -f "DummyWin Sigma"; sleep 1
  open_win Gam 300 60 700 250 green; drag $(tab Gam) $(tab Alpha)
  open_win Nu 20 420 300 200 green second; sleep 3; $B/WinCtl setframe Nu 20 500 300 200; $B/WinCtl setframe Nu2 700 500 300 200; sleep 1
  drag $(tab Nu) $(tab Alpha); drag $(tab Nu2) $(tab Alpha)
  say "info $MODE jump: group $(row_of Alpha)"
  local bad="" n=0 pairs="Alpha:Beta Beta:Gam Gam:Alpha Nu:Alpha Alpha:Nu2 Nu2:Nu Nu:Nu2 Beta:Nu Nu2:Gam Gam:Nu"
  for ms in 100 180 280 400 650; do for p in $pairs; do
    local a=${p%:*} b=${p#*:}; n=$((n+1))
    $B/Mouse clicks $(tab $a) $(tab $b) $ms; sleep 1.5
    local f=$(sees); [ "$f" = "$b" ] || bad="$bad $a-$b@$ms=$f"
  done; done
  check "$MODE jump: click two tabs quickly, the second one stays in front ($n pairs)" "${bad:-none}" "none"
  bad=""; for p in Alpha Gam Nu2 Beta Nu; do for d in 9 -9; do $B/Mouse wiggle $(tab $p) $d; sleep 1.2; f=$(sees); [ "$f" = "$p" ] || bad="$bad $p($d)=$f"; done; done
  check "$MODE jump: shaky click still switches" "${bad:-none}" "none"
  local r=$(row_of Alpha) w; for w in Alpha Beta Gam Nu Nu2; do menu $w 固定成图标; done
  bad=""; for p in Alpha Gam Nu2 Beta Nu; do for d in 9 -9; do $B/Mouse wiggle $(tab $p) $d; sleep 1.2; f=$(sees); [ "$f" = "$p" ] || bad="$bad $p($d)=$f"; done; done
  check "$MODE jump: shaky click on icons switches, order unchanged" "${bad:-none} $(row_of Alpha)" "none $r"
  # 点了标签，马上去点别的程序的窗口：标签的窗口不会又跳回来
  open_win Else 20 60 240 200 gray; bad=""
  for p in Alpha Nu2 Gam; do $B/Mouse clicks $(tab $p) 120 650 150; sleep 1.5; f=$(sees); [ "$f" = Else ] || bad="$bad $p=$f"; done
  check "$MODE jump: click a tab, then another window right away" "${bad:-none}" "none"
  pkill -f "DummyWin Else"
}
# 鼠标推到标签上方的屏幕顶边：自动隐藏的菜单栏不拉下来；没有标签的地方照常拉下来（只在菜单栏自动隐藏时测）
#   先关掉这个功能（testNoEdge）走一遍，看这样移鼠标会不会把菜单栏拉下来；再打开走一遍
shown_n() { grep -c "menu bar shown=true" ~/Library/Logs/WindowTabs.log; }
came() {  # came 做什么 参数…：移完鼠标后，菜单栏拉下来过几次
  $B/Mouse hover 60 500; sleep 2; local n=$(shown_n); "$@"; sleep 1.2; local m=$(shown_n); $B/Mouse hover 60 500; sleep 1.5; echo $((m - n))
}
up() { $B/Mouse hover $1 200; sleep 0.2; $B/Mouse hover $1 30; $B/Mouse hover $1 0; sleep 0.3; $B/Mouse hover $(($1+3)) 0; sleep 0.8; }
top_drag() { $B/Mouse down $1 $2; for d in 10 20 30 40; do $B/Mouse move $(($1+d)) $(($2-d/2)); sleep 0.05; done; $B/Mouse move $(($1+50)) 0; sleep 0.3; $B/Mouse move $(($1+30)) 0; sleep 0.8; $B/Mouse move $1 $2; $B/Mouse up $1 $2; }
# 菜单栏管理软件（例如 Thaw）在菜单栏那一层一直放着一个横跨屏幕顶边的透明窗口：不能当成菜单栏弹出来了，
# 不然鼠标碰一次屏幕顶边，标签让路以后就再也不回来
bartool() {
  local A=/tmp/BarTool.app; rm -rf $A; mkdir -p $A/Contents/MacOS
  cat > /tmp/bartool.swift <<'S'
import AppKit
let app = NSApplication.shared; app.setActivationPolicy(.accessory)
let s = NSScreen.main!.frame
let w = NSPanel(contentRect: NSRect(x: 0, y: s.maxY - 38, width: s.width, height: 38), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
w.isOpaque = false; w.backgroundColor = .clear; w.ignoresMouseEvents = true
w.level = .mainMenu; w.collectionBehavior = [.canJoinAllSpaces, .stationary]
w.setFrameOrigin(NSPoint(x: 0, y: s.maxY - 38)); w.orderFrontRegardless()
app.run()
S
  swiftc -o $A/Contents/MacOS/BarTool /tmp/bartool.swift 2>/dev/null
  /usr/libexec/PlistBuddy -c "Add CFBundleIdentifier string test.bartool" -c "Add CFBundleExecutable string BarTool" -c "Add CFBundlePackageType string APPL" $A/Contents/Info.plist > /dev/null
  vis() { case "$($B/Bars)" in 0:*) echo no;; *) echo yes;; esac; }   # 屏幕上有没有看得见的标签栏（透明度大于 0）
  pkill -f DummyWin; pkill -x WindowTabs; pkill -9 -x TextEdit; sleep 1.5; defaults delete com.solomenn.windowtabs savedGroups 2>/dev/null
  defaults write com.solomenn.windowtabs testTop -int 38   # 和真刘海屏一样：可用范围从刘海下沿开始
  open $A; sleep 2; open $B/WindowTabs.app; sleep 3; echo hello > /tmp/bar.txt; open -a TextEdit /tmp/bar.txt; sleep 5; $B/WinCtl setframe bar.txt 300 38 700 400; sleep 2
  $B/Mouse hover 300 600; sleep 1; check "$MODE bar tool running: tabs show" "$(vis)" yes
  $B/Mouse hover 850 20; $B/Mouse hover 850 0; sleep 1.5; screencapture -x $S/$MODE-bartool-menu.png; check "$MODE bar tool running: menu bar pulled down, tabs make way" "$(vis)" no
  $B/Mouse hover 300 600; sleep 2.5; screencapture -x $S/$MODE-bartool-after.png; check "$MODE bar tool running: mouse gone, tabs come back" "$(vis)" yes
  local x y; read x y < <(tab bar.txt); $B/Mouse path $x 200 $x 0 2>/dev/null || $B/Mouse hover $x 0; sleep 1; check "$MODE bar tool running: pushing up over a tab keeps the menu bar away" "$(vis)" yes
  pkill -x BarTool; pkill -9 -x TextEdit; $B/Mouse hover 300 600
  defaults delete com.solomenn.windowtabs testTop
}

edge() {  # 用真实软件"文本编辑"：测试窗口 DummyWin 没有菜单，它在最前面时系统不会拉下菜单栏
  pkill -f DummyWin; pkill -x WindowTabs; sleep 1.5; defaults delete com.solomenn.windowtabs savedGroups 2>/dev/null
  open $B/WindowTabs.app; sleep 3; echo hello > /tmp/edge.txt; open -a TextEdit /tmp/edge.txt; sleep 5
  $B/WinCtl setframe edge.txt 300 38 700 400; sleep 2
  local x y; read x y < <(tab edge.txt); say "info $MODE edge: tab at $x $y"
  defaults write com.solomenn.windowtabs testNoEdge -bool true; sleep 1
  local a=$(came up $x) b=$(came top_drag $x $y); $B/WinCtl setframe edge.txt 300 38 700 400; sleep 1.5
  check "$MODE edge, guard off: menu bar comes down over a tab, while dragging, away from tabs" "$a $b $(came up 850)" "1 1 1"
  defaults delete com.solomenn.windowtabs testNoEdge; sleep 1; read x y < <(tab edge.txt)
  check "$MODE edge: pushing up over a tab keeps the menu bar away" "$(came up $x)" "0"
  check "$MODE edge: dragging a tab along the top edge keeps the menu bar away" "$(came top_drag $x $y)" "0"
  $B/WinCtl setframe edge.txt 300 38 700 400; sleep 1.5
  check "$MODE edge: where there is no tab the menu bar still comes down" "$(came up 850)" "1"
  read x y < <(tab edge.txt); open_win Low 20 60 240 200 gray; front Low
  $B/Mouse hover $x 200; $B/Mouse hover $x 0; sleep 0.4; $B/Mouse here 0 0; sleep 1.2
  check "$MODE edge: push up all the way and click without moving: hits the tab" "$(sees)" "edge.txt"
  pkill -x TextEdit; pkill -f "DummyWin Low"
}

# 重开 WindowTabs 后组还在、卡住的程序不跳出来、双击 × 只关一个、对话框没有标签、标签很多时都在屏幕里
reopen() { pkill -x WindowTabs; sleep 1; open $B/WindowTabs.app; sleep 3.5; }
rare() {
  fresh; pkill -f "DummyWin Sigma"; sleep 1; open_win Gam 60 60 500 250 green; drag $(tab Gam) $(tab Alpha)
  local r=$(row_of Alpha)
  $B/WinCtl minimize Beta; sleep 1.5; $B/WinCtl hide Gam; sleep 1.5; reopen
  check "$MODE restart: only Alpha is on screen" "$(row_of Alpha)" "Alpha"
  $B/WinCtl restore Beta; sleep 2; $B/WinCtl unhide Gam; sleep 2.5
  check "$MODE restart: the minimized and the hidden one are back in the group" "$(row_of Alpha)" "$r"
  # 卡住的程序：点它的标签，再点别的标签，它缓过来以后不跳出来；再点它的标签，照样能用
  front Alpha; local p=$(pgrep -f "DummyWin Beta "); kill -STOP $p; $B/Mouse click $(tab Beta); sleep 1; $B/Mouse click $(tab Gam); sleep 1.5; kill -CONT $p; sleep 2.5
  check "$MODE stuck app: Gam stays in front after Beta wakes up" "$(sees)" "Gam"
  $B/Mouse click $(tab Beta); sleep 1.5; check "$MODE stuck app: clicking Beta again works" "$(sees)" "Beta"
  # 双击 ×
  pkill -f DummyWin; sleep 1.5; open_win Alpha 300 440 700 300 red; open_win Beta 60 60 500 250 blue; drag $(tab Beta) $(tab Alpha)
  local f=$(row_of Alpha); f=${f%%,*}; front $f; read X Y < <(btn $f 16); $B/Mouse clicks $X $Y $X $Y 250; sleep 3
  check "$MODE double click x closes one tab only" "$(python3 -c "import json;print(sum(len(g['tabs']) for g in json.load(open('$J'))['groups']))")" "1"
  read X Y < <(btn $(python3 -c "import json;print(json.load(open('$J'))['groups'][0]['tabs'][0]['title'])") 16); $B/Mouse click $X $Y; sleep 2
  check "$MODE the next x click works as usual" "$(python3 -c "import json;print(sum(len(g['tabs']) for g in json.load(open('$J'))['groups']))")" "0"
  # 打开文件的对话框
  pkill -f DummyWin; echo hi > /tmp/dlg.txt; open -a TextEdit /tmp/dlg.txt; sleep 5; $B/Mouse cmd 31 0 0; sleep 3; screencapture -x $S/$MODE-open-dialog.png
  check "$MODE open dialog has no tab" "$(count Open) $(count dlg.txt)" "0 1"
  $B/Mouse key 53 0 0; sleep 1; pkill -9 -x TextEdit; sleep 1
  # 14 个标签
  open_win T1 300 440 500 300 blue; open_win T2 60 60 400 250 blue; drag $(tab T2) $(tab T1)
  defaults write com.solomenn.windowtabs autoJoin -bool true; sleep 1; for i in 3 4 5 6 7 8 9 10 11 12 13 14; do open_win T$i 60 60 400 250 blue; done; defaults write com.solomenn.windowtabs autoJoin -bool false
  $B/Mouse hover 60 650; sleep 1; screencapture -x $S/$MODE-many.png
  check "$MODE 14 tabs all on screen" "$(python3 -c "import json;g=[g for g in json.load(open('$J'))['groups'] if len(g['tabs'])>2][0];print(len(g['tabs']),sum(t['x']+t['w']<=1024 for t in g['tabs']))")" "14 14"
  $B/Mouse click $(tab T1); sleep 1.2; check "$MODE 14 tabs: the first is reachable" "$(sees)" "T1"; $B/Mouse click $(tab T13); sleep 1.2; check "$MODE 14 tabs: the 13th is reachable" "$(sees)" "T13"
  $B/Mouse hover $(tab T9); sleep 1; screencapture -x $S/$MODE-many-name.png
  # 整组在桌面 2 上
  pkill -f DummyWin; sleep 2; $B/Mouse ctrl 124 0 0; sleep 3; open_win Alpha 300 440 700 300 red; open_win Beta 60 60 500 250 blue; drag $(tab Beta) $(tab Alpha); r=$(row_of Alpha)
  $B/Mouse ctrl 123 0 0; sleep 3; reopen; $B/Mouse ctrl 124 0 0; sleep 3.5; screencapture -x $S/$MODE-desktop2.png
  check "$MODE restart: the group on desktop 2 is still a group" "$(row_of Alpha)" "$r"
  $B/Mouse ctrl 123 0 0; sleep 2.5; pkill -f DummyWin
}

# 衍生窗口（同一个软件的第二、第三个窗口）：只固定点的那一个；每个都能单独改名。用真实软件"文本编辑"和测试窗口各测一遍
kids_of() {  # kids_of 主窗口 衍生窗口1 [衍生窗口2]
  local m=$1 a=$2 b=$3
  menu $m 固定成图标; check "$MODE kids of $m: pin the main window, only it is pinned" "$(pins)" "$m"
  $B/Mouse cmdclick $(tab $a); sleep 0.8; type_in KidA; key 36
  check "$MODE kids of $m: cmd-click renames a derived window only" "$(count KidA) $(count $a) $(count $m)" "1 0 1"
  if [ -n "$b" ]; then menu $b 重命名标签; sleep 0.3; type_in KidB; key 36; check "$MODE kids of $m: right-click rename another one" "$(count KidB) $(count KidA) $(count $b)" "1 1 0"; fi
  screencapture -x "$S/$MODE-kids-$m.png"
  reopen; check "$MODE kids of $m: after WindowTabs restarts" "$(count KidA) $(pins)" "1 $m"
  menu KidA 固定成图标; check "$MODE kids of $m: pin a derived window too" "$(pins)" "$(echo $m KidA | tr ' ' '\n' | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')"
  menu $m 取消固定; check "$MODE kids of $m: unpin the main window, the derived one stays pinned" "$(pins)" "KidA"
  menu KidA 取消固定; menu KidA 恢复原名; check "$MODE kids of $m: original name is back" "$(count KidA) $(count $a) $(pins)" "0 1 none"
}
kids() {
  # 前面几组测试固定过的程序不要带过来
  pkill -x WindowTabs; sleep 1; for k in pinnedApps pinnedWindows; do defaults delete com.solomenn.windowtabs $k 2>/dev/null; done
  fresh; pkill -f DummyWin; sleep 1.5; open_win Nu 300 436 700 243 green second; sleep 3
  $B/WinCtl setframe Nu 300 57 700 275; $B/WinCtl setframe Nu2 210 400 400 280; sleep 1; front Nu
  kids_of Nu Nu2
  pkill -f DummyWin; for k in 1 2 3; do echo $k > /tmp/doc$k.txt; done; open -a TextEdit /tmp/doc1.txt; sleep 4; open -a TextEdit /tmp/doc2.txt; sleep 2.5; open -a TextEdit /tmp/doc3.txt; sleep 2.5
  $B/WinCtl setframe doc1.txt 300 57 600 250; $B/WinCtl setframe doc2.txt 60 350 440 300; $B/WinCtl setframe doc3.txt 560 370 440 300; sleep 1.5
  kids_of doc1.txt doc2.txt doc3.txt
  # 衍生窗口在组里时
  drag $(tab doc2.txt) $(tab doc1.txt); $B/Mouse cmdclick $(tab doc2.txt); sleep 0.8; type_in InGroup; key 36
  check "$MODE kids: rename a derived window inside a group" "$(count InGroup) $(count doc2.txt)" "2 0"
  # 固定着主窗口，再新开一个窗口
  menu doc1.txt 固定成图标; echo 4 > /tmp/doc4.txt; open -a TextEdit /tmp/doc4.txt; sleep 3.5
  check "$MODE kids: a window opened later is not pinned" "$(pins) $(count doc4.txt)" "doc1.txt 1"
  pkill -9 -x TextEdit
}

# 别的软件的面板压在标签上：点击归面板；面板透明、点得穿时：点击归标签。拖进一排时放哪插哪。拆出来的窗口不出屏幕
top() {
  cat > /tmp/panel.swift <<'S'
import AppKit
// 用法：panel 样子（solid 不透明；clear 透明，像收起的刘海；through 盖满屏幕但鼠标点得穿，像下雪的画面）
let kind = CommandLine.arguments[1]
final class V: NSView {
    override func draw(_ r: NSRect) { if kind == "solid" { NSColor.black.setFill(); bounds.fill() } else if kind == "clear" { NSColor.black.setFill(); NSRect(x: 260, y: bounds.height - 32, width: 120, height: 32).fill() } else { NSColor(white: 1, alpha: 0.3).setFill(); bounds.fill() } }
    override func mouseDown(with e: NSEvent) { print("click"); fflush(stdout) }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
}
let app = NSApplication.shared; app.setActivationPolicy(.accessory)
let s = NSScreen.main!.frame, big = kind == "through"
let r = big ? s : NSRect(x: 192, y: s.maxY - 190, width: 640, height: 190)
let w = NSPanel(contentRect: r, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
w.isOpaque = false; w.backgroundColor = .clear; if big { w.ignoresMouseEvents = true }   // 不能写成 = false：明写过以后，透明的地方也会接住点击
w.level = big ? .screenSaver : .mainMenu + 3; w.contentView = V(frame: NSRect(origin: .zero, size: r.size)); w.setFrameOrigin(r.origin); w.orderFrontRegardless()
app.run()
S
  swiftc -o /tmp/panel /tmp/panel.swift 2>/dev/null
  fresh; pkill -f "DummyWin Sigma"; sleep 1; open_win Gam 60 60 500 250 green; drag $(tab Gam) $(tab Alpha); front Alpha
  local x y n pp; read x y < <(tab Beta)
  /tmp/panel solid > /tmp/panel.txt & pp=$!; sleep 2; screencapture -x $S/$MODE-panel.png
  $B/Mouse click $x $y; sleep 1; check "$MODE panel on top: it gets the click, the hidden tab does not" "$(grep -c click /tmp/panel.txt) $(sees)" "1 Alpha"
  $B/Mouse rclick $x $y; sleep 1; check "$MODE panel on top: right-click opens no tab menu" "$(lim 10 $B/WinCtl menuitem 关闭标签)" "none"; $B/Mouse key 53 0 0
  kill $pp; sleep 1; /tmp/panel clear > /tmp/panel.txt & pp=$!; sleep 2
  $B/Mouse click $x $y; sleep 1.2; check "$MODE collapsed panel (see-through): the tab gets the click" "$(grep -c click /tmp/panel.txt) $(sees)" "0 Beta"
  kill $pp; sleep 1; /tmp/panel through > /tmp/panel.txt & pp=$!; sleep 2
  $B/Mouse click $(tab Gam); sleep 1.2; check "$MODE click-through overlay: the tab gets the click" "$(sees)" "Gam"
  kill $pp; sleep 0.5
  # 放哪插哪
  local w; at() { python3 -c "import json;[print(int(t['x']+t['w']*$2),int(t['y']+t['h']/2)) for g in json.load(open('$J'))['groups'] for t in g['tabs'] if t['title']=='$1']" | head -1; }
  local r=$(row_of Alpha) a b d; IFS=, read a b d <<< "$r"
  open_win Del 20 60 240 200 gray; read X Y < <(at $b 0.15); drag $(tab Del) $X $Y; check "$MODE drop on the left part of the 2nd tab" "$(row_of Alpha)" "$a,Del,$b,$d"
  check "$MODE dropped tab stays under the mouse" "$(python3 - $X <<'P'
import json,sys
x=float(sys.argv[1]); t=[t for g in json.load(open('/tmp/windowtabs-state.json'))['groups'] for t in g['tabs'] if t['title']=='Del'][0]
print(t['x']<=x<=t['x']+t['w'])
P
)" True
  menu Del 从组里拆出来; $B/WinCtl setframe Del 20 420 300 250; sleep 1; drag $(tab Del) $(at $a 0.1); check "$MODE drop on the left part of the 1st tab" "$(row_of Alpha)" "Del,$a,$b,$d"
  menu Del 从组里拆出来; $B/WinCtl setframe Del 20 420 300 250; sleep 1; drag $(tab Del) $(at $d 0.8); check "$MODE drop on the right part of the last tab" "$(row_of Alpha)" "$a,$b,$d,Del"
  menu Del 从组里拆出来; $B/WinCtl setframe Del 20 420 300 250; sleep 1; read x y < <(tab Del); read X Y < <(at $b 0.2)
  $B/Mouse down $x $y; for i in 1 2 3 4 5 6; do $B/Mouse move $((x+(X-x)*i/6)) $((y+(Y-y)*i/6)); sleep 0.05; done; sleep 0.5; screencapture -x $S/$MODE-hole.png; $B/Mouse move $x $y; sleep 0.5; screencapture -x $S/$MODE-hole-gone.png; $B/Mouse key 53 0 0; $B/Mouse up $x $y; sleep 1
  check "$MODE drag over the row and away again: nothing changes" "$(row_of Alpha) $(row_of Del)" "$a,$b,$d Del"
  read x y < <(tab Del); read X Y < <(at $d 0.7)
  $B/Mouse down $x $y; for i in 1 2 3 4 5 6; do $B/Mouse move $((x+(X-x)*i/6)) $((y+(Y-y)*i/6)); sleep 0.05; done
  local seen=""; for i in 1 2 3 4 5 6 7 8; do $B/Mouse move $((X+i%2)) $Y; sleep 0.15; seen="$seen$(at $d 0) "; done; $B/Mouse up $X $Y; sleep 1.2
  check "$MODE hovering near the right end does not flicker" "$(echo "$seen" | xargs -n2 | tail -n +3 | sort -u | wc -l | tr -d ' ') $(row_of Alpha | tr , '\n' | sort | xargs)" "1 $(printf '%s\n' $a $b $d Del | sort | xargs)"
  # 拆出来不出屏幕
  pkill -f DummyWin; sleep 1.5; open_win Alpha 0 60 1020 680 red; open_win Beta 60 60 500 250 blue; drag $(tab Beta) $(tab Alpha); menu Beta 从组里拆出来
  check "$MODE detach from a big group stays on screen" "$(read x y w h < <($B/WinCtl frame Beta); echo $((x + w <= 1024)) $((w > 600)))" "1 1"
  pkill -f DummyWin
}

# 固定的标签改的名字，程序退出再打开还在；组里有大小固定的小窗口时，点它，别的标签不动
keep() {
  pkill -x WindowTabs; pkill -9 -x TextEdit; sleep 1; for k in pinnedApps pinnedWindows pinnedNames; do defaults delete com.solomenn.windowtabs $k 2>/dev/null; done
  fresh; pkill -f DummyWin; sleep 1.5; echo m > /tmp/mail.txt; open -a TextEdit /tmp/mail.txt; sleep 4
  menu mail.txt 固定成图标; $B/Mouse cmdclick $(tab mail.txt); sleep 0.8; type_in Work; key 36
  reopen_mail() { osascript -e 'tell application "TextEdit" to quit'; sleep 3; open -a TextEdit /tmp/mail.txt; sleep 5; }
  reopen_mail; check "$MODE keep: name after the app restarts" "$(count Work) $(pins)" "1 Work"
  osascript -e 'tell application "TextEdit" to quit'; pkill -x WindowTabs; sleep 3; open -a TextEdit /tmp/mail.txt; sleep 4; open $B/WindowTabs.app; sleep 4
  check "$MODE keep: name after both restart" "$(count Work) $(pins)" "1 Work"
  menu Work 恢复原名; reopen_mail; check "$MODE keep: original name stays original" "$(count mail.txt) $(pins)" "1 mail.txt"
  $B/Mouse cmdclick $(tab mail.txt); sleep 0.8; type_in Work; key 36; menu Work 取消固定; check "$MODE keep: unpinned keeps its name" "$(count Work) $(pins)" "1 none"
  reopen_mail; check "$MODE keep: unpinned, then restarted: plain tab" "$(count mail.txt) $(pins)" "1 none"
  pkill -9 -x TextEdit
  fresh; pkill -f "DummyWin Sigma"; open -a Calculator; sleep 4; $B/WinCtl setframe Calculator 40 300 230 400; sleep 1; drag $(tab Calculator) $(after Beta)
  xs() { python3 -c "import json;print([(t['title'],int(t['x']),int(t['w'])) for g in json.load(open('$J'))['groups'] if len(g['tabs'])>1 for t in g['tabs']])"; }
  $B/Mouse click $(tab Alpha); sleep 1.5; local a="$(xs)"; $B/Mouse click $(tab Calculator); sleep 1.5; screencapture -x $S/$MODE-calc.png
  check "$MODE keep: tabs stay put when the small window is in front" "$(xs)" "$a"
  $B/Mouse click $(tab Beta); sleep 1.5; check "$MODE keep: and the others can still be clicked" "$($B/WinCtl front x) $([ "$(xs)" = "$a" ] && echo same)" "Beta same"
  # 刚放进组就拖它的标题栏：整组一起走，不错开
  menu Calculator 从组里拆出来; $B/WinCtl setframe Calculator 40 300 230 400; sleep 1
  $B/Mouse down $(tab Calculator); read X Y < <(after Beta); for i in 1 2 3 4 5; do $B/Mouse move $((X-40+i*8)) $Y; sleep 0.05; done; $B/Mouse up $X $Y; sleep 0.8
  read a b c d < <($B/WinCtl frame Calculator); $B/Mouse glide $((a+165)) $((b+12)) $((a+105)) $((b+132)); sleep 1.5; read x y c d < <($B/WinCtl frame Calculator)
  check "$MODE keep: drag the small window right after it joined: the group goes along" "$(grp Alpha) $([ $x -lt $((a-30)) ] && echo moved) $($B/WinCtl frame Alpha | cut -d' ' -f1,2)" "Alpha,Beta,Calculator moved $x $y"
  killall Calculator; pkill -f DummyWin
  # 固定的标签：关闭其他、关闭右侧时留下，关闭这一组时一起关
  fresh; pkill -f "DummyWin Sigma"; open_win Gam 60 60 500 250 green; drag $(tab Gam) $(after Beta); menu Beta 固定成图标
  menu Alpha 关闭右侧标签; sleep 1; check "$MODE keep: close right keeps the pinned tab" "$(grp Alpha) $(alive Gam)" "Alpha,Beta no"
  open_win Gam 60 60 500 250 green; drag $(tab Gam) $(tab Alpha); menu Gam 关闭其他标签; sleep 1; check "$MODE keep: close others keeps the pinned tab" "$(grp Gam) $(alive Alpha)" "Beta,Gam no"
  menu Gam 关闭这一组; sleep 1; check "$MODE keep: close group closes the pinned tab too" "$(count Beta) $(alive Beta) $(alive Gam)" "0 no no"
  defaults delete com.solomenn.windowtabs pinnedApps
  # 标签很多：点正中间是切换，不是关闭
  fresh; pkill -f "DummyWin Sigma"; $B/WinCtl setframe Alpha 300 57 600 300; $B/WinCtl setframe Beta 300 57 600 300; local k; for k in 3 4 5 6 7 8 9; do open_win T$k 60 60 400 250 green; drag $(tab T$k) $(tab Beta); done
  $B/Mouse hover $(tab T4); sleep 1; screencapture -x $S/$MODE-nine.png; $B/Mouse click $(tab T4); sleep 1.5
  check "$MODE keep: nine tabs, the middle of a tab switches to it" "$($B/WinCtl front x) $(count T4)" "T4 9"
  $B/Mouse mclick $(tab T4); sleep 1.5; check "$MODE keep: middle click still closes it" "$(count T4) $(alive T4)" "0 no"
  pkill -f DummyWin
}

# 固定成图标只管右键的那一个窗口：Nu 和 Nu2 是同一个程序的两个窗口
pins() { python3 -c "import json;print(' '.join(sorted(t['title'] for g in json.load(open('$J'))['groups'] for t in g['tabs'] if t['pinned'])) or 'none')"; }
pinone() {
  pkill -f DummyWin; pkill -x WindowTabs; sleep 1.5
  for k in savedGroups pinnedWindows pinnedApps testPinAll; do defaults delete com.solomenn.windowtabs $k 2>/dev/null; done
  open $B/WindowTabs.app; sleep 3
  open_win Nu 300 436 700 243 green second; sleep 3
  $B/WinCtl setframe Nu 300 57 700 275; $B/WinCtl setframe Nu2 210 400 400 280; sleep 1
  front Nu; menu Nu 固定成图标
  check "$MODE pin one: only Nu is pinned" "$(pins)" "Nu"
  # 重新打开 WindowTabs：还是只有 Nu
  pkill -x WindowTabs; sleep 1; open $B/WindowTabs.app; sleep 3.5
  check "$MODE pin one: after WindowTabs restarts" "$(pins)" "Nu"
  # 程序退出再打开（Nu2 比 Nu 晚 2 秒左右打开）：第一个窗口 Nu 自动固定，Nu2 不固定
  pkill -f DummyWin; sleep 2; open_win Nu 300 436 700 243 green second; sleep 3
  check "$MODE pin one: after the app restarts" "$(count Nu) $(count Nu2) $(pins)" "1 1 Nu"
  # 只关掉固定着的 Nu，Nu2 还在：Nu2 不会变成图标
  $B/WinCtl setframe Nu 300 57 700 275; $B/WinCtl setframe Nu2 210 400 400 280; front Nu
  menu Nu 关闭标签
  check "$MODE pin one: closing Nu does not pin Nu2" "$(count Nu) $(count Nu2) $(pins)" "0 1 none"
  # 再固定 Nu2，然后取消：都没有了，程序重开也不再固定
  front Nu2; menu Nu2 固定成图标
  check "$MODE pin one: pin Nu2" "$(pins)" "Nu2"
  menu Nu2 取消固定
  pkill -f DummyWin; sleep 2; open_win Nu 300 436 700 243 green second; sleep 3
  check "$MODE pin one: unpinned stays unpinned" "$(pins)" "none"
  # 旧版本留下的记录（只有 pinnedApps）：更新后只固定最早打开的窗口
  pkill -x WindowTabs; sleep 1; defaults delete com.solomenn.windowtabs pinnedWindows 2>/dev/null
  defaults write com.solomenn.windowtabs pinnedApps -array "$PWD/$B/DummyWin"; open $B/WindowTabs.app; sleep 3.5
  check "$MODE pin one: old record pins the first window" "$(pins)" "Nu"
  defaults delete com.solomenn.windowtabs pinnedApps; defaults delete com.solomenn.windowtabs pinnedWindows
}

pkill -x WindowTabs; pkill -f DummyWin
$B/WinCtl closeall com.apple.finder
defaults write com.solomenn.windowtabs autoJoin -bool false
defaults delete com.solomenn.windowtabs testNotch 2>/dev/null; defaults delete com.solomenn.windowtabs testBandIgnoresMouse 2>/dev/null
# 只跑几组时：ONLY="jump; edge" bash ci/clicks.sh，只在和用户的 Mac 一样的第 2 种里跑这几组
# 1. 菜单栏一直显示，标签在菜单栏下面
MODE=plain; [ -n "$ONLY" ] || { ux; names; pinone; slide; slide pin; row; run; covered; }
cp ~/Library/Logs/WindowTabs.log $S/plain.log; rm -f ~/Library/Logs/WindowTabs.log
# 2. 和用户的 Mac 一样：菜单栏自动隐藏、有刘海、标签在刘海那一条里，点击被菜单栏截走
lim 15 osascript -e 'tell application "System Events" to tell dock preferences to set autohide menu bar to true'
defaults write com.solomenn.windowtabs testNotch "452,572,38"
defaults write com.solomenn.windowtabs testBandIgnoresMouse -bool true
sleep 3
MODE=band; if [ -n "$ONLY" ]; then eval "$ONLY"; else top; keep; rare; kids; jump; edge; bartool; ux; names; pinone; slide; slide pin; row; run; covered; fi
cp ~/Library/Logs/WindowTabs.log $S/band.log; rm -f ~/Library/Logs/WindowTabs.log
# 3. 有刘海，但系统仍把菜单栏算在屏幕高度里：标签栏放在菜单栏上面一层（第 2 种里放在普通窗口那一层）
lim 15 osascript -e 'tell application "System Events" to tell dock preferences to set autohide menu bar to false'
sleep 4
MODE=above; [ -n "$ONLY" ] || { ux; names; pinone; slide; slide pin; row; run; covered; }
cp ~/Library/Logs/WindowTabs.log $S/above.log
defaults delete com.solomenn.windowtabs testNotch; defaults delete com.solomenn.windowtabs testBandIgnoresMouse; defaults delete com.solomenn.windowtabs autoJoin
lim 15 osascript -e 'tell application "System Events" to tell dock preferences to set autohide menu bar to false'
$B/WinCtl closeall com.apple.finder   # 关掉这里打开的访达窗口，不留给后面的测试
pkill -f DummyWin
say "PASS $(grep -c ^PASS $S/result.txt) FAIL $(grep -c ^FAIL $S/result.txt)"
