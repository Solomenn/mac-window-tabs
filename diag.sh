#!/bin/bash
# 标签栏不显示时，把判断原因要用的东西一次打印出来；只读，不改任何设置
# 用法：让标签不显示的那个窗口留在屏幕上，然后运行
#   curl -fsSL https://raw.githubusercontent.com/Solomenn/mac-window-tabs/main/diag.sh | bash
D=com.solomenn.windowtabs; L=~/Library/Logs/WindowTabs.log
echo "== 系统 $(sw_vers -productVersion)，现在 $(date -u '+%F %T') UTC"
echo "== WindowTabs 编译时间（UTC） $(TZ=UTC stat -f %Sm -t '%F %T' /Applications/WindowTabs.app/Contents/Info.plist 2>&1)；正在运行：$(ps -axo lstart=,comm= | grep 'WindowTabs$' | head -3 | tr '\n' ';')"
echo "== 设置"
for k in noAutoJoin noTabDerived pinnedApps autoJoin testNotch testNoEdge; do echo "$k = $(defaults read $D $k 2>/dev/null | tr -d '\n ')"; done
echo "自动隐藏菜单栏 = $(defaults read -g _HIHideMenuBar 2>/dev/null)；铺满留边距 = $(defaults read com.apple.WindowManager EnableTiledWindowMargins 2>/dev/null)"
echo "== 屏幕上的窗口，从前到后（程序 | 层级 | 透明度 | x y 宽 高）"
osascript -l JavaScript -e '
ObjC.import("CoreGraphics"); ObjC.import("AppKit");
const list = ObjC.deepUnwrap(ObjC.castRefToObject($.CGWindowListCopyWindowInfo(1, 0)));
list.filter(w => w.kCGWindowLayer >= 0 && w.kCGWindowBounds.Width > 30).map(w => {
  const b = w.kCGWindowBounds, a = $.NSRunningApplication.runningApplicationWithProcessIdentifier(w.kCGWindowOwnerPID);
  const id = a.isNil() ? "" : ObjC.unwrap(a.bundleIdentifier);
  return [w.kCGWindowOwnerName + " (" + id + ")", w.kCGWindowLayer, w.kCGWindowAlpha, b.X + " " + b.Y + " " + b.Width + " " + b.Height].join(" | ");
}).join("\n")' 2>&1
echo "== 日志：屏幕"
grep "screen frame" $L | tail -3
echo "== 日志：最近 60 行"
grep -vE "screen frame|mouseDown|finish dragging" $L | tail -60
