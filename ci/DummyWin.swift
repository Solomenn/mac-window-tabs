// 测试用：打开一个带大字标题的彩色窗口
// 用法：DummyWin 标题 x y 宽 高 颜色 [fixed、shrink、reopen、second、hideandwait、bounce 或 accessory]（x、y 是窗口左下角，以主屏幕左下角为原点；颜色是 red / blue / green）
import Cocoa

@main
@MainActor
enum Main {
    static var window: NSWindow?
    static var window2: NSWindow?
    static var reopenWindow: NSWindow?
    static let delegate = Reopen()

    static func main() {
        let a = CommandLine.arguments
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        // 第 7 个参数写 accessory 时，程序不在程序坞里显示图标（模拟 xhsocr 这种菜单栏程序；macOS 不让这种程序隐藏）
        if a.count > 7, a[7] == "accessory" { app.setActivationPolicy(.accessory) }
        app.delegate = delegate
        let rect = NSRect(x: Double(a[2])!, y: Double(a[3])!, width: Double(a[4])!, height: Double(a[5])!)
        // 第 7 个参数写 fixed 时，窗口大小固定、不能缩放（模拟系统设置）
        var style: NSWindow.StyleMask = [.titled, .closable, .resizable, .miniaturizable]
        if a.count > 7, a[7] == "fixed" { style.remove(.resizable) }
        let w = Bouncy(contentRect: rect, styleMask: style,
                         backing: .buffered, defer: false)
        w.title = a[1]
        let colors: [String: NSColor] = ["red": .systemRed, "blue": .systemBlue, "green": .systemGreen]
        let content = NSView()
        content.wantsLayer = true
        content.layer?.backgroundColor = (colors[a[6]] ?? .gray).cgColor
        let label = NSTextField(labelWithString: a[1])
        label.font = .boldSystemFont(ofSize: 56)
        label.textColor = .white
        label.frame = NSRect(x: 30, y: 30, width: 500, height: 80)
        content.addSubview(label)
        w.contentView = content
        w.setFrame(w.frameRect(forContentRect: rect), display: true)
        w.makeKeyAndOrderFront(nil)
        window = w
        // 第 7 个参数写 reopen 时，3 秒后关掉这个窗口（程序继续在后台运行），6 秒后再开一个标题为"原标题2"的新窗口
        if a.count > 7, a[7] == "reopen" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { w.orderOut(nil) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                let w2 = NSWindow(contentRect: rect, styleMask: style, backing: .buffered, defer: false)
                w2.title = a[1] + "2"
                w2.contentView = NSView()
                w2.makeKeyAndOrderFront(nil)
                window2 = w2
            }
        }
        // 第 7 个参数写 hideandwait 时，2 秒后把窗口藏起来（不销毁，像微信点红色按钮）；之后程序被叫到前面时，把同一个窗口拿出来
        if a.count > 7, a[7] == "hideandwait" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { w.orderOut(nil) }
            reopenWindow = w
        }
        // 第 7 个参数写 second 时，3 秒后再开一个标题为"原标题2"的窗口，第一个窗口不关（相当于 ⌘N）
        if a.count > 7, a[7] == "second" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                let w2 = NSWindow(contentRect: rect.offsetBy(dx: 60, dy: -60), styleMask: style, backing: .buffered, defer: false)
                w2.title = a[1] + "2"
                w2.contentView = NSView()
                w2.makeKeyAndOrderFront(nil)
                window2 = w2
            }
        }
        // 第 7 个参数写 shrink 时，窗口打开 1 秒后自己改小（模拟小红书这类启动时自己调窗口大小的程序）
        // 写 shrinklate 时，8 秒后才自己改小（模拟小红书用着用着自己改窗口大小）
        if a.count > 7, a[7] == "shrink" || a[7] == "shrinklate" {
            DispatchQueue.main.asyncAfter(deadline: .now() + (a[7] == "shrink" ? 1 : 8)) {
                var f = w.frame
                f.size = NSSize(width: 320, height: 220)
                w.setFrame(f, display: true)
            }
        }
        // 第 7 个参数写 bounce 时，每 0.3 秒检查一次：窗口顶边不在屏幕顶边 → 把窗口摆回屏幕左上角，大小不变
        // （模拟 PlayCover 包的 iOS 程序"椅子上有猫"，不让别人挪它的窗口）
        if a.count > 7, a[7] == "bounce" {
            Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { _ in
                MainActor.assumeIsolated {
                    guard let s = NSScreen.screens.first else { return }
                    var f = w.frame
                    if abs(f.maxY - s.frame.maxY) < 1 && f.minX == 0 { return }
                    f.origin = NSPoint(x: 0, y: s.frame.maxY - f.height)
                    w.setFrame(f, display: true)
                }
            }
        }
        // 第 7 个参数写 busy 时，窗口打开 2 秒后主线程一直忙：每忙 1 秒才空 0.02 秒（模拟正在卡的程序）
        if a.count > 7, a[7] == "busy" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { _ in usleep(1_000_000) }
            }
        }
        app.activate(ignoringOtherApps: true)
        app.run()
    }
}

// 程序被叫到前面时（在程序坞里点它、或被 WindowTabs 叫出来），把藏起来的窗口拿出来
@MainActor
final class Reopen: NSObject, NSApplicationDelegate {
    func applicationDidBecomeActive(_ notification: Notification) {
        if CommandLine.arguments.count > 7, CommandLine.arguments[7] == "noreopen" { return }
        if let w = Main.reopenWindow, !w.isVisible { w.makeKeyAndOrderFront(nil) }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // 第 7 个参数写 noreopen：程序坞点它时什么也不做，最小化的窗口也不还原（模拟 Game Life 这类 Python 打包的程序）
        if CommandLine.arguments.count > 7, CommandLine.arguments[7] == "noreopen" { return false }
        if let w = Main.reopenWindow, !w.isVisible { w.makeKeyAndOrderFront(nil) }
        return true
    }
}

// bounce 模式下，系统不把窗口限制在菜单栏下面，窗口顶边能摆到屏幕顶边 y = 0（和"椅子上有猫"一样）
final class Bouncy: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        if CommandLine.arguments.count > 7, CommandLine.arguments[7] == "bounce" { return frameRect }
        return super.constrainFrameRect(frameRect, to: screen)
    }
}
