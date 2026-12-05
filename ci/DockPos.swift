// 测试用：打印程序坞里标题为某个名字的图标中心点（以主屏幕左上角为原点）
// 用法：DockPos Finder
import Cocoa

@main
enum Main {
    static func main() {
        let name = CommandLine.arguments[1]
        guard let dock = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == "com.apple.dock" }) else { return }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        func children(_ e: AXUIElement) -> [AXUIElement] {
            var v: CFTypeRef?
            AXUIElementCopyAttributeValue(e, kAXChildrenAttribute as CFString, &v)
            return (v as? [AXUIElement]) ?? []
        }
        func str(_ e: AXUIElement, _ a: String) -> String? {
            var v: CFTypeRef?
            AXUIElementCopyAttributeValue(e, a as CFString, &v)
            return v as? String
        }
        for list in children(app) {
            for item in children(list) where str(item, kAXTitleAttribute) == name {
                var pv: CFTypeRef?
                var sv: CFTypeRef?
                AXUIElementCopyAttributeValue(item, kAXPositionAttribute as CFString, &pv)
                AXUIElementCopyAttributeValue(item, kAXSizeAttribute as CFString, &sv)
                var p = CGPoint.zero
                var s = CGSize.zero
                if let pv { AXValueGetValue(pv as! AXValue, .cgPoint, &p) }
                if let sv { AXValueGetValue(sv as! AXValue, .cgSize, &s) }
                print(Int(p.x + s.width / 2), Int(p.y + s.height / 2))
                return
            }
        }
        print("0 0")
    }
}
