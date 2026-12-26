#!/bin/bash
# 一直开着的测试机每次跑这个文件（ci/keep.sh 负责编译、开权限、开好桌面 2）
# 现在做：标签上的鼠标操作（ci/clicks.sh）和完整回归（ci/full.sh）都已经通过，把这台机器上编好的 WindowTabs 换到 Releases 里（install.sh 装的就是它）
cd "$(dirname "$0")/../build"
codesign --verify --deep --strict WindowTabs.app && rm -f WindowTabs.zip && ditto -c -k --keepParent WindowTabs.app WindowTabs.zip \
  && gh release upload latest WindowTabs.zip --clobber --repo Solomenn/mac-window-tabs \
  && echo "release: uploaded, md5 $(md5 -q WindowTabs.app/Contents/MacOS/WindowTabs)" > ../shots/result.txt || echo "release: failed" > ../shots/result.txt
# 发布的提交：de6f649（固定标签的名字一起记住；小窗口在最前面时标签不动；没显示全的名字停上去看全名；改名的输入框从标签原位展开、收起旧名字）
