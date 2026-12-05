// 测试用：打开一个带大字标题的彩色窗口
// 用法：DummyWin 标题 x y 宽 高 颜色 [fixed]（x、y 是窗口左下角，以主屏幕左下角为原点；颜色是 red / blue / green）
import Cocoa

@main
@MainActor
enum Main {
    static var window: NSWindow?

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
        app.activate(ignoringOtherApps: true)
        app.run()
    }
}
