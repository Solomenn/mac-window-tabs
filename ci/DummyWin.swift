// 测试用：打开一个带大字标题的彩色窗口
// 用法：DummyWin 标题 x y 宽 高 颜色 [fixed、shrink、reopen 或 second]（x、y 是窗口左下角，以主屏幕左下角为原点；颜色是 red / blue / green）
import Cocoa

@main
@MainActor
enum Main {
    static var window: NSWindow?
    static var window2: NSWindow?

    static func main() {
        let a = CommandLine.arguments
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let rect = NSRect(x: Double(a[2])!, y: Double(a[3])!, width: Double(a[4])!, height: Double(a[5])!)
        // 第 7 个参数写 fixed 时，窗口大小固定、不能缩放（模拟系统设置）
        var style: NSWindow.StyleMask = [.titled, .closable, .resizable, .miniaturizable]
        if a.count > 7, a[7] == "fixed" { style.remove(.resizable) }
        let w = NSWindow(contentRect: rect, styleMask: style,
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
        app.activate(ignoringOtherApps: true)
        app.run()
    }
}
