// 测试用：打印现在屏幕上看得到的 WindowTabs 标签栏（不算菜单栏图标）：个数和每个的位置大小（左上角为原点）
//   后面再打印屏幕上看得到的 DummyWin 窗口的名字，用来对比"窗口出现了"和"标签栏出现了"哪个先
// 用法：Bars → 例 "2: 300,33,700,24 300,433,700,24 | wins Alpha Beta"
//       Bars screen → 打印主屏幕的高度，例 "1080"
import Cocoa

if CommandLine.arguments.count > 1, CommandLine.arguments[1] == "screen" {
    print(Int(NSScreen.screens.first?.frame.height ?? 0))
    exit(0)
}
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
// Bars layers → 打印每个标签栏在第几层（0 是普通窗口那一层，26 是菜单栏上面一层）
if CommandLine.arguments.count > 1, CommandLine.arguments[1] == "layers" {
    print(list.filter { $0[kCGWindowOwnerName as String] as? String == "WindowTabs" }.map { "\($0[kCGWindowLayer as String] as? Int ?? -1)" }.joined(separator: " "))
    exit(0)
}
var out: [String] = []
var wins: [String] = []
for w in list {
    let owner = w[kCGWindowOwnerName as String] as? String ?? ""
    let layer = w[kCGWindowLayer as String] as? Int ?? 0
    if owner == "DummyWin" && layer == 0 { wins.append(w[kCGWindowName as String] as? String ?? "?") }
    guard owner == "WindowTabs" else { continue }
    let b = w[kCGWindowBounds as String] as? [String: CGFloat] ?? [:]
    let r = CGRect(x: b["X"] ?? 0, y: b["Y"] ?? 0, width: b["Width"] ?? 0, height: b["Height"] ?? 0)
    if (w[kCGWindowAlpha as String] as? Double ?? 1) <= 0 { continue }   // 全透明的看不见，不算
    if layer == 25 || r.width < 40 { continue }   // 菜单栏图标
    out.append("\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height))")
}
print("\(out.count): \(out.joined(separator: " ")) | wins \(wins.sorted().joined(separator: " "))")
