// 测试用：模拟鼠标
// 用法：Mouse down x y / Mouse move x y / Mouse up x y / Mouse click x y（x、y 以主屏幕左上角为原点）
import CoreGraphics
import Foundation

@main
enum Main {
    static func main() {
        let a = CommandLine.arguments
        let p = CGPoint(x: Double(a[2])!, y: Double(a[3])!)
        func post(_ type: CGEventType) {
            CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .left)?
                .post(tap: .cghidEventTap)
        }
        switch a[1] {
        case "down":
            post(.mouseMoved); usleep(150_000); post(.leftMouseDown)
        case "move":
            post(.leftMouseDragged)
        case "up":
            post(.leftMouseUp)
        case "click":
            post(.mouseMoved); usleep(150_000); post(.leftMouseDown); usleep(80_000); post(.leftMouseUp)
        default:
            break
        }
        usleep(60_000)
    }
}
