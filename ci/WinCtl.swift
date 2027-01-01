// 测试用：按标题找到窗口，替用户做一个动作
// 用法：WinCtl minimize 标题 / restore 标题 / minimized 标题（打印窗口是否最小化：true / false）/ hide 标题 / hidden 标题 / unhide 标题（隐藏窗口所在的程序、打印它是否隐藏、让它重新显示）/ fullscreen 标题 / unfullscreen 标题 / frame 标题（打印位置和大小）
//       setframe 标题 x y 宽 高（左上角为原点；模拟系统或程序自己挪窗口、改大小）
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
        // menuitem 标题：在 WindowTabs 弹出来的菜单里找到这一项，打印它的中心点 "x y"；没有菜单或找不到时打印 "none"
        // front：打印屏幕上最靠前的普通窗口的标题
        if cmd == "menuitem" || cmd == "front" {
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
            for w in list {
                let layer = w[kCGWindowLayer as String] as? Int ?? 0
                if cmd == "front" {
                    if layer == 0, w[kCGWindowOwnerName as String] as? String != "WindowTabs" { print(w[kCGWindowName as String] as? String ?? "?"); return }
                    continue
                }
                guard w[kCGWindowOwnerName as String] as? String == "WindowTabs", layer == 101,
                      let b = w[kCGWindowBounds as String] as? [String: Any], let r = CGRect(dictionaryRepresentation: b as CFDictionary) else { continue }
                var ys: [CGFloat] = []
                for y in stride(from: r.minY + 2, to: r.maxY, by: 3) {
                    var el: AXUIElement?
                    if AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(r.midX), Float(y), &el) == .success,
                       let el, str(el, kAXTitleAttribute) == title { ys.append(y) }
                }
                if let lo = ys.first, let hi = ys.last { print(Int(r.midX), Int((lo + hi) / 2)); return }
            }
            print("none")
            return
        }
        // drawn 标题：打印系统现在把这个窗口画在哪、多大（调度中心里是缩略图的位置和大小；frame 打印的是窗口真正的）
        if cmd == "drawn" {
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
            for w in list where w[kCGWindowName as String] as? String == title && w[kCGWindowOwnerName as String] as? String != "WindowTabs" {
                guard let b = w[kCGWindowBounds as String] as? [String: Any], let r = CGRect(dictionaryRepresentation: b as CFDictionary) else { continue }
                print(Int(r.minX), Int(r.minY), Int(r.width), Int(r.height)); return
            }
            print("none"); return
        }
        for app in NSWorkspace.shared.runningApplications {
            let el = AXUIElementCreateApplication(app.processIdentifier)
            var v: CFTypeRef?
            guard AXUIElementCopyAttributeValue(el, kAXWindowsAttribute as CFString, &v) == .success,
                  let list = v as? [AXUIElement] else { continue }
            // closeall 程序编号：按这个程序每个窗口的红色关闭按钮（例如 closeall com.apple.finder）
            if cmd == "closeall" {
                guard app.bundleIdentifier == title else { continue }
                for w in list {
                    var b: CFTypeRef?
                    if AXUIElementCopyAttributeValue(w, kAXCloseButtonAttribute as CFString, &b) == .success, let b { AXUIElementPerformAction(b as! AXUIElement, kAXPressAction as CFString) }
                }
                return
            }
            for w in list where str(w, kAXTitleAttribute) == title {
                switch cmd {
                case "minimize":
                    AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
                case "restore":
                    AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
                case "minimized":
                    var m: CFTypeRef?
                    AXUIElementCopyAttributeValue(w, kAXMinimizedAttribute as CFString, &m)
                    print((m as? Bool) ?? false)
                case "hide":     // 隐藏这个窗口所在的程序（相当于在程序里按 ⌘H）
                    app.hide()
                case "hidden":   // 打印这个窗口所在的程序是不是被隐藏了：true / false
                    print(app.isHidden)
                case "unhide":   // 让这个窗口所在的程序重新显示
                    app.unhide()
                case "raise":
                    AXUIElementSetAttributeValue(el, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
                    AXUIElementPerformAction(w, kAXRaiseAction as CFString)
                case "setframe":
                    var p = CGPoint(x: Double(a[3])!, y: Double(a[4])!)
                    var s = CGSize(width: Double(a[5])!, height: Double(a[6])!)
                    if let v = AXValueCreate(.cgSize, &s) { AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, v) }
                    if let v = AXValueCreate(.cgPoint, &p) { AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, v) }
                case "fullscreen":
                    AXUIElementSetAttributeValue(w, "AXFullScreen" as CFString, kCFBooleanTrue)
                case "unfullscreen":
                    AXUIElementSetAttributeValue(w, "AXFullScreen" as CFString, kCFBooleanFalse)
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
