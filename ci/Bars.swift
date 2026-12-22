// 测试用：打印现在屏幕上看得到的 WindowTabs 标签栏（不算菜单栏图标）：个数和每个的位置大小（左上角为原点）
// 用法：Bars → 例 "2: 300,33,700,24 300,433,700,24"
import Cocoa

let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
var out: [String] = []
for w in list where (w[kCGWindowOwnerName as String] as? String) == "WindowTabs" {
    let layer = w[kCGWindowLayer as String] as? Int ?? 0
    let b = w[kCGWindowBounds as String] as? [String: CGFloat] ?? [:]
    let r = CGRect(x: b["X"] ?? 0, y: b["Y"] ?? 0, width: b["Width"] ?? 0, height: b["Height"] ?? 0)
    if layer == 25 || r.width < 40 { continue }   // 菜单栏图标
    out.append("\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height))")
}
print("\(out.count): \(out.joined(separator: " "))")
