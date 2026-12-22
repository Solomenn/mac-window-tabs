// 测试用：新建一个桌面（打开调度中心 → 按右上角的"+" → 关掉调度中心），打印结果
// 用法：SpaceAdd；需要辅助功能权限（按"+"要通过辅助功能接口）
import Cocoa

// 在 e 下面一层层找描述（AXDescription）是 want 的元素，最多找 depth 层
func find(_ e: AXUIElement, _ want: String, _ depth: Int) -> AXUIElement? {
    var v: CFTypeRef?
    AXUIElementCopyAttributeValue(e, kAXDescriptionAttribute as CFString, &v)
    if let d = v as? String, d.lowercased() == want { return e }
    guard depth > 0 else { return nil }
    var kids: CFTypeRef?
    AXUIElementCopyAttributeValue(e, kAXChildrenAttribute as CFString, &kids)
    for k in (kids as? [AXUIElement]) ?? [] { if let f = find(k, want, depth - 1) { return f } }
    return nil
}

let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
p.arguments = ["-a", "Mission Control"]
try? p.run()
p.waitUntilExit()
sleep(2)
guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { print("no Dock"); exit(1) }
let app = AXUIElementCreateApplication(dock.processIdentifier)
if let b = find(app, "add desktop", 12) {
    print("add desktop pressed: \(AXUIElementPerformAction(b, kAXPressAction as CFString) == .success)")
} else {
    print("add desktop button not found")
}
sleep(1)
// 按 Esc 关掉调度中心
for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down)?.post(tap: .cghidEventTap); usleep(50_000) }
sleep(1)
