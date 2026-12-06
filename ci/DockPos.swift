// 测试用：打印程序坞里标题为某个名字的图标中心点（以主屏幕左上角为原点）
// 用法：DockPos Finder
import Cocoa

@main
enum Main {
    static func main() {
        let name = CommandLine.arguments[1]
        let wantLast = CommandLine.arguments.count > 2 && CommandLine.arguments[2] == "last"   // 同名图标有几个时取最后一个
        var found: (Int, Int)?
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
                if found != nil && !wantLast { break }
                var pv: CFTypeRef?
                var sv: CFTypeRef?
                AXUIElementCopyAttributeValue(item, kAXPositionAttribute as CFString, &pv)
                AXUIElementCopyAttributeValue(item, kAXSizeAttribute as CFString, &sv)
                var p = CGPoint.zero
                var s = CGSize.zero
                if let pv { AXValueGetValue(pv as! AXValue, .cgPoint, &p) }
                if let sv { AXValueGetValue(sv as! AXValue, .cgSize, &s) }
                found = (Int(p.x + s.width / 2), Int(p.y + s.height / 2))
                if !wantLast { break }
            }
        }
        if let f = found { print(f.0, f.1) } else { print("0 0") }
    }
}
