#!/bin/bash
# 一直开着的测试机每次跑这个文件（ci/keep.sh 负责编译、开权限、开好桌面 2）
# 现在做：测试已经通过，把这台机器上编好的 WindowTabs 换到 Releases 里（install.sh 装的就是它）
cd "$(dirname "$0")/../build"
codesign --verify --deep --strict WindowTabs.app && rm -f WindowTabs.zip && ditto -c -k --keepParent WindowTabs.app WindowTabs.zip \
  && gh release upload latest WindowTabs.zip --clobber --repo Solomenn/mac-window-tabs \
  && echo "release: uploaded, md5 $(md5 -q WindowTabs.app/Contents/MacOS/WindowTabs)" > ../shots/result.txt || echo "release: failed" > ../shots/result.txt
# 发布的提交：4cc7cca（别的软件放在菜单栏那一层的窗口不再当成菜单栏：标签给菜单栏让路以后会回来）
