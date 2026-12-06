// 测试用：按标题找到窗口，替用户做一个动作
// 用法：WinCtl minimize 标题 / WinCtl restore 标题 / WinCtl zoom 标题（按窗口的绿色按钮旁的放大，等于双击标题栏）/ WinCtl frame 标题（打印位置和大小）
import Cocoa

@main
enum Main {
    static func main() {
        let a = CommandLine.arguments
        let cmd = a[1], title = a[2]
        func str(_ e: AXUIElement, _ k: String) -> String? {
            var v: CFTypeRef?
            AXUIElementCopyAttributeValue(e, k as CFString, &v)
            return v as? String
        }
        for app in NSWorkspace.shared.runningApplications {
            let el = AXUIElementCreateApplication(app.processIdentifier)
            var v: CFTypeRef?
            guard AXUIElementCopyAttributeValue(el, kAXWindowsAttribute as CFString, &v) == .success,
                  let list = v as? [AXUIElement] else { continue }
            for w in list where str(w, kAXTitleAttribute) == title {
                switch cmd {
                case "minimize":
                    AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
                case "restore":
                    AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
                case "zoom":
                    var b: CFTypeRef?
                    if AXUIElementCopyAttributeValue(w, kAXZoomButtonAttribute as CFString, &b) == .success, let b {
                        AXUIElementPerformAction(b as! AXUIElement, kAXPressAction as CFString)
                    }
                default:
                    var pv: CFTypeRef?
                    var sv: CFTypeRef?
                    AXUIElementCopyAttributeValue(w, kAXPositionAttribute as CFString, &pv)
                    AXUIElementCopyAttributeValue(w, kAXSizeAttribute as CFString, &sv)
                    var p = CGPoint.zero
                    var s = CGSize.zero
                    if let pv { AXValueGetValue(pv as! AXValue, .cgPoint, &p) }
                    if let sv { AXValueGetValue(sv as! AXValue, .cgSize, &s) }
                    print(Int(p.x), Int(p.y), Int(s.width), Int(s.height))
                }
                return
            }
        }
        print("not found")
    }
}
