#!/bin/bash
# 关掉测试机上残留的系统弹窗"确定要打开这个从网上下载的程序吗"（宽 260、高 274）：点它的 Cancel
cd "$(dirname "$0")/.."
for i in 1 2 3 4; do
  at=$(swift - <<'S'
import CoreGraphics
import Foundation
for d in CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as! [[String: Any]] {
    let r = CGRect(dictionaryRepresentation: d[kCGWindowBounds as String] as! CFDictionary)!
    if abs(r.width - 260) < 4, abs(r.height - 274) < 4 { print(Int(r.minX + 70), Int(r.maxY - 30), d[kCGWindowOwnerName as String] ?? ""); break }
}
S
)
  echo "dialog: ${at:-none}"
  [ -z "$at" ] && break
  build/Mouse click $(echo $at | cut -d' ' -f1,2); sleep 2
done
