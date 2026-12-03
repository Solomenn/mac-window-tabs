# WindowTabs for Mac

给 Mac 上每个窗口的头顶挂一个标签。把一个窗口的标签拖到另一个窗口的标签上，两个窗口就叠在同一个位置、共用一排标签；点哪个标签，哪个窗口就到最前面。不同程序的窗口也能放进同一组。

| 每个窗口头顶一个标签 | 把 Beta 的标签拖到 Alpha 上之后 |
| --- | --- |
| ![](docs/start.png) | ![](docs/grouped.png) |

## 安装

1. 打开 [Releases 页面](https://github.com/Solomenn/mac-window-tabs/releases/tag/latest)，下载 WindowTabs.zip，解压后把 WindowTabs.app 拖进“应用程序”文件夹。
2. 双击打开。Mac 提示“无法验证开发者”时，到“系统设置 > 隐私与安全性”页面最下面点“仍要打开”。
3. 到“系统设置 > 隐私与安全性 > 辅助功能”，打开 WindowTabs 的开关。打开后不用重启程序，几秒内标签就会出现。

换新版本时，先在“辅助功能”列表里选中旧的 WindowTabs、点下方的减号删掉，再打开新版本，重新打开它的开关。

## 用法

- **合并**：把一个窗口的标签拖到另一个窗口的标签上（或者那个窗口的标题栏上）。那个窗口罩上蓝色时松手。
- **切换**：点标签。点到的窗口摆到组的位置上，原来显示的窗口挪到屏幕右下角藏起来。
- **拆开**：把标签从标签栏上拖下来，松手的地方就是这个窗口的新位置。
- **调整顺序**：在同一排里左右拖标签。
- **关闭**：点标签右端的“×”（当前标签一直显示，其他标签鼠标移上去才显示），或者用鼠标中键点标签。
- **滚轮切换**：鼠标停在标签栏上滚动滚轮，往下滚切到右边一个标签，往上滚切到左边一个标签。
- **右键菜单**：关闭标签、关闭其他标签、关闭右侧标签、关闭这一组、重命名标签、恢复原名、从组里拆出来。
- **移动整组**：拖正在显示的那个窗口的标题栏；缩放也一样。点别的标签时，那个窗口会出现在新位置、变成新大小。
- **退出**：退出 WindowTabs 时，藏在右下角的窗口都会摆回组的位置上。
- **怎么退出**：点菜单栏上的叠层图标，选“退出 WindowTabs”。

标签总在窗口上方，不挡窗口内容。窗口贴着菜单栏时（例如点了绿色按钮放大），WindowTabs 把窗口往下挪一个标签的高度，腾出地方放标签；全屏的窗口不显示标签。

## 自己编译

需要 Mac 上装有 Xcode 命令行工具（终端里运行 xcode-select --install）。

```
bash ci/build.sh
open build/WindowTabs.app
```

## 文件

- Sources/WindowTabs.swift：整个程序
- Info.plist：程序的名字、编号、不在程序坞显示图标
- ci/build.sh：编译出 build/WindowTabs.app
- ci/test.sh、ci/DummyWin.swift、ci/Mouse.swift、ci/state.py、ci/grant.py：GitHub Actions 在真 Mac 上开测试窗口、模拟鼠标拖标签、截图
- .github/workflows/build.yml：每次推送到 main，编译、测试、截图推到 ci-shots 分支，再把 WindowTabs.zip 发布到 Releases
