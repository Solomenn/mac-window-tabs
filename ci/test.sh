#!/bin/bash
# 测试：开两个窗口 Alpha、Beta → 启动 WindowTabs → 把 Beta 的标签拖到 Alpha 的标签上 →
# 点 Alpha 的标签 → 点 Beta 的标签 → 把 Beta 的标签拖出去；每一步截图，结果写进 shots/result.txt
set -x
cd "$(dirname "$0")/.."
S=shots
mkdir -p $S
B=build
shot() { screencapture -x "$S/$1.png"; }
say() { echo "$*" | tee -a $S/result.txt; }
state() { cp /tmp/windowtabs-state.json "$S/$1.json" 2>/dev/null; }
drag() {  # drag 起点x 起点y 终点x 终点y 截图名前缀
  $B/Mouse down "$1" "$2"
  for i in 1 2 3 4 5 6; do
    X=$(( $1 + ($3 - $1) * i / 6 )); Y=$(( $2 + ($4 - $2) * i / 6 ))
    $B/Mouse move $X $Y
    sleep 0.25
    [ $i = 2 ] || [ $i = 4 ] || [ $i = 6 ] && shot "$5-frame$i"
  done
  $B/Mouse up "$3" "$4"
}

# 访达先不放进"不自动加入组的程序"名单（名单里的程序不挂标签），下面几步要用访达窗口的标签；名单最后再测
defaults write com.solomenn.windowtabs noAutoJoin -array com.apple.systempreferences com.apple.ActivityMonitor com.apple.Preview com.apple.archiveutility
$B/DummyWin Alpha 30 260 440 300 red &
$B/DummyWin Beta 550 160 440 300 blue &
$B/DummyWin Delta 1010 -220 300 250 gray &
sleep 3
open $B/WindowTabs.app
sleep 4
shot 01-start
state 01-start
win() { python3 -c "import json;[print(t['win']) for g in json.load(open('/tmp/windowtabs-state.json'))['groups'] for t in g['tabs'] if t['title']=='$1']"; }
say "Delta (left off-screen by old version) now at $(win Delta) (want x 80 or so, on screen)"
ALPHA_WIN=$(win Alpha)
say "start: Alpha=$(python3 ci/state.py tab Alpha) Beta=$(python3 ci/state.py tab Beta)"

read AX AY < <(python3 ci/state.py tab Alpha)
read BX BY < <(python3 ci/state.py tab Beta)
drag $BX $BY $AX $AY 02-drag
sleep 1.5
shot 03-grouped
state 03-grouped
say "after join: Alpha group has $(python3 ci/state.py count Alpha) tabs (want 2)"
say "after join: Beta window $(win Beta), Alpha window $(win Alpha), Alpha before join $ALPHA_WIN (want all three equal)"
# 拖着组里显示的窗口（Beta）的标题栏移动，看藏起来的 Alpha 会不会露出来
read FX FY < <(python3 -c "import json;g=[g for g in json.load(open('/tmp/windowtabs-state.json'))['groups'] if g['active']=='Beta'][0]['frame'];print(int(g['x']+g['w']-60),int(g['y']+12))")
$B/Mouse down $FX $FY
for i in 1 2 3 4 5 6; do $B/Mouse move $((FX + 20*i)) $((FY + 15*i)); sleep 0.1; [ $i = 3 ] && shot 03b-moving-frame3; done
shot 03b-moving-group
$B/Mouse up $((FX + 120)) $((FY + 90))
sleep 1
state 03b-moved
say "after moving group: Beta window $(win Beta), Alpha window $(win Alpha) (want equal, moved by 120,90)"

read AX AY < <(python3 ci/state.py tab Alpha)
$B/Mouse click $AX $AY
sleep 1.5
shot 04-click-alpha
state 04-click-alpha
say "after click Alpha: active=$(python3 -c "import json;print([g['active'] for g in json.load(open('/tmp/windowtabs-state.json'))['groups']])")"

read BX BY < <(python3 ci/state.py tab Beta)
$B/Mouse click $BX $BY
sleep 1.5
shot 05-click-beta
state 05-click-beta
say "after click Beta: active=$(python3 -c "import json;print([g['active'] for g in json.load(open('/tmp/windowtabs-state.json'))['groups']])")"

order() { python3 -c "import json;print([[t['title'] for t in g['tabs']] for g in json.load(open('/tmp/windowtabs-state.json'))['groups'] if len(g['tabs'])>1])"; }
active() { python3 -c "import json;print([g['active'] for g in json.load(open('/tmp/windowtabs-state.json'))['groups']])"; }

# 在标签栏上往下滚一格：切到右边一个标签（Beta 在最右，转回 Alpha）
read AX AY < <(python3 ci/state.py tab Alpha)
$B/Mouse scroll $AX $AY -3
sleep 1.5
shot 05b-scrolled
say "after scroll: active=$(active) (want Alpha active)"

# 快捷键：⌃⌥→ 切到右边一个标签（Alpha 右边是 Beta）；⌃⌥1 切到第一个标签
$B/Mouse chord 124 0 0
sleep 1.5
say "after ctrl-opt-right: active=$(active), order=$(order) (want the tab right of Alpha active)"
$B/Mouse chord 18 0 0
sleep 1.5
say "after ctrl-opt-1: active=$(active), order=$(order) (want the first tab active)"
read AX AY < <(python3 ci/state.py tab Alpha)
$B/Mouse click $AX $AY
sleep 1.5

# ⌘W：另一个程序 HotKeyHog 把 ⌘W 注册成了全局快捷键（模拟占住 ⌘W 的程序）
#   → Alpha 在最前面 → 按 ⌘W → WindowTabs 先收到：Alpha 的程序被隐藏，窗口没有关掉，HotKeyHog 收不到 → 重新显示；再按 ⌘⇧W 同样只隐藏
rm -f /tmp/hog.log
$B/HotKeyHog > /tmp/hog.out 2>&1 &
HOG=$!
sleep 1.5
read AX AY < <(python3 ci/state.py tab Alpha)
$B/Mouse click $AX $AY
sleep 1.5
$B/Mouse cmd 13 0 0
sleep 1.5
say "after cmd-W with hog: $(cat /tmp/hog.out) Alpha hidden=$($B/WinCtl hidden Alpha) (want true), Alpha tabs=$(python3 ci/state.py count Alpha) (want 0: its tab left the bar), hog got $(cat /tmp/hog.log 2>/dev/null | wc -l | tr -d ' ') (want 0), Alpha window $($B/WinCtl frame Alpha) (want a position, not 'not found')"
$B/WinCtl unhide Alpha
sleep 1
read AX AY < <(python3 ci/state.py tab Alpha)
$B/Mouse click $AX $AY
sleep 1.5
$B/Mouse cmdshift 13 0 0
sleep 1.5
say "after cmd-shift-W: Alpha hidden=$($B/WinCtl hidden Alpha) (want true), Alpha tabs=$(python3 ci/state.py count Alpha) (want 0), Alpha window $($B/WinCtl frame Alpha) (want a position, not 'not found')"
kill $HOG 2>/dev/null
$B/WinCtl unhide Alpha
sleep 1
read AX AY < <(python3 ci/state.py tab Alpha)
$B/Mouse click $AX $AY
sleep 1.5

# 鼠标停在不是当前的标签上：显示关闭按钮
read BX BY < <(python3 ci/state.py tab Beta)
$B/Mouse hover $BX $BY
sleep 0.8
shot 05c-hover-close

# 在同一排里把 Beta 拖到 Alpha 前面：调整顺序
read AX AY < <(python3 ci/state.py tab Alpha)
read BX BY < <(python3 ci/state.py tab Beta)
drag $BX $BY $((AX - 60)) $AY 05d-reorder
sleep 1.5
say "after reorder: order=$(order) (want Beta before Alpha)"

# 右键标签：弹出菜单，截图后点一下桌面空白处收起（和用户一样；WindowTabs 在后台，按 Esc 收不起它的菜单）
read AX AY < <(python3 ci/state.py tab Alpha)
$B/Mouse rclick $AX $AY
sleep 1
shot 05e-menu
$B/Mouse click 900 150
sleep 1

read BX BY < <(python3 ci/state.py tab Beta)
drag $BX $BY 600 560 06-detach
sleep 1.5
shot 07-detached
state 07-detached
say "after detach: Alpha group has $(python3 ci/state.py count Alpha) tabs (want 1), Beta group has $(python3 ci/state.py count Beta) (want 1)"

# 窗口贴着菜单栏时，标签压在标题栏上；Finder 窗口也挂标签
$B/DummyWin Gamma 520 430 480 300 green &
open -a Finder ~
sleep 4
shot 08-top-and-finder
state 08-top-and-finder
say "top window Gamma: tab center=$(python3 ci/state.py tab Gamma) frame=$(python3 -c "import json;print([g['frame'] for g in json.load(open('/tmp/windowtabs-state.json'))['groups'] if g['active']=='Gamma'])") (want Gamma alone, tab center 13 above the window top)"

# 点 Gamma 标签上的关闭按钮：Gamma 窗口关掉
G=$(python3 -c "import json;[print(int(t['x']+t['w']-16),int(t['y']+t['h']/2)) for g in json.load(open('/tmp/windowtabs-state.json'))['groups'] for t in g['tabs'] if t['title']=='Gamma']")
$B/Mouse click $G
sleep 1.5
shot 09-closed-gamma
say "after close button: Gamma tabs=$(python3 ci/state.py count Gamma) (want 0)"

# 鼠标中键点 Finder 标签：Finder 窗口关掉
read FX FY < <(python3 ci/state.py tab runner)
$B/Mouse mclick $FX $FY
sleep 1.5
shot 10-middle-closed-finder
say "after middle click: Finder tabs=$(python3 ci/state.py count runner) (want 0)"

# 新程序自动加入当前组：先把 Alpha 拖到 Beta 上合成一组，再启动一个新程序 Epsilon
read AX AY < <(python3 ci/state.py tab Alpha)
read BX BY < <(python3 ci/state.py tab Beta)
drag $AX $AY $BX $BY 11-regroup
sleep 1.5
$B/DummyWin Epsilon 300 200 360 260 green &
sleep 3
shot 12-new-app-joined
state 12-new-app-joined
say "new app: Epsilon group has $(python3 ci/state.py count Epsilon) tabs (want 3), Epsilon window $(win Epsilon), Alpha window $(win Alpha) (want equal)"

# 大小固定的新程序（模拟系统设置）：不自动加入当前组；手动拖进组后，组里其他窗口也不变大小
BEFORE=$(win Alpha)
$B/DummyWin Zeta 80 420 300 200 red fixed &
sleep 3
shot 13-fixed-app
say "fixed app: Zeta group has $(python3 ci/state.py count Zeta) tabs (want 1), Alpha window $(win Alpha), before $BEFORE (want equal)"
read ZX ZY < <(python3 ci/state.py tab Zeta)
read EX EY < <(python3 ci/state.py tab Epsilon)
drag $ZX $ZY $EX $EY 14-fixed-join
sleep 2
shot 15-fixed-joined
state 15-fixed-joined
say "fixed joined: Zeta group has $(python3 ci/state.py count Zeta) tabs (want 4), Alpha window $(win Alpha), before $BEFORE (want equal size)"

read EX EY < <(python3 ci/state.py tab Epsilon)
$B/Mouse click $EX $EY
sleep 1

# 点 Epsilon 标签上的 ×：窗口关掉，Epsilon 这个程序也退出
G=$(python3 -c "import json;[print(int(t['x']+t['w']-16),int(t['y']+t['h']/2)) for g in json.load(open('/tmp/windowtabs-state.json'))['groups'] for t in g['tabs'] if t['title']=='Epsilon']")
pgrep -f "DummyWin Epsilon" >/dev/null && say "before tab x: Epsilon running"
$B/Mouse hover $G
sleep 0.5
$B/Mouse click $G
sleep 2
shot 17-tab-x-quit
say "after tab x: Epsilon process $(pgrep -f 'DummyWin Epsilon' >/dev/null && echo RUNNING || echo QUIT) (want QUIT), Epsilon tabs=$(python3 ci/state.py count Epsilon) (want 0)"

# 模拟刘海（x 从 452 到 572、那一条高 38）和自动隐藏的菜单栏；关掉自动加入组，开一个贴着菜单栏的宽窗口 Theta
defaults write -g _HIHideMenuBar -bool true
killall SystemUIServer ControlCenter Dock 2>/dev/null
sleep 4
shot 17b-menubar-autohide
defaults write com.solomenn.windowtabs testNotch "452,572,38"
defaults write com.solomenn.windowtabs autoJoin -bool false
sleep 2.5
$B/DummyWin Theta 300 440 700 300 blue &
sleep 4
shot 18-notch-single
state 18-notch-single
say "notch single: Theta window $(win Theta) (want y 38), Theta tab center $(python3 ci/state.py tab Theta) (want y 25), tab bar actually at $(python3 -c "import json;[print(g['panel']) for g in json.load(open('/tmp/windowtabs-state.json'))['groups'] if g['active']=='Theta']") (want y 12)"
# Theta 被挪到顶边比那一条下沿低 12（标签会一半挂在那一条下面）→ Theta 被挪回贴着那一条下沿，标签栏回到 y 12
$B/WinCtl setframe Theta 300 50 700 282
sleep 1.5
shot 18b-notch-snap-up
say "notch snap up: Theta window $($B/WinCtl frame Theta) (want y 38), tab bar at $(python3 -c "import json;[print(g['panel']) for g in json.load(open('/tmp/windowtabs-state.json'))['groups'] if g['active']=='Theta']") (want y 12)"
# 把 Alpha、Beta 的标签拖到 Theta 的标签上（落点在 Theta 标签的下半截，避开测试机一直显示的菜单栏）
for T in Alpha Beta; do
  read TX TY < <(python3 ci/state.py tab Theta)
  read SX SY < <(python3 ci/state.py tab $T)
  drag $SX $SY $TX $((TY + 9)) 19-notch-join-$T
  sleep 2
done
shot 20-notch-group
state 20-notch-group
say "notch group: $(python3 -c "
import json
for g in json.load(open('/tmp/windowtabs-state.json'))['groups']:
    if any(t['title']=='Theta' for t in g['tabs']):
        print('window', g['frame'], 'tabs', [(t['title'], int(t['x']), int(t['x']+t['w']), int(t['y'])) for t in g['tabs']], '(want 3 tabs, y 12, none between 452 and 572)', 'tab bar actually at', g['panel'], '(want y 12)')
")"
# 模拟真刘海屏：刘海那一条里的点击全被菜单栏截走，标签栏自己收不到，靠 WindowTabs 自己盯着鼠标
defaults write com.solomenn.windowtabs testBandIgnoresMouse -bool true
sleep 1
# 点刘海那一条里的 Alpha 标签：Alpha 成为 active（点得动）
active() { python3 -c "import json;print([g['active'] for g in json.load(open('/tmp/windowtabs-state.json'))['groups']])"; }
say "before band click: active=$(active)"
read TX TY < <(python3 ci/state.py tab Alpha)
$B/Mouse click $TX $TY
sleep 1.5
shot 21-band-click
say "band click on Alpha at $TX,$TY: active=$(active) (want Alpha in Theta group)"
read TX TY < <(python3 ci/state.py tab Theta)
$B/Mouse click $TX $TY
sleep 1.5
say "band click on Theta at $TX,$TY: active=$(active) (want Theta)"
# 把鼠标推到屏幕最顶边：菜单栏弹出来，刘海那一条里的标签让路；往下移到菜单上，标签仍不出来；鼠标离开、菜单栏收回后，标签回来
$B/Mouse hover 200 0
sleep 1
$B/Mouse hover 210 14
sleep 1
shot 21e-menubar-in-use
VIS1=$(python3 -c "import json;print([g['panel'] for g in json.load(open('/tmp/windowtabs-state.json'))['groups'] if any(t['title']=='Theta' for t in g['tabs'])])")
$B/Mouse hover 600 400
sleep 3
shot 21f-menubar-gone
read TX TY < <(python3 ci/state.py tab Alpha)
$B/Mouse click $TX $TY
sleep 1.5
say "menu bar gesture: made way $(grep -c 'tabs make way' ~/Library/Logs/WindowTabs.log) times (want 1); after menu bar gone, click Alpha: active=$(active) (want Alpha)"

# 刘海那一条里把 Beta 的标签拖出来：Beta 离开这一组
read TX TY < <(python3 ci/state.py tab Beta)
drag $TX $TY 500 600 21b-band-detach
sleep 2
shot 21c-band-detached
say "band drag out Beta: Beta group has $(python3 ci/state.py count Beta) tabs (want 1), Theta group has $(python3 ci/state.py count Theta) (want 2)"
# 再把 Beta 拖回 Theta 那一组（拖到 Theta 的标签上）
read SX SY < <(python3 ci/state.py tab Beta)
read TX TY < <(python3 ci/state.py tab Theta)
drag $SX $SY $TX $((TY + 9)) 21d-band-rejoin
sleep 2
say "band drag back Beta: Theta group has $(python3 ci/state.py count Theta) (want 3)"
# 刘海那一条里两组叠在一起：前面的窗口 Sigma 也贴着顶、和 Theta 那一组的标签左右重叠 → 只显示 Sigma 的标签
vis() { python3 -c "import json;print([g['visible'] for g in json.load(open('/tmp/windowtabs-state.json'))['groups'] if any(t['title']=='$1' for t in g['tabs'])])"; }
$B/DummyWin Sigma 150 440 500 300 green &
sleep 4
shot 21g-band-two-groups
say "band overlap, Sigma in front: Sigma bar visible=$(vis Sigma), Theta bar visible=$(vis Theta) (want both True)"
# 两排重叠的地方（x 309，避开标签上的 – 和 ×）：Sigma 在前，点下去点到的是 Sigma 的标签
$B/Mouse click 309 25
sleep 2
say "click overlap while Sigma in front: front window=$($B/WinCtl front x) (want Sigma)"
# 点 Theta 那一组没被盖住的 Alpha 标签：Theta 那一组到前面，它的标签栏压到 Sigma 上面
read AX AY < <(python3 ci/state.py tab Alpha)
$B/Mouse click $AX $AY
sleep 2
shot 21h-band-theta-front
$B/Mouse click 309 25
sleep 2
say "click overlap after Theta group came to front: front window=$($B/WinCtl front x) (want Theta)"
pkill -f "DummyWin Sigma"
sleep 1
defaults delete com.solomenn.windowtabs testBandIgnoresMouse
defaults delete com.solomenn.windowtabs testNotch
defaults delete com.solomenn.windowtabs autoJoin
defaults write -g _HIHideMenuBar -bool false

# 新程序 Kappa 加入 Theta 那一组后 1 秒自己把窗口改小：组里其他窗口不跟着变小
read TX TY < <(python3 ci/state.py tab Theta)
$B/Mouse click $TX $((TY + 9))
sleep 1
BEFORE=$(win Alpha)
$B/DummyWin Kappa 200 200 500 400 green shrink &
sleep 5
shot 22-self-shrink
say "self-shrinking app: Kappa group has $(python3 ci/state.py count Kappa) tabs (want 4), Kappa window $(win Kappa), Alpha window $(win Alpha), before $BEFORE (want Alpha unchanged)"

# 程序坞：Finder 在最前面时点 Finder 图标 → Finder 隐藏；再点 → 显示；再点 → 隐藏
finder_shown() { python3 -c "import json;print([t['shown'] for g in json.load(open('/tmp/windowtabs-state.json'))['groups'] for t in g['tabs'] if t['title']=='Applications'])"; }
# 访达窗口单独成组，不加入正在用的组
defaults write com.solomenn.windowtabs autoJoin -bool false
open /Applications
sleep 2
read DX DY < <($B/DockPos Finder)
say "dock: Finder icon at $DX,$DY; before: Applications shown=$(finder_shown)"
for n in 1 2 3; do
  $B/Mouse click $DX $DY
  sleep 2
  shot 23-dock-click$n
  say "dock click $n: Applications shown=$(finder_shown) (want [], [True], []: hidden Finder has no tab)"
done
$B/Mouse click $DX $DY
sleep 1
defaults delete com.solomenn.windowtabs autoJoin

# ---------- 日常用法 ----------
group_of() { python3 -c "import json;print([[t['title'] for t in g['tabs']] for g in json.load(open('/tmp/windowtabs-state.json'))['groups'] if any(t['title']=='$1' for t in g['tabs'])])"; }
focus_theta() {  # 点 Theta 那一组的 Theta 标签，让它成为正在用的组
  read TX TY < <(python3 ci/state.py tab Theta)
  $B/Mouse click $TX $((TY + 9))
  sleep 1
}
# 先关掉盖在 Theta 标签上的访达窗口：点访达标签上的 ×（访达只关窗口、不退出）
G=$(python3 -c "import json;[print(int(t['x']+t['w']-16),int(t['y']+t['h']/2)) for g in json.load(open('/tmp/windowtabs-state.json'))['groups'] for t in g['tabs'] if t['title']=='Applications' and t['shown']]")
[ -n "$G" ] && { $B/Mouse hover $G; sleep 0.5; $B/Mouse click $G; sleep 1.5; }
shot 24a-before-scenarios
say "scenarios start: Theta group=$(group_of Theta)"

# 情况 1：程序关掉窗口后一直在后台运行，再开新窗口（模拟微信）→ 新窗口加入正在用的组
focus_theta
$B/DummyWin Mu 200 200 400 300 red reopen &
sleep 4
focus_theta
sleep 4
shot 24b-reopen
say "1 background app reopens: Mu2 in $(group_of Mu2) (want in Theta group, and no Mu tab left over from the closed window)"
# 情况 1b：程序把窗口藏起来（像微信点红色按钮），再点它留在组里的标签 → 程序把窗口拿出来
open -n $B/DummyApp.app --args Omi 200 200 400 300 blue hideandwait
sleep 4
G=$(python3 -c "import json;[print(int(t['x']+t['w']/2),int(t['y']+t['h']/2)) for g in json.load(open('/tmp/windowtabs-state.json'))['groups'] for t in g['tabs'] if t['title']=='Omi']")
say "1b Omi hid its window: Omi in $(group_of Omi), shown=$(python3 -c "import json;print([t['shown'] for g in json.load(open('/tmp/windowtabs-state.json'))['groups'] for t in g['tabs'] if t['title']=='Omi'])")"
[ -n "$G" ] && $B/Mouse click $G
sleep 3
say "1b click Omi tab: shown=$(python3 -c "import json;print([t['shown'] for g in json.load(open('/tmp/windowtabs-state.json'))['groups'] for t in g['tabs'] if t['title']=='Omi'])") (want True)"

# 情况 2：屏幕上已经有窗口的程序再开一个窗口（相当于 ⌘N）→ 新窗口单独成组
focus_theta
$B/DummyWin Nu 150 150 400 300 green second &
sleep 5
shot 24c-second-window
say "2 second window of same app: Nu in $(group_of Nu) (want in Theta group), Nu2 in $(group_of Nu2) (want alone)"

# 情况 2b：点副窗口 Nu2 标签上的 × → 只关 Nu2，Nu 这个程序还在；再点 Nu 标签上的 ×（最后一个窗口）→ 程序退出
xclose() {
  G=$(python3 -c "import json;[print(int(t['x']+t['w']-16),int(t['y']+t['h']/2)) for g in json.load(open('/tmp/windowtabs-state.json'))['groups'] for t in g['tabs'] if t['title']=='$1' and t['shown']]" | head -1)
  [ -n "$G" ] && { read GX GY <<< "$G"; $B/WinCtl raise "$1"; sleep 0.5; G=$(python3 -c "import json;[print(int(t['x']+t['w']-16),int(t['y']+t['h']/2)) for g in json.load(open('/tmp/windowtabs-state.json'))['groups'] for t in g['tabs'] if t['title']=='$1' and t['shown']]" | head -1); $B/Mouse hover $G; sleep 0.5; $B/Mouse click $G; }
  sleep 2
}
xclose Nu2
say "2b close secondary window Nu2: Nu2 tabs=$(python3 ci/state.py count Nu2) (want 0), Nu process $(pgrep -f 'DummyWin Nu ' >/dev/null && echo RUNNING || echo QUIT) (want RUNNING)"

# 情况 2c：把 Xi 之外的单独窗口 Nu2 已关；把单独一组的 Delta 的标签拖到 Theta 窗口的标题栏上（不是标签栏）→ 不合组
read DX DY < <(python3 ci/state.py tab Delta)
read WX WY WW WH < <($B/WinCtl frame Theta)
drag $DX $DY $((WX + WW / 2)) $((WY + 14)) 24f-drop-on-titlebar
sleep 2
say "2c drop tab on another window's title bar: Delta group has $(python3 ci/state.py count Delta) tabs (want 1)"

# 情况 2d：程序只有一个窗口、被最小化了，它自己不会还原（模拟 Game Life）→ 点程序坞图标，WindowTabs 把窗口还原
open -n $B/DummyPsi.app --args Psi 260 160 420 300 green noreopen
sleep 4
$B/WinCtl minimize Psi
sleep 2
read DX DY < <($B/DockPos DummyPsi last)
$B/Mouse click $DX $DY
sleep 2
shot 24g-dock-restore
say "2d dock click on app with only a minimized window: Psi window $($B/WinCtl frame Psi), shown=$(python3 -c "import json;print([t['shown'] for g in json.load(open('/tmp/windowtabs-state.json'))['groups'] for t in g['tabs'] if t['title']=='Psi'])") (want True)"

# 情况 3：点组里 Alpha 的黄色按钮最小化 → Alpha 的标签从 Theta 那一组消失 → 恢复 Alpha → 标签回到原来的位置，窗口和 Theta 一样位置、一样大
BEFORE=$(group_of Theta)
$B/WinCtl minimize Alpha
sleep 2
shot 24c3-minimized
say "3 minimized: Alpha tabs=$(python3 ci/state.py count Alpha) (want 0), Theta group=$(group_of Theta) (want before without Alpha; before $BEFORE)"
$B/WinCtl restore Alpha
sleep 2
shot 24c4-restored
say "3 restored: Theta group=$(group_of Theta) (want same as before $BEFORE), Alpha window $($B/WinCtl frame Alpha), Theta window $($B/WinCtl frame Theta) (want same position and size)"

# 情况 3b：隐藏组里 Alpha 的程序（相当于 ⌘H）→ Alpha 的标签从 Theta 那一组消失 → 程序重新显示 → 标签回到原来的位置，窗口和 Theta 一样位置、一样大
BEFORE=$(group_of Theta)
$B/WinCtl hide Alpha
sleep 2
shot 24c5-hidden
say "3b hidden: Alpha tabs=$(python3 ci/state.py count Alpha) (want 0), Theta group=$(group_of Theta) (want before without Alpha; before $BEFORE)"
$B/WinCtl unhide Alpha
sleep 2
shot 24c6-unhidden
say "3b unhidden: Theta group=$(group_of Theta) (want same as before $BEFORE), Alpha window $($B/WinCtl frame Alpha), Theta window $($B/WinCtl frame Theta) (want same position and size)"

# 情况 3b2：点 Delta 标签上的隐藏键"–"（在 × 左边 18 像素；Delta 单独一组，标签 200 像素宽，宽于 120 才显示隐藏键）→ Delta 的程序隐藏，标签消失 → 程序重新显示 → Delta 的标签回来
$B/WinCtl raise Delta
sleep 1
state 24c5b-before-hide-button
G=$(python3 -c "import json;[print(int(t['x']+t['w']-34),int(t['y']+t['h']/2)) for g in json.load(open('/tmp/windowtabs-state.json'))['groups'] for t in g['tabs'] if t['title']=='Delta' and t['shown']]" | head -1)
DW=$(python3 -c "import json;[print(int(t['w'])) for g in json.load(open('/tmp/windowtabs-state.json'))['groups'] for t in g['tabs'] if t['title']=='Delta']" | head -1)
$B/Mouse hover $G
sleep 0.8
shot 24c5b-hover-hide-button
$B/Mouse click $G
sleep 2
shot 24c5c-hide-button-clicked
say "3b2 hide button: Delta tab width=$DW (want >= 120), Delta app hidden=$($B/WinCtl hidden Delta) (want true), Delta tabs=$(python3 ci/state.py count Delta) (want 0)"
$B/WinCtl unhide Delta
sleep 2
shot 24c5d-hide-button-back
say "3b2 unhidden: Delta tabs=$(python3 ci/state.py count Delta) (want 1), Delta app hidden=$($B/WinCtl hidden Delta) (want false)"

# 情况 3c：Theta 那一组正在用 → 按 ⌘⇧D → 组里的程序都藏起来，Theta 的标签也消失 → 再按 ⌘⇧D → 整组回来，标签顺序和之前一样
focus_theta
BEFORE=$(group_of Theta)
$B/Mouse cmdshift 2 0 0
sleep 2
shot 24c7-group-hidden
say "3c cmd-shift-D: Theta hidden=$($B/WinCtl hidden Theta) Alpha hidden=$($B/WinCtl hidden Alpha) (want true true), Theta tabs=$(python3 ci/state.py count Theta) (want 0)"
$B/Mouse cmdshift 2 0 0
sleep 2.5
shot 24c8-group-back
say "3c cmd-shift-D again: Theta group=$(group_of Theta) (want same as before $BEFORE), Theta hidden=$($B/WinCtl hidden Theta) (want false)"

# 情况 3d：模拟触发角"显示桌面"：系统把 Theta 推到屏幕左边外面、把同组的 Alpha 推到右边外面
#   → WindowTabs 不把 Alpha 拉回来 → 系统把两个窗口挪回原位 → 两个窗口还和组一样位置、一样大
focus_theta
read GX GY GW GH < <($B/WinCtl frame Theta)
$B/WinCtl setframe Theta $((20 - GW)) $GY $GW $GH
$B/WinCtl setframe Alpha 1004 $GY $GW $GH
sleep 2
shot 24c9-show-desktop
say "3d pushed aside: Theta window $($B/WinCtl frame Theta) (want x = $((20 - GW))), Alpha window $($B/WinCtl frame Alpha) (want 1004 $GY $GW $GH: not pulled back)"
$B/WinCtl setframe Theta $GX $GY $GW $GH
$B/WinCtl setframe Alpha $GX $GY $GW $GH
sleep 2
shot 24c10-show-desktop-back
say "3d back: Theta window $($B/WinCtl frame Theta), Alpha window $($B/WinCtl frame Alpha) (want both $GX $GY $GW $GH), Theta tabs=$(python3 ci/state.py count Theta) (want not 0)"

# 情况 3e：用户的情况——Theta 那一组在屏幕中间 → 用户点了别的程序（点在组外面）→ 同时系统把 Theta 推到左边一半
#   → 组的位置不变，组里的 Alpha 不跟着跑到左边 → 系统把 Theta 放回原处 → 一切照旧
focus_theta
sleep 1
read GX GY GW GH < <($B/WinCtl frame Theta)
$B/Mouse click 60 400
$B/WinCtl setframe Theta $((GX - 400)) $GY $GW $GH
sleep 2
shot 24c11-pushed-left
say "3e clicked elsewhere, Theta pushed left: Theta $($B/WinCtl frame Theta) (want x $((GX - 400))), Alpha $($B/WinCtl frame Alpha) (want $GX $GY $GW $GH: not pulled left)"
$B/WinCtl setframe Theta $GX $GY $GW $GH
sleep 2
say "3e Theta put back: Theta $($B/WinCtl frame Theta), Alpha $($B/WinCtl frame Alpha) (want both $GX $GY $GW $GH)"

# 情况 4：双击组里最前面那个窗口的标题栏放大 → 组里其他窗口跟着变成一样大
focus_theta
sleep 3.5
read WX WY WW WH < <($B/WinCtl frame Theta)
$B/Mouse dclick $((WX + WW / 2)) $((WY + 12))
sleep 2.5
shot 24d-zoom
say "4 double-click title bar of Theta: Theta window $($B/WinCtl frame Theta) (was $WX $WY $WW $WH), Beta window $($B/WinCtl frame Beta) (want Beta same as Theta)"

# 情况 6：组里最前面的窗口全屏，再退出全屏 → 组里其他窗口大小不变
BEFORE=$($B/WinCtl frame Beta)
$B/WinCtl fullscreen Theta
sleep 4
shot 24e-fullscreen
$B/WinCtl unfullscreen Theta
sleep 4
say "6 fullscreen and back: Beta window $($B/WinCtl frame Beta), before $BEFORE (want same), Theta window $($B/WinCtl frame Theta), Theta group=$(group_of Theta)"

# 情况 7：组里的程序用着用着自己把窗口改小（模拟小红书，加入组 8 秒后改小）→ 组里其他窗口不变
focus_theta
$B/DummyWin Xi 200 200 500 400 red shrinklate &
sleep 12
say "7 app shrinks itself later: Xi window $($B/WinCtl frame Xi), Beta window $($B/WinCtl frame Beta), Theta window $($B/WinCtl frame Theta) (want Beta and Theta unchanged, not 320 220)"

# 情况 7b：程序每 0.3 秒把自己的窗口摆回屏幕左上角 y = 0（模拟"椅子上有猫"）→ WindowTabs 最多把它往下挪一次，窗口不一直变矮
$B/DummyWin Cat 200 200 400 500 red bounce &
sleep 10
shot 7b-bounce
say "7b app bounces its window back to the top: make room Cat $(grep -c 'make room Cat' ~/Library/Logs/WindowTabs.log) times (want 1), stopped $(grep -c 'stop making room Cat' ~/Library/Logs/WindowTabs.log) times (want 1), Cat window $($B/WinCtl frame Cat) (want height about 500 minus one move, not shrinking)"
pkill -f "DummyWin Cat"
sleep 1

# 情况 8：组里后面的窗口 Beta 被挪到 x = 0、变大（模拟 Chromium 窗口被双击放大后又退到后面）→ Beta 被摆回组的位置
focus_theta
sleep 1
$B/WinCtl setframe Beta 0 60 900 420
sleep 1.5
shot 24h-back-window-moved
say "8 back window moved to x 0: Beta window $($B/WinCtl frame Beta), Theta window $($B/WinCtl frame Theta) (want same)"
# 直接把 Beta 提到最前（不点标签）→ 标签栏左边 = Beta 窗口左边 + 6
$B/WinCtl raise Beta
sleep 1.5
shot 24i-back-window-raised
say "8 Beta raised: Beta window $($B/WinCtl frame Beta), tab bar at $(python3 -c "import json;print([g['panel'] for g in json.load(open('/tmp/windowtabs-state.json'))['groups'] if g['active']=='Beta'])") (want bar x = Beta window x + 6)"

# 情况 9：组的大小是用户调好的，新程序的窗口贴着屏幕顶边、大小不同 → 新窗口变成组的位置和大小，组不变
focus_theta
sleep 1
BEFORE=$($B/WinCtl frame Theta)
$B/DummyWin Rho 150 440 500 300 green &
sleep 5
shot 24j-new-window-fits-group
say "9 new app at screen top: Rho window $($B/WinCtl frame Rho), Theta window $($B/WinCtl frame Theta), before $BEFORE (want all three same)"
pkill -f "DummyWin Rho"
sleep 1

# 情况 5：组里的程序直接退出 → 它的标签消失，组里其他窗口不受影响
BEFORE=$($B/WinCtl frame Beta)
pkill -f "DummyWin Kappa"
sleep 2
say "5 app quit: Kappa tabs=$(python3 ci/state.py count Kappa) (want 0), Theta group=$(group_of Theta), Beta window $($B/WinCtl frame Beta), before $BEFORE (want same)"

# 重新打开 WindowTabs：分组照原样恢复
BEFORE=$(group_of Theta)
pkill -x WindowTabs
sleep 2
open $B/WindowTabs.app
sleep 5
say "after restarting WindowTabs: Theta group=$(group_of Theta), before $BEFORE (want same)"

# "衍生窗口不挂标签的程序"名单里放 DummyApp → 打开 DummyApp 的 Lam 窗口，3 秒后它自己再开一个 Lam2 窗口
#   → Lam 挂标签，Lam2 不挂 → 把 DummyApp 从名单里去掉 → Lam2 挂上标签
defaults write com.solomenn.windowtabs noTabDerived -array com.solomenn.dummyapp
open -n $B/DummyApp.app --args Lam 120 120 420 300 blue second
sleep 6
shot 26-derived-tabless
say "derived in list: Lam group tabs=$(python3 ci/state.py count Lam) (want not 0: Lam has a tab; Lam is a new app, so it joins the current group and this counts the whole group), Lam2 tabs=$(python3 ci/state.py count Lam2) (want 0), Lam2 window $($B/WinCtl frame Lam2) (want a position, not 'not found')"
defaults write com.solomenn.windowtabs noTabDerived -array
sleep 2
shot 27-derived-back
say "derived list empty: Lam2 tabs=$(python3 ci/state.py count Lam2) (want 1)"

# 不在程序坞里显示图标的程序（像 xhsocr）：点它标签上的"–" → macOS 不让它隐藏，WindowTabs 改成把窗口最小化，标签消失 → 窗口还原 → 标签回来
$B/DummyWin Pho 200 200 460 300 green accessory &
sleep 4
$B/WinCtl raise Pho
sleep 1
G=$(python3 -c "import json;[print(int(t['x']+t['w']-34),int(t['y']+t['h']/2)) for g in json.load(open('/tmp/windowtabs-state.json'))['groups'] for t in g['tabs'] if t['title']=='Pho' and t['shown']]" | head -1)
PW=$(python3 -c "import json;[print(int(t['w'])) for g in json.load(open('/tmp/windowtabs-state.json'))['groups'] for t in g['tabs'] if t['title']=='Pho']" | head -1)
say "accessory app: Pho tabs=$(python3 ci/state.py count Pho) (want not 0), Pho tab width=$PW (want >= 120 so the hide button shows)"
$B/Mouse hover $G
sleep 0.8
shot 29-accessory-hover-hide
$B/Mouse click $G
sleep 2
shot 29b-accessory-hide-clicked
say "accessory hide button: Pho minimized=$($B/WinCtl minimized Pho) (want true), Pho tabs=$(python3 ci/state.py count Pho) (want 0)"
$B/WinCtl restore Pho
sleep 2
shot 29c-accessory-restored
say "accessory restored: Pho minimized=$($B/WinCtl minimized Pho) (want false), Pho tabs=$(python3 ci/state.py count Pho) (want not 0)"

# 把 DummyApp 固定成图标（Omi 是 DummyApp 的窗口，在 Theta 那一组里）：Omi 的标签变成 36 像素宽，下一个标签紧挨着它；点 Omi 的标签照样切到 Omi
#   → 取消固定：Omi 的标签变回和组里其他标签一样宽
defaults write com.solomenn.windowtabs testPinAll -bool true
defaults write com.solomenn.windowtabs pinnedApps -array com.solomenn.dummyapp
sleep 2
state 28-pinned
shot 28-pinned
pinned_info() { python3 -c "
import json
for g in json.load(open('/tmp/windowtabs-state.json'))['groups']:
    ts=g['tabs']
    for i,t in enumerate(ts):
        if t['title']=='Omi':
            nxt=ts[i+1] if i+1<len(ts) else None
            other=[u['w'] for u in ts if u['title']!='Omi' and not u.get('pinned')]
            print('Omi w=%d pinned=%s, next tab starts at Omi x + %s, other tabs w=%s' % (t['w'], t.get('pinned'), (int(nxt['x']-t['x']) if nxt else 'none'), sorted(set(int(x) for x in other))))
"; }
say "pinned: $(pinned_info) (want Omi w=36 pinned=True, next tab at Omi x + 36, other tabs wider than 36)"
read LX LY < <(python3 ci/state.py tab Omi)
$B/Mouse click $LX $LY
sleep 1.5
shot 28b-pinned-clicked
say "click pinned Omi: active=$(python3 -c "import json;print([g['active'] for g in json.load(open('/tmp/windowtabs-state.json'))['groups'] if any(t['title']=='Omi' for t in g['tabs'])])") (want ['Omi']), Omi app hidden=$($B/WinCtl hidden Omi) (want false: no hide button on a pinned tab)"
defaults write com.solomenn.windowtabs pinnedApps -array
defaults delete com.solomenn.windowtabs testPinAll
sleep 2
shot 28c-unpinned
say "unpinned: $(pinned_info) (want Omi w same as other tabs, pinned=False)"

# 把访达放进"不自动加入组的程序"名单：访达窗口的标签消失，窗口还在
defaults write com.solomenn.windowtabs noAutoJoin -array-add com.apple.finder
open /Applications
sleep 3
shot 25-finder-tabless
say "finder in list: Applications tabs=$(python3 ci/state.py count Applications) (want 0), Applications window $($B/WinCtl frame Applications) (want a position, not 'not found')"

# 情况 9：切换桌面（新建桌面 2，用 ⌃→ ⌃← 真的切换）
#   9a. 在桌面 1 用 Theta 那一组 → ⌃→ 到桌面 2 → 桌面 2 上看不到任何标签栏
#   9b. 用户的情况：桌面 2 上本来就开着一个程序（Ypsi），WindowTabs 重新打开时在桌面 1，没见过它
#       → ⌃→ 到桌面 2，WindowTabs 第一次看到 Ypsi → Ypsi 单独一个标签，不进桌面 1 的 Theta 那一组；桌面 2 上只有 Ypsi 的标签栏
#   9c. ⌃← 回到桌面 1 → 0.6 秒内 Theta 那一组的标签栏出来，组里没有 Ypsi
say "9 add desktop: $($B/SpaceAdd)"
focus_theta
sleep 1
BEFORE=$(group_of Theta)
say "9a desktop 1: bars $($B/Bars), Theta group=$BEFORE"
$B/Mouse ctrl 124 0 0
sleep 2
shot 90-desktop2
say "9a after ctrl-right: bars $($B/Bars) (want 0: nothing of desktop 1 here)"
$B/DummyWin Ypsi 200 200 500 320 red &
sleep 3
say "9b Ypsi opened on desktop 2: bars $($B/Bars)"
pkill -x WindowTabs
sleep 1
$B/Mouse ctrl 123 0 0
sleep 2
open $B/WindowTabs.app
sleep 5
focus_theta
sleep 1
say "9b restarted on desktop 1: Theta group=$(group_of Theta) (want same as before $BEFORE)"
$B/Mouse ctrl 124 0 0
sleep 3
shot 91-desktop2-ypsi
say "9b after ctrl-right: Ypsi group=$(group_of Ypsi) (want [['Ypsi']] alone), Theta group=$(group_of Theta) (want no Ypsi), bars $($B/Bars) (want 1: only Ypsi's)"
$B/Mouse ctrl 123 0 0
sleep 0.3
say "9c back on desktop 1 after 0.3 s: bars $($B/Bars) (want same bars as on desktop 1 before: they stayed there), Theta group=$(group_of Theta) (want same as before $BEFORE)"
sleep 1.5
shot 92-desktop1-back

# 情况 10：模仿用户一整套连续操作，三个新窗口 Edge、Code、Chat（都是单独的程序），每一步都检查
#   10a 打开三个窗口，把 Code、Chat 的标签拖到 Edge 的标签上合成一组 → 三个窗口一样位置、一样大
#   10b 点 Code 标签 → Code 到最前面
#   10c 点 Chat 标签，按 ⌘W → Chat 藏起来、标签消失；让 Chat 重新显示 → 标签回到第 3 个
#   10d 按 ⌘⇧D → 三个都藏起来；再按 ⌘⇧D → 三个都回来，顺序不变
#   10e 拖 Code 的标题栏把窗口往右下挪 → 三个窗口一起挪
#   10f 拖 Code 窗口的右边框把它拉宽 → 三个窗口一起变宽
#   10g ⌃→ 到桌面 2，⌃← 回桌面 1 → 组和窗口都不变，标签栏马上回来
#   10h Chat 的程序自己退出 → Chat 的标签消失，剩下两个不动
#   10i 点 Code 标签上的 × → Code 的程序退出，只剩 Edge 一个标签
# 先关掉前面测试留下的窗口，免得它们的标签栏和这三个窗口的标签叠在一起、点错
pkill -f "DummyWin" 2>/dev/null; pkill -x DummyApp 2>/dev/null; pkill -x DummyPsi 2>/dev/null
sleep 2
fr() { $B/WinCtl frame "$1"; }
tab() { python3 ci/state.py tab "$1"; }
defaults write com.solomenn.windowtabs autoJoin -bool false
$B/DummyWin Edge 100 150 600 400 blue &
$B/DummyWin Code 300 100 500 350 green &
$B/DummyWin Chat 500 50 400 300 red &
sleep 3
$B/WinCtl raise Code; sleep 1   # 先提到前面：被别的窗口盖住的标签看不见，也拖不到
read EX EY < <(tab Edge); read CX CY < <(tab Code); drag $CX $CY $EX $EY 100-join-code; sleep 1.5
$B/WinCtl raise Chat; sleep 1
read EX EY < <(tab Edge); read CX CY < <(tab Chat); drag $CX $CY $EX $EY 101-join-chat; sleep 1.5
defaults write com.solomenn.windowtabs autoJoin -bool true
shot 102-grouped
G0=$(group_of Edge)
say "10a grouped: $G0 (want Edge, Code, Chat in one group), Edge $(fr Edge), Code $(fr Code), Chat $(fr Chat) (want all three same)"

read X Y < <(tab Code); $B/Mouse click $X $Y; sleep 1.5
say "10b click Code: active=$(active) (want Code in the Edge group)"

read X Y < <(tab Chat); $B/Mouse click $X $Y; sleep 1.5
$B/Mouse cmd 13 0 0; sleep 2
say "10c cmd-W on Chat: Chat hidden=$($B/WinCtl hidden Chat) (want true), Edge group=$(group_of Edge) (want Edge, Code)"
$B/WinCtl unhide Chat; sleep 2
say "10c Chat back: Edge group=$(group_of Edge) (want same as $G0), Chat $(fr Chat), Edge $(fr Edge) (want same)"

read X Y < <(tab Edge); $B/Mouse click $X $Y; sleep 1.5
$B/Mouse cmdshift 2 0 0; sleep 2
shot 103-group-hidden
say "10d cmd-shift-D: Edge hidden=$($B/WinCtl hidden Edge) Code hidden=$($B/WinCtl hidden Code) Chat hidden=$($B/WinCtl hidden Chat) (want true true true), Edge tabs=$(python3 ci/state.py count Edge) (want 0)"
$B/Mouse cmdshift 2 0 0; sleep 2.5
say "10d cmd-shift-D again: Edge group=$(group_of Edge) (want same as $G0), Edge $(fr Edge), Code $(fr Code), Chat $(fr Chat) (want all three same)"

read X Y < <(tab Code); $B/Mouse click $X $Y; sleep 1.5
read WX WY WW WH < <(fr Code)
drag $((WX + WW / 2)) $((WY + 12)) $((WX + WW / 2 + 80)) $((WY + 12 + 60)) 104-move-group
sleep 2
say "10e moved Code by 80,60 (from $WX $WY): Edge $(fr Edge), Code $(fr Code), Chat $(fr Chat) (want all three same; the drag moves them about 80,60)"

read WX WY WW WH < <(fr Code)
drag $((WX + WW - 1)) $((WY + WH / 2)) $((WX + WW + 59)) $((WY + WH / 2)) 105-resize-group
sleep 2
say "10f dragged Code's right edge 60 to the right (was $WW wide): Edge $(fr Edge), Code $(fr Code), Chat $(fr Chat) (want all three same and wider than $WW)"

BEFORE=$(fr Code)
$B/Mouse ctrl 124 0 0; sleep 2
say "10g on desktop 2: bars $($B/Bars) (want 0: the Edge group's bar stays on desktop 1)"
$B/Mouse ctrl 123 0 0; sleep 0.3
say "10g back on desktop 1 after 0.3 s: bars $($B/Bars), Edge group=$(group_of Edge) (want same as $G0), Code $(fr Code) (want same as $BEFORE)"
sleep 1.5
shot 106-back-desktop1

pkill -x -f "$B/DummyWin Chat" 2>/dev/null || pkill -f "DummyWin Chat"; sleep 2
say "10h Chat quit: Edge group=$(group_of Edge) (want Edge, Code), Edge $(fr Edge), Code $(fr Code) (want same as each other)"

read X Y < <(tab Code); $B/Mouse click $X $Y; sleep 1.5
G=$(python3 -c "import json;[print(int(t['x']+t['w']-16),int(t['y']+t['h']/2)) for g in json.load(open('/tmp/windowtabs-state.json'))['groups'] for t in g['tabs'] if t['title']=='Code']")
$B/Mouse click $G; sleep 2
shot 107-closed-code
say "10i close Code tab: Code process $(pgrep -f 'DummyWin Code' >/dev/null && echo RUNNING || echo QUIT) (want QUIT), Edge group=$(group_of Edge) (want Edge alone)"

cp ~/Library/Logs/WindowTabs.log $S/app.log 2>/dev/null
exit 0
