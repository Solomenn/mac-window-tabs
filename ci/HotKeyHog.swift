// 测试用：把 ⌘W 注册成自己的全局快捷键（模拟把 ⌘W 当快捷键占住的程序）
// 每收到一次 ⌘W，就往 /tmp/hog.log 里写一行 "hog got cmd-W"
import Cocoa
import Carbon.HIToolbox

@main
enum Main {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            if let h = FileHandle(forWritingAtPath: "/tmp/hog.log") ?? {
                FileManager.default.createFile(atPath: "/tmp/hog.log", contents: nil)
                return FileHandle(forWritingAtPath: "/tmp/hog.log")
            }() {
                h.seekToEndOfFile()
                h.write("hog got cmd-W\n".data(using: .utf8)!)
                h.closeFile()
            }
            return noErr
        }, 1, &spec, nil, nil)
        var ref: EventHotKeyRef?
        let r = RegisterEventHotKey(UInt32(kVK_ANSI_W), UInt32(cmdKey), EventHotKeyID(signature: OSType(0x484F_4721), id: 1),
                                    GetApplicationEventTarget(), 0, &ref)
        print("hog registered cmd-W: \(r == noErr)")
        app.run()
    }
}
