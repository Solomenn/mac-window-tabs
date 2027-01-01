// WindowTabs for Mac
// 给屏幕上每个窗口的头顶挂一排标签；把一个窗口的标签拖到另一个窗口的标签上，
// 两个窗口就叠在同一个位置、共用一排标签；点哪个标签，哪个窗口就到最前面。
//
// 程序每 0.1 秒做一次 tick()，按时间顺序：
//   1. scan() 列出屏幕上所有普通窗口（位置、大小、前后顺序）
//   2. 已经关掉的窗口从它所在的组里删掉；新出现的窗口各自成为只有一个成员的组
//   3. 每个组的窗口都叠在同一个位置、一样大；最前面的那个是 active 窗口。
//      active 窗口被移动或缩放过时，其余窗口挪到同样的位置、变成同样大
//   4. 把这个组的标签栏放到 active 窗口头顶
// 另外每秒 60 次查一次最前面那个程序正在用的窗口：它被拖着移动或缩放时，标签栏和同组窗口马上跟上

import Cocoa
import ApplicationServices
import Carbon.HIToolbox

// 苹果没有公开、但各家窗口管理软件都在用的函数：从辅助功能接口拿到的窗口对象，换算成窗口编号
@_silgen_name("_AXUIElementGetWindow")
func _AXUIElementGetWindow(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

// MARK: - 日志：写到 ~/Library/Logs/WindowTabs.log

let logURL = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Logs/WindowTabs.log")

func log(_ text: String) {
    let line = "\(Date()) \(text)\n"
    if let handle = try? FileHandle(forWritingTo: logURL) {
        handle.seekToEndOfFile()
        handle.write(line.data(using: .utf8)!)
        try? handle.close()
    } else {
        try? line.write(to: logURL, atomically: true, encoding: .utf8)
    }
}

// MARK: - 坐标换算
// 系统给的窗口位置以主屏幕左上角为原点、y 向下；AppKit 画自己的窗口时以主屏幕左下角为原点、y 向上。

func primaryHeight() -> CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

func toAppKit(_ r: CGRect) -> NSRect {
    NSRect(x: r.minX, y: primaryHeight() - r.maxY, width: r.width, height: r.height)
}

func toTopLeft(_ p: NSPoint) -> CGPoint { CGPoint(x: p.x, y: primaryHeight() - p.y) }

// MARK: - 一个窗口

struct Win {
    let id: CGWindowID     // 窗口编号
    let pid: pid_t         // 窗口所属程序的进程号
    let frame: CGRect      // 位置和大小，左上角为原点
    let z: Int             // 前后顺序：0 是最靠前的窗口
}

// MARK: - 辅助功能接口：读窗口标题、移动窗口、把窗口提到最前

func axString(_ e: AXUIElement, _ attr: String) -> String? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(e, attr as CFString, &value) == .success else { return nil }
    return value as? String
}

func axSetFrame(_ e: AXUIElement, _ r: CGRect) {
    var origin = r.origin
    var size = r.size
    // 新的大小不比现在大（例如放大到贴着程序坞的窗口要往下挪 38、矮 38）→ 先改小再挪：
    //   先挪的话，窗口底边会先伸到程序坞下面，这时系统不让改高度，底边就一直压在程序坞下面
    if let now = axFrame(e), size.width <= now.width + 1, size.height <= now.height + 1 {
        if let v = AXValueCreate(.cgSize, &size) { AXUIElementSetAttributeValue(e, kAXSizeAttribute as CFString, v) }
        if let v = AXValueCreate(.cgPoint, &origin) { AXUIElementSetAttributeValue(e, kAXPositionAttribute as CFString, v) }
        return
    }
    if let v = AXValueCreate(.cgPoint, &origin) { AXUIElementSetAttributeValue(e, kAXPositionAttribute as CFString, v) }
    if let v = AXValueCreate(.cgSize, &size) { AXUIElementSetAttributeValue(e, kAXSizeAttribute as CFString, v) }
    // 先改大小可能把窗口推出屏幕边缘被系统挪回来，所以位置再设一次
    if let v = AXValueCreate(.cgPoint, &origin) { AXUIElementSetAttributeValue(e, kAXPositionAttribute as CFString, v) }
}

func axFrame(_ e: AXUIElement) -> CGRect? {
    var pv: CFTypeRef?
    var sv: CFTypeRef?
    guard AXUIElementCopyAttributeValue(e, kAXPositionAttribute as CFString, &pv) == .success,
          AXUIElementCopyAttributeValue(e, kAXSizeAttribute as CFString, &sv) == .success,
          let p = pv, let z = sv else { return nil }
    var origin = CGPoint.zero
    var size = CGSize.zero
    AXValueGetValue(p as! AXValue, .cgPoint, &origin)
    AXValueGetValue(z as! AXValue, .cgSize, &size)
    return CGRect(origin: origin, size: size)
}

func axSetOrigin(_ e: AXUIElement, _ p: CGPoint) {
    var origin = p
    if let v = AXValueCreate(.cgPoint, &origin) { AXUIElementSetAttributeValue(e, kAXPositionAttribute as CFString, v) }
}

// 按窗口自己的红色关闭按钮；程序有没保存的内容时，会照常弹出"是否保存"
func axClose(_ e: AXUIElement) {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(e, kAXCloseButtonAttribute as CFString, &value) == .success,
          let v = value, CFGetTypeID(v) == AXUIElementGetTypeID() else { return }
    AXUIElementPerformAction(v as! AXUIElement, kAXPressAction as CFString)
}

func axRaise(_ e: AXUIElement, pid: pid_t) {
    let app = AXUIElementCreateApplication(pid)
    // 先把这个窗口定为程序的主窗口、提到程序自己的窗口最前面，再把程序叫到最前面：程序到最前面时带出来的就是它
    AXUIElementSetAttributeValue(e, kAXMainAttribute as CFString, kCFBooleanTrue)
    AXUIElementPerformAction(e, kAXRaiseAction as CFString)
    AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    AXUIElementPerformAction(e, kAXRaiseAction as CFString)
}

@MainActor
final class AXCache {
    private var elements: [CGWindowID: AXUIElement] = [:]
    private var standard: [CGWindowID: Bool] = [:]
    private var missedAt: [CGWindowID: Date] = [:]

    // 切换桌面后调用：忘掉"找不到"的记录，下一次马上重找
    //   系统给程序列窗口时只列当前桌面上的窗口：四指滑到另一个桌面时，那个桌面的窗口已经出现在屏幕上，
    //   系统的窗口列表却要等切换完成才把它们列进来；这期间找不到的窗口如果按"2 秒内不再重找"处理，标签就要晚 2 秒才出来
    func forgetMisses() { missedAt.removeAll() }

    // 按窗口编号找到辅助功能接口里的窗口对象；找不到时 2 秒内不再重找（切换桌面时会提前清掉，见 forgetMisses）
    func element(_ w: Win) -> AXUIElement? {
        if let e = elements[w.id] { return e }
        if let t = missedAt[w.id], Date().timeIntervalSince(t) < 2 { return nil }
        let app = AXUIElementCreateApplication(w.pid)
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
           let list = value as? [AXUIElement] {
            for e in list {
                var id: CGWindowID = 0
                if _AXUIElementGetWindow(e, &id) == .success { elements[id] = e }
            }
        }
        if let e = elements[w.id] { return e }
        missedAt[w.id] = Date()
        return nil
    }

    // 只给普通窗口挂标签；菜单、弹出框、工具面板都不算
    func isStandard(_ w: Win) -> Bool {
        if let s = standard[w.id] { return s }
        guard let e = element(w) else { return false }
        var s = axString(e, kAXSubroleAttribute) == kAXStandardWindowSubrole
        // "打开""存储"对话框自称是普通窗口：看它的标识，或者它挡着程序里别的窗口不让点（模态）→ 是对话框，不挂标签
        if s {
            var m: CFTypeRef?
            AXUIElementCopyAttributeValue(e, kAXModalAttribute as CFString, &m)
            let ident = axString(e, "AXIdentifier") ?? ""
            if (m as? Bool) ?? false || ["open-panel", "save-panel"].contains(ident) {
                log("dialog, no tab: \(axString(e, kAXTitleAttribute) ?? "") \(ident)")
                s = false
            }
        }
        standard[w.id] = s
        return s
    }

    // 窗口能不能改大小：系统设置、计算器这类大小固定的窗口不能
    private var resizable: [CGWindowID: Bool] = [:]
    func isResizable(_ w: Win) -> Bool {
        if let r = resizable[w.id] { return r }
        guard let e = element(w) else { return true }
        var settable: DarwinBoolean = false
        let r = AXUIElementIsAttributeSettable(e, kAXSizeAttribute as CFString, &settable) == .success && settable.boolValue
        resizable[w.id] = r
        return r
    }

    // 回答很慢的程序（正在卡）：进程号 → 到什么时候之前不再反复问它
    //   不停地问的话，WindowTabs 自己也跟着卡住，点标签、拖标签都要等很久才有反应
    private var slowUntil: [pid_t: Date] = [:]
    func isSlow(_ pid: pid_t) -> Bool { slowUntil[pid].map { Date() < $0 } ?? false }

    // 问进程 pid 一次；等了超过 0.1 秒 → 2 秒内算它回答很慢
    func timed<T>(_ pid: pid_t, _ ask: () -> T) -> T {
        let t = Date()
        let r = ask()
        slowUntil[pid] = Date().timeIntervalSince(t) > 0.1 ? Date().addingTimeInterval(2) : nil
        return r
    }

    // 忘掉这个窗口的窗口对象，下次用时重新找（程序把窗口藏起来又拿出来以后，旧的窗口对象可能不能用了）；找不到就接着用旧的
    func refresh(_ w: Win) {
        let old = elements.removeValue(forKey: w.id)
        missedAt[w.id] = nil
        if element(w) == nil { elements[w.id] = old }
    }

    // 只留 ids 里的窗口的记录，其余的忘掉
    func keepOnly(_ ids: Set<CGWindowID>) {
        resizable = resizable.filter { ids.contains($0.key) }
        elements = elements.filter { ids.contains($0.key) }
        standard = standard.filter { ids.contains($0.key) }
    }
}

// MARK: - 标签栏

struct TabItem: Equatable {
    let id: CGWindowID
    let title: String
    let icon: NSImage?
    let active: Bool
    var fixed: CGFloat? = nil   // 固定成图标的标签想要多宽；普通标签是 nil
                                //   没改过名 → TabBarView.pinnedWidth，只显示图标
                                //   改过名 → 放得下图标和新名字那么宽
    var pinned: Bool { fixed != nil }
}

@MainActor
final class TabBarView: NSView {
    var items: [TabItem] = [] { didSet { leave(oldValue); changed(oldValue.map { $0.id }) } }
    var tabWidth: CGFloat = 160 { didSet { changed(nil) } }
    var onClick: ((CGWindowID) -> Void)?
    var onDrop: ((CGWindowID, NSPoint) -> Void)?
    var onDragMove: ((CGWindowID, NSPoint) -> Void)?
    var onClose: ((CGWindowID) -> Void)?
    var onHide: ((CGWindowID) -> Void)?         // 点了标签上的隐藏键"–"：传入这个标签的窗口
    var onMenu: ((CGWindowID) -> NSMenu?)?
    var onScroll: ((Int) -> Void)?              // 传入 +1：切到右边一个标签；-1：切到左边一个标签

    private var downID: CGWindowID?             // 按下的是哪个窗口的标签；没按着时是 nil
    private var released: (NSPoint, Int)?       // track() 发现左键已经松开：那一刻鼠标在哪、之后又查了几次；还按着时是 nil
    private var downOnClose = false             // 按下的位置在关闭按钮上
    private var downOnHide = false              // 按下的位置在隐藏键上
    private var downCmd = false                 // 按下时按着 ⌘
    var onRename: ((CGWindowID) -> Void)?       // 按住 ⌘ 点标签：给这个标签改名
    var onPress: (() -> Void)?                  // 鼠标左键按在标签栏上
    private var downPoint = NSPoint.zero
    private var downAt = Date.distantPast       // 什么时候按下的
    private static var lastButton: (at: Date, p: NSPoint) = (.distantPast, .zero)   // 上次点 × 或 – 是什么时候、在屏幕上哪里
    private var dragging = false
    private var ghost: NSPanel?
    private var hoverIndex: Int? { didSet { if hoverIndex != oldValue { nameTip(); if !dragging { if slide == nil { recolorOnly = true }; startSlide() } } } }   // 鼠标停在哪个标签上
    private var hoverClose = false              // 鼠标停在那个标签的关闭按钮上
    private var hoverHide = false               // 鼠标停在那个标签的隐藏键上
    private var scrollSum: CGFloat = 0
    private var lastScroll = Date.distantPast
    private var scrolledAt = Date.distantPast   // 上一次收到滚动是什么时候

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // 标签栏横跨刘海时，前 gapAfter 个标签排在刘海左边，其余的跳过刘海（宽 gapWidth）排在右边
    var gapAfter: Int? { didSet { changed(nil) } }
    var gapWidth: CGFloat = 0

    // MARK: 拖着标签换位置、标签滑动

    var onReorder: (([CGWindowID]) -> Void)?                  // 在这一排里换了位置：传入从左到右的新顺序
    var overOther: ((CGWindowID, NSPoint) -> Bool)?           // 拖到屏幕上的点 p 时，是不是正在别的组的标签上
    var rowMinX: CGFloat = 0, rowMaxX: CGFloat = 0            // 这个组的窗口左右两边在屏幕上的横坐标
    var notchMinX: CGFloat?                                   // 这一排标签在刘海那一条里时，刘海左边缘在屏幕上的横坐标；不在时是 nil

    private var inRow = false                                 // 正拖着的标签还留在这一排里（false：已经拉出去，变成跟着鼠标的半透明标签）
    private var slotNow = 0                                   // 留在这一排里时，现在松手会排在第几个
    private var shown: [CGWindowID: (x: CGFloat, w: CGFloat)] = [:]   // 每个标签现在画在哪、画多宽；滑动时一点点靠近该在的位置
    private var slide: Timer?
    private var slideAt = Date()
    private var ghostOffset = NSPoint.zero                    // 半透明标签刚出现时离鼠标该在的位置差多少，很快缩到 0

    // 别的组的标签正拖在这一排上：要插到第几个标签前面（等于标签个数时是最后）；没有时是 nil。那里空出一块地方，旁边的标签滑开
    //   空位和其他标签的宽度都按"拖来的标签已经放进来"算（见 Controller 里的 placeRow），所以松手时标签不用再挪
    private(set) var hole: Int?
    private(set) var holeFixed: CGFloat?         // 拖来的标签固定成图标时，它想要多宽；普通标签是 nil
    func openHole(_ k: Int?, fixed: CGFloat? = nil) -> Bool {
        if hole == k { return false }
        hole = k
        holeFixed = fixed
        recolorOnly = false
        startSlide()
        return true
    }

    // 鼠标在屏幕上的点 p 时，拖来的标签该插到第几个标签前面：在一个标签的左边四成 → 插到它前面，其余 → 插到它后面
    func holeIndex(atScreen p: NSPoint) -> Int {
        guard let x = local(p)?.x else { return items.count }
        let at = layout(items)
        return items.filter { t in at[t.id].map { $0.x + $0.w * 0.4 <= x } ?? false }.count
    }

    private func layout(_ list: [TabItem]) -> [CGWindowID: (x: CGFloat, w: CGFloat)] { place(list).tabs }

    // 按 list 的顺序从左排到右，每个标签该在哪、多宽
    //   有空位时，空位也占一格：例：3 个标签、空位在第 1 个标签后面 → 第 1 个标签、空位、第 2 个标签、第 3 个标签
    private func place(_ list: [TabItem]) -> (tabs: [CGWindowID: (x: CGFloat, w: CGFloat)], hole: (x: CGFloat, w: CGFloat)?) {
        var r: [CGWindowID: (x: CGFloat, w: CGFloat)] = [:]
        var free: (x: CGFloat, w: CGFloat)?
        var x: CGFloat = 0, n = 0
        func add(_ fixed: CGFloat?) -> (x: CGFloat, w: CGFloat) {
            if n == gapAfter { x += gapWidth }
            n += 1
            let w = TabBarView.width(fixed, tabWidth)
            defer { x += w }
            return (x, w)
        }
        for (i, t) in list.enumerated() {
            if i == hole { free = add(holeFixed) }
            r[t.id] = add(t.fixed)
        }
        if let k = hole, k >= list.count { free = add(holeFixed) }
        return (r, free)
    }

    // 现在看上去的顺序：没在拖 → 就是 items；拖着的标签留在这一排里 → 它在第 slotNow 个；已经拉出去 → 没有它，后面的标签补上空位
    //   只有一个标签时，拖的是整个窗口，它一直画在原处
    private func order() -> [TabItem] {
        guard dragging, items.count > 1, let id = downID, let t = items.first(where: { $0.id == id }) else { return items }
        var list = items.filter { $0.id != id }
        if inRow { list.insert(t, at: min(slotNow, list.count)) }
        return list
    }

    // 拖着的标签左边在 x 时，离哪个位置最近，就排在哪个位置
    private func nearestSlot(_ id: CGWindowID, _ x: CGFloat) -> Int {
        guard let t = items.first(where: { $0.id == id }) else { return 0 }
        let others = items.filter { $0.id != id }
        var best = (0, CGFloat.infinity)
        for k in 0...others.count {
            var list = others
            list.insert(t, at: k)
            let d = abs((layout(list)[id]?.x ?? 0) - x)
            if d < best.1 { best = (k, d) }
        }
        return best.0
    }

    // 鼠标在屏幕上的点 p 时，拖着的标签左边该在哪；拖过头时停在这一排的最边上
    private func dragX(_ id: CGWindowID, _ p: NSPoint) -> CGFloat {
        let w = TabBarView.width(items.first { $0.id == id }?.fixed, tabWidth)
        let end = layout(items).values.map { $0.x + $0.w }.max() ?? bounds.width
        return min(max(0, (local(p)?.x ?? 0) - grabX), max(0, end - w))
    }

    // 拖到屏幕上的点 p 时，标签算不算还留在这一排里：
    //   这一排只有它一个，或者正在别的组的标签上 → 不算
    //   现在留在这一排里 → 上下离开这一排超过 30 点，或者左右离开窗口超过 60 点，才算拉出去（手抖、拖过头都不会脱离组）
    //   现在已经拉出去了 → 回到离这一排 12 点以内，才重新插进来（两个距离不一样，标签不会在边上来回跳）
    private func staysInRow(_ id: CGWindowID, _ p: NSPoint, now: Bool) -> Bool {
        guard items.count > 1, let f = window?.frame, !(overOther?(id, p) ?? false) else { return false }
        let dy: CGFloat = now ? 30 : 12, dx: CGFloat = now ? 60 : 10
        let l = min(rowMinX, f.minX), r = max(rowMaxX, f.maxX)
        return p.y >= f.minY - dy && p.y <= f.maxY + dy && p.x >= l - dx && p.x <= r + dx
    }

    // 每个标签现在画成什么样，一点点靠近该有的样子（0 到 1）
    private struct Look {
        var alpha: CGFloat = 0     // 有多不透明：新出现的从 0 到 1
        var active: CGFloat = 0    // 1 是当前标签的颜色，0 是其他标签的颜色
        var hover: CGFloat = 0     // 1 是鼠标停在上面的颜色
        var sign: CGFloat = 0      // × 和 – 有多清楚
    }
    private var looks: [CGWindowID: Look] = [:]
    private var leaving: [(item: TabItem, x: CGFloat, w: CGFloat, look: Look)] = []   // 已经关掉、正在收拢的标签
    private var dropped: CGWindowID?       // 刚拖出去松手的标签：它从这一排消失时不播收拢的动画

    static var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }   // 系统设置里开了"减弱动态效果"

    private func wantLook(_ i: Int) -> Look {
        Look(alpha: 1, active: items[i].active ? 1 : 0, hover: hoverIndex == i ? 1 : 0, sign: showsClose(i) ? 1 : 0)
    }

    // 点了标签 id：点到的标签马上亮起大半，剩下的一点再慢慢变；不能等动画，窗口的程序正忙时动画会晚一点才动
    func lightUp(_ id: CGWindowID) {
        for t in items {
            guard var v = looks[t.id] else { continue }
            v.active = t.id == id ? max(0.75, v.active) : min(0.25, v.active)
            looks[t.id] = v
        }
        startSlide()
    }

    // 标签从这一排消失（窗口关了、最小化了、程序隐藏了）：从现在的宽度收拢到 0，同时淡出
    private func leave(_ old: [TabItem]) {
        if TabBarView.still || items.isEmpty { leaving = []; return }
        for t in old where !items.contains(where: { $0.id == t.id }) {
            if t.id == dropped { dropped = nil; continue }
            guard let v = shown[t.id], let k = looks[t.id], v.w > 1 else { continue }
            leaving.append((t, v.x, v.w, k))
        }
    }

    // 动画播着的时候，标签可能还画在这一排右边以外的地方：标签栏要有多宽才画得下
    var extent: CGFloat {
        if slide == nil { return 0 }
        return (shown.values.map { $0.x + $0.w } + leaving.map { $0.x + $0.w }).max() ?? 0
    }

    // 标签、宽度、刘海有变化后：
    //   正拖着、正在滑动，或者标签的顺序、个数变了 → 滑到新位置
    //   只是宽度变了（例如用户正在缩放窗口）→ 马上到新位置，紧跟着窗口
    //   新来的标签：这一排原来就有标签 → 从 0 宽展开；整排都是新的 → 直接在它的位置上，淡入
    //   拖进来的标签 → 出现在给它空出来的那块地方
    private func changed(_ oldIDs: [CGWindowID]?) {
        if hole != nil, let new = items.first(where: { shown[$0.id] == nil }) {
            if !TabBarView.still, let h = place(items.filter { $0.id != new.id }).hole { shown[new.id] = h }
            hole = nil
        }
        let want = layout(order())
        let fresh = oldIDs?.isEmpty ?? true
        for (id, t) in want where shown[id] == nil { shown[id] = fresh || TabBarView.still ? t : (t.x, 0) }
        shown = shown.filter { e in items.contains { $0.id == e.key } }
        looks = looks.filter { e in items.contains { $0.id == e.key } }
        if TabBarView.still {
            for i in items.indices { looks[items[i].id] = wantLook(i) }
        } else {
            for i in items.indices where looks[items[i].id] == nil { looks[items[i].id] = Look(active: items[i].active ? 1 : 0) }
        }
        let recolor = items.indices.contains { !near(looks[items[$0].id], wantLook($0)) }
        if dragging || slide != nil && !recolorOnly || oldIDs.map({ !$0.isEmpty && $0 != items.map { $0.id } }) ?? false {
            recolorOnly = false
            startSlide()
        } else {
            for (id, t) in want { shown[id] = t }
            if recolor { recolorOnly = true; startSlide() }
        }
        needsDisplay = true
    }

    private var recolorOnly = false   // 这次动画只变颜色：标签的位置和宽度紧跟着窗口，不慢慢滑
    private func near(_ a: Look?, _ b: Look) -> Bool {
        guard let a else { return false }
        return abs(a.alpha - b.alpha) < 0.01 && abs(a.active - b.active) < 0.01 && abs(a.hover - b.hover) < 0.01 && abs(a.sign - b.sign) < 0.01
    }

    // 一次换掉标签、宽度和刘海；标签的顺序、个数变了时，宽度也一起慢慢变
    func update(items new: [TabItem], tabWidth w: CGFloat, gapAfter g: Int?, gapWidth gw: CGFloat) {
        if new.map({ $0.id }) != items.map({ $0.id }), !items.isEmpty { recolorOnly = false; startSlide() }
        if gapWidth != gw { gapWidth = gw }
        if gapAfter != g { gapAfter = g }
        if tabWidth != w { tabWidth = w }
        if items != new { items = new }
    }

    private func startSlide() {
        if slide != nil { return }
        slideAt = Date()
        let t = Timer(timeInterval: 1.0 / 120, target: self, selector: #selector(slideStep), userInfo: nil, repeats: true)
        RunLoop.main.add(t, forMode: .common)
        slide = t
    }

    // 每个标签往该在的位置靠近一点：离得远走得快、离得近走得慢，约 0.2 秒到位；系统设置里开了"减弱动态效果"时直接到位
    //   用过去了多久来算走多远：WindowTabs 卡了一下时，标签不会变慢，只是少画几帧
    @objc private func slideStep() {
        let dt = min(0.1, Date().timeIntervalSince(slideAt))
        slideAt = Date()
        let k = TabBarView.still ? 1 : CGFloat(1 - exp(-dt * 20))
        var moving = false
        for (id, t) in layout(order()) {
            if dragging, inRow, id == downID { continue }   // 拖着的标签由 track() 跟着鼠标走
            guard var v = shown[id] else { shown[id] = t; continue }
            v.x += (t.x - v.x) * k
            v.w += (t.w - v.w) * k
            if abs(t.x - v.x) < 0.4, abs(t.w - v.w) < 0.4 { v = t } else { moving = true }
            shown[id] = v
        }
        // 颜色、× 和 –：约 0.15 秒变到位
        let c = TabBarView.still ? 1 : CGFloat(1 - exp(-dt * 24))
        for i in items.indices {
            let to = wantLook(i)
            guard var v = looks[items[i].id] else { looks[items[i].id] = to; continue }
            v.alpha += (to.alpha - v.alpha) * c
            v.active += (to.active - v.active) * c
            v.hover += (to.hover - v.hover) * c
            v.sign += (to.sign - v.sign) * c
            if near(v, to) { v = to } else { moving = true }
            looks[items[i].id] = v
        }
        for j in leaving.indices {
            leaving[j].w *= 1 - k
            leaving[j].look.alpha *= 1 - c
        }
        leaving.removeAll { $0.w < 1 || $0.look.alpha < 0.02 }
        if !leaving.isEmpty { moving = true }
        needsDisplay = true
        if !moving, !dragging {
            slide?.invalidate()
            slide = nil
            recolorOnly = false
        }
    }

    // 第 i 个标签现在画在哪
    private func shownRect(_ i: Int) -> NSRect {
        guard let v = shown[items[i].id] else { return tabRect(i) }
        return NSRect(x: v.x, y: 0, width: max(1, v.w - 2), height: bounds.height)
    }

    // 普通标签宽度不到 64 像素时只画图标，和固定成图标的标签一样：没有 ×，鼠标停上去显示名字，关它用右键菜单或中键
    //   这么窄时名字只露得出一两个字母，× 又会压到标签正中间
    //   例：9 个标签、每个 46 宽 → 以前点正中间想切换，却点到 × 把它关了
    static let iconOnlyBelow: CGFloat = 64
    // 固定着又改过名的标签本来就按名字的宽度排、没有 ×：被挤到不到 46 像素时才只画图标
    static let namedIconBelow: CGFloat = 46
    func iconOnly(_ i: Int) -> Bool { i < items.count && iconOnly(items[i]) }
    private func iconOnly(_ t: TabItem) -> Bool {
        TabBarView.width(t.fixed, tabWidth) < (t.pinned ? TabBarView.namedIconBelow : TabBarView.iconOnlyBelow)
    }

    // 固定成图标、没改过名的标签宽多少
    static let pinnedWidth: CGFloat = 36
    // 一个标签宽多少：fixed 是 nil（普通标签）→ tabWidth；固定成图标的 → fixed，但不比普通标签宽，最窄 pinnedWidth
    //   例：固定着、改名叫"工作"的标签想要 64 宽，普通标签宽 150 → 宽 64；标签太多、普通标签只剩 40 宽 → 它也宽 40，只显示图标
    static func width(_ fixed: CGFloat?, _ tabWidth: CGFloat) -> CGFloat { fixed.map { min($0, max(pinnedWidth, tabWidth)) } ?? tabWidth }
    func width(_ i: Int) -> CGFloat { i < items.count ? TabBarView.width(items[i].fixed, tabWidth) : tabWidth }

    // 前 i 个标签加起来多宽（不算刘海）
    //   例：tabWidth 150，第 1 个标签固定成图标 → base(0) = 0，base(1) = 36，base(2) = 186
    func base(_ i: Int) -> CGFloat { (0..<max(0, i)).reduce(0) { $0 + width($1) } }

    // 第 i 个标签左边缘离标签栏左端多远
    func tabX(_ i: Int) -> CGFloat {
        base(i) + ((gapAfter.map { i >= $0 } ?? false) ? gapWidth : 0)
    }

    func tabRect(_ i: Int) -> NSRect {
        NSRect(x: tabX(i), y: 0, width: width(i) - 2, height: bounds.height)
    }

    // 横坐标 x（离标签栏左端多远）落在第几个标签的位置上；落在刘海里时算刘海右边那个
    func slot(atX x: CGFloat) -> Int {
        var v = x
        if let k = gapAfter, x >= base(k) { v = max(base(k), x - gapWidth) }
        var i = 0
        while i < items.count - 1, v >= base(i + 1) { i += 1 }
        return i
    }

    // 关闭按钮"×"在标签右端；当前标签一直显示（标签宽度不到 120 像素时除外），其他标签在鼠标停在上面时显示
    func closeRect(_ i: Int) -> NSRect { closeRect(in: tabRect(i)) }
    private func closeRect(in r: NSRect) -> NSRect { NSRect(x: r.maxX - 22, y: r.midY - 8, width: 16, height: 16) }

    // 隐藏键"–"在关闭按钮左边，和关闭按钮同时显示
    // 标签宽度不到 120 像素（一组里标签多、每个标签被挤窄）时不显示隐藏键：
    //   例：4 个标签、每个 72 像素宽 → 隐藏键会盖住标签正中间，点标签想切换却把程序藏了 → 这时只显示 ×
    func hideRect(_ i: Int) -> NSRect { closeRect(i).offsetBy(dx: -18, dy: 0) }
    func showsHide(_ i: Int) -> Bool { showsClose(i) && tabWidth >= 120 }

    // 标签宽度不到 120 像素时，当前标签也要鼠标停上去才显示 ×：一直显示会盖住名字
    //   例：一组 7 个标签、每个 80 像素宽 → 当前标签显示名字；鼠标停上去，名字右边出现 ×
    // 固定成图标的标签不显示 × 和 –（太窄，按钮会盖住图标）；要关它用中键或右键菜单
    func showsClose(_ i: Int) -> Bool { i < items.count && !items[i].pinned && !iconOnly(i) && (items[i].active && tabWidth >= 120 || hoverIndex == i) }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for t in trackingAreas { removeTrackingArea(t) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseMoved(with event: NSEvent) { updateHover(convert(event.locationInWindow, from: nil)) }
    override func mouseEntered(with event: NSEvent) { updateHover(convert(event.locationInWindow, from: nil)) }
    override func mouseExited(with event: NSEvent) {
        hoverIndex = nil
        hoverClose = false
        hoverHide = false
        needsDisplay = true
    }

    private func updateHover(_ p: NSPoint) {
        let i = dragging ? nil : index(at: p)   // 拖着标签时，路过的标签不显示 × 和 –
        let onClose = i.map { closeRect($0).contains(p) } ?? false
        let onHide = i.map { showsHide($0) && hideRect($0).contains(p) } ?? false
        if i != hoverIndex || onClose != hoverClose || onHide != hoverHide {
            hoverIndex = i
            hoverClose = onClose
            hoverHide = onHide
            needsDisplay = true
        }
    }

    // 鼠标中键点标签：关闭这个标签的窗口
    override func otherMouseDown(with event: NSEvent) {
        guard event.buttonNumber == 2, let i = index(at: convert(event.locationInWindow, from: nil)) else { return }
        onClose?(items[i].id)
    }

    // 右键点标签：弹出菜单
    override func rightMouseDown(with event: NSEvent) {
        hideTip()
        guard let i = index(at: convert(event.locationInWindow, from: nil)), let menu = onMenu?(items[i].id) else { return }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    // 在标签栏上滚动滚轮：往下滚切到右边一个标签，往上滚切到左边一个标签；两次切换至少隔 0.15 秒
    override func scrollWheel(with event: NSEvent) {
        // 不算切换标签的滚动：手指离开后的惯性、刚点过标签 0.5 秒内（手指在鼠标或触控板上蹭了一下）
        if event.momentumPhase != [] || Date().timeIntervalSince(downAt) < 0.5 { scrollSum = 0; return }
        // 和上一次滚动隔了 0.3 秒以上：从头算，不把零零碎碎蹭到的几下加在一起
        if Date().timeIntervalSince(scrolledAt) > 0.3 { scrollSum = 0 }
        scrolledAt = Date()
        scrollSum += event.scrollingDeltaY
        let step: CGFloat = event.hasPreciseScrollingDeltas ? 20 : 1
        guard abs(scrollSum) >= step, Date().timeIntervalSince(lastScroll) > 0.15 else { return }
        onScroll?(scrollSum < 0 ? 1 : -1)
        scrollSum = 0
        lastScroll = Date()
    }

    // 系统换成深色或浅色时，标签跟着换颜色
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        // 系统是深色时用后一个灰度，浅色时用前一个（0 是黑，1 是白）
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        func gray(_ light: CGFloat, _ night: CGFloat) -> NSColor { NSColor(white: dark ? night : light, alpha: 1) }
        let text = gray(0, 0.95), sign = gray(0.25, 0.85), press = NSColor(white: dark ? 1 : 0, alpha: dark ? 0.2 : 0.14)
        func mix(_ a: CGFloat, _ b: CGFloat, _ k: CGFloat) -> CGFloat { a + (b - a) * k }
        // 画一个标签：r 是它现在的位置，k 是它现在的样子；over 是鼠标停在它的哪个键上（0 没有、1 是 ×、2 是 –）
        func tab(_ item: TabItem, _ r: NSRect, _ k: Look, iconOnly: Bool, hide: Bool, held: Bool, over: Int) {
            guard let cg = NSGraphicsContext.current?.cgContext else { return }
            cg.saveGState()
            defer { cg.restoreGState() }
            cg.setAlpha(k.alpha)
            if k.alpha < 1 { cg.beginTransparencyLayer(auxiliaryInfo: nil) }
            defer { if k.alpha < 1 { cg.endTransparencyLayer() } }
            if held {
                NSGraphicsContext.saveGraphicsState()
                let sh = NSShadow()
                sh.shadowColor = NSColor(white: 0, alpha: 0.45)
                sh.shadowBlurRadius = 7
                sh.set()
                gray(0.9, 0.36).setFill()
                NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6).fill()
                NSGraphicsContext.restoreGraphicsState()
            }
            let round = min(6, r.width / 2)
            let path = NSBezierPath(roundedRect: r, xRadius: round, yRadius: round)
            let a = k.active, h = k.hover * (1 - a)
            gray(mix(mix(0.80, 0.88, h), 0.97, a), mix(mix(0.17, 0.23, h), 0.32, a)).setFill()
            path.fill()
            NSRect(x: r.minX, y: r.minY, width: r.width, height: r.height / 2).fill()  // 下边两个角做成直角
            gray(0.55, 0.42).setStroke()
            path.lineWidth = 0.5
            path.stroke()
            cg.clip(to: r)   // 正在展开或收拢的窄标签：图标和名字不画到外面去

            if iconOnly {
                // 只在标签正中画图标；没有图标时画标题的第一个字
                if let icon = item.icon {
                    icon.draw(in: NSRect(x: r.midX - 8, y: r.midY - 8, width: 16, height: 16))
                } else {
                    let first = String(item.title.prefix(1)) as NSString
                    let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: text]
                    let size = first.size(withAttributes: attrs)
                    first.draw(at: NSPoint(x: r.midX - size.width / 2, y: r.midY - size.height / 2), withAttributes: attrs)
                }
                return
            }
            var textX = r.minX + 8
            if let icon = item.icon {
                icon.draw(in: NSRect(x: r.minX + 7, y: r.midY - 8, width: 16, height: 16))
                textX = r.minX + 28
            }
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingTail
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 12, weight: a > 0.5 ? .semibold : .regular),
                .foregroundColor: text,
                .paragraphStyle: style,
            ]
            // × 和 – 淡入时，名字右边跟着一点点让出位置
            let textRect = NSRect(x: textX, y: r.midY - 8, width: max(0, r.maxX - mix(8, hide ? 44 : 26, k.sign) - textX), height: 16)
            (item.title as NSString).draw(in: textRect, withAttributes: attrs)

            if k.sign < 0.02 { return }
            let ink = sign.withAlphaComponent(k.sign), c = closeRect(in: r)
            if over == 1 {
                press.setFill()
                NSBezierPath(roundedRect: c, xRadius: 4, yRadius: 4).fill()
            }
            let x = NSBezierPath()
            x.move(to: NSPoint(x: c.minX + 4.5, y: c.minY + 4.5))
            x.line(to: NSPoint(x: c.maxX - 4.5, y: c.maxY - 4.5))
            x.move(to: NSPoint(x: c.minX + 4.5, y: c.maxY - 4.5))
            x.line(to: NSPoint(x: c.maxX - 4.5, y: c.minY + 4.5))
            x.lineWidth = 1.4
            ink.setStroke()
            x.stroke()
            if hide {
                let b = c.offsetBy(dx: -18, dy: 0)
                if over == 2 {
                    press.setFill()
                    NSBezierPath(roundedRect: b, xRadius: 4, yRadius: 4).fill()
                }
                let bar = NSBezierPath()
                bar.move(to: NSPoint(x: b.minX + 4, y: b.midY))
                bar.line(to: NSPoint(x: b.maxX - 4, y: b.midY))
                bar.lineWidth = 1.4
                ink.setStroke()
                bar.stroke()
            }
        }
        // 正在收拢的标签先画，压在别的标签下面
        for t in leaving {
            tab(t.item, NSRect(x: t.x, y: 0, width: max(1, t.w - 2), height: bounds.height), t.look,
                iconOnly: iconOnly(t.item), hide: tabWidth >= 120, held: false, over: 0)
        }
        // 拖着的标签最后画，压在别的标签上面；它已经拉出去时不画
        let held = dragging && items.count > 1 ? items.firstIndex { $0.id == downID } : nil
        for i in items.indices.filter({ $0 != held && items[$0].id != flyingBack }) + (inRow ? held.map { [$0] } ?? [] : []) {
            tab(items[i], shownRect(i), looks[items[i].id] ?? wantLook(i), iconOnly: iconOnly(i), hide: tabWidth >= 120, held: i == held,
                over: hoverIndex == i ? (hoverClose ? 1 : hoverHide ? 2 : 0) : 0)
        }
    }

    private func index(at p: NSPoint) -> Int? {
        (0..<items.count).first { tabRect($0).insetBy(dx: -1, dy: 0).contains(NSPoint(x: p.x, y: min(p.y, bounds.height - 1))) }
    }

    // 按下标签后，每秒看 120 次鼠标：
    //   鼠标键还按着，且离按下的位置超过 4 像素 → 算拖动：
    //     还在这一排里 → 标签在这一排里跟着鼠标左右滑，别的标签滑开让出位置
    //     拉出这一排了 → 变成半透明标签跟着鼠标走，这一排剩下的标签补上它的空位
    //   鼠标键松开了 → 等系统发来的"松开"消息，它带着松手那一刻的位置；又查了 14 次还没来 → 用刚发现松开时鼠标的位置
    //     例：点完 × 马上把鼠标移走 → 不能用"现在鼠标在哪"来判断，要用松手那一刻的位置
    // 不只靠系统发来的"拖动""松开"消息，这些消息在有的 macOS 版本里发不到不在前台的程序
    private var tracker: Timer?

    override func mouseDown(with event: NSEvent) { press(atScreen: screenPoint(event), cmd: event.modifierFlags.contains(.command)) }

    // 鼠标消息 event 发生那一刻，鼠标在屏幕上的位置（AppKit，左下角为原点）
    private func screenPoint(_ event: NSEvent) -> NSPoint {
        event.window?.convertPoint(toScreen: event.locationInWindow) ?? NSEvent.mouseLocation
    }

    // 屏幕上的点 p 有没有落在某个标签上（刘海那一段空着，不算）
    func hasTab(atScreen p: NSPoint) -> Bool { local(p).flatMap { index(at: $0) } != nil }

    // 每个标签在屏幕上的位置（左上角为原点）
    func tabFrames() -> [CGRect] {
        guard let w = window else { return [] }
        return (0..<items.count).map { i in
            let r = w.convertToScreen(convert(tabRect(i).insetBy(dx: -1, dy: 0), to: nil))
            return CGRect(x: r.minX, y: primaryHeight() - r.maxY, width: r.width, height: r.height)
        }
    }

    // 现在是不是有一个标签正按着
    var isPressed: Bool { downID != nil }

    var hovering: Bool { hoverIndex != nil }   // 鼠标停在这排标签上

    // 鼠标在屏幕上的点 p：更新鼠标停在哪个标签、哪个按钮上；p 是 nil 表示鼠标不在这排标签上
    private var tip: NSPanel?          // 固定成图标的标签下面显示名字的小窗口；没显示时是 nil
    private var tipTimer: Timer?

    // 鼠标停在哪个标签上变了：先收起上一个名字；停在看不到全名的标签上 → 0.3 秒后还停着，就在标签下面显示全名
    // 第 i 个标签上看不看得到全名：只显示图标，或者名字放不下、末尾是省略号 → 看不到
    //   鼠标停在普通标签上时右端有 × 和 –，名字能用的地方要减掉它们
    private func nameHidden(_ i: Int) -> Bool {
        if iconOnly(i) { return true }
        let font = NSFont.systemFont(ofSize: 12, weight: items[i].active ? .semibold : .regular)
        let need = (items[i].title as NSString).size(withAttributes: [.font: font]).width
        let right: CGFloat = items[i].pinned ? 8 : tabWidth >= 120 ? 44 : 26
        return ceil(need) > tabRect(i).width - (items[i].icon == nil ? 8 : 28) - right
    }

    // 正在改名：输入框就盖在标签上，不再显示旧名字
    private var renaming: Bool { hotKeyController?.nameBox != nil }

    private func nameTip() {
        tipTimer?.invalidate()
        tipTimer = nil
        hideTip()
        guard let i = hoverIndex else { return }   // 看不看得到全名每次现看：鼠标停着没动时，名字也可能变长（例如刚改完名）
        let id = items[i].id
        let t = Timer(timeInterval: 0.3, repeats: true) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self else { t.invalidate(); return }
                // 鼠标已经不在这个标签上、标签正按着、标签栏收起来了、看得到全名了、正在改名 → 收起名字
                guard let j = self.items.firstIndex(where: { $0.id == id }), self.nameHidden(j), !self.renaming, self.hoverIndex == j, self.downID == nil,
                      let w = self.window as? TabBarPanel, w.shownHere,
                      let q = self.local(NSEvent.mouseLocation), self.tabRect(j).insetBy(dx: -1, dy: -1).contains(q) else {
                    self.hideTip()
                    return
                }
                if self.tip == nil { self.showTip(self.items[j].title, under: w.convertToScreen(self.convert(self.tabRect(j), to: nil))) }
            }
        }
        RunLoop.main.add(t, forMode: .default)   // 右键菜单打开着时不跑，不会在菜单上面弹出名字
        tipTimer = t
    }

    func hideTip() {
        TabBarView.fadeOut(tip)
        tip = nil
    }

    // 小窗口淡出后收起
    static func fadeOut(_ p: NSPanel?) {
        guard let p else { return }
        if still { p.orderOut(nil); return }
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = 0.14
            p.animator().alphaValue = 0
        }, completionHandler: { MainActor.assumeIsolated { p.orderOut(nil) } })
    }

    // 小窗口淡入到 alpha
    static func fadeIn(_ p: NSPanel, to alpha: CGFloat = 1) {
        if still { p.alphaValue = alpha; p.orderFront(nil); return }
        p.alphaValue = 0
        p.orderFront(nil)
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.12
            p.animator().alphaValue = alpha
        }
    }

    private func showTip(_ name: String, under r: NSRect) {
        let label = NSTextField(labelWithString: name)
        label.font = .systemFont(ofSize: 12)
        label.lineBreakMode = .byTruncatingTail
        label.sizeToFit()
        let w = min(600, ceil(label.frame.width)), h = ceil(label.frame.height)
        var f = NSRect(x: r.minX, y: r.minY - h - 12, width: w + 16, height: h + 8)
        if let s = window?.screen { f.origin.x = max(s.frame.minX, min(f.minX, s.frame.maxX - f.width)) }
        let panel = GhostPanel(contentRect: f, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = NSWindow.Level(rawValue: Controller.bandLevel.rawValue + 1)
        panel.ignoresMouseEvents = true
        let back = NSVisualEffectView(frame: NSRect(origin: .zero, size: f.size))
        back.material = .toolTip
        back.state = .active
        back.wantsLayer = true
        back.layer?.cornerRadius = 5
        label.frame = NSRect(x: 8, y: 4, width: w, height: h)
        back.addSubview(label)
        panel.contentView = back
        TabBarView.fadeIn(panel)
        tip = panel
    }

    func hover(atScreen p: NSPoint?) {
        if let q = p.flatMap({ local($0) }), bounds.contains(q) { updateHover(q) } else if hoverIndex != nil { updateHover(NSPoint(x: -100, y: -100)) }
    }

    // 屏幕坐标（AppKit，左下角为原点）换成这排标签里的坐标
    func local(_ screenPoint: NSPoint) -> NSPoint? {
        guard let w = window else { return nil }
        return convert(w.convertPoint(fromScreen: screenPoint), from: nil)
    }

    // 点击没有直接送到标签栏（例如在刘海那一条里被菜单栏截走）时，WindowTabs 自己盯着鼠标，从这里进来：
    //   左键按下 → 和直接按在标签上一样，之后的拖动、松开由 track() 每秒查 120 次鼠标完成
    //   右键 → 弹出右键菜单；中键 → 关闭这个标签
    //   左键松开 → 用松手那一刻的位置结束点击或拖动
    //   caught 为 true：这一下是 StripTap 拦下来的，系统和别的程序都没收到，所以"松开"也只会从 StripTap 来
    func externalLeftDown(atScreen p: NSPoint, cmd: Bool, caught: Bool = false) {
        press(atScreen: p, cmd: cmd)
        self.caught = caught
    }
    func externalLeftUp(atScreen p: NSPoint) { finish(at: p, exact: true) }

    func externalRightDown(atScreen p: NSPoint) {
        hideTip()
        guard let q = local(p), let i = index(at: q), let menu = onMenu?(items[i].id) else { return }
        // 不在主队列的任务里弹：菜单打开着时，那个任务一直不结束，主队列就一直堵着，
        //   输入框收不到输入的字（只有回车有用）。交给运行循环去弹，主队列就空出来了
        RunLoop.main.perform(inModes: [.common]) { [weak self] in
            MainActor.assumeIsolated { if let self { menu.popUp(positioning: nil, at: q, in: self) } }
        }
    }

    func externalMiddleDown(atScreen p: NSPoint) {
        guard let q = local(p), let i = index(at: q) else { return }
        onClose?(items[i].id)
    }

    // × 和 – 能按到的范围：左右和画出来的一样宽，上下是整个标签的高度
    private func pressRect(_ r: NSRect) -> NSRect { NSRect(x: r.minX - 1, y: 0, width: r.width + 2, height: bounds.height) }

    private var grabX: CGFloat = 0              // 按下的地方离这个标签的左边多远；拖动时半透明标签和鼠标一直保持这个距离

    private var grabY: CGFloat = 0              // 按下的地方离标签下边多远

    private var caught = false                  // 现在按着的这一下是 StripTap 拦下来的

    func press(atScreen p: NSPoint, cmd: Bool = false) {
        onPress?()
        hideTip()
        flyingBack = nil
        dropped = nil
        // 刚点过 × 或 –，又在同一个地方按下，间隔不到系统的双击时间？
        //   是 → 这是双击的第二下，不理会：第一个标签关掉后，下一个标签正好滑到鼠标底下，不能把它也关了
        //   否 → 照常
        if Date().timeIntervalSince(TabBarView.lastButton.at) < NSEvent.doubleClickInterval,
           hypot(p.x - TabBarView.lastButton.p.x, p.y - TabBarView.lastButton.p.y) < 8 {
            log("second click of a double click on a button, ignored")
            downID = nil
            return
        }
        guard let q = local(p) else { return }
        caught = false
        ghost?.orderOut(nil)
        ghost = nil
        let i = index(at: q)
        downID = i.map { items[$0].id }
        downCmd = cmd
        // 按着 ⌘ 时，点在 × 和 – 上也算点标签（改名），不会误关、误藏
        downOnClose = !cmd && (i.map { showsClose($0) && pressRect(closeRect($0)).contains(q) } ?? false)
        downOnHide = !cmd && !downOnClose && (i.map { showsHide($0) && pressRect(hideRect($0)).contains(q) } ?? false)
        downPoint = p
        downAt = Date()
        grabX = i.map { q.x - tabRect($0).minX } ?? 0
        grabY = q.y
        dragging = false
        inRow = false
        released = nil
        log("mouseDown index=\(i.map(String.init) ?? "nil") on=\(downOnClose ? "x" : downOnHide ? "minus" : "tab")")
        tracker?.invalidate()
        tracker = nil
        if downID == nil { return }
        let t = Timer(timeInterval: 1.0 / 120, target: self, selector: #selector(track), userInfo: nil, repeats: true)
        RunLoop.main.add(t, forMode: .common)
        tracker = t
    }

    override func mouseDragged(with event: NSEvent) { track() }

    override func mouseUp(with event: NSEvent) { finish(at: screenPoint(event), exact: true) }

    @objc private func track() {
        guard let id = downID else { return }
        // StripTap 拦下来的那一下，系统不知道左键按着，问系统会得到"没按"；所以一直算按着，等 StripTap 送来"松开"
        let held = caught || NSEvent.pressedMouseButtons & 1 != 0
        if !held {
            // 数次数、不数时间：WindowTabs 自己卡了一下时，"松开"的消息还在排队，两次检查之间它会先被处理
            let r = released ?? (NSEvent.mouseLocation, 0)
            released = (r.0, r.1 + 1)
            if r.1 >= 14 { finish(at: r.0, exact: false) }
            return
        }
        guard let item = items.first(where: { $0.id == id }) else { return }
        let now = NSEvent.mouseLocation
        if !dragging, !downOnClose, !downOnHide, hypot(now.x - downPoint.x, now.y - downPoint.y) > 4 {
            dragging = true
            inRow = items.count > 1
            slotNow = items.firstIndex { $0.id == id } ?? 0
            hoverIndex = nil
            startSlide()
        }
        guard dragging else { return }
        let stays = staysInRow(id, now, now: inRow)
        if stays {
            if !inRow {
                inRow = true
                ghost?.orderOut(nil)
                ghost = nil
                log("back in row")
            }
            let x = dragX(id, now)
            slotNow = nearestSlot(id, x)
            shown[id] = (x, shown[id]?.w ?? tabWidth)
            needsDisplay = true
        } else {
            let to = NSPoint(x: now.x - grabX, y: now.y - grabY)
            if ghost == nil {
                // 从它现在画着的地方出发，很快追上鼠标
                if inRow, let f = window?.frame, let v = shown[id] { ghostOffset = NSPoint(x: f.minX + v.x - to.x, y: f.minY - to.y) } else { ghostOffset = .zero }
                if inRow { log("pulled out of row") }
                inRow = false
                showGhost(item)
                ghostAt = Date()
            }
            let k = CGFloat(exp(-Date().timeIntervalSince(ghostAt) * 20))
            ghost?.setFrameOrigin(NSPoint(x: to.x + ghostOffset.x * k, y: to.y + ghostOffset.y * k))
        }
        onDragMove?(id, now)
    }
    private var ghostAt = Date.distantPast      // 半透明标签是什么时候出现的

    // 左键松开了，松手的位置是 p；exact 为 true 表示 p 是系统"松开"消息里带的、松手那一刻的位置
    //   按在 × 或 – 上 → 松手时还在这个按钮上才算；移出按钮再松开，什么也不做
    //   拖动过，或者 p 离按下的位置超过 4 像素（拖得很快，track() 一次都没赶上）→ 算"放下"：
    //     松手时标签还在这一排里 → 排到离得最近的位置，滑进去（交给 onReorder）；顺序没变、又只挪了不到 12 像素 → 是手抖，算点击
    //     已经拉出这一排 → 交给 onDrop
    //   否则 → 算"点击"（交给 onClick）
    private func finish(at p: NSPoint, exact: Bool) {
        tracker?.invalidate()
        tracker = nil
        TabBarView.fadeOut(ghost)
        ghost = nil
        guard let id = downID else { return }
        let onClose = downOnClose, onHideButton = downOnHide
        // 按下不到 0.35 秒就松开，并且只移了不到 14 像素？
        //   是 → 是点标签时手抖了一下，照样算点击：不换位置、不拆组
        //   否 → 移动过的算拖动
        let shaky = Date().timeIntervalSince(downAt) < 0.35 && hypot(p.x - downPoint.x, p.y - downPoint.y) < 14
        let dropped = !shaky && dragging || !shaky && exact && !onClose && !onHideButton && hypot(p.x - downPoint.x, p.y - downPoint.y) > 4
        // 趁 dragging、inRow 还没清掉，先算出松手时在不在这一排里、排在第几个
        var newOrder: [TabItem]?
        if dropped, staysInRow(id, p, now: dragging ? inRow : true), let t = items.first(where: { $0.id == id }) {
            var list = items.filter { $0.id != id }
            list.insert(t, at: min(nearestSlot(id, dragX(id, p)), list.count))
            newOrder = list
        }
        downID = nil
        dragging = false
        inRow = false
        released = nil
        startSlide()
        guard let i = items.firstIndex(where: { $0.id == id }) else { log("finish: tab is gone"); return }
        log("finish dragging=\(dropped) exact=\(exact)")
        if shaky { onDragMove?(id, NSPoint(x: -9999, y: -9999)) }   // 收起可能刚罩上的蓝色
        if onClose || onHideButton {
            let r = pressRect(onClose ? closeRect(i) : hideRect(i)).insetBy(dx: -4, dy: -4)
            guard let q = local(p), r.contains(q) else { log("released outside the button"); return }
            TabBarView.lastButton = (Date(), downPoint)
            if onClose { self.onClose?(id) } else { onHide?(id) }
        } else if let list = newOrder {
            onDragMove?(id, NSPoint(x: -9999, y: -9999))   // 收起可能还罩着的蓝色
            if list.map({ $0.id }) == items.map({ $0.id }), hypot(p.x - downPoint.x, p.y - downPoint.y) < 12 { clicked(id); return }
            items = list
            onReorder?(list.map { $0.id })
        } else if dropped {
            self.dropped = id
            onDrop?(id, p)
        } else {
            clicked(id)
        }
    }

    private var flyingBack: CGWindowID?   // 按 esc 后，哪个标签正飞回原位（飞到之前这一排里先不画它）；没有时是 nil

    // 正拖着标签时按了 esc：不拆、不合、不换顺序，标签回到原位；鼠标之后松开也什么都不做
    //   还留在这一排里 → 滑回原来的位置
    //   已经拉出这一排 → 半透明标签飞回原来的位置
    //   返回 true 表示真的取消了一次拖动；没在拖标签时返回 false
    func cancelDrag() -> Bool {
        guard dragging, let id = downID else { return false }
        log("drag cancelled by esc")
        tracker?.invalidate()
        tracker = nil
        onDragMove?(id, NSPoint(x: -9999, y: -9999))   // 收起可能还罩着的蓝色
        downID = nil
        dragging = false
        inRow = false
        released = nil
        if let g = ghost, let w = window, let i = items.firstIndex(where: { $0.id == id }),
           !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let home = w.convertToScreen(convert(tabRect(i), to: nil))
            if items.count > 1 { flyingBack = id }
            ghost = nil
            NSAnimationContext.runAnimationGroup({ c in
                c.duration = 0.2
                g.animator().setFrame(NSRect(origin: home.origin, size: g.frame.size), display: true)
            }, completionHandler: { [weak self] in
                MainActor.assumeIsolated {
                    g.orderOut(nil)
                    guard let self, self.flyingBack == id else { return }
                    self.flyingBack = nil
                    if let t = self.layout(self.order())[id] { self.shown[id] = t }
                    self.needsDisplay = true
                }
            })
        } else {
            ghost?.orderOut(nil)
            ghost = nil
        }
        startSlide()
        return true
    }

    // 点了标签：按着 ⌘ → 改名；没按 → 切到这个窗口
    private func clicked(_ id: CGWindowID) { downCmd ? onRename?(id) : onClick?(id) }

    // 改名用的输入框摆在哪（屏幕上的位置，左下角为原点）：盖在标签上，至少 160 像素宽
    //   标签比 160 窄 → 向右加宽；右边会碰到刘海 → 往左挪，刚好不碰到为止
    func nameRect(_ id: CGWindowID) -> NSRect? {
        guard let w = window, let i = items.firstIndex(where: { $0.id == id }) else { return nil }
        var r = w.convertToScreen(convert(tabRect(i), to: nil))
        r.size.width = max(160, r.width)
        if let n = notchMinX, r.minX < n { r.origin.x = min(r.minX, max(n, r.minX + tabRect(i).width) - r.width) }
        if let s = w.screen { r.origin.x = max(s.frame.minX, min(r.minX, s.frame.maxX - r.width)) }
        return r
    }

    // 拖动时跟着鼠标走的半透明标签
    private func showGhost(_ item: TabItem) {
        let w = TabBarView.width(item.fixed, tabWidth)
        let panel = GhostPanel(contentRect: NSRect(x: 0, y: 0, width: w, height: bounds.height),
                               styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = NSWindow.Level(rawValue: Controller.bandLevel.rawValue + 1)   // 比刘海那一条里的标签栏高一层，拖到那里时不会被挡住
        panel.ignoresMouseEvents = true
        panel.alphaValue = 0.85
        let view = TabBarView(frame: NSRect(x: 0, y: 0, width: w, height: bounds.height))
        view.tabWidth = tabWidth
        view.items = [TabItem(id: item.id, title: item.title, icon: item.icon, active: true, fixed: item.fixed)]
        panel.contentView = view
        TabBarView.fadeIn(panel, to: 0.85)
        ghost = panel
    }
}

@MainActor
final class TabBarPanel: NSPanel {
    let bar: TabBarView

    init() {
        bar = TabBarView(frame: .zero)
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .normal
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        acceptsMouseMovedEvents = true
        collectionBehavior = [.managed, .ignoresCycle, .fullScreenAuxiliary]
        contentView = bar
    }

    // 系统默认会把窗口挪出菜单栏和刘海那一条；标签栏要放进那一条，所以原样保留程序给的位置
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    // 标签栏收起时顺便收起它下面显示着的名字小窗：组被清掉后标签栏会释放，靠它自己的定时器就再也收不起来了
    override func orderOut(_ sender: Any?) {
        bar.hideTip()
        super.orderOut(sender)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    // 用户现在看得见这个标签栏吗：在当前桌面上，而且没有变成全透明
    //   别的桌面上的标签栏位置可能和这里的一样，点击、拖动都不能算到它头上
    var shownHere: Bool { isVisible && isOnActiveSpace && alphaValue > 0 }

    // on 为 true：标签栏变成全透明，鼠标点得到它下面的东西，但它还留在自己的桌面上；false：恢复
    func setClear(_ on: Bool) {
        let a: CGFloat = on ? 0 : 1
        if alphaValue == a { return }
        alphaValue = a
        ignoresMouseEvents = on
    }
}

// MARK: - 组：叠在同一个位置、共用一排标签的几个窗口

@MainActor
final class Group {
    var members: [CGWindowID]
    var active: CGWindowID?          // 组里最前面、标签显示为选中的那个窗口；新建的组里是唯一的成员
    var frame: CGRect?               // 组的位置和大小，左上角为原点；跟着 active 窗口的位置和大小走
    var seen: (CGWindowID, CGRect)?  // 上次看到 active 窗口时，它是哪个窗口、在什么位置、多大
    var settleUntil = Date.distantPast // 有窗口刚加入组：到这个时间之前，它自己改大小、挪位置都不带动组里其他窗口
    var quietUntil = Date.distantPast // 程序自己刚换过 active 窗口或挪过窗口；到这个时间之前，不根据窗口前后顺序和位置改组
    var barRect = CGRect.zero        // 标签栏的位置，左上角为原点
    var lastOrder: (CGWindowID, Int)?
    var placed: (NSRect, Date) = (.zero, .distantPast)   // 上次 tick() 看到的标签栏位置（WindowTabs 自己放的），和它变成这个位置的时间
    var alignedTo: CGRect?           // 上次把组里后面的窗口往哪个位置和大小摆；还没摆过时是 nil
    var unseenSince: Date?           // 标签栏在当前桌面上、组里的窗口却一个都看不到，这种情况从什么时候开始；没有这种情况时是 nil
    var frozen = false               // 组里有窗口被系统临时画到了别处（见 Controller 的 drawnAway），组先不动
    var elsewhereSince: Date?        // 窗口在当前桌面上、标签栏却在别的桌面上，这种情况从什么时候开始；没有这种情况时是 nil
    let panel: TabBarPanel

    init(_ members: [CGWindowID]) {
        self.members = members
        active = members.first
        panel = TabBarPanel()
    }
}

// MARK: - 菜单项：点了就执行 handler

@MainActor
final class ActionItem: NSMenuItem {
    var handler: () -> Void = {}
    @objc func run() { handler() }

    static func make(_ title: String, enabled: Bool = true, _ handler: @escaping () -> Void) -> ActionItem {
        let item = ActionItem(title: title, action: #selector(ActionItem.run), keyEquivalent: "")
        item.target = item
        item.handler = handler
        item.isEnabled = enabled
        return item
    }
}

// MARK: - 快捷键

// 快捷键要找的 Controller：applicationDidFinishLaunching 里 registerHotKeys() 时填上
@MainActor weak var hotKeyController: Controller?

// 注册快捷键（系统层面的，不管哪个程序在最前面都有效；按下后这组按键不再送给最前面的程序）：
//   ⌃⌥→ → 当前组切到右边一个标签（到最右再转回最左）
//   ⌃⌥← → 当前组切到左边一个标签（到最左再转回最右）
//   ⌃⌥1 到 ⌃⌥9 → 当前组切到第 1 到第 9 个标签；组里没有这么多标签时什么也不做
//   当前组 = 用户最后用过的窗口所在的组
//   例：组里是 Theta、Alpha、Beta，正在用 Alpha → 按 ⌃⌥→ → Beta 到最前面 → 按 ⌃⌥1 → Theta 到最前面
@MainActor func registerHotKeys(_ c: Controller) {
    hotKeyController = c
    var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
        var hk = EventHotKeyID()
        GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                          nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
        let n = Int(hk.id)
        DispatchQueue.main.async { MainActor.assumeIsolated { hotKeyController?.hotKey(n) } }
        return noErr
    }, 1, &spec, nil, nil)
    // 每个快捷键的编号：1 到 9 是 ⌃⌥1 到 ⌃⌥9，100 是 ⌃⌥→，101 是 ⌃⌥←
    let digits = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
    var keys: [(key: Int, id: Int)] = [(kVK_RightArrow, 100), (kVK_LeftArrow, 101)]
    for (i, k) in digits.enumerated() { keys.append((k, i + 1)) }
    for k in keys {
        var ref: EventHotKeyRef?
        let r = RegisterEventHotKey(UInt32(k.key), UInt32(controlKey | optionKey),
                                    EventHotKeyID(signature: OSType(0x5754_4142), id: UInt32(k.id)),
                                    GetApplicationEventTarget(), 0, &ref)
        if r != noErr { log("hot key \(k.id) not registered: \(r)") }
    }
}

// MARK: - ⌘W 隐藏程序

// 键盘监听：startCmdWTap() 建好后放在这里；系统把它关掉时，回调里要用它重新打开
nonisolated(unsafe) var cmdWTap: CFMachPort?
nonisolated(unsafe) var escTaken = false   // 刚按下的 esc 是不是用来取消拖标签了

// 在任何程序里按 ⌘W 或 ⌘⇧W？
//   是 → 这一下按键不交给程序，改成隐藏这个程序（和按 ⌘H 一样），窗口不会被关掉
//   否（别的键，或者同时按着 ⌥ 或 ⌃）→ 照常交给程序
//   例：微信在最前面 → 按 ⌘W → 微信被隐藏；Edge 在最前面 → 按 ⌘⇧W → 整个 Edge 被隐藏，标签页一个也没关
// 监听放在键盘刚把按键送进系统的地方（.cghidEventTap），在系统匹配全局快捷键之前：
//   放在后面（.cgSessionEventTap）时，别的程序注册成全局快捷键的 ⌘W 会先被系统交给那个程序，这里收不到
//   例：微信在最前面，手按 ⌘W → 放在后面时收不到、微信也不隐藏；放在前面时收得到，微信被隐藏
// 还没有辅助功能权限时先不建（没权限时建出来的监听收不到按键，之后打开权限也不会变好）：每 2 秒看一次，有权限了再建
// 已经建过的监听先拆掉再建（辅助功能权限被关掉又打开后，tick() 会调用这里重建）
@MainActor func startCmdWTap() {
    if let old = cmdWTap {
        CGEvent.tapEnable(tap: old, enable: false)
        CFMachPortInvalidate(old)
        cmdWTap = nil
    }
    guard AXIsProcessTrusted() else {
        log("cmd-W tap waits for accessibility permission")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { if cmdWTap == nil { startCmdWTap() } }
        return
    }
    let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
    cmdWTap = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
                                eventsOfInterest: mask, callback: { _, type, event, _ in
        // 系统嫌回调太慢、或者别的原因把监听关掉了：马上重新打开
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let t = cmdWTap { CGEvent.tapEnable(tap: t, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        let f = event.flags
        let key = event.getIntegerValueField(.keyboardEventKeycode)
        // 按的是 esc，并且正拖着标签？
        //   是 → 取消这次拖动，esc 不交给程序；按住不放时后面重复发来的 esc 也不交给程序
        //   否 → esc 照常交给程序
        if type == .keyDown, key == Int64(kVK_Escape) {
            if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
                escTaken = MainActor.assumeIsolated { hotKeyController?.groups.contains { $0.panel.bar.cancelDrag() } ?? false }
            }
            return escTaken ? nil : Unmanaged.passUnretained(event)
        }
        // ⌘Tab、⌘空格：用户自己在换程序
        if type == .keyDown, f.contains(.maskCommand), key == Int64(kVK_Tab) || key == Int64(kVK_Space) {
            DispatchQueue.main.async { MainActor.assumeIsolated { hotKeyController?.leftBehind = [:] } }
        }
        guard type == .keyDown, f.contains(.maskCommand), !f.contains(.maskAlternate), !f.contains(.maskControl)
        else { return Unmanaged.passUnretained(event) }
        // 按的是 ⌘⇧D？
        //   是 → 这一下按键不交给程序，改成藏起或放出当前组（见 toggleGroupHidden）
        //   否 → 往下看是不是 ⌘W
        if key == Int64(kVK_ANSI_D) && f.contains(.maskShift) {
            DispatchQueue.main.async { MainActor.assumeIsolated { hotKeyController?.toggleGroupHidden() } }
            return nil
        }
        guard key == Int64(kVK_ANSI_W) else { return Unmanaged.passUnretained(event) }
        // 这一下按键本来要送去的进程（按键事件自己带着）；取不到时是 0，hideApp 改用最前面的程序
        let pid = pid_t(event.getIntegerValueField(.eventTargetUnixProcessID))
        DispatchQueue.main.async { MainActor.assumeIsolated { hideApp(pid) } }
        return nil
    }, userInfo: nil)
    guard let t = cmdWTap else {
        log("cmd-W tap not created, retry in 2 s")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { startCmdWTap() }
        return
    }
    CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, t, 0), .commonModes)
    CGEvent.tapEnable(tap: t, enable: true)
    log("cmd-W tap started")
}

// 进程 pid 的程序的普通窗口：on 是 true → 全部最小化；false → 已经最小化的全部还原
@MainActor func setMinimized(_ pid: pid_t, _ on: Bool) {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &value) == .success,
          let list = value as? [AXUIElement] else { return }
    for e in list where axString(e, kAXSubroleAttribute) == kAXStandardWindowSubrole {
        var m: CFTypeRef?
        AXUIElementCopyAttributeValue(e, kAXMinimizedAttribute as CFString, &m)
        if ((m as? Bool) ?? false) != on {
            AXUIElementSetAttributeValue(e, kAXMinimizedAttribute as CFString, on ? kCFBooleanTrue : kCFBooleanFalse)
        }
    }
}

// 隐藏进程 pid 的程序（pid 是 0 或找不到时，隐藏最前面的程序）：
//   程序在程序坞里没有图标吗？（菜单栏程序，例如 xhsocr：macOS 不让这种程序隐藏，下面三步都没用）
//     是 → 把它的普通窗口全部最小化，标签照样从组里消失；窗口还原后标签回到原来的位置
//     否 → 按下面三步隐藏
//   1. 叫程序自己隐藏（NSRunningApplication 的 hide）
//   2. 0.15 秒后还没隐藏（微信就是这样）→ 用辅助功能把它标成隐藏（AXHidden）
//   3. 再过 0.15 秒还没隐藏 → 替用户给这个程序按一次 ⌘H
@MainActor func hideApp(_ pid: pid_t) {
    let found = pid > 0 ? NSRunningApplication(processIdentifier: pid) : nil
    guard let app = found ?? NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid() else { return }
    let target = app.processIdentifier
    if app.activationPolicy != .regular {
        log("hide \(app.localizedName ?? "") pid=\(target): no Dock icon, minimize its windows instead")
        setMinimized(target, true)
        return
    }
    log("cmd-W hide \(app.localizedName ?? "") pid=\(target)")
    app.hide()
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
        if app.isHidden { return }
        log("cmd-W hide() ignored, set AXHidden")
        AXUIElementSetAttributeValue(AXUIElementCreateApplication(target), kAXHiddenAttribute as CFString, kCFBooleanTrue)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            if app.isHidden { return }
            log("cmd-W AXHidden ignored, send cmd-H")
            for down in [true, false] {
                let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_H), keyDown: down)
                e?.flags = .maskCommand
                e?.postToPid(target)
            }
        }
    }
}

// MARK: - 拦下按在屏幕最顶上标签上的点击

// 标签栏在屏幕最顶上、菜单栏的地盘里时，点击会被菜单栏截走，或者落到标签下面的桌面上：
//   只是旁听这一下的话，下面的东西也会收到它。例：右键点标签 → 桌面的右键菜单也弹出来，把标签的右键菜单挤掉
// 所以在鼠标刚把点击送进系统的地方（.cghidEventTap）拦：
//   按下的地方在屏幕最顶上某个看得见的标签上？
//     是 → 这一下不再往下送，交给 WindowTabs 处理；之后的"松开"也拦下来，"拖动"改成普通的"鼠标移动"再送出去（鼠标箭头照常动）
//     否 → 原样送出去
//   WindowTabs 自己的菜单正打开着，或者别的程序有菜单展开着 → 一律原样送出去（这一下是用来选菜单项、收起菜单的）
// 在自己的线程里跑：WindowTabs 的主线程卡一下时，全系统的鼠标点击不会跟着卡
final class StripTap: @unchecked Sendable {
    private let lock = NSLock()
    private var tabs: [(window: Int, rects: [CGRect])] = []   // 屏幕最顶上每个标签栏的窗口编号、它的每个标签在哪（左上角为原点）；fastTick() 每秒更新 60 次
    private var menuOpen = false                              // WindowTabs 自己有菜单打开着
    private var edges: [CGRect] = []                          // 鼠标在这些地方时不让它碰到屏幕顶边：每块从屏幕顶边开始，鼠标停在它的下沿（左上角为原点）
    private var nameBox: CGRect?                              // 改名用的输入框在哪（左上角为原点）；没在改名时是 nil。点在它上面不拦
    private var port: CFMachPort?
    private var caught: Set<Int64> = []                       // 哪几个鼠标键按下时被拦下来了（0 左键、1 右键、2 中键），松开时也要拦
    private var asRight = false                               // 按住 ⌃ 点左键，当成右键
    // 拦下一次按下或松开后，在主线程上调用：什么键（0 左键、1 右键、2 中键）、按下还是松开、哪个标签栏的窗口编号（松开时是 nil）、位置（左上角为原点）、是不是按着 ⌘
    var handler: (@MainActor (Int64, Bool, Int?, CGPoint, Bool) -> Void)?

    func setTabs(_ t: [(window: Int, rects: [CGRect])]) { lock.lock(); tabs = t; lock.unlock() }
    func setMenuOpen(_ on: Bool) { lock.lock(); menuOpen = on; lock.unlock() }
    func setEdges(_ e: [CGRect]) { lock.lock(); edges = e; lock.unlock() }
    func setNameBox(_ r: CGRect?) { lock.lock(); nameBox = r; lock.unlock() }

    // 点 q（左上角为原点）上看得见的、最上面的标签栏的窗口编号；numbers 是标签正好在点 q 上的那几个标签栏
    //   从前到后看点 q 上的每个窗口：先碰到标签栏 → 就是它；先碰到别的程序的普通窗口（第 0 到 3 层）或展开的菜单（第 101 层）→ 标签被盖住了，返回 nil
    //   别的程序放在很高一层的面板（例如展开的"刘海"）压在标签上，按下去点到的是那块面板 → 标签被盖住了，返回 nil
    //     面板在点 q 上是透明的、点得穿的（例如收起的"刘海"、下雪的画面）→ 不算盖住
    static func topmost(at q: CGPoint, among numbers: [Int]) -> Int? {
        if numbers.isEmpty { return nil }
        let me = Int(getpid())
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        if let n = hitWindow(at: q), let d = list.first(where: { $0[kCGWindowNumber as String] as? Int == n }),
           d[kCGWindowOwnerPID as String] as? Int != me, let layer = d[kCGWindowLayer as String] as? Int, layer > 3, !(24...25).contains(layer) {
            return nil   // 第 24、25 层是菜单栏和菜单栏图标：标签在刘海那一条里时，点击会被它们截走，那种点击仍然算点标签
        }
        for d in list {
            if let n = d[kCGWindowNumber as String] as? Int, numbers.contains(n) { return n }
            guard let layer = d[kCGWindowLayer as String] as? Int, (0...3).contains(layer) || layer == 101,
                  d[kCGWindowOwnerPID as String] as? Int != me,
                  (d[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let b = d[kCGWindowBounds as String] as? [String: Any],
                  let r = CGRect(dictionaryRepresentation: b as CFDictionary) else { continue }
            if r.contains(q) { return nil }
        }
        return nil
    }

    // 在点 q（左上角为原点）按下鼠标，会点到哪个窗口（任何程序的）；透明的、点得穿的窗口系统会跳过去
    //   NSWindow 的这个方法标着只能在主线程上用，但它只是去问系统、不碰界面；这里在监听鼠标的线程上，所以直接按函数地址调用
    static func hitWindow(at q: CGPoint) -> Int? {
        let sel = NSSelectorFromString("windowNumberAtPoint:belowWindowWithWindowNumber:")
        guard let m = class_getClassMethod(NSWindow.self, sel) else { return nil }
        let f = unsafeBitCast(method_getImplementation(m), to: (@convention(c) (AnyClass, Selector, NSPoint, Int) -> Int).self)
        let n = f(NSWindow.self, sel, NSPoint(x: q.x, y: CGDisplayBounds(CGMainDisplayID()).height - q.y), 0)
        return n > 0 ? n : nil
    }

    // 别的程序有没有展开着的菜单
    private static func otherMenuOpen() -> Bool {
        let me = Int(getpid())
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.contains { $0[kCGWindowLayer as String] as? Int == 101 && $0[kCGWindowOwnerPID as String] as? Int != me }
    }

    // 有辅助功能权限后调用一次；权限关掉又打开后再调用一次（先拆掉旧的）
    func start() {
        if let old = port { CGEvent.tapEnable(tap: old, enable: false); CFMachPortInvalidate(old); port = nil }
        var mask: CGEventMask = 0
        for t: CGEventType in [.mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp] {
            mask |= CGEventMask(1) << CGEventMask(t.rawValue)
        }
        guard let p = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
                                        callback: { _, type, event, me in
            Unmanaged<StripTap>.fromOpaque(me!).takeUnretainedValue().handle(type, event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { log("strip tap not created"); return }
        port = p
        let source = CFMachPortCreateRunLoopSource(nil, p, 0)
        let t = Thread {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            CGEvent.tapEnable(tap: p, enable: true)
            CFRunLoopRun()
        }
        t.qualityOfService = .userInteractive
        t.start()
        log("strip tap started")
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        // 系统把监听关掉了：马上重新打开
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let p = port { CGEvent.tapEnable(tap: p, enable: true) }
            // 左键正按着标签：监听关掉的这一会儿可能漏掉"松开"，就当现在松开了
            if caught.contains(0), !asRight { send(0, false, nil, CGEvent(source: nil)?.location ?? event.location) }
            caught.removeAll()
            return pass
        }
        let q = event.location
        if type == .mouseMoved || type == .leftMouseDragged {
            // 鼠标正要碰到标签上方的屏幕顶边（或者正拖着标签，要碰到任何地方的顶边）？
            //   是 → 停在这一块的下沿：标签上方时停在标签上，正拖着标签时停在离顶边 4 像素的地方。系统看到鼠标碰到顶边，才会把自动隐藏的菜单栏拉下来
            //   否 → 不动。没有标签的地方（包括刘海）照常碰得到顶边，菜单栏照常拉下来
            //   例：标签在 y = 6 到 32，鼠标往上冲到 y = 0 → 停在 y = 9，正好在标签上，菜单栏不出来
            lock.lock()
            let edge = edges.first { q.x >= $0.minX && q.x < $0.maxX && q.y < $0.maxY && q.y > $0.minY - 40 }
            let numbers = tabs.map { $0.window }
            lock.unlock()
            // 标签被别的程序的面板盖住了（例如展开的"刘海"）→ 用户在用那块面板，不拦鼠标
            if let edge, edge.height <= 4 || StripTap.topmost(at: CGPoint(x: q.x, y: edge.maxY), among: numbers) != nil {
                let to = CGPoint(x: q.x, y: edge.maxY)
                event.location = to
                CGWarpMouseCursorPosition(to)
                CGAssociateMouseAndMouseCursorPosition(1)   // 不加这句，挪完鼠标后系统会有 0.25 秒不理会鼠标
            }
            if type == .leftMouseDragged, caught.contains(0) { event.type = .mouseMoved }
            return pass
        }
        let button = event.getIntegerValueField(.mouseEventButtonNumber)
        switch type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            caught.remove(button)
            guard button <= 2 else { return pass }
            lock.lock()
            let hit = menuOpen || nameBox?.contains(q) == true ? [] : tabs.filter { $0.rects.contains { $0.contains(q) } }.map { $0.window }
            lock.unlock()
            guard let w = StripTap.topmost(at: q, among: hit), !StripTap.otherMenuOpen() else { return pass }
            caught.insert(button)
            if button == 0 { asRight = event.flags.contains(.maskControl) }
            send(button == 0 && asRight ? 1 : button, true, w, q, cmd: event.flags.contains(.maskCommand))
            return nil
        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            guard caught.remove(button) != nil else { return pass }
            send(button == 0 && asRight ? 1 : button, false, nil, q)
            return nil
        default:
            return pass
        }
    }

    private func send(_ button: Int64, _ down: Bool, _ window: Int?, _ q: CGPoint, cmd: Bool = false) {
        DispatchQueue.main.async { MainActor.assumeIsolated { self.handler?(button, down, window, q, cmd) } }
    }
}

// MARK: - 主控制

@MainActor
final class Controller: NSObject {
    let ax: AXCache
    var groups: [Group] = []
    var wins: [CGWindowID: Win] = [:]
    var titles: [CGWindowID: (String, Date)] = [:]
    var lastSeen: [CGWindowID: Win] = [:]   // 每个窗口最后一次出现在屏幕上时的样子；程序被隐藏后靠它找回进程号
    var roomTries: [CGWindowID: Int] = [:]   // 每个窗口被往下挪过几次
    var frameLastTick: [CGWindowID: CGRect] = [:]    // 上次 tick() 时每个窗口的位置和大小
    var frameChangedAt: [CGWindowID: Date] = [:]     // 每个窗口上次被 tick() 看到位置或大小变了的时间；一直没变过的没有
    var roomSetAt: [CGWindowID: Date] = [:]  // 每个窗口最近一次被往下挪的时间
    var roomHeld: Set<CGWindowID> = []       // 被往下挪之后，tick() 看到过窗口真的停在了挪到的位置上
    var snapTries: [CGWindowID: Int] = [:]   // 每个窗口被往上挪到贴着刘海那一条下沿过几次
    // 用户给标签改的名字：只改这一个窗口的标签。退出 WindowTabs 后还在；窗口关了就忘掉
    var customNames: [CGWindowID: String] = {
        var r: [CGWindowID: String] = [:]
        for (id, n) in UserDefaults.standard.dictionary(forKey: "tabNames") as? [String: String] ?? [:] { if let k = UInt32(id) { r[k] = n } }
        return r
    }() {
        didSet {
            if customNames == oldValue { return }
            UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: customNames.map { (String($0.key), $0.value) }), forKey: "tabNames")
        }
    }
    var nameBox: NameBox?                         // 正在改名时的输入框
    var lastState = ""
    let myPid = getpid()
    let tabHeight: CGFloat = 26
    var timer: Timer?
    var fastTimer: Timer?
    weak var currentGroup: Group?           // 用户最后用过的窗口所在的组；fastTick() 每秒 60 次更新
    var seenPids: Set<pid_t> = []           // 出现过窗口的程序的进程号
    var shownLastTick: Set<CGWindowID> = []   // 上一次 tick() 时屏幕上看得到的窗口
    var awayFrom: [CGWindowID: (group: Group, index: Int)] = [:]   // 最小化（点黄色按钮）或程序被隐藏（⌘H、⌘W、⌘⇧D）、被拿出组的窗口：原来在哪一组、排第几个（从 0 数）
    // 有窗口被拿出去的组：拿出第一个窗口之前，组里标签的顺序（窗口编号从左到右）；这些窗口回来时按这个顺序排
    //   例：组里是 Theta、Alpha、Beta → 按 ⌘⇧D 三个都拿出去 → 记下 [Theta, Alpha, Beta] → 回来时还排成 Theta、Alpha、Beta
    var awayOrder: [ObjectIdentifier: [CGWindowID]] = [:]
    // 原来的组已经没了（窗口全被拿出去）：原来的组 → 第一个回来的窗口新建的组；后面回来的窗口都加进这个组
    //   程序不是同一刻重新显示的，可能隔了好几次 tick()，所以要一直记着，直到这一组拿出去的窗口全部回来
    var rebornGroup: [ObjectIdentifier: Group] = [:]
    var firstTick = true                    // 程序刚启动、第一次 tick() 时为 true；这时屏幕上已有的窗口都不算新程序
    var quitOnTabClose: Bool {              // 菜单栏里"点标签上的 × 时退出程序"的开关，默认打开
        get { UserDefaults.standard.object(forKey: "quitOnTabClose") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "quitOnTabClose") }
    }
    var autoJoin: Bool {                    // 菜单栏里"新打开的程序加入当前组"的开关，默认打开
        get { UserDefaults.standard.object(forKey: "autoJoin") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "autoJoin") }
    }
    let highlight: NSPanel
    var highlightAt: NSRect?   // 蓝色现在罩在哪（或正滑向哪）；没有罩着时是 nil

    override init() {
        ax = AXCache()
        highlight = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        highlight.isOpaque = false
        highlight.backgroundColor = .clear
        highlight.hasShadow = false
        highlight.level = .floating
        highlight.ignoresMouseEvents = true
        highlight.hidesOnDeactivate = false
        let v = NSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = NSColor.systemBlue.withAlphaComponent(0.18).cgColor
        v.layer?.borderColor = NSColor.systemBlue.cgColor
        v.layer?.borderWidth = 4
        v.layer?.cornerRadius = 10
        highlight.contentView = v
    }

    func start() {
        // 切换到另一个桌面（四指滑动、⌃← ⌃→、点调度中心）：
        //   马上忘掉"找不到窗口"的记录并检查一次，再在 0.15、0.3、0.6、1 秒后各检查一次（系统的窗口列表在切换动画结束后才更新）
        //   例：在桌面 1 四指滑到桌面 2 → 滑动结束 → 桌面 2 上那一组的标签马上出来，不用等 2 秒
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                log("desktop switched")
                self?.spaceSwitchedAt = Date()
                for delay in [0.0, 0.15, 0.3, 0.6, 1.0] {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                        self?.ax.forgetMisses()
                        self?.tick()
                    }
                }
            }
        }
        let t = Timer(timeInterval: 0.1, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(t, forMode: .common)
        timer = t
        let fast = Timer(timeInterval: 1.0 / 60, target: self, selector: #selector(fastTick), userInfo: nil, repeats: true)
        RunLoop.main.add(fast, forMode: .common)
        fastTimer = fast
    }

    func scan() -> [CGWindowID: Win] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return [:] }
        var out: [CGWindowID: Win] = [:]
        var z = 0
        ownBounds = [:]
        ownZ = [:]
        for d in list {
            if let pid = d[kCGWindowOwnerPID as String] as? Int, pid_t(pid) == myPid,
               let number = d[kCGWindowNumber as String] as? Int,
               let bounds = d[kCGWindowBounds as String] as? [String: Any],
               let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary) {
                ownBounds[number] = rect
                ownZ[number] = z
                continue
            }
            guard (d[kCGWindowLayer as String] as? Int) == 0,
                  let pid = d[kCGWindowOwnerPID as String] as? Int, pid_t(pid) != myPid,
                  let number = d[kCGWindowNumber as String] as? Int,
                  let bounds = d[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { continue }
            if let alpha = d[kCGWindowAlpha as String] as? Double, alpha <= 0 { continue }
            if rect.width < 100 || rect.height < 60 { continue }
            let w = Win(id: CGWindowID(number), pid: pid_t(pid), frame: rect, z: z)
            z += 1
            if ax.isStandard(w) { out[w.id] = w }
        }
        return out
    }

    var lastBandOrder: [ObjectIdentifier] = []   // 刘海那一条里各组标签栏上次排好的前后顺序（从后到前）
    var menuBarShownNow = false             // 这次 tick() 时，自动隐藏的菜单栏是不是正弹出来显示着
    var hiddenForMenu = false               // 用户把鼠标推到了屏幕最顶边，刘海那一条里的标签为菜单栏让路；菜单栏收回去后变回 false

    // 每秒 60 次：鼠标碰到屏幕最顶边（离顶边不到 3 像素）→ 标签为菜单栏让路；菜单栏收回去 → 不再让路
    func checkMenuGesture() {
        let y = toTopLeft(NSEvent.mouseLocation).y
        // 鼠标左键按着（多半正拖着标签往顶上放）时不让路：标签一让路就看不见要放到哪个标签上了
        if y <= 3, !hiddenForMenu, NSEvent.pressedMouseButtons & 1 == 0, !groups.contains(where: { $0.panel.bar.isPressed }), menuBarAutoHides() {
            hiddenForMenu = true
            log("tabs make way for menu bar")
            // 只让当前桌面上的让路，而且只变透明、不拿走：别的桌面上的标签栏一直留着，切过去时马上看得到
            for g in groups where g.panel.isOnActiveSpace && g.barRect.minY < visibleTop(of: g.barRect) - 1 { g.panel.setClear(true) }
        }
    }

    var spaceSwitchedAt = Date.distantPast   // 上次切换桌面的时间；没切换过是很久以前
    // 桌面正在滑动（四指滑动、⌃← ⌃→ 的动画还没播完）时，系统报给我们的窗口位置是滑到一半的位置，不是窗口真正的位置
    //   怎么知道正在滑：标签栏也跟着自己的桌面一起滑；系统报的标签栏位置比 WindowTabs 放的位置横着差了 3 像素以上，并且鼠标左键没按着
    //   正在滑 → 这一刻到 0.3 秒后：不收标签栏、不摆窗口、不跟着挪组、新窗口不加入组；滑完以后照常
    //   例：桌面 2 上 Edge 在 x = 0 → 四指滑回桌面 1 → 动画中系统报 Edge 在 x = -1083、标签栏在 x = -1077
    //       → WindowTabs 什么都不动 → 动画结束，Edge 回到 x = 0，标签栏一直在原位，跟着桌面一起出现
    var slidingUntil = Date.distantPast
    var ownBounds: [Int: CGRect] = [:]   // 这次 scan() 时系统报的 WindowTabs 自己的窗口（标签栏）位置，按窗口编号
    var ownZ: [Int: Int] = [:]           // 这次 scan() 时 WindowTabs 自己的每个窗口（标签栏）前面有几个普通窗口，按窗口编号
    var trustLost = false   // 运行中发现辅助功能权限没了（例如开关被关掉、权限被重置）；权限回来后变回 false
    // 辅助功能权限从有变成没有（传 false）、从没有变成有（传 true）时调用；菜单栏图标用它切换成警告样子、再切回来
    var onTrustChange: ((Bool) -> Void)?

    // 系统有没有把窗口临时画到别处（例如进了调度中心，窗口被缩小排开；窗口自己其实没动）：
    //   系统的窗口列表报的是画出来的位置和大小，辅助功能接口报的是窗口真正的位置和大小，两个对不上 → 是临时画到别处
    //   例：Edge 真正在 (47, 81)、大小 1317 x 812 → 进调度中心 → 窗口列表报 (311, 478)、372 x 241，辅助功能接口报的还是 1317 x 812
    //       → Edge 记进 drawnAway，它那一组先不动 → 退出调度中心，两个又对上了 → 从 drawnAway 去掉，照常
    var drawnAway: Set<CGWindowID> = []
    var agreed: [CGWindowID: CGRect] = [:]      // 每个窗口上次两个对得上时，窗口列表报的位置和大小
    var awaySince: [CGWindowID: Date] = [:]     // drawnAway 里的每个窗口，从什么时候开始对不上

    // 每次 tick() 拿到窗口列表后调用一次，更新 drawnAway。组里每个看得到的窗口：
    //   窗口列表报的和上次对得上时一样 → 没动，不用问它的程序
    //   它的程序正在卡、问不到 → 保持原来的结论
    //   相差不到 1 → 对得上
    //   对不上 → 记进 drawnAway；鼠标左键按着时只看大小（拖标题栏时窗口列表会比程序快一点，位置本来就会差一些）
    //     从来没对上过的窗口（有的程序两边一直报得不一样）→ 只有同时还有别的窗口对不上时才记
    //     对不上超过 5 秒，而别的窗口都对得上 → 是这个程序自己报得不一样，不是调度中心，去掉
    func checkDrawnAway() {
        let down = NSEvent.pressedMouseButtons & 1 != 0
        agreed = agreed.filter { wins[$0.key] != nil }
        drawnAway = drawnAway.filter { wins[$0] != nil }
        var off: [CGWindowID] = [], on = 0
        for id in groups.flatMap({ $0.members }) {
            guard let w = wins[id] else { continue }
            if agreed[id] == w.frame { drawnAway.remove(id); on += 1; continue }
            if ax.isSlow(w.pid) { continue }
            guard let e = ax.element(w), let real = ax.timed(w.pid, { axFrame(e) }) else { continue }
            let sizeOff = abs(real.width - w.frame.width) > 1 || abs(real.height - w.frame.height) > 1
            let placeOff = abs(real.minX - w.frame.minX) > 1 || abs(real.minY - w.frame.minY) > 1
            if sizeOff || placeOff && !down { off.append(id) } else if !placeOff {
                agreed[id] = w.frame
                drawnAway.remove(id)
                on += 1
            }
        }
        if !drawnAway.isEmpty || off.contains(where: { agreed[$0] != nil }) { drawnAway.formUnion(off) }
        awaySince = awaySince.filter { drawnAway.contains($0.key) }
        for id in drawnAway {
            let since = awaySince[id] ?? Date()
            awaySince[id] = since
            if on > 0, Date().timeIntervalSince(since) > 5 {
                log("\(title(id)) keeps reporting another frame than the window list, stop waiting for it")
                agreed[id] = nil
                drawnAway.remove(id)
            }
        }
    }

    // 窗口真正的位置和大小；问不到时用窗口列表报的
    func realFrame(_ w: Win) -> CGRect {
        if ax.isSlow(w.pid) { return w.frame }
        return ax.element(w).flatMap { e in ax.timed(w.pid) { axFrame(e) } } ?? w.frame
    }

    @objc func tick() {
        // 有没有辅助功能权限？
        //   没有 → 所有标签栏先收起来（读不到窗口，留着的标签栏不会再更新，哪个标签亮着也不对）；什么也不做
        //   刚从没有变成有 → 重建 ⌘W 的键盘监听（没权限时建的监听收不到按键）；照常往下做
        //   一直有 → 照常往下做
        //   例：重新安装后在「辅助功能」里关掉 WindowTabs 的开关 → 标签栏消失 → 打开开关 → 标签栏回来，⌘W 又能隐藏程序
        guard AXIsProcessTrusted() else {
            if !trustLost {
                trustLost = true
                log("accessibility permission lost, hide tab bars")
                for g in groups { g.panel.orderOut(nil) }
                stripTap.setTabs([])
                onTrustChange?(false)
            }
            return
        }
        if trustLost {
            trustLost = false
            log("accessibility permission back, restart cmd-W tap")
            startCmdWTap()
            stripTap.start()
            onTrustChange?(true)
        }
        // ⌘W 的键盘监听被系统关掉了（系统嫌回调太慢、或者别的原因），而且回调里没来得及重新打开？
        //   是 → 这里重新打开；否 → 不动
        if let t = cmdWTap, !CGEvent.tapIsEnabled(tap: t) {
            log("cmd-W tap was off, turn it on again")
            CGEvent.tapEnable(tap: t, enable: true)
        }
        let shown = menuBarAutoHides() && (menuBarOnScreen() ?? false)
        if shown != menuBarShownNow { log("menu bar shown=\(shown)") }
        menuBarShownNow = shown
        // 菜单栏收回去了，并且鼠标已经离开屏幕最顶边：标签回来
        if hiddenForMenu, !shown, toTopLeft(NSEvent.mouseLocation).y > 3 {
            hiddenForMenu = false
            for g in groups { g.panel.setClear(false) }
        }
        wins = scan()
        // 桌面正在滑动吗：鼠标左键没按着，并且有一个标签栏，系统报的位置比 WindowTabs 放的位置横着差了 3 像素以上、竖着没差，
        //   而且这个标签栏最近 0.25 秒没被 WindowTabs 挪过（刚挪过的，系统报的位置可能还没跟上）？
        //   是 → 记下"滑动中"，持续到 0.3 秒后；第一次发现时写一行日志
        //   否 → 不动
        //   例：桌面 1 往左滑出 300 像素时，桌面 1 的标签栏差 -300，桌面 2 的标签栏差 +1234（两个桌面差的不一样多）→ 滑动中
        for g in groups where g.panel.isVisible {
            if g.placed.0 != g.panel.frame { g.placed = (g.panel.frame, Date()) }
            guard NSEvent.pressedMouseButtons & 1 == 0, Date().timeIntervalSince(g.placed.1) > 0.25,
                  let r = ownBounds[g.panel.windowNumber] else { continue }
            let dx = r.minX - g.panel.frame.minX
            guard abs(dx) > 3, abs(r.minY - (primaryHeight() - g.panel.frame.maxY)) <= 3 else { continue }
            if Date() >= slidingUntil { log("desktop sliding, leave everything as it is: a tab bar is off by \(Int(dx))") }
            slidingUntil = Date().addingTimeInterval(0.3)
        }
        let sliding = Date() < slidingUntil
        for (id, w) in wins { lastSeen[id] = w }
        // 还存在的窗口：包括屏幕上看不到的（程序被隐藏、窗口最小化、在别的桌面上）
        let alive = allWindowIDs()
        lastSeen = lastSeen.filter { alive.contains($0.key) }
        // 还存在的窗口都记着，包括别的桌面上的：切回那个桌面时直接用记下的，不用重新问系统
        ax.keepOnly(alive)
        // 上次 tick() 看不到、这次又出现的窗口：重新找一次它的窗口对象；这时找不到就接着用记下的（例如桌面还在滑动，系统还没把它列出来）
        //   例：在微信里点红色按钮 → 窗口藏起来 → 点微信的标签 → 窗口又出现，原来记下的窗口对象已经不能用了，要换成新的
        for (id, w) in wins where !shownLastTick.contains(id) { ax.refresh(w) }
        // 哪些窗口的位置或大小和上次 tick() 不一样：记下变化的时间（layoutBar 等窗口停稳了才往下挪它）
        //   而且是用户正按着鼠标拖它 → 它被往下挪过几次从头算起：用户又把它拖到顶上，不是程序自己弹回去的
        for (id, w) in wins {
            if let old = frameLastTick[id], old != w.frame {
                frameChangedAt[id] = Date()
                if NSEvent.pressedMouseButtons & 1 != 0, lastMouseDownWindow == id {
                    roomTries[id] = 0
                    snapTries[id] = 0
                    roomSetAt[id] = nil
                    roomHeld.remove(id)
                }
            }
        }
        frameLastTick = wins.mapValues { $0.frame }
        frameChangedAt = frameChangedAt.filter { wins[$0.key] != nil }
        roomTries = roomTries.filter { wins[$0.key] != nil }
        roomSetAt = roomSetAt.filter { wins[$0.key] != nil }
        roomHeld = roomHeld.filter { wins[$0] != nil }
        aligned = aligned.filter { wins[$0.key] != nil }
        snapTries = snapTries.filter { wins[$0.key] != nil }
        customNames = customNames.filter { alive.contains($0.key) }
        fullScreen = fullScreen.filter { alive.contains($0.key) }
        updatePins(alive: alive)
        if let b = nameBox, !groups.contains(where: { $0.members.contains(b.id) }) { b.finish(save: false) }   // 正在改名的窗口关了

        // 组里的窗口上次 tick() 还看得到、这次看不到了，并且是被最小化了（点了黄色按钮），或者它的程序被隐藏了（⌘H、点程序坞图标隐藏）？
        //   是 → 从组里拿出来，标签从标签栏上消失；记下它原来在哪一组、排第几个
        //   否 → 不动（例如像微信那样点红色按钮只把窗口藏起来，标签留在原位）
        //   例：组里是 Edge、微信、VS Code，在微信里按 ⌘H → 标签栏只剩 Edge、VS Code
        for g in groups {
            for (i, m) in g.members.enumerated() where wins[m] == nil && alive.contains(m) {
                guard let w = lastSeen[m] else { continue }
                // 程序被隐藏：不要求上次还看得到（系统标记"已隐藏"可能比窗口消失晚一点，下一次 tick() 再拿出来）
                let hidden = NSRunningApplication(processIdentifier: w.pid)?.isHidden ?? false
                guard hidden || shownLastTick.contains(m) && isMinimized(w) else { continue }
                log("\(hidden ? "hidden" : "minimized") \(title(m)), tab leaves group")
                awayFrom[m] = (g, i)
                if awayOrder[ObjectIdentifier(g)] == nil { awayOrder[ObjectIdentifier(g)] = g.members }
            }
            g.members.removeAll { awayFrom[$0] != nil }
        }
        awayFrom = awayFrom.filter { alive.contains($0.key) }

        // 用户用标签上的 ×、中键或右键菜单关掉的窗口，现在屏幕上看不到了？
        //   是 → 标签从标签栏上消失。程序可能还在后台留着这个窗口，光看"窗口还存不存在"会以为它只是藏起来了
        //   否 → 不动（例如程序正在问"要不要保存"）；1 分钟后还在屏幕上，就当用户不关了
        //   例：微信在组里 → 右键微信的标签，选"关闭标签" → 微信的窗口没了、程序还在后台 → 微信的标签也消失
        for (id, at) in closing {
            if wins[id] == nil {
                log("closed \(title(id)), tab leaves group")
                for g in groups { g.members.removeAll { $0 == id } }
                // 程序可能还在后台留着这个窗口，当它已经没了：下次打开的主窗口才会接着固定
                pinnedWins[id] = nil
                pinSeen[id] = nil
                closing[id] = nil
            } else if Date().timeIntervalSince(at) > 60 { closing[id] = nil }
        }

        // 窗口真的销毁了才从组里删掉；其他看不到的窗口（在别的桌面或全屏里、像微信那样点红色按钮只藏起来）标签留在原位
        // "不挂标签的程序"名单里的程序：它们的窗口不挂标签，已经在组里的也拿出来
        let tabless = tablessWindows()
        for g in groups { g.members.removeAll { !alive.contains($0) || lastSeen[$0] == nil || tabless.contains($0) } }

        // 被拿出组的窗口又出现在屏幕上了（窗口恢复了，或者程序重新显示了）：
        //   原来的组还在、里面还有标签？
        //     是 → 放回原来的位置（排第几个不变），挪到组的位置、变成和组一样大，成为 active
        //     否 → 原来同一组、这次一起出现的窗口还是合成一组（例如一组里只有微信的两个窗口，⌘H 后再显示）；不自动加入别的组
        //   例：组里是 Edge、微信、VS Code，在微信里按 ⌘H → 标签栏只剩 Edge、VS Code → 在程序坞里点微信
        //       → 标签栏变回 Edge、微信、VS Code，微信的窗口在 Edge 的位置
        //   放回去时排第几个：按拿出去之前的顺序（awayOrder），排在原来就在它左边、现在已经在组里的标签后面
        for (id, from) in awayFrom.filter({ wins[$0.key] != nil }).sorted(by: { $0.value.index < $1.value.index }) {
            awayFrom[id] = nil
            if tabless.contains(id) { continue }
            let key = ObjectIdentifier(from.group)
            let order = awayOrder[key] ?? []
            // 窗口 w 在拿出去之前排第几个；不在记录里的排最后
            let rank: (CGWindowID) -> Int = { w in order.firstIndex(of: w) ?? Int.max }
            if groups.contains(where: { $0 === from.group }), !from.group.members.isEmpty {
                let at = from.group.members.filter { rank($0) < rank(id) }.count
                log("back \(title(id)), back to group at \(at)")
                rejoin(id, to: from.group, at: at)
            } else if let g = rebornGroup[key], groups.contains(where: { $0 === g }), !g.members.isEmpty {
                let at = g.members.filter { rank($0) < rank(id) }.count
                log("back \(title(id)), joins the others of its gone group at \(at)")
                rejoin(id, to: g, at: at)
            } else {
                log("back \(title(id)), its group is gone, stays alone")
                let g = makeGroup([id])
                groups.append(g)
                rebornGroup[key] = g
            }
        }
        // 一组拿出去的窗口全部回来（或者关掉）了：它的顺序记录和新建组的记录都不用再留
        let stillAway = Set(awayFrom.values.map { ObjectIdentifier($0.group) })
        awayOrder = awayOrder.filter { stillAway.contains($0.key) }
        rebornGroup = rebornGroup.filter { stillAway.contains($0.key) }
        for g in groups where g.members.isEmpty { g.panel.orderOut(nil) }
        groups.removeAll { $0.members.isEmpty }

        // 新出现的窗口：
        //   它的程序原本在屏幕上一个窗口都没有（刚启动，或者一直在后台运行、刚被点开），不是访达、系统设置这类系统程序，
        //   窗口能改大小，开关打开着，用户最后用的组至少有 2 个标签，
        //   并且那个组在当前桌面上看得到（至少有一个窗口在屏幕上），离上次切换桌面也超过 2 秒？
        //     是 → 加入那个组：挪到组的位置、变成一样大，成为 active
        //     否 → 单独成组
        //   例：Edge 和 VS Code 合成一组，正在用 VS Code → 打开微信 → 微信的窗口出现在 VS Code 的位置，标签排在 VS Code 右边
        //   例：桌面 1 上 Edge 和 VS Code 一组，桌面 2 上开着 Qoder → 四指滑到桌面 2 → WindowTabs 第一次看到 Qoder 的窗口
        //       → 这是切换桌面后才看到的，不算新打开的程序；Edge 那一组也不在这个桌面上 → Qoder 单独成组，不会被拉进桌面 1 的那一组
        // WindowTabs 刚启动：照上次退出前记下的分组恢复（窗口编号在程序没退出时不变）
        if firstTick { restoreGroups(alive: alive, tabless: tabless) }
        let known = Set(groups.flatMap { $0.members })
        for id in wins.keys.sorted() where !known.contains(id) && !tabless.contains(id) {
            guard let w = wins[id] else { continue }
            rescueIfHidden(w)
            let appHadWindows = wins.values.contains { $0.pid == w.pid && known.contains($0.id) }
            let newApp = !firstTick && !appHadWindows && allowedToAutoJoin(w.pid)
            let resizable = ax.isResizable(w)
            let g = currentGroup.flatMap { cg in groups.contains(where: { $0 === cg }) ? cg : nil }
            let groupHere = g?.members.contains { wins[$0] != nil } ?? false
            let justSwitched = Date().timeIntervalSince(spaceSwitchedAt) < 2
            if newApp, autoJoin, resizable, let g, g.members.count >= 2, groupHere, !justSwitched, !sliding {
                log("new app joins \(title(id)) -> \(g.active.map { title($0) } ?? "")")
                join(id, to: g)
            } else {
                if !firstTick {
                    log("new window \(title(id)) stays alone: appHadWindows=\(appHadWindows) allowed=\(allowedToAutoJoin(w.pid)) " +
                        "autoJoin=\(autoJoin) resizable=\(resizable) currentGroupTabs=\(g?.members.count ?? 0) " +
                        "currentGroupOnThisDesktop=\(groupHere) justSwitchedDesktop=\(justSwitched)")
                }
                groups.append(makeGroup([id]))
            }
        }
        seenPids.formUnion(wins.values.map { $0.pid })
        shownLastTick = Set(wins.keys)
        firstTick = false

        // 桌面正在滑动：组都不更新（窗口位置是滑到一半的，按它摆会收起标签栏、把窗口拉走）
        if !sliding {
            checkDrawnAway()
            for g in groups { update(g) }
            orderBandBars()
        }
        saveGroups()
        writeState()
    }

    func makeGroup(_ members: [CGWindowID]) -> Group {
        let g = Group(members)
        g.frame = members.first.flatMap { wins[$0] }.map { realFrame($0) }
        g.panel.bar.onClick = { [weak self] id in self?.focus(id) }
        g.panel.bar.onRename = { [weak self] id in self?.renameInPlace(id) }
        g.panel.bar.onPress = { [weak self] in self?.focusTurn += 1; self?.nameBox?.finish(save: true) }
        g.panel.bar.onDragMove = { [weak self] id, point in self?.hover(id, at: point) }
        g.panel.bar.onDrop = { [weak self] id, point in self?.drop(id, at: point) }
        g.panel.bar.overOther = { [weak self] id, point in self.map { $0.target(for: id, at: toTopLeft(point)) != nil } ?? false }
        g.panel.bar.onReorder = { [weak self, weak g] ids in
            guard let self, let g else { return }
            let rest = g.members.filter { !ids.contains($0) }   // 拖动时刚加进组、那排标签里还没有的窗口：排在最后
            let new = ids.filter { g.members.contains($0) } + rest
            if new != g.members { log("reorder \(new.map { self.title($0) })") }
            g.members = new
            self.tick()
        }
        g.panel.bar.onClose = { [weak self] id in self?.closeTab(id) }
        g.panel.bar.onHide = { [weak self] id in self?.hideTab(id) }
        g.panel.bar.onMenu = { [weak self] id in self?.menu(for: id) }
        g.panel.bar.onScroll = { [weak self, weak g] step in
            guard let self, let g, let a = g.active, let i = g.members.firstIndex(of: a), g.members.count > 1 else { return }
            self.focus(g.members[(i + step + g.members.count) % g.members.count])
        }
        return g
    }

    // 每次 tick() 对每个组按顺序做：
    //   1. active 窗口被关掉了，或者别的组员跑到了它前面（点了那个窗口、在程序坞里点了它的程序）？
    //      → 组里最前面的窗口成为 active
    //   2. 同一个 active 窗口和上次看到时比，位置或大小变了（用户移动、缩放、双击标题栏放大了它）？
    //      → 组的位置跟着改，其余组员挪到同样的位置、变成同样大
    //      换了 active 窗口（点了别的标签、有窗口刚加入）时不算：组的位置和大小不变
    //   3. 组里其他看得到的窗口不在组的位置（被双击放大过又退到后面、被程序自己挪过）？
    //      → 摆回组的位置、变成和组一样大
    //   4. 把标签栏放到 active 窗口头顶
    func update(_ g: Group) {
        let ms = g.members.compactMap { wins[$0] }
        // 组里的窗口一个都看不到（多半是在别的桌面上；被藏起来、最小化、关掉的窗口已经被拿出组了）：
        //   标签栏不动，留在它自己的桌面上；切回那个桌面时，它跟着桌面一起出现，不用重新摆
        //   但标签栏就在当前桌面上、窗口却看不到，连续 1 秒都这样，并且离上次切换桌面超过 2 秒？
        //     是 → 程序把窗口关掉了、只是没销毁，标签栏下面已经没有窗口：收起标签栏；窗口再出现时标签栏跟着回来
        //     否 → 不动
        //     正在调度中心里时不算：太小的缩略图 scan() 会跳过，看起来像窗口没了
        //     例：RoxyChrome 的窗口"金枝"单独一组 → 窗口关了、系统里还留着它 → 1 秒后那条空标签栏收起来
        guard let front = ms.min(by: { $0.z < $1.z }) else {
            guard drawnAway.isEmpty, g.panel.isVisible, g.panel.isOnActiveSpace, Date().timeIntervalSince(spaceSwitchedAt) > 2 else { g.unseenSince = nil; return }
            let since = g.unseenSince ?? Date()
            g.unseenSince = since
            if Date().timeIntervalSince(since) > 1 {
                log("no window under the tab bar of \(g.members.map { title($0) }), hide the bar")
                g.unseenSince = nil
                g.panel.orderOut(nil)
                g.lastOrder = nil
                g.barRect = .zero
            }
            return
        }
        g.unseenSince = nil
        // 窗口在当前桌面上，标签栏却还留在别的桌面上（窗口被挪到了这个桌面），并且不是刚切换完桌面？
        //   是 → 先把标签栏收起来，下面重新摆，它就出现在当前桌面上
        //   否 → 不动（刚切换完桌面的 1 秒内，系统可能还没把"当前桌面"换过来）
        //   要连续 1.5 秒都是这样才算：四指刚开始滑时，另一个桌面的窗口已经露出来了，它的标签栏本来就该在那个桌面上
        if g.panel.isVisible && !g.panel.isOnActiveSpace {
            if g.elsewhereSince == nil { g.elsewhereSince = Date() }
        } else { g.elsewhereSince = nil }
        if let t = g.elsewhereSince, Date().timeIntervalSince(t) > 1.5, Date().timeIntervalSince(spaceSwitchedAt) > 1 {
            g.elsewhereSince = nil
            log("tab bar of \(title(front.id)) is on another desktop, bring it here")
            // 只收起来再放出来，系统还是把它放回原来的桌面；要先告诉系统"放出来时挪到当前桌面"，挪完再改回去
            g.panel.orderOut(nil)
            g.panel.collectionBehavior.insert(.moveToActiveSpace)
            g.panel.orderFront(nil)
            let panel = g.panel
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { panel.collectionBehavior.remove(.moveToActiveSpace) }
            g.lastOrder = nil
        }
        let quiet = Date() < g.quietUntil

        let activeGone = g.active.map { wins[$0] == nil || !g.members.contains($0) } ?? true
        if activeGone || (!quiet && front.id != g.active) {
            if !activeGone { log("came to front \(title(front.id))") }
            g.active = front.id
        }
        guard let a = g.active.flatMap({ wins[$0] }) else { return }

        // 组里有看得到的窗口大半跑到了屏幕外面（例如触发角"显示桌面"，系统把所有窗口推到屏幕边上）？
        //   系统是一边播动画一边推的，active 窗口可能还没推出去、别的窗口已经出去了，所以组里每个窗口都要看
        //   是 → 组里的窗口一个都不挪、组的位置不变，标签栏先收起来；等系统把窗口挪回来，再照常摆
        //   否 → 照常往下做
        //   例：鼠标移到触发角 → 系统把 Chrome 推到屏幕左边外面、把同组的 Qoder 推到右边外面 → WindowTabs 不把 Qoder 拉回来
        //       → 鼠标离开触发角 → 系统把两个窗口都挪回原位 → 标签栏回来
        if let off = ms.first(where: { mostlyOffScreen($0.frame) }) {
            if g.panel.isVisible {
                log("\(title(off.id)) pushed off screen \(off.frame), leave group alone")
                g.panel.orderOut(nil)
            }
            g.lastOrder = nil
            g.barRect = .zero
            return
        }

        // 组里有窗口被系统临时画到了别处（例如进了调度中心）？
        //   是 → 组的位置和大小不变，窗口一个都不挪，标签栏留在原位；等窗口回来再照常
        //   否 → 照常往下做
        //   刚点了标签、刚有窗口加入组时不等：那时窗口正被 WindowTabs 自己挪过去，下面都按组的位置算，不看窗口列表报的
        let placing = g.members.count > 1 && (quiet || Date() < g.settleUntil)
        let away = placing ? nil : ms.first { drawnAway.contains($0.id) }
        if (away != nil) != g.frozen {
            g.frozen = away != nil
            if let w = away { log("\(title(w.id)) is drawn at \(w.frame) for now (Mission Control?), leave group at \(g.frame ?? .zero)") }
            else { log("windows of \(title(a.id)) are back, group at \(g.frame ?? .zero)") }
        }
        if away != nil { return }

        if !drawnAway.contains(a.id) { follow(g, a, a.frame, quiet: quiet) }
        if !quiet { alignMembers(g, active: a) }
        layoutBar(g, front: a)
    }

    // 位置和大小是 f 的窗口（左上角为原点），在所有屏幕上露出来的面积不到它自己面积的三成？
    //   例：700 宽的窗口被推到 x = -680，只露出 20 宽 → 是
    func mostlyOffScreen(_ f: CGRect) -> Bool {
        guard f.width > 0, f.height > 0, let top = NSScreen.screens.first?.frame.maxY else { return false }
        var shown: CGFloat = 0
        for sc in NSScreen.screens {
            // NSScreen 的坐标以左下角为原点，换成左上角为原点再和窗口比
            let r = CGRect(x: sc.frame.minX, y: top - sc.frame.maxY, width: sc.frame.width, height: sc.frame.height)
            let i = r.intersection(f)
            if !i.isNull { shown += i.width * i.height }
        }
        return shown < 0.3 * f.width * f.height
    }

    // 两个位置和大小相差都不到 1（系统窗口列表给整数，组的位置可能带 .5）
    func same(_ a: CGRect, _ b: CGRect, sizeToo: Bool) -> Bool {
        let p = abs(a.minX - b.minX) < 1 && abs(a.minY - b.minY) < 1
        return sizeToo ? p && abs(a.width - b.width) < 1 && abs(a.height - b.height) < 1 : p
    }

    var aligned: [CGWindowID: CGRect] = [:]   // 每个窗口上次被摆回组的位置之前，它在哪、多大

    // 组里除 active 以外、屏幕上看得到的每个窗口：
    //   和组的位置一样（能改大小的窗口还要一样大）？
    //     是 → 不动
    //     否，并且上次摆它之前它也是现在这个样子（程序不让挪，例如窗口最小也比组大）→ 不动，免得来回拉扯
    //     否 → 摆回组的位置、变成和组一样大（大小固定的窗口只挪位置）
    //   鼠标左键按着（用户正在拖窗口）、active 窗口全屏时都先不摆
    //   例：组在 (153, 41)，Chromium 窗口被双击放大到 (0, 33)，然后点了 Qoder 的标签，Chromium 退到后面
    //       → Chromium 被摆回 (153, 41)、变成和组一样大，不再从 Qoder 左边露出一截
    func alignMembers(_ g: Group, active a: Win) {
        guard g.members.count > 1, let gf = g.frame, NSEvent.pressedMouseButtons & 1 == 0 else { return }
        // active 窗口还在变（系统正播着铺满的动画）→ 等它停稳再摆后面的窗口：动画中间摆的位置都是半路上的
        if !isSettled(a.id) { return }
        // 组换了位置或大小 → 每个窗口都可以重新摆一次（"摆不动的窗口不反复摆"只对同一个位置算）
        if g.alignedTo != gf {
            g.alignedTo = gf
            for id in g.members { aligned[id] = nil }
        }
        var activeFull: Bool?   // active 窗口是不是全屏：有窗口要摆时才去问系统，平时不多花这一次查询
        for id in g.members where id != a.id {
            guard let w = wins[id] else { continue }
            if same(w.frame, gf, sizeToo: ax.isResizable(w)) { aligned[id] = nil; continue }
            if let last = aligned[id], same(last, w.frame, sizeToo: true) { continue }
            if activeFull == nil { activeFull = isFullScreen(a) }
            if activeFull == true { return }
            if isFullScreen(w) { continue }
            guard let e = ax.element(w) else { continue }
            log("align \(title(id)) \(w.frame) -> \(gf)")
            axSetFrame(e, gf)
            aligned[id] = w.frame
        }
    }

    // 组的位置改成 f，除了 except 这个窗口，其余组员都挪到 f、变成同样大
    // active 窗口 a 现在在 f：
    //   和上次看到的是同一个窗口，并且位置或大小变了？
    //     是，并且 a 能改大小 → 组的位置和大小都改成 f，其余组员挪过去、变成一样大
    //     是，但 a 大小固定（例如系统设置） → 只改组的位置；其余组员只挪位置，大小不变
    //     否（换了 active 窗口，或者没变） → 组不变
    //   例：组里是 Edge 和 VS Code，系统设置被拖进组 → 系统设置还是原来的大小，Edge 和 VS Code 也不变小
    var followLoggedAt = Date.distantPast   // 上次组跟着窗口改位置的时间
    func follow(_ g: Group, _ a: Win, _ f: CGRect, quiet: Bool) {
        if quiet { return }
        // active 窗口全屏了：组里其他窗口不跟着变成全屏那么大；退出全屏后窗口回到原来的位置和大小，组也不变
        if isFullScreen(a) { return }
        defer { g.seen = (a.id, f) }
        if g.frame == nil { g.frame = f }
        // 有窗口刚加入组的头 3 秒，用户正按着鼠标拖这个窗口（按下以后鼠标移动了超过 3 像素）？
        //   是 → 这 3 秒提前结束，从组的位置算起，组跟着走
        //   否 → 程序自己调整窗口（例如小红书启动时把窗口改小）不算用户缩放，组不变
        //   例：把计算器拖进组，1 秒后就拖它的标题栏往左 100 → 整组一起往左 100
        if Date() < g.settleUntil {
            let q = toTopLeft(NSEvent.mouseLocation)
            guard NSEvent.pressedMouseButtons & 1 != 0, lastMouseDownWindow == a.id, let d = lastMouseDownAt, hypot(q.x - d.x, q.y - d.y) > 3,
                  let gf = g.frame else { return }
            g.settleUntil = .distantPast
            g.seen = (a.id, CGRect(origin: gf.origin, size: f.size))
        }
        // 只有用户用鼠标改的才算：鼠标左键按着（拖边角、拖标题栏），或者刚松开不到 0.6 秒，或者刚双击过不到 1.5 秒（双击标题栏放大）
        // 程序自己改大小、挪位置（例如小红书切换页面时把窗口改小）时，组和组里其他窗口都不动
        // 双击标题栏放大时，放大动画可能在松开鼠标 0.6 秒后才走完，所以双击之后 1.5 秒内都算
        // 还要求鼠标是按在这个窗口上的（标题栏、边框、边角，往外多算 10 像素）：
        //   点的是别处（切到别的程序、点墙纸显示桌面、点程序坞），系统同时把这个窗口推开或挪动了 → 不算用户挪的，组不跟着走
        //   例：Qoder 那一组在屏幕中间 → 点了别的程序的窗口，系统把 Qoder 推到左边 → 组的位置不变，组里别的窗口不跟着跑到左边
        let byMouse = NSEvent.pressedMouseButtons & 1 != 0 || Date().timeIntervalSince(lastMouseActivity) < 0.6
            || Date().timeIntervalSince(lastDoubleClick) < 1.5
        if !byMouse { return }
        guard let s = g.seen, s.0 == a.id, s.1 != f, let old = g.frame else { return }
        if lastMouseDownWindow != a.id {
            log("\(title(a.id)) moved \(s.1) -> \(f), but the mouse went down on \(lastMouseDownWindow.map { title($0) } ?? "nothing"): group stays")
            return
        }
        var target = ax.isResizable(a) ? f : CGRect(origin: CGPoint(x: old.minX + f.minX - s.1.minX, y: old.minY + f.minY - s.1.minY), size: old.size)
        // 刚双击过（双击标题栏放大），并且放大后的窗口底边伸到了程序坞上沿下面？
        //   是 → 底边收回到程序坞上沿：active 窗口也改成这个大小。不然组里别的窗口会被系统挡在程序坞上沿，和 active 窗口高度对不上
        //   否 → 照常
        //   例：标签让出位置后窗口在 57..768，程序坞上沿在 715 → 改成 57..715，组里每个窗口都是 658 高
        if Date().timeIntervalSince(lastDoubleClick) < 1.5,
           let sc = NSScreen.screens.first(where: { $0.frame.contains(NSPoint(x: target.midX, y: primaryHeight() - target.midY)) }) {
            let bottom = primaryHeight() - sc.visibleFrame.minY
            if target.maxY > bottom + 1, bottom - target.minY > 100 {
                target.size.height = bottom - target.minY
                log("zoomed past the Dock, clamp \(title(a.id)) \(f) -> \(target)")
                if let e = ax.element(a) { axSetFrame(e, target) }
            }
        }
        if Date().timeIntervalSince(followLoggedAt) > 1 { log("group follows \(title(a.id)) \(old) -> \(target)") }   // 拖动时一秒几十次，只记每一串的第一次
        followLoggedAt = Date()
        g.frame = target
        for id in g.members where id != a.id {
            if let w = wins[id], w.frame != target, let e = ax.element(w) { axSetFrame(e, target) }
        }
    }

    // 每秒 60 次：屏幕最顶上的标签可能收不到"鼠标移动"的消息（被菜单栏截走），自己看鼠标停在哪个标签上，那个标签才会显示 × 和 –
    func hoverBand() {
        let p = NSEvent.mouseLocation
        let over = stripBar(at: p)
        let strip = groups.filter { inMenuBarStrip($0) }
        for g in strip { g.panel.bar.hover(atScreen: g === over ? p : nil) }
        // 其他标签栏：鼠标已经不在上面了，却没收到系统的"鼠标离开"（例如刚拖完标签）→ 收起 × 和 –
        for g in groups where g.panel.bar.hovering && !g.panel.frame.contains(p) && !strip.contains(where: { $0 === g }) { g.panel.bar.hover(atScreen: nil) }
        stripTap.setTabs(strip.map { ($0.panel.windowNumber, $0.panel.bar.tabFrames()) })
        stripTap.setEdges(edges(strip))
    }

    // 鼠标在哪些地方时不让它碰到屏幕顶边（见 StripTap 的 edges）：
    //   菜单栏没有设成自动隐藏，或者用户正在用菜单栏（标签已经让开）→ 没有
    //   正拖着标签 → 每个屏幕的整条顶边
    //   否则 → 屏幕最顶上每个标签正上方的那一段，一直到标签里面 3 像素：鼠标往上推到头，正好停在标签上，直接就能点
    //   顶边上面还接着另一个屏幕时不算顶边：鼠标要能过去
    func edges(_ strip: [Group]) -> [CGRect] {
        guard menuBarAutoHides(), !hiddenForMenu, !menuBarShownNow, !UserDefaults.standard.bool(forKey: "testNoEdge") else { return [] }
        let h = primaryHeight(), screens = NSScreen.screens
        func free(_ r: CGRect) -> Bool { !screens.contains { $0.frame.contains(NSPoint(x: r.midX, y: h - r.minY + 1)) } }
        var out: [CGRect] = []
        if groups.contains(where: { $0.panel.bar.isPressed }) {
            out = screens.map { CGRect(x: $0.frame.minX, y: h - $0.frame.maxY, width: $0.frame.width, height: 4) }
        } else {
            for g in strip {
                guard let sc = screens.first(where: { $0.frame.intersects(g.panel.frame) }) else { continue }
                let top = h - sc.frame.maxY
                out += g.panel.bar.tabFrames().map { CGRect(x: $0.minX, y: top, width: $0.width + 2, height: max(4, $0.minY + 3 - top)) }
            }
        }
        return out.filter(free)
    }

    // 每秒 60 次：最前面那个程序正在用的窗口，如果是某个组的 active 窗口，并且位置或大小变了，
    // 标签栏和同组窗口马上跟过去，不等 0.1 秒一次的 tick()
    @objc func fastTick() {
        guard AXIsProcessTrusted() else { return }
        checkMenuGesture()
        hoverBand()
        if Date() < slidingUntil { return }   // 桌面正在滑动：不跟着挪组
        guard let app = NSWorkspace.shared.frontmostApplication else { return }
        let pid = app.processIdentifier
        guardFront(pid)
        if ax.isSlow(pid) { return }   // 最前面的程序正在卡：先不问它
        var value: CFTypeRef?
        let answer = ax.timed(pid) { AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXFocusedWindowAttribute as CFString, &value) }
        guard answer == .success,
              let v = value, CFGetTypeID(v) == AXUIElementGetTypeID() else { return }
        let e = v as! AXUIElement
        var id: CGWindowID = 0
        guard _AXUIElementGetWindow(e, &id) == .success else { return }
        if let cg = groups.first(where: { $0.members.contains(id) }) { currentGroup = cg }
        guard let g = groups.first(where: { $0.active == id }), Date() >= g.quietUntil, g.seen?.0 == id,
              let f = axFrame(e), f != g.seen?.1, let w = wins[id] else { return }
        let moved = Win(id: id, pid: w.pid, frame: f, z: w.z)
        wins[id] = moved
        follow(g, moved, f, quiet: false)
        layoutBar(g, front: moved, fromFast: true)
    }

    // 旧版本把组里的窗口藏在屏幕右下角外面；第一次看到这样的窗口时，把它挪回屏幕左上部
    func rescueIfHidden(_ w: Win) {
        guard let s = NSScreen.screens.first else { return }
        let vf = s.visibleFrame
        let right = vf.maxX, bottom = primaryHeight() - vf.minY, top = primaryHeight() - vf.maxY
        guard w.frame.minX >= right - 150, w.frame.minY >= bottom - 150, let e = ax.element(w) else { return }
        let size = CGSize(width: min(w.frame.width, vf.width - 160), height: min(w.frame.height, vf.height - 160))
        let f = CGRect(origin: CGPoint(x: vf.minX + 80, y: top + 80), size: size)
        log("rescue \(title(w.id)) \(w.frame) -> \(f)")
        axSetFrame(e, f)
    }

    // 窗口停稳了吗：位置和大小 0.25 秒没变，而且不是用户刚拖完它（松手不到 0.4 秒）
    func isSettled(_ id: CGWindowID) -> Bool {
        if let t = frameChangedAt[id], Date().timeIntervalSince(t) < 0.25 { return false }
        return !(lastMouseDownWindow == id && Date().timeIntervalSince(lastMouseActivity) < 0.4)
    }

    // 标签栏总是放在当前窗口的正上方，不压窗口自己的内容：
    //   标签栏最高能放到哪：
    //     屏幕有刘海，并且菜单栏设成了自动隐藏 → 屏幕顶边；窗口顶边最高到刘海那一条的下沿
    //     否则 → 菜单栏下沿
    //   窗口上方放得下标签栏？
    //     放得下 → 标签栏放在窗口上方
    //     放不下，且这个窗口被挪过不到 3 次 → 把窗口往下挪到刚好放得下，高度减少同样多；下一次 tick() 再放标签栏
    //     放不下，且已经挪过 3 次（例如全屏窗口挪不动） → 不显示标签栏
    //     放不下，且挪下去 3 秒内程序自己又把窗口弹回顶上（例如"椅子上有猫"） → 不再挪，不显示标签栏
    //   标签栏碰到刘海时，碰到的标签和后面的标签跳到刘海右边接着排
    //   例：菜单栏显示着，Edge 顶边贴着菜单栏下沿（y = 25）→ Edge 被挪到 y = 51 → 标签栏在 y = 25 到 51
    //   例：刘海那一条高 38、菜单栏自动隐藏，Edge 顶边在 y = 0 → Edge 被挪到 y = 38 → 标签栏在 y = 12 到 38，在刘海那一条里
    func layoutBar(_ g: Group, front: Win, fromFast: Bool = false) {
        // 全屏的窗口不挂标签栏
        if isFullScreen(front) {
            if g.panel.isVisible { g.panel.orderOut(nil) }
            g.lastOrder = nil
            g.barRect = .zero
            return
        }
        var f = front.frame
        // 组里不止一个窗口，并且这个窗口刚加入组（3 秒内）或刚点了它的标签（0.6 秒内）？
        //   是 → 它正被挪到组的位置、变成组的大小，系统窗口列表里还是它原来的位置和大小
        //        → 按组的位置和大小来算（大小固定的窗口只用组的位置），下面挪窗口、改组的位置都从组的样子出发，组的大小不跟着新窗口变
        //   否 → 用窗口现在的位置和大小
        //   例：组是用户调好的 (153, 41, 1147, 816)，新打开的程序窗口贴着屏幕顶边、大小 (150, 0, 500, 332)
        //       → 新窗口变成 (153, 41, 1147, 816)，组不变
        if g.members.count > 1, let gf = g.frame, Date() < g.settleUntil || Date() < g.quietUntil {
            f = ax.isResizable(front) ? gf : CGRect(origin: gf.origin, size: f.size)
        }
        let band = notchBand(of: f)
        let barTop = band?.top ?? visibleTop(of: f)
        let lowestTop = max(barTop + tabHeight, band?.bottom ?? 0)   // 窗口顶边最高能到哪
        // 有刘海那一条时，窗口顶边比那一条的下沿低一点、又不到一个标签高（例如 y = 41，那一条下沿 32）？
        //   是 → 标签栏会一半在那一条里、一半挂在下面，压住别的窗口的标题栏，也和别的组的标签不在一条线上
        //        → 把窗口往上挪到顶边贴着那一条的下沿，底边不动（大小固定的窗口只挪位置）；每个窗口最多挪 3 次
        //   鼠标左键还按着（用户正拖着窗口）时先不挪，等松手
        //   例：系统设置顶边在 y = 32、标签在 y = 6；Qoder 顶边在 y = 41、标签在 y = 15，压住系统设置的标题栏
        //       → Qoder 挪到 y = 32，两组标签都在 y = 6
        //   窗口的位置或大小还在变（系统正播着动画）时也先不挪，停稳 0.25 秒再挪
        //   用户刚把它拖到这里、松手不到 0.4 秒时也先不挪：系统的动画要过一会儿才开始播
        let settled = isSettled(front.id)
        if let b = band, !fromFast, settled, f.minY > b.bottom + 1, f.minY - tabHeight < b.bottom - 1,
           NSEvent.pressedMouseButtons & 1 == 0, snapTries[front.id, default: 0] < 3, let e = ax.element(front) {
            snapTries[front.id, default: 0] += 1
            let resizable = ax.isResizable(front)
            let moved = resizable ? CGRect(x: f.minX, y: b.bottom, width: f.width, height: f.maxY - b.bottom)
                                  : CGRect(origin: CGPoint(x: f.minX, y: b.bottom), size: f.size)
            log("snap up \(title(front.id)) \(f) -> \(moved)")
            axSetFrame(e, moved)
            if let old = g.frame {
                g.frame = resizable ? moved : CGRect(origin: CGPoint(x: old.minX, y: b.bottom), size: old.size)
            }
            g.seen = (front.id, moved)
            f = moved
        } else if let b = band, abs(f.minY - b.bottom) <= 1 {
            snapTries[front.id] = 0
        }
        // 窗口被往下挪过以后，程序自己又把它弹回顶上？（例如 PlayCover 包的 iOS 程序"椅子上有猫"，
        //   每次都把窗口摆回 y = 0，只保留当前高度）
        //   每次挪都会让窗口变矮，不停下来窗口就一直变矮、标签栏一直闪，所以：
        //   挪完 3 秒内，tick() 先看到窗口停在挪到的位置上，然后又看到它顶到上面 → 认定程序不让挪，
        //     不再挪这个窗口（"最多试 3 次"直接用完），不显示标签栏
        //   挪完 3 秒内，窗口一直停在挪到的位置上 → 照常执行，不清零"挪过几次"
        //   挪完超过 3 秒，tick() 看到窗口有空位 → "挪过几次"清零（以后用户再把它拖到顶上，还会再挪）
        //   例：猫的窗口顶边 y = 0、高 778 → WindowTabs 把它挪到 y = 32、高 746 → 猫又把它摆回 y = 0、高 746
        //       → WindowTabs 不再挪，窗口停在 y = 0、高 746，只矮了一次
        let justMoved = roomSetAt[front.id].map { Date().timeIntervalSince($0) < 3 } ?? false
        if f.minY >= lowestTop - 1 {
            // 只在 0.1 秒一次的 tick() 看到窗口有空位时才清零；每秒 60 次的 fastTick() 读到的位置可能比系统窗口列表新，
            // 两边一会儿说有空位、一会儿说没有，会让"最多试 3 次"失效
            if !fromFast {
                if justMoved {
                    roomHeld.insert(front.id)
                } else {
                    roomTries[front.id] = 0
                    roomHeld.remove(front.id)
                }
            }
        } else {
            if justMoved, roomHeld.contains(front.id) {
                log("window bounced back, stop making room \(title(front.id)) \(f)")
                roomTries[front.id] = 3
                roomHeld.remove(front.id)
            }
            let tries = roomTries[front.id, default: 0]
            g.panel.orderOut(nil)
            g.lastOrder = nil
            g.barRect = .zero
            // 鼠标左键还按着（用户正拖着窗口）：窗口归系统管，挪不动，等松手再挪
            if NSEvent.pressedMouseButtons & 1 != 0 { return }
            // 窗口大半在屏幕外（例如点了墙纸"显示桌面"，系统把窗口推开了）：不去挪它，等它自己回来
            if f.maxY < 60 || f.minY > primaryHeight() - 60 { return }
            // 用户刚双击过（多半是双击标题栏放大窗口）：等 0.6 秒放大的动画播完再挪；动画中间挪，动画结束时窗口会被系统摆到别的位置
            if Date().timeIntervalSince(lastDoubleClick) < 0.6 { return }
            // 窗口的位置或大小还在变（例如拖到屏幕顶边，系统正播着把它放大铺满的动画）？
            //   是 → 等它停稳 0.25 秒再挪；动画中间挪，会马上被动画盖掉，3 次机会用完以后标签栏就再也不出来了
            //   否 → 马上挪
            //   例：窗口被拖到顶边 → 系统用 0.4 秒把它放大成 (0, 0, 1024, 711) → 停稳后挪成 (0, 38, 1024, 673) → 标签栏出现在它上面
            //   每秒 60 次的 fastTick() 不挪：它看到的位置变化还没被 tick() 记下，不知道窗口停稳了没有
            if fromFast || !settled { return }
            if tries < 3, let e = ax.element(front) {
                roomTries[front.id] = tries + 1
                roomSetAt[front.id] = Date()
                roomHeld.remove(front.id)
                // 窗口往下挪出标签的位置；底边超出了程序坞上沿（例如双击标题栏把窗口放大到整个屏幕那么高）？
                //   是 → 底边停在程序坞上沿，窗口变矮：组里别的窗口也摆得进这个大小
                //   否 → 底边不动
                //   例：屏幕高 768、程序坞上沿在 716，窗口放大成 0..768 → 挪成 57..716，而不是 57..768
                var bottom = f.maxY
                if let sc = NSScreen.screens.first(where: { $0.frame.contains(NSPoint(x: f.midX, y: primaryHeight() - f.midY)) }) {
                    bottom = min(bottom, primaryHeight() - sc.visibleFrame.minY)
                }
                let moved = CGRect(x: f.minX, y: lowestTop, width: f.width, height: max(100, bottom - lowestTop))
                log("make room \(title(front.id)) \(f) -> \(moved)")
                axSetFrame(e, moved)
                // 组的位置也跟着改，不然下次点标签时窗口又被摆回原来贴着顶的位置，再挪一次、再矮一截
                g.frame = moved
                g.seen = (front.id, moved)
            }
            return
        }

        // 整排标签按多宽的窗口排：
        //   最前面的窗口大小固定、比组窄（例如计算器）→ 按组的宽度排：点到它时，别的标签不缩、不挪位置
        //   否则 → 就是最前面那个窗口的宽度
        //   例：组宽 688，计算器宽 230 → 标签排在 688 宽里，点计算器前后每个标签都在原来的地方
        let rowMaxX = g.members.count > 1 && !ax.isResizable(front) ? max(f.maxX, f.minX + (g.frame?.width ?? 0)) : f.maxX
        var pins = g.members.map { fixedWidth($0) }
        // 别的组的标签正拖在这一排上 → 按它已经放进来算宽度；已经放进来了 → 不重复算
        if let k = g.panel.bar.hole, g.members == g.panel.bar.items.map({ $0.id }) { pins.insert(g.panel.bar.holeFixed, at: min(k, pins.count)) }
        let y = f.minY - tabHeight
        let (startX, tabW, gapAfter, gapWidth) = placeRow(pins: pins, from: f.minX + 6, to: rowMaxX - 6, y: y, band: band,
            screenRight: (NSScreen.screens.first { $0.frame.contains(NSPoint(x: f.midX, y: primaryHeight() - f.midY)) }?.frame.maxX).map { $0 - 4 } ?? rowMaxX - 6)
        let total = pins.reduce(0) { $0 + TabBarView.width($1, tabW) }
        let rect = CGRect(x: startX, y: y, width: total + gapWidth, height: tabHeight)
        g.barRect = rect

        let items = g.members.map { id in
            TabItem(id: id, title: title(id), icon: icon(id), active: id == front.id, fixed: fixedWidth(id))
        }
        let bar = g.panel.bar
        bar.rowMinX = f.minX
        bar.rowMaxX = rowMaxX
        bar.notchMinX = band.flatMap { y < $0.bottom ? $0.notchMinX : nil }
        bar.update(items: items, tabWidth: tabW, gapAfter: gapAfter, gapWidth: gapWidth)
        // 标签正在收拢、滑动时，标签栏先保持能画下它们的宽度，播完再缩回来；多出来的地方是透明的，点得到下面的东西
        let r = toAppKit(CGRect(x: rect.minX, y: rect.minY, width: max(rect.width, bar.extent), height: rect.height))
        if g.panel.frame != r { g.panel.setFrame(r, display: true) }

        // 标签栏放在哪一层：
        //   在刘海那一条里（标签栏顶边高过菜单栏下沿）→ 菜单栏上面一层：系统不许普通窗口进那一条；
        //     用户把鼠标推到屏幕最顶边（想用菜单栏）→ 这排标签收起来，让出菜单栏，直到菜单栏收回去；
        //     用户从下往上把鼠标移到标签上（想点标签）→ 菜单栏就算弹出来，标签也留着，照样点得到
        //   否则 → 只比自己的窗口高一层：被别的窗口挡住时，标签栏也一起被挡住
        let inBand = rect.minY < visibleTop(of: f) - 1
        if inBand && hiddenForMenu {
            g.panel.setClear(true)
            return
        }
        g.panel.setClear(false)
        let wantLevel: NSWindow.Level = inBand ? Controller.bandLevel : .normal
        if g.panel.level != wantLevel {
            g.panel.level = wantLevel
            g.lastOrder = nil
        }
        // 测试用：defaults write com.solomenn.windowtabs testBandIgnoresMouse -bool true，模拟刘海那一条里的点击被菜单栏截走
        g.panel.ignoresMouseEvents = (inBand || band.map { rect.minY < $0.bottom } ?? false) && UserDefaults.standard.bool(forKey: "testBandIgnoresMouse")
        if inBand {
            if !g.panel.isVisible { g.panel.orderFront(nil) }
            if g.panel.frame != r { g.panel.setFrame(r, display: true) }
        } else if !g.panel.isVisible || g.lastOrder?.0 != front.id || g.lastOrder?.1 != front.z
                    || !fromFast && ownZ[g.panel.windowNumber].map({ $0 != front.z }) ?? false {
            // 最后一个条件：标签栏前面的普通窗口，和自己的窗口前面的普通窗口个数不一样 → 有别的窗口插到了标签栏和它的窗口之间，重新放到自己窗口上面
            //   例：Nu 和 Nu2 是同一个程序的两个窗口，点 Nu2 → 系统把两个窗口一起提上来，Nu 插在 Nu2 和它的标签栏之间，压住了 Nu2 标签上的 ×
            g.panel.order(.above, relativeTo: Int(front.id))
            g.lastOrder = (front.id, front.z)
        }
    }

    // 一排标签从 from 排到 to（pins 里每个标签一项：普通标签是 nil，固定成图标的是它想要的宽度）：
    //   固定成图标的标签要多宽给多宽（没改过名的 36，改过名的放得下名字），但不比普通标签宽；其余标签平分剩下的宽度（最宽 maxTab，放不下时缩到只剩图标）
    //   碰到刘海时左右两段分开排，左边能放几个就放几个，其余放右边，右边放不下就把标签改窄 1 再试
    //   例：从 300 排到 1000，刘海 x 从 452 到 572，3 个标签 → 标签宽 146，第 1 个在 306 到 452，第 2、3 个在 572 到 864
    //   例：从 0 排到 600，4 个标签，第 1 个固定成图标 → 它宽 36，其余 3 个各宽 188
    func placeRow(pins: [CGFloat?], from: CGFloat, to: CGFloat, y: CGFloat, band: NotchBand?, screenRight: CGFloat = .infinity, maxTab: CGFloat = 200)
        -> (CGFloat, CGFloat, Int?, CGFloat) {
        let count = pins.count
        let pinned = CGFloat(pins.filter { $0 != nil }.count)
        let others = max(1, CGFloat(count) - pinned)
        // 每个标签宽 w、右边最多到 end 时怎么排；放得下返回 true
        func row(_ w: CGFloat, _ end: CGFloat) -> (fits: Bool, startX: CGFloat, gapAfter: Int?, gapWidth: CGFloat) {
            // 前 k 个标签加起来多宽
            func sum(_ k: Int) -> CGFloat { (0..<k).reduce(0) { $0 + TabBarView.width(pins[$1], w) } }
            guard let b = band, y < b.bottom, from < b.notchMaxX, end > b.notchMinX else { return (from + sum(count) <= end, from, nil, 0) }
            // 刘海左边能整个放下前几个标签，其余的放刘海右边
            let leftW = max(0, b.notchMinX - from)
            var k = 0
            while k < count, sum(k + 1) <= leftW { k += 1 }
            if k == count { return (true, from, nil, 0) }
            if k == 0 { let x = max(from, b.notchMaxX); return (x + sum(count) <= end, x, nil, 0) }
            return (b.notchMaxX + sum(count) - sum(k) <= end, from, k, b.notchMaxX - (from + sum(k)))
        }
        // 从最宽开始一点点变窄，直到放得下：
        //   先试着放在窗口的宽度里，最窄到 36（只剩图标，和固定成图标的标签一样宽）
        //   还放不下 → 允许伸到窗口右边外面、屏幕右边以内，最窄到 20
        //   例：窗口 500 宽、14 个标签 → 每个只剩图标，都在屏幕里
        let room = max(80, to - from) - pinned * TabBarView.pinnedWidth
        var w = floor(min(maxTab, max(36, room / others)))
        while w > 36, !row(w, max(to, from + 80)).fits { w -= 1 }
        let end = max(to, screenRight)
        if !row(w, end).fits { while w > 20, !row(w, end).fits { w -= 1 } }
        let r = row(w, end)
        return (r.startX, w, r.gapAfter, r.gapWidth)
    }

    // 刘海那一条：屏幕有刘海、菜单栏自动隐藏时才有；top 是屏幕顶边，bottom 是那一条的下沿，
    // notchMinX、notchMaxX 是刘海的左右两边（都以主屏幕左上角为原点）
    struct NotchBand { let top: CGFloat; let bottom: CGFloat; let notchMinX: CGFloat; let notchMaxX: CGFloat }
    var hideMenuBarCache: (Bool, Date) = (false, .distantPast)

    var sawMenuBarHidden = false            // 程序运行期间，有没有看到过菜单栏不在屏幕上
    var lastDiag = ""

    // 菜单栏是不是自动隐藏的，两种办法有一种说是就算是：
    //   1. 系统设置里"自动隐藏和显示菜单栏"（全局设置 _HIHideMenuBar 为 1）
    //   2. 程序运行期间看到过一次菜单栏不在屏幕上（菜单栏一直显示的人永远看不到这种情况）
    //   鼠标移到顶边、菜单栏临时出来时，结果不变，标签栏不会跟着上下跳
    func menuBarAutoHides() -> Bool {
        if Date().timeIntervalSince(hideMenuBarCache.1) < 2 { return hideMenuBarCache.0 }
        let global = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)
        let pref = (global?["_HIHideMenuBar"] as? NSNumber)?.boolValue ?? false
        let shown = menuBarOnScreen()
        if shown == false { sawMenuBarHidden = true }
        let v = pref || sawMenuBarHidden
        hideMenuBarCache = (v, Date())
        if let sc = NSScreen.screens.first {
            let d = "screen frame=\(sc.frame) visible=\(sc.visibleFrame) safeTop=\(sc.safeAreaInsets.top) " +
                "left=\(String(describing: sc.auxiliaryTopLeftArea)) right=\(String(describing: sc.auxiliaryTopRightArea)) " +
                "_HIHideMenuBar=\(String(describing: global?["_HIHideMenuBar"])) menuBarOnScreen=\(String(describing: shown)) autoHide=\(v)"
            if d != lastDiag { log(d); lastDiag = d }
        }
        return v
    }

    var barTools: [pid_t: Bool] = [:]       // 在菜单栏那一层放了窗口的程序：true 是别的软件，false 是系统自己的
    // pid 这个程序是不是别的软件（不是系统的）：系统的菜单栏由 WindowServer 或 com.apple. 开头的程序画，WindowServer 不是普通程序，查不到
    func isBarTool(_ pid: pid_t) -> Bool {
        if let v = barTools[pid] { return v }
        guard let app = NSRunningApplication(processIdentifier: pid) else { return false }   // 查不到时不记下来，下次再查
        let v = !(app.bundleIdentifier ?? "").hasPrefix("com.apple.")
        if v { log("not the menu bar: a window of \(app.localizedName ?? "") on the menu bar level") }
        barTools[pid] = v
        return v
    }

    // 菜单栏这个窗口现在在不在屏幕上：找菜单栏那一层、横跨屏幕顶边的窗口；一个都找不到时返回 nil（不下结论）
    //   那一层的窗口是别的软件的（例如 Thaw 一直放着一个 1470 宽、38 高的窗口）→ 不是菜单栏，跳过
    //     不跳过的话，会一直以为菜单栏弹出来着：鼠标碰一次屏幕顶边，标签给菜单栏让路以后就再也不回来
    func menuBarOnScreen() -> Bool? {
        let level = Int(CGWindowLevelForKey(.mainMenuWindow))
        guard let all = CGWindowListCopyWindowInfo([.excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
        var found = false
        for d in all where (d[kCGWindowLayer as String] as? Int) == level {
            guard let b = d[kCGWindowBounds as String] as? [String: Any],
                  let r = CGRect(dictionaryRepresentation: b as CFDictionary), r.width > 300 else { continue }
            if let pid = d[kCGWindowOwnerPID as String] as? Int, isBarTool(pid_t(pid)) { continue }
            found = true
            let onScreen = (d[kCGWindowIsOnscreen as String] as? Bool) ?? false
            if onScreen && r.minY >= -1 { return true }
        }
        return found ? false : nil
    }

    func notchBand(of f: CGRect) -> NotchBand? {
        let center = NSPoint(x: f.midX, y: primaryHeight() - f.midY)
        guard let s = NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? NSScreen.main else { return nil }
        let top = primaryHeight() - s.frame.maxY
        // 测试用：defaults write com.solomenn.windowtabs testNotch "刘海左边,刘海右边,那一条的高度"，模拟主屏幕上有刘海、菜单栏自动隐藏
        if let t = UserDefaults.standard.string(forKey: "testNotch"), s == NSScreen.screens.first {
            let v = t.split(separator: ",").compactMap { Double($0) }
            if v.count == 3 { return NotchBand(top: top, bottom: top + v[2], notchMinX: v[0], notchMaxX: v[1]) }
        }
        guard s.safeAreaInsets.top > 0, menuBarAutoHides(),
              let left = s.auxiliaryTopLeftArea, let right = s.auxiliaryTopRightArea else { return nil }
        return NotchBand(top: top, bottom: top + s.safeAreaInsets.top, notchMinX: left.maxX, notchMaxX: right.minX)
    }

    // 窗口所在屏幕上，菜单栏下沿的 y 值（左上角为原点）
    func visibleTop(of f: CGRect) -> CGFloat {
        let center = NSPoint(x: f.midX, y: primaryHeight() - f.midY)
        let screen = NSScreen.screens.first { $0.frame.contains(center) } ?? NSScreen.main
        guard let s = screen else { return 0 }
        // 测试用：defaults write com.solomenn.windowtabs testTop 38，模拟真刘海屏：菜单栏自动隐藏着，系统仍把刘海那一条算在可用范围外面
        let t = UserDefaults.standard.integer(forKey: "testTop")
        if t > 0, s == NSScreen.screens.first { return CGFloat(t) }
        return primaryHeight() - s.visibleFrame.maxY
    }

    func title(_ id: CGWindowID) -> String {
        if let name = customNames[id] { return name }
        if let cached = titles[id], Date().timeIntervalSince(cached.1) < 1 || wins[id] == nil || ax.isSlow(wins[id]!.pid) { return cached.0 }
        var t = ""
        if let w = wins[id] {
            let now = ax.element(w).flatMap { e in ax.timed(w.pid) { axString(e, kAXTitleAttribute) } }
            // 这次没读到（例如窗口正在消失）→ 接着用上次读到的，不换成程序名
            if now == nil, let cached = titles[id] { titles[id] = (cached.0, Date()); return cached.0 }
            t = now ?? ""
        }
        if t.isEmpty, let w = wins[id] { t = NSRunningApplication(processIdentifier: w.pid)?.localizedName ?? "窗口" }
        titles[id] = (t, Date())
        return t
    }

    func icon(_ id: CGWindowID) -> NSImage? {
        guard let w = wins[id] ?? lastSeen[id] else { return nil }
        return NSRunningApplication(processIdentifier: w.pid)?.icon
    }

    // 点标签：这个标签的窗口提到最前面，成为 active；窗口都不挪位置
    // 点了标签，它的程序卡着没反应，用户就去点了别处：这个程序缓过来以后会自己跳到最前面
    //   leftBehind：这样的程序的进程号 → 到什么时候之前要防着它、已经拦过几次
    //   wanted：用户现在用的窗口。防着的程序自己跳出来时，把 wanted 重新提到最前面
    //   用户自己去点这个程序的窗口、标签、程序坞，或者按 ⌘Tab、⌘空格 → 不再防着它
    //   例：点 Edge 的标签，Edge 卡住 → 点微信的标签，微信到最前面 → 3 秒后 Edge 缓过来跳到前面 → 马上换回微信
    var leftBehind: [pid_t: (until: Date, times: Int)] = [:]
    var wanted: CGWindowID?
    func guardFront(_ pid: pid_t) {
        if leftBehind.isEmpty { return }
        leftBehind = leftBehind.filter { Date() < $0.value.until }
        guard let l = leftBehind[pid] else { return }
        guard l.times < 5, let id = wanted, let w = wins[id], w.pid != pid, let e = ax.element(w) else { return }
        leftBehind[pid] = (l.until, l.times + 1)
        log("app that was stuck came to front by itself, back to \(title(id))")
        axRaise(e, pid: w.pid)
    }

    var focusTurn = 0   // 用户每点一次标签、每在别处按下一次鼠标，就加 1；之前那次点标签留下的"过一会儿再检查"看到它变了就不再做
    func focus(_ id: CGWindowID, retry: Int = 0) {
        if retry == 0 {
            focusTurn += 1
            if let w = wins[id] ?? lastSeen[id] { leftBehind[w.pid] = nil }
        }
        let turn = focusTurn
        // 这个标签的窗口现在看不到（程序被隐藏、窗口最小化、程序把窗口藏起来了）：
        //   程序被隐藏了 → 把程序显示出来
        //   窗口最小化了 → 把窗口还原
        //   都不是 → 把程序叫到前面（真正的程序用程序坞那种打开方式，程序会把自己的窗口拿出来）
        //   0.3 秒后再试一次把窗口摆到组的位置、提到最前；最多试 3 次
        if wins[id] == nil, let w = lastSeen[id], let app = NSRunningApplication(processIdentifier: w.pid) {
            log("bring back \(app.localizedName ?? "") hidden=\(app.isHidden) retry=\(retry)")
            if retry >= 3 { return }
            if app.isHidden { app.unhide() }
            var value: CFTypeRef?
            var unminimized = false
            if AXUIElementCopyAttributeValue(AXUIElementCreateApplication(w.pid), kAXWindowsAttribute as CFString, &value) == .success,
               let list = value as? [AXUIElement] {
                for e in list {
                    var wid: CGWindowID = 0
                    if _AXUIElementGetWindow(e, &wid) == .success, wid == id {
                        AXUIElementSetAttributeValue(e, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
                        unminimized = true
                    }
                }
            }
            if !app.isHidden && !unminimized { callApp(app) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                guard let self, self.focusTurn == turn else { return }
                self.tick()
                self.focus(id, retry: retry + 1)
            }
            return
        }
        guard let g = groups.first(where: { $0.members.contains(id) }), let w = wins[id] else { return }
        log("click \(title(id))")
        // 先让点到的标签亮起来，马上画到屏幕上，再去换窗口：窗口的程序正忙时，换窗口要等它回应
        g.panel.bar.items = g.panel.bar.items.map { TabItem(id: $0.id, title: $0.title, icon: $0.icon, active: $0.id == id, fixed: $0.fixed) }
        g.panel.bar.lightUp(id)
        g.panel.displayIfNeeded()
        CATransaction.flush()
        guard let e = ax.element(w) else { log("click \(title(id)): window object not found"); return }
        // 点到的窗口先摆回组的位置、变成和组一样大（它可能自己跑到了别处），再提到最前
        if g.members.count > 1, let f = g.frame, w.frame != f { axSetFrame(e, f) }
        g.active = id
        g.quietUntil = Date().addingTimeInterval(0.6)
        wanted = id
        let before = NSWorkspace.shared.frontmostApplication?.processIdentifier
        axRaise(e, pid: w.pid)
        tick()
        // 0.3 秒后看这个窗口到没到最前面：
        //   这 0.3 秒里用户又点了别的标签、别的窗口，或者换到了别的程序 → 什么也不做，不和用户抢
        //     例：点 Edge 的标签 → 0.2 秒后点微信的标签 → 微信在最前面，Edge 不会又跳出来
        //   到了 → 什么也不做
        //   没到 → 把它的程序叫到前面，再提一次
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self else { return }
            let now = NSWorkspace.shared.frontmostApplication?.processIdentifier
            if self.focusTurn != turn || now != w.pid && now != before {
                log("click \(self.title(id)): user moved on")
                if now != w.pid { self.leftBehind[w.pid] = (Date().addingTimeInterval(60), 0) }
                return
            }
            // 窗口是它的程序正在用的窗口，或者屏幕上它的程序的窗口里它最靠前（程序里开着搜索框之类的小窗口时，正在用的是小窗口）
            self.wins = self.scan()
            let top = self.wins.values.filter { $0.pid == w.pid }.min { $0.z < $1.z }?.id
            let ok = now == w.pid && (self.frontWindowID(of: w.pid) == id || top == id)
            log("click \(self.title(id)) result: frontmost=\(ok)")
            if ok { return }
            if let app = NSRunningApplication(processIdentifier: w.pid) { self.callApp(app) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                guard let self, self.focusTurn == turn, let w2 = self.wins[id] else { return }
                self.ax.refresh(w2)   // 第一次没提到最前，可能是记下的窗口对象不能用了：重新找一次再提
                guard let e2 = self.ax.element(w2) else { return }
                axRaise(e2, pid: w2.pid)
            }
        }
    }

    // 把程序叫到前面：真正的程序（.app）用程序坞那种打开方式；其他的直接设成最前面的程序
    func callApp(_ app: NSRunningApplication) {
        if let url = app.bundleURL, url.pathExtension == "app" {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        } else {
            AXUIElementSetAttributeValue(AXUIElementCreateApplication(app.processIdentifier), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
            app.activate(options: [])
        }
    }

    // 程序 pid 现在正在用的窗口的编号
    func frontWindowID(of pid: pid_t) -> CGWindowID? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXFocusedWindowAttribute as CFString, &v) == .success,
              let x = v, CFGetTypeID(x) == AXUIElementGetTypeID() else { return nil }
        var wid: CGWindowID = 0
        return _AXUIElementGetWindow(x as! AXUIElement, &wid) == .success ? wid : nil
    }

    // 刘海那一条里的标签栏放在哪一层：菜单栏上面一层
    static let bandLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 1)

    // 标签栏是不是在屏幕最顶上、菜单栏的地盘里（顶边离屏幕顶边不到 40 像素）：这里的点击可能被菜单栏截走，标签栏自己收不到
    func inMenuBarStrip(_ g: Group) -> Bool {
        guard g.panel.shownHere, let sc = NSScreen.screens.first(where: { $0.frame.intersects(g.panel.frame) }) else { return false }
        return sc.frame.maxY - g.panel.frame.maxY < 40
    }

    // 屏幕上的点 p（AppKit 坐标）落在屏幕最顶上的哪排标签上：几排标签叠在一起时，取看得见的、最上面那一排；没有就是 nil
    //   只管屏幕最顶上的：别处的标签栏自己收得到点击；收不到，就是被别的窗口盖住了，那一下本来就不是点标签
    //   例：Alpha 那一组和 Sigma 都贴着屏幕顶，Sigma 在前 → 点 Sigma 标签上的 × → 关的是 Sigma，不是压在下面的 Alpha
    func stripBar(at p: NSPoint) -> Group? {
        let hit = groups.filter { $0.panel.frame.contains(p) && inMenuBarStrip($0) && $0.panel.bar.hasTab(atScreen: p) }
        guard let n = StripTap.topmost(at: toTopLeft(p), among: hit.map { $0.panel.windowNumber }) else { return nil }
        return hit.first { $0.panel.windowNumber == n }
    }

    let stripTap = StripTap()

    // 开始拦按在屏幕最顶上标签上的点击；拦下来的每一下交给那个标签栏
    func startStripTap() {
        stripTap.handler = { [weak self] button, down, window, q, cmd in
            guard let self else { return }
            let p = NSPoint(x: q.x, y: primaryHeight() - q.y)
            if !down {
                if button == 0 { self.groups.first(where: { $0.panel.bar.isPressed })?.panel.bar.externalLeftUp(atScreen: p) }
                return
            }
            guard let g = self.groups.first(where: { $0.panel.windowNumber == window }) else { return }
            log("strip tap button=\(button) at \(q)")
            switch button {
            case 0: g.panel.bar.externalLeftDown(atScreen: p, cmd: cmd, caught: true)
            case 1: g.panel.bar.externalRightDown(atScreen: p)
            default: g.panel.bar.externalMiddleDown(atScreen: p)
            }
        }
        // WindowTabs 自己的菜单（右键菜单、菜单栏图标的菜单）打开着的时候不拦
        for (name, open) in [(NSMenu.didBeginTrackingNotification, true), (NSMenu.didEndTrackingNotification, false)] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [stripTap] _ in stripTap.setMenuOpen(open) }
        }
        if AXIsProcessTrusted() { stripTap.start() }   // 没有权限时，等 tick() 发现权限回来了再开始
    }

    // 这个组的标签那一整排：上下和标签栏一样高，左右和窗口 fw 一样宽，包括标签右边的空白
    func tabRow(_ g: Group, _ fw: Win) -> CGRect {
        let l = min(g.barRect.minX, fw.frame.minX), r = max(g.barRect.maxX, fw.frame.maxX)
        return CGRect(x: l, y: g.barRect.minY, width: r - l, height: g.barRect.height)
    }

    // 落点在哪个组上（拖到窗口的标题栏上不算）。分两步找，每一步里几个组都符合时取最靠前的：
    //   第 1 步：落点在某个组的标签栏上（四周放宽 8 像素）
    //   第 2 步：第 1 步没找到 → 落点在某个组的标签那一整排上，包括标签右边的空白
    //     例：组里 3 个标签都固定成图标，一共才 106 像素宽 → 在图标右边的空白处松手，也算放进这个组
    //     落点在自己这一排上，并且自己这一组有好几个标签，或者自己这一排压在那个组前面 → 不算，这是在自己窗口头顶上拖
    //   两步都一样：标签栏的这个地方被前面的窗口盖住了（用户看不见）→ 不算
    //   落点在自己这排标签上，这排有好几个标签，并且这里没被那个组的标签压住 → 不算，这是在调整自己这排的顺序
    func target(for id: CGWindowID, at p: CGPoint) -> Group? {
        let src = groups.first { $0.members.contains(id) }
        let front = src?.active.flatMap { wins[$0] }   // 自己这一组最前面的窗口
        var onBar: (Group, Int)?, onRow: (Group, Int)?
        for g in groups where !g.members.contains(id) {
            guard g.panel.shownHere, let a = g.active, let fw = wins[a] else { continue }
            let covered = wins.values.contains { $0.z < fw.z && !g.members.contains($0.id) && $0.frame.contains(p) }
            // 这一排已经给拖来的标签留出了空位 → 和窗口一样宽的整排都算标签：
            //   留空位时标签会变窄，只看标签的话，鼠标可能一下子落到这排外面，空位又收回去、来回闪，松手也放不进来
            //   例：标签在 572 到 972，鼠标在 872 → 留出空位后标签变成 306 到 864，鼠标还算在这一排上
            let bar = g.panel.bar.hole == nil ? g.barRect : g.barRect.union(tabRow(g, fw))
            if bar.insetBy(dx: -8, dy: -8).contains(p) {
                if covered, g.panel.level != Controller.bandLevel { continue }
                if onBar == nil || fw.z < onBar!.1 { onBar = (g, fw.z) }
            } else if !covered, tabRow(g, fw).insetBy(dx: 0, dy: -8).contains(p) {
                if let src, let front, front.z < fw.z || src.members.count > 1, tabRow(src, front).insetBy(dx: 0, dy: -8).contains(p) { continue }
                if onRow == nil || fw.z < onRow!.1 { onRow = (g, fw.z) }
            }
        }
        if let b = onBar, let src, let front, src.members.count > 1, src.barRect.contains(p), front.z < b.1 || !b.0.barRect.contains(p) { return nil }
        return (onBar ?? onRow)?.0
    }

    // 收起蓝色
    // 收起给拖来的标签留的空位；keep 这个组的留着
    func closeHoles(except keep: Group? = nil) {
        var any = false
        for g in groups where g !== keep { if g.panel.bar.openHole(nil) { any = true } }
        if any { tick() }
    }
    func unlight() {
        if highlightAt == nil { return }
        highlightAt = nil
        if TabBarView.still { highlight.orderOut(nil); return }
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = 0.14
            highlight.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated { if let self, self.highlightAt == nil { self.highlight.orderOut(nil) } }
        })
    }
    // 拖着标签移动时：经过哪个组，就给那个组的窗口和标签栏罩上蓝色；没经过任何组就收起蓝色
    func hover(_ id: CGWindowID, at point: NSPoint) {
        guard let g = target(for: id, at: toTopLeft(point)), let a = g.active, let fw = wins[a] else {
            unlight()
            closeHoles()
            return
        }
        // 这一排里给拖来的标签空出地方：松手就插在那里
        closeHoles(except: g)
        if g.panel.bar.openHole(g.panel.bar.holeIndex(atScreen: point), fixed: fixedWidth(id)) { tick() }
        // 蓝色淡入；从一个窗口移到另一个窗口时，蓝色滑过去
        let r = toAppKit(fw.frame.union(g.barRect))
        if highlightAt == r { return }
        let first = highlightAt == nil
        highlightAt = r
        if TabBarView.still {
            highlight.setFrame(r, display: true)
            highlight.alphaValue = 1
            highlight.orderFront(nil)
            return
        }
        if first {
            highlight.setFrame(r.insetBy(dx: 10, dy: 10), display: true)
            highlight.alphaValue = 0
            highlight.orderFront(nil)
        }
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.16
            c.timingFunction = CAMediaTimingFunction(name: .easeOut)
            highlight.animator().alphaValue = 1
            highlight.animator().setFrame(r, display: true)
        }
    }

    // 松开拖动的标签：
    //   落点在别的组上？
    //     是 → 被拖的窗口加入那个组：挪到那个组的位置、变成一样大，提到最前
    //     否，且被拖的窗口原来在多窗口的组里 → 它离开原来的组，单独成组，摆到落点下方
    //     否，且被拖的窗口原来就单独一组 → 窗口挪到落点下方
    //   被拖的窗口原来是它那个组的 active 窗口时 → 原来的组里，剩下的窗口中最前面的那个成为 active
    func drop(_ id: CGWindowID, at point: NSPoint) {
        unlight()
        defer { closeHoles() }
        guard let src = groups.first(where: { $0.members.contains(id) }),
              let w = wins[id], let e = ax.element(w) else { return }
        let p = toTopLeft(point)
        let size = src.frame?.size ?? w.frame.size
        let target = target(for: id, at: p)
        // 插到目标那一排的哪个标签前面；nil 是排在最后
        let before = target.flatMap { t -> CGWindowID? in
            let k = t.panel.bar.holeIndex(atScreen: point), list = t.panel.bar.items
            return k < list.count ? list[k].id : nil
        }

        // 落点还在自己这排标签上：调整标签顺序（只有一个标签时什么也不做）
        if target == nil, src.barRect.insetBy(dx: -8, dy: -8).contains(p) {
            if src.members.count > 1, let from = src.members.firstIndex(of: id) {
                let to = src.panel.bar.slot(atX: p.x - src.barRect.minX)
                src.members.remove(at: from)
                src.members.insert(id, at: to)
                log("reorder \(title(id)) \(from) -> \(to)")
            }
            tick()
            return
        }

        if target == nil && src.members.count == 1 {
            log("move \(title(id)) drop=\(p)")
            axSetOrigin(e, CGPoint(x: p.x - 30, y: p.y + tabHeight / 2))
            axRaise(e, pid: w.pid)
            tick()
            return
        }

        src.members.removeAll { $0 == id }
        if src.active == id { src.active = nil }

        if let t = target {
            log("join \(title(id)) -> \(t.active.map { title($0) } ?? "")")
            join(id, to: t, before: before)
        } else {
            log("detach \(title(id)) drop=\(p)")
            let g = makeGroup([id])
            g.frame = CGRect(origin: CGPoint(x: p.x - 30, y: p.y + tabHeight / 2), size: size)
            groups.append(g)
            if let f = g.frame { axSetFrame(e, f) }
            axRaise(e, pid: w.pid)
            g.quietUntil = Date().addingTimeInterval(0.6)
        }
        tick()
    }

    var fullScreen: [CGWindowID: Bool] = [:]   // 每个窗口上次问到的"是不是全屏"

    // 窗口是不是全屏（点了绿色按钮进入全屏）；它的程序正在卡时，用上次问到的
    func isFullScreen(_ w: Win) -> Bool {
        if ax.isSlow(w.pid), let last = fullScreen[w.id] { return last }
        guard let e = ax.element(w) else { return false }
        var v: CFTypeRef?
        let r = ax.timed(w.pid) { AXUIElementCopyAttributeValue(e, "AXFullScreen" as CFString, &v) }
        if r == .cannotComplete, let last = fullScreen[w.id] { return last }
        let full = r == .success && (v as? Bool) ?? false
        fullScreen[w.id] = full
        return full
    }

    // 看不到的窗口要不要留着标签：程序被隐藏了，或者窗口最小化了
    func keepsTab(_ w: Win) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: w.pid) else { return false }
        if app.isHidden { return true }
        return isMinimized(w)
    }

    // 窗口 w 是不是最小化了（点了黄色按钮）
    func isMinimized(_ w: Win) -> Bool {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(w.pid), kAXWindowsAttribute as CFString, &value) == .success,
              let list = value as? [AXUIElement] else { return false }
        for e in list {
            var id: CGWindowID = 0
            if _AXUIElementGetWindow(e, &id) == .success, id == w.id {
                var m: CFTypeRef?
                AXUIElementCopyAttributeValue(e, kAXMinimizedAttribute as CFString, &m)
                return (m as? Bool) ?? false
            }
        }
        return false
    }

    // 刘海那一条里的标签栏都在菜单栏上面同一层，不会自己跟着窗口分前后；照 WindowTabs 的规则手动排：
    //   哪一组的窗口越靠前，它的标签栏就越靠上；两排重叠的地方显示前面那组的，没重叠的地方后面那组的照样露出来
    //   例：Qoder 那一组在 Obsidian 那一组前面 → Qoder 的标签压在 Obsidian 的标签上面；点一下 Obsidian 的窗口 → 顺序对调
    func orderBandBars() {
        // 只排当前桌面上的：留在别的桌面上的标签栏一提到最前面，就会被拉到当前桌面来
        let band = groups.filter { $0.panel.isVisible && $0.panel.isOnActiveSpace && $0.panel.level == Controller.bandLevel }
        let backToFront = band.sorted { a, b in
            let za = a.members.compactMap { wins[$0]?.z }.min() ?? Int.max
            let zb = b.members.compactMap { wins[$0]?.z }.min() ?? Int.max
            return za > zb
        }
        let ids = backToFront.map { ObjectIdentifier($0) }
        if ids == lastBandOrder { return }
        lastBandOrder = ids
        for g in backToFront { g.panel.orderFront(nil) }
    }

    // 把分组记下来：每组是一串窗口编号；只记 2 个窗口以上的组
    var lastSaved: [[Int]] = []
    //   暂时拿出组的窗口（最小化了、程序隐藏了）也记在它原来的组里，WindowTabs 重新打开后它们回来时还在一组
    //   连同每个窗口是哪个进程的一起记：重启电脑后窗口编号会重新用，进程对不上的就不是同一个窗口
    func saveGroups() {
        // 组 → 它现在的标签和它拿出去的窗口，按拿出去之前的顺序
        var order: [ObjectIdentifier] = [], ids: [ObjectIdentifier: [CGWindowID]] = [:]
        for g in groups { order.append(ObjectIdentifier(g)); ids[ObjectIdentifier(g)] = g.members }
        for (id, from) in awayFrom.sorted(by: { $0.value.index < $1.value.index }) {
            let old = ObjectIdentifier(from.group), key = rebornGroup[old].map { ObjectIdentifier($0) } ?? old
            if ids[key] == nil { order.append(key); ids[key] = [] }
            let was = awayOrder[old] ?? []
            let rank: (CGWindowID) -> Int = { w in was.firstIndex(of: w) ?? Int.max }
            let at = ids[key]!.filter { rank($0) < rank(id) }.count
            ids[key]!.insert(id, at: min(at, ids[key]!.count))
        }
        let list = order.compactMap { ids[$0] }.filter { $0.count > 1 }.map { $0.map { Int($0) } }
        let keep = Set(list.flatMap { $0 }).union(customNames.keys.map { Int($0) })
        if list == lastSaved, keep == lastKept { return }
        lastSaved = list
        lastKept = keep
        UserDefaults.standard.set(list, forKey: "savedGroups")
        let owners = allOwners()
        UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: keep.compactMap { n in owners[CGWindowID(n)].map { (String(n), Int($0)) } }), forKey: "savedOwners")
    }
    var lastKept: Set<Int> = []

    // 系统里还存在的每个窗口（包括藏起来的、别的桌面上的）是哪个进程的
    func allOwners() -> [CGWindowID: pid_t] {
        guard let list = CGWindowListCopyWindowInfo([.excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [:] }
        var out: [CGWindowID: pid_t] = [:]
        for d in list where (d[kCGWindowLayer as String] as? Int) == 0 {
            if let n = d[kCGWindowNumber as String] as? Int, let p = d[kCGWindowOwnerPID as String] as? Int { out[CGWindowID(n)] = pid_t(p) }
        }
        return out
    }

    // 照记下的分组恢复：每组里还存在、并且在屏幕上的窗口凑够 2 个，就合成一组，摆在最前面那个窗口的位置
    //   一组里现在看得到的窗口 → 合成一组
    //   看不到的（最小化了、程序隐藏了、在别的桌面上）→ 记成"暂时拿出组"，出现时由 tick() 放回这一组原来的位置
    //   一组里的窗口一个都看不到（例如整组在桌面 2 上）→ 先出现的那个新建一组，其余的跟着进去
    func restoreGroups(alive: Set<CGWindowID>, tabless: Set<CGWindowID>) {
        let now = allOwners(), was = UserDefaults.standard.dictionary(forKey: "savedOwners") as? [String: Int]
        // 旧版本没记过进程（was 是 nil）时，只看窗口还在不在
        func same(_ id: CGWindowID) -> Bool { alive.contains(id) && (was.map { $0[String(id)].map { pid_t($0) } == now[id] } ?? true) }
        if was != nil { customNames = customNames.filter { same($0.key) || namedByPin.contains($0.key) } }
        guard let saved = UserDefaults.standard.array(forKey: "savedGroups") as? [[Int]] else { return }
        for list in saved {
            let all = list.map { CGWindowID($0) }.filter { id in
                same(id) && !tabless.contains(id) && awayFrom[id] == nil && !groups.contains { $0.members.contains(id) }
            }
            guard all.count > 1 else { continue }
            let ids = all.filter { wins[$0] != nil }
            let g = makeGroup(ids)
            if let front = ids.compactMap({ wins[$0] }).min(by: { $0.z < $1.z }) {
                g.active = front.id
                g.frame = front.frame
                groups.append(g)
                for id in ids where id != front.id {
                    if let w = wins[id], w.frame != front.frame, let e = ax.element(w) { axSetFrame(e, front.frame) }
                }
            }
            for (i, id) in all.enumerated() where wins[id] == nil { awayFrom[id] = (g, i) }
            if ids.count < all.count { awayOrder[ObjectIdentifier(g)] = all }
            log("restored group \(ids.map { title($0) }), \(all.count - ids.count) not on screen now")
        }
    }

    // 所有还存在的普通窗口的编号，包括屏幕上看不到的
    func allWindowIDs() -> Set<CGWindowID> {
        guard let list = CGWindowListCopyWindowInfo([.excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        var out: Set<CGWindowID> = []
        for d in list where (d[kCGWindowLayer as String] as? Int) == 0 {
            if let n = d[kCGWindowNumber as String] as? Int { out.insert(CGWindowID(n)) }
        }
        return out
    }

    // MARK: 点程序坞图标：程序在最前面就隐藏，不在最前面就照常显示（和 Windows 任务栏一样）
    var dockToggle: Bool {                  // 菜单栏里"点程序坞图标切换显示和隐藏"的开关，默认打开
        get { UserDefaults.standard.object(forKey: "dockToggle") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "dockToggle") }
    }
    var dockMonitor: Any?
    var ownMonitor: Any?   // 接住按在标签栏上、却送去了 WindowTabs 自己别的窗口（例如菜单栏图标）的点击
    var lastMouseActivity = Date.distantPast   // 用户最近一次按下或松开鼠标左键的时间
    var lastDoubleClick = Date.distantPast     // 用户最近一次双击鼠标左键（第二下松开）的时间
    var lastMouseDownWindow: CGWindowID?   // 用户最近一次按下鼠标左键时，鼠标下面最靠前的那个窗口（往外多算 10 像素，算上边框和边角）；按在空白处是 nil
    var lastMouseDownAt: CGPoint?          // 用户最近一次按下鼠标左键的位置，左上角为原点
    var dockPending: (pid: pid_t, at: Date)?   // 按下鼠标时点的是哪个程序的图标、它当时在最前面

    func startDockWatch() {
        dockMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            let type = event.type
            let button = event.buttonNumber
            let clicks = event.clickCount
            let cmd = event.modifierFlags.contains(.command)
            let p = event.locationInWindow   // 发给别的程序的消息没有窗口，这里就是按下或松开那一刻在屏幕上的位置
            Task { @MainActor in
                guard let self else { return }
                // 正在改名，点了别的地方 → 用新名字。正在用输入法拼字时不算：点的可能是候选字
                if type != .leftMouseUp, let b = self.nameBox, !b.composing { b.finish(save: true) }
                if type != .leftMouseUp { self.focusTurn += 1 }
                if type == .leftMouseDown || type == .leftMouseUp { self.lastMouseActivity = Date() }
                if type == .leftMouseDown {
                    let q = toTopLeft(p)
                    self.lastMouseDownAt = q
                    // 点在哪个窗口上就是要用它，不再防着它的程序；点在程序坞、菜单栏、桌面上 → 都不再防着
                    if self.leftBehind.isEmpty || !self.isDockAppItem(at: q), let hit = self.wins.values.filter({ $0.frame.contains(q) }).min(by: { $0.z < $1.z }) {
                        self.leftBehind[hit.pid] = nil
                        self.wanted = hit.id
                    } else { self.leftBehind = [:] }
                    self.lastMouseDownWindow = self.wins.values.filter { $0.frame.insetBy(dx: -10, dy: -10).contains(q) }.min(by: { $0.z < $1.z })?.id
                }
                if type == .leftMouseUp, clicks >= 2 { self.lastDoubleClick = Date() }
                // 有一个标签正按着，松开的消息送去了别的程序：用松手那一刻的位置结束点击或拖动
                if type == .leftMouseUp, let g = self.groups.first(where: { $0.panel.bar.isPressed }) {
                    g.panel.bar.externalLeftUp(atScreen: p)
                    return
                }
                // 按在屏幕最顶上的标签上，但点击送去了别的程序（被菜单栏截走）：WindowTabs 自己处理
                if type != .leftMouseUp, let g = self.stripBar(at: p) {
                    log("tab bar click taken over by WindowTabs type=\(type.rawValue)")
                    switch type {
                    case .leftMouseDown: g.panel.bar.externalLeftDown(atScreen: p, cmd: cmd)
                    case .rightMouseDown: g.panel.bar.externalRightDown(atScreen: p)
                    default: if button == 2 { g.panel.bar.externalMiddleDown(atScreen: p) }
                    }
                    return
                }
                if type == .leftMouseDown || type == .leftMouseUp { self.dockMouse(down: type == .leftMouseDown, at: p) }
            }
        }
        // 上面的监听只收得到发给别的程序的点击。按在标签栏上、点击却送去了 WindowTabs 自己的别的窗口时，从这里接住：
        //   按下的地方在屏幕最顶上某个看得见的标签上，并且这一下没有送到这排标签？
        //     是 → WindowTabs 自己处理（和直接按在标签上一样），这一下不再往下送
        //     否 → 照常送出
        //   例：刘海那一条里，菜单栏弹出来了，Beta 的标签正好压在 WindowTabs 的菜单栏图标上
        //       → 按下 Beta 的标签 → 不弹出 WindowTabs 的菜单，照常拖动 Beta 的标签
        ownMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self else { return event }
                let p = NSEvent.mouseLocation
                if let b = self.nameBox, event.window === b { return event }   // 点在改名的输入框里
                guard let g = self.stripBar(at: p), event.window !== g.panel else { return event }
                let cmd = event.modifierFlags.contains(.command)
                log("tab bar click taken over from WindowTabs's own window type=\(event.type.rawValue)")
                switch event.type {
                case .leftMouseDown: g.panel.bar.externalLeftDown(atScreen: p, cmd: cmd)
                case .rightMouseDown: g.panel.bar.externalRightDown(atScreen: p)
                default: if event.buttonNumber == 2 { g.panel.bar.externalMiddleDown(atScreen: p) }
                }
                return nil
            }
        }
    }

    // 鼠标在程序坞上按下、松开：
    //   按下时：点的是某个程序的图标，这个程序是当前程序，并且屏幕上有它的窗口？
    //     是，并且屏幕上最靠前的窗口就是它的 → 松开时隐藏这个程序
    //     是，但它的窗口被别的窗口挡着 → 松开时把它的窗口提到最前面（第一下就显示，不会先藏起来）
    //     否 → 什么也不做，系统照常把程序调到前面（或把隐藏的程序显示出来）
    //   松开时：1 秒内、还在同一个图标上才算
    //   例：VS Code 在最前面 → 点程序坞里的 VS Code → VS Code 隐藏 → 再点 → 系统把它显示出来
    var dockRaisePending: (pid: pid_t, at: Date)?   // 按下时这个程序是当前程序，但它的窗口被别的窗口挡着

    func dockMouse(down: Bool, at point: NSPoint) {
        lastMouseActivity = Date()
        guard dockToggle else { return }
        let app = dockApp(at: toTopLeft(point))
        if down {
            dockPending = nil
            dockRaisePending = nil
            guard let a = app, a.isActive, wins.values.contains(where: { $0.pid == a.processIdentifier }) else { return }
            // 屏幕上最靠前的那个普通窗口是不是这个程序的：是 → 松开时隐藏；不是（被别的窗口挡着）→ 松开时提到最前面
            let top = wins.values.min(by: { $0.z < $1.z })
            if top?.pid == a.processIdentifier {
                dockPending = (a.processIdentifier, Date())
            } else {
                dockRaisePending = (a.processIdentifier, Date())
            }
            return
        }
        defer { dockPending = nil; dockRaisePending = nil }
        // 点的是程序坞里的一个程序图标：0.4 秒后看被叫到前面的程序，它屏幕上没有窗口、只有最小化的窗口 → 还原最近最小化的那个
        // 不靠名字对程序：像 Game Life 这样跑在 python3 进程里的程序，图标名字和进程名字对不上，也能还原
        if isDockAppItem(at: toTopLeft(point)) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.restoreMinimizedOfFrontApp() }
        }
        if let r = dockRaisePending, Date().timeIntervalSince(r.at) < 1, let a = app, a.processIdentifier == r.pid {
            log("dock raise \(a.localizedName ?? "")")
            a.activate(options: [.activateAllWindows])
            if let w = wins.values.filter({ $0.pid == r.pid }).min(by: { $0.z < $1.z }), let e = ax.element(w) { axRaise(e, pid: w.pid) }
            return
        }
        guard let pending = dockPending, Date().timeIntervalSince(pending.at) < 1,
              let a = app, a.processIdentifier == pending.pid else { return }
        log("dock hide \(a.localizedName ?? "")")
        a.hide()
    }

    // 鼠标位置 p 上是不是程序坞里的一个程序图标（不管能不能对上是哪个进程）
    func isDockAppItem(at p: CGPoint) -> Bool {
        var el: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(p.y), &el) == .success,
              let e = el else { return false }
        return axString(e, kAXRoleAttribute) == "AXDockItem" && axString(e, kAXSubroleAttribute) == "AXApplicationDockItem"
    }

    // 最前面的程序屏幕上一个窗口都没有、但有最小化的窗口 → 还原第一个最小化的窗口，提到最前
    func restoreMinimizedOfFrontApp() {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != myPid else { return }
        let pid = app.processIdentifier
        if wins.values.contains(where: { $0.pid == pid }) { return }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &value) == .success,
              let list = value as? [AXUIElement] else { return }
        for e in list {
            var m: CFTypeRef?
            AXUIElementCopyAttributeValue(e, kAXMinimizedAttribute as CFString, &m)
            if (m as? Bool) == true {
                log("dock restore minimized window of \(app.localizedName ?? "") title=\(axString(e, kAXTitleAttribute) ?? "")")
                AXUIElementSetAttributeValue(e, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
                AXUIElementPerformAction(e, kAXRaiseAction as CFString)
                return
            }
        }
    }

    // 鼠标位置 p 上是不是程序坞里某个正在运行的程序的图标；是就返回这个程序
    func dockApp(at p: CGPoint) -> NSRunningApplication? {
        var el: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(p.y), &el) == .success,
              let e = el, axString(e, kAXRoleAttribute) == "AXDockItem",
              axString(e, kAXSubroleAttribute) == "AXApplicationDockItem" else { return nil }
        var v: CFTypeRef?
        if AXUIElementCopyAttributeValue(e, kAXURLAttribute as CFString, &v) == .success, let u = v as? URL {
            let path = u.standardizedFileURL.path
            if let a = NSWorkspace.shared.runningApplications.first(where: { $0.bundleURL?.standardizedFileURL.path == path }) { return a }
        }
        let name = axString(e, kAXTitleAttribute)
        return NSWorkspace.shared.runningApplications.first { $0.localizedName == name && $0.activationPolicy == .regular }
    }

    // 不挂标签的程序（按程序的编号记住），它们的窗口不挂标签，也不加入任何组：用户在菜单栏"不挂标签的程序"里增删；
    // 第一次运行时是访达、系统设置、活动监视器、预览、归档实用工具
    static let defaultNoAutoJoin = [
        "com.apple.finder", "com.apple.systempreferences", "com.apple.ActivityMonitor",
        "com.apple.Preview", "com.apple.archiveutility",
    ]
    var noAutoJoin: [String] {
        get { UserDefaults.standard.stringArray(forKey: "noAutoJoin") ?? Controller.defaultNoAutoJoin }
        set { UserDefaults.standard.set(newValue, forKey: "noAutoJoin") }
    }

    func toggleNoAutoJoin(_ bundleID: String) {
        var list = noAutoJoin
        if let i = list.firstIndex(of: bundleID) { list.remove(at: i) } else { list.append(bundleID) }
        noAutoJoin = list
        log("noAutoJoin = \(list)")
    }

    // 衍生窗口不挂标签的程序（按程序的编号记住）：用户在菜单栏"衍生窗口不挂标签的程序"里增删；第一次运行时名单是空的
    var noTabDerived: [String] {
        get { UserDefaults.standard.stringArray(forKey: "noTabDerived") ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "noTabDerived") }
    }

    func toggleNoTabDerived(_ bundleID: String) {
        var list = noTabDerived
        if let i = list.firstIndex(of: bundleID) { list.remove(at: i) } else { list.append(bundleID) }
        noTabDerived = list
        log("noTabDerived = \(list)")
    }

    // 固定成图标：只固定右键选的那一个窗口，同一个程序的别的窗口（例如它弹出来的看图窗口、新开的窗口）照样是普通标签
    //   标签只显示图标、宽 TabBarView.pinnedWidth；用户给它改过名 → 显示图标和新名字。都不显示 × 和 –，在组里的位置不变
    //   记三样东西，退出 WindowTabs 后都还在：
    //     pinnedWins：哪些窗口固定了（窗口编号 → 它的程序）。窗口还在，就一直固定着
    //     pinnedApps：哪些程序有窗口被固定过（bundle 编号；没有编号的程序用可执行文件的路径）
    //     pinnedNames：固定着的标签改的名字（程序的编号 → 名字）
    //   窗口没了以后，这个程序再打开窗口时？
    //     固定过的窗口都没了，并且这个程序没有别的窗口 → 新出现的这个就是它的主窗口，自动固定
    //     否则 → 不固定
    //   例：固定微信的主窗口 → 在微信里点开一张图，看图窗口是普通标签 → 退出微信再打开，微信的主窗口又是图标
    var pinnedApps: [String] {
        get { UserDefaults.standard.stringArray(forKey: "pinnedApps") ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "pinnedApps") }
    }

    // 固定着的标签改的名字，按程序记（和 pinnedApps 一样的编号 → 名字）；这个程序退出再打开，自动固定的那个窗口接着用这个名字
    //   什么时候改：给固定着的标签改名、恢复原名，或者固定、取消固定时。窗口关了、程序退出时不动
    //   同一个程序固定着好几个窗口 → 记最先打开的那个的名字，因为重新打开后自动固定的也是最先打开的
    //   例：固定微信、改名叫"工作" → {"com.tencent.xinWeChat": "工作"} → 退出微信再打开，标签还是图标加"工作"
    var pinnedNames: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: "pinnedNames") as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "pinnedNames") }
    }
    func rememberPinnedName(_ id: CGWindowID) {
        guard let w = wins[id] ?? lastSeen[id] else { return }
        let k = pinKey(w.pid)
        if k.isEmpty { return }
        pinnedNames[k] = pinnedWins.filter { $0.value == k }.keys.min().flatMap { customNames[$0] }
    }
    var namedByPin: Set<CGWindowID> = []   // 这次运行里，自动固定时接着用了记下的名字的窗口

    func pinKey(_ pid: pid_t) -> String {
        let b = bundle(pid)
        if !b.isEmpty { return b }
        return NSRunningApplication(processIdentifier: pid)?.executableURL?.path ?? ""
    }

    lazy var pinnedWins: [CGWindowID: String] = {
        var r: [CGWindowID: String] = [:]
        for (id, k) in UserDefaults.standard.dictionary(forKey: "pinnedWindows") as? [String: String] ?? [:] { if let n = UInt32(id) { r[n] = k } }
        return r
    }() {
        didSet {
            if pinnedWins == oldValue { return }
            UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: pinnedWins.map { (String($0.key), $0.value) }), forKey: "pinnedWindows")
        }
    }
    var pinSeen: [CGWindowID: String] = [:]     // 见过的窗口和它的程序；窗口没了就去掉

    // 固定成图标的标签想要多宽；没固定时返回 nil
    //   用户给它改过名？
    //     是 → 图标左边 28、名字的宽度、右边 10，最窄 48，最宽 200（更长的名字末尾用省略号）
    //     否 → 只放图标，36
    func fixedWidth(_ id: CGWindowID) -> CGFloat? {
        guard isPinned(id) else { return nil }
        guard let name = customNames[id] else { return TabBarView.pinnedWidth }
        let text = (name as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold)]).width
        return min(200, max(48, ceil(text) + 39))
    }

    func isPinned(_ id: CGWindowID) -> Bool {
        // 测试用：defaults write com.solomenn.windowtabs testPinAll -bool true，pinnedApps 里的程序的每个窗口都固定
        if UserDefaults.standard.bool(forKey: "testPinAll"), let w = wins[id] ?? lastSeen[id] { return pinnedApps.contains(pinKey(w.pid)) }
        return pinnedWins[id] != nil
    }

    // 每次 tick() 都看一遍：忘掉已经没了的窗口；有新窗口出现时，看它是不是固定过的程序重新打开的主窗口
    //   alive 是系统里还存在的所有窗口，包括藏起来的、别的桌面上的
    func updatePins(alive: Set<CGWindowID>) {
        pinSeen = pinSeen.filter { alive.contains($0.key) }
        if pinnedWins.contains(where: { !alive.contains($0.key) }) { pinnedWins = pinnedWins.filter { alive.contains($0.key) } }
        let new = wins.keys.filter { pinSeen[$0] == nil }.sorted()   // 编号小的窗口先打开，同一个程序一次出现几个时取最先打开的
        if new.isEmpty { return }
        let apps = pinnedApps
        for id in new {
            let k = pinKey(wins[id]!.pid)
            // 重启电脑后窗口编号会重新用：这个编号记着的是别的程序 → 不是同一个窗口，不算固定
            if let old = pinnedWins[id], old != k { pinnedWins[id] = nil }
            if apps.contains(k), !pinnedWins.values.contains(k), !pinSeen.values.contains(k) {
                pinnedWins[id] = k
                log("pin first window of \(k)")
                if let name = pinnedNames[k] { customNames[id] = name; namedByPin.insert(id) }
            }
            pinSeen[id] = k
        }
    }

    func togglePinned(_ id: CGWindowID) {
        guard let w = wins[id] ?? lastSeen[id] else { return }
        let k = pinKey(w.pid)
        var list = pinnedApps
        if pinnedWins[id] != nil {
            pinnedWins[id] = nil
            // 这个程序没有别的固定着的窗口了 → 以后重新打开也不再自动固定
            if !pinnedWins.values.contains(k) { list.removeAll { $0 == k } }
        } else {
            pinnedWins[id] = k
            if !k.isEmpty, !list.contains(k) { list.append(k) }
        }
        pinnedApps = list
        rememberPinnedName(id)
        log("pinned \(title(id)) = \(pinnedWins[id] != nil)")
        log("pinnedApps = \(list)")
        tick()
    }

    var bundleOf: [pid_t: String] = [:]   // 每个进程号对应的程序编号（例如 com.apple.finder）；进程活着时不会变

    // 进程号 pid 的程序编号；没有编号的程序返回空字符串
    func bundle(_ pid: pid_t) -> String {
        if let b = bundleOf[pid] { return b }
        let id = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? ""
        bundleOf[pid] = id
        return id
    }

    // 屏幕上的窗口里，哪些不挂标签、不进任何组：
    //   1. 窗口的程序在"不挂标签的程序"名单里？
    //      是 → 不挂标签
    //      例：名单里有访达 → 打开"应用程序"文件夹，这个访达窗口头顶没有标签，也不会加入正在用的组
    //   2. 窗口的程序在"衍生窗口不挂标签的程序"名单里，并且这个窗口不是这个程序最早打开、还没关的那个窗口？
    //      是 → 不挂标签
    //      否 → 照常挂标签
    //      最早打开的窗口 = 窗口编号最小的那个（系统给后打开的窗口的编号更大）；只在 WindowTabs 在屏幕上见过、还没关的窗口里比，
    //      所以被藏起来、最小化的主窗口仍然算最早打开的那个
    //      例：名单里有微信 → 微信主窗口照常挂标签 → 在微信里点开一张图片 → 图片窗口头顶没有标签，也不加入任何组
    //          → 把微信主窗口关掉（真的关掉，不是藏起来）→ 图片窗口成了最早打开的窗口，挂上标签
    func tablessWindows() -> Set<CGWindowID> {
        let list = Set(noAutoJoin)
        let derivedList = Set(noTabDerived)
        let pids = Set(wins.values.map { $0.pid }).union(lastSeen.values.map { $0.pid })
        bundleOf = bundleOf.filter { pids.contains($0.key) }
        var out: Set<CGWindowID> = []
        for w in wins.values {
            let id = bundle(w.pid)
            if list.contains(id) || id == "com.apple.SystemPreferences" && list.contains("com.apple.systempreferences") { out.insert(w.id) }
        }
        var first: [pid_t: CGWindowID] = [:]   // 名单里每个程序最早打开、还没关的窗口
        for w in lastSeen.values where derivedList.contains(bundle(w.pid)) { first[w.pid] = min(first[w.pid] ?? w.id, w.id) }
        for w in wins.values {
            if let f = first[w.pid], w.id != f { out.insert(w.id) }
        }
        return out
    }

    // 这个程序可不可以自动加入组：不在上面的名单里
    func allowedToAutoJoin(_ pid: pid_t) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return false }
        if let id = app.bundleIdentifier, noAutoJoin.contains(id) || id == "com.apple.SystemPreferences" && noAutoJoin.contains("com.apple.systempreferences") { return false }
        return true
    }

    // 窗口 id 加入组 g：挪到组的位置、变成一样大，提到最前，成为 active
    func join(_ id: CGWindowID, to g: Group, before: CGWindowID? = nil) {
        guard let w = wins[id], let e = ax.element(w) else { return }
        // 组里同一个程序还有看不见、又不是最小化或隐藏的旧窗口（例如微信点红色按钮藏起来的那个）：新窗口来了，旧标签删掉
        g.members.removeAll { m in
            guard wins[m] == nil, let old = lastSeen[m], old.pid == w.pid else { return false }
            if keepsTab(old) { return false }
            log("drop leftover tab \(title(m))")
            if pinnedWins[m] != nil {   // 旧窗口固定着 → 换成新窗口固定，名字也接着用
                pinnedWins[id] = pinnedWins[m]; pinnedWins[m] = nil
                if customNames[id] == nil { customNames[id] = customNames[m] }
            }
            return true
        }
        g.members.insert(id, at: before.flatMap { g.members.firstIndex(of: $0) } ?? g.members.count)
        if let f = g.frame { axSetFrame(e, f) }
        g.active = id
        g.quietUntil = Date().addingTimeInterval(0.6)
        g.settleUntil = Date().addingTimeInterval(3)
        axRaise(e, pid: w.pid)
    }

    // 最小化后又恢复的窗口 id 放回组 g，排在第 index 个（从 0 数；组里窗口变少了就排最后）：
    // 挪到组的位置、变成一样大，成为 active；窗口刚恢复，已经在最前面，不用再提
    func rejoin(_ id: CGWindowID, to g: Group, at index: Int) {
        guard let w = wins[id] else { return }
        g.members.insert(id, at: min(index, g.members.count))
        if let f = g.frame, !same(w.frame, f, sizeToo: ax.isResizable(w)), let e = ax.element(w) { axSetFrame(e, f) }
        g.active = id
        g.quietUntil = Date().addingTimeInterval(0.6)
    }

    var closing: [CGWindowID: Date] = [:]   // 用户从标签上关掉的窗口，和按下关闭的时间；标签消失后去掉

    // 关闭这些窗口：按每个窗口自己的关闭按钮
    func close(_ ids: [CGWindowID]) {
        for id in ids {
            guard let w = wins[id], let e = ax.element(w) else { log("close: no window \(id)"); continue }
            log("close \(title(id))")
            closing[id] = Date()
            axClose(e)
        }
    }

    // 点标签上的隐藏键"–"：这个程序还有没有别的标签？
    //   有 → 只把这个窗口最小化，它的标签消失，别的标签不动；窗口还原后标签回到原来的位置
    //   没有 → 隐藏这个程序（和 ⌘W、⌘H 一样），标签消失；程序重新显示后标签回到原来的位置
    //   例：便笺开着两张 → 点其中一张的"–" → 只收起这一张，另一张还在
    func hideTab(_ id: CGWindowID) {
        guard let w = wins[id] else { return }
        if otherWindows(pid: w.pid, except: [id]) > 0, let e = ax.element(w),
           AXUIElementSetAttributeValue(e, kAXMinimizedAttribute as CFString, kCFBooleanTrue) == .success {
            log("minimize only \(title(id))")
            return
        }
        hideApp(w.pid)
    }

    // 点标签上的 ×，或者用中键点标签：和 CloseToQuit 点窗口红色 × 一样
    //   1. 按这个窗口自己的关闭按钮，窗口关掉
    //   2. 开关打开着，并且这个程序不是访达？
    //      是 → 过 0.3 秒让这个程序退出（和按 ⌘Q 一样，没保存的文档照常问要不要保存）
    //      否 → 只关窗口，程序继续运行
    func closeTab(_ id: CGWindowID) { closeTabs([id]) }

    // 一次关几个标签（右键菜单的"关闭标签""关闭其他标签""关闭右侧标签""关闭这一组"），和逐个点它们的 × 一样
    func closeTabs(_ ids: [CGWindowID]) {
        var quit: [NSRunningApplication] = []
        for pid in Set(ids.compactMap { wins[$0]?.pid }) {
            // 这个程序除了要关的这些，还有没有别的标签（包括最小化的窗口）：有 → 只关窗口，程序继续运行
            let others = otherWindows(pid: pid, except: Set(ids))
            if others > 0 { log("close only, \(others) other windows left"); continue }
            guard quitOnTabClose, let app = NSRunningApplication(processIdentifier: pid), app.bundleIdentifier != "com.apple.finder" else { continue }
            quit.append(app)
        }
        close(ids)
        if quit.isEmpty { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            for app in quit where !app.isTerminated {
                log("quit \(app.localizedName ?? "")")
                app.terminate()
            }
        }
    }

    // 上一次按 ⌘⇧D 藏起来的程序（进程号），和当时最前面的那个程序；还没按过、或者已经放出来了是 nil
    var groupHiddenByKey: (pids: [pid_t], front: pid_t)?

    // 按了 ⌘⇧D：
    //   上一次按 ⌘⇧D 藏起来的程序里，还有在屏幕上一个窗口都看不到的吗？（直接看屏幕，不问系统"藏没藏"：系统的回答可能不准）
    //     有 → 把这些程序全部重新显示，标签回到原来的组和位置；当时最前面的那个程序回到最前面
    //     没有 → 把当前组（用户最后用过的窗口所在的组）里每个窗口的程序都隐藏，记下这些程序
    //   例：组里是 Obsidian、Chrome、Qoder，正在用 Chrome → 按 ⌘⇧D → 三个程序都藏起来，看得到桌面
    //       → 再按 ⌘⇧D → 三个程序回来，标签栏还是 Obsidian、Chrome、Qoder，Chrome 在最前面
    //   同一个程序在别的组里也有窗口时，那些窗口也会一起藏起来（隐藏是按程序算的）
    func toggleGroupHidden() {
        if let h = groupHiddenByKey,
           h.pids.contains(where: { p in NSRunningApplication(processIdentifier: p) != nil && !wins.values.contains { $0.pid == p } }) {
            groupHiddenByKey = nil
            log("cmd-shift-D show \(h.pids)")
            // 重新显示进程 p 的程序：叫程序自己显示，再用辅助功能把它标成不隐藏（有的程序只认其中一种）
            func show(_ p: pid_t) {
                NSRunningApplication(processIdentifier: p)?.unhide()
                AXUIElementSetAttributeValue(AXUIElementCreateApplication(p), kAXHiddenAttribute as CFString, kCFBooleanFalse)
                // 程序坞里没有图标的程序，藏起时是把窗口最小化的（见 hideApp）→ 把窗口还原
                if NSRunningApplication(processIdentifier: p)?.activationPolicy != .regular { setMinimized(p, false) }
            }
            for p in h.pids where p != h.front { show(p) }
            show(h.front)
            NSRunningApplication(processIdentifier: h.front)?.activate(options: [])
            return
        }
        guard let g = currentGroup, groups.contains(where: { $0 === g }), !g.members.isEmpty else { return }
        var pids: [pid_t] = []
        for m in g.members {
            if let w = wins[m] ?? lastSeen[m], !pids.contains(w.pid), w.pid != getpid() { pids.append(w.pid) }
        }
        guard let first = pids.first else { return }
        let front = g.active.flatMap { (wins[$0] ?? lastSeen[$0])?.pid } ?? first
        groupHiddenByKey = (pids, front)
        log("cmd-shift-D hide \(pids)")
        for p in pids { hideApp(p) }
    }

    // 按了快捷键 n（编号见 registerHotKeys）：当前组切到对应的标签
    func hotKey(_ n: Int) {
        guard let g = currentGroup, groups.contains(where: { $0 === g }), !g.members.isEmpty else { return }
        let count = g.members.count
        let i = g.active.flatMap { g.members.firstIndex(of: $0) } ?? 0
        let target: Int
        switch n {
        case 100: target = (i + 1) % count
        case 101: target = (i - 1 + count) % count
        default:
            guard n - 1 < count else { return }
            target = n - 1
        }
        log("hot key \(n) -> \(title(g.members[target]))")
        focus(g.members[target])
    }

    // 点 × 之后要不要退出程序：看进程 pid 除了 except 里的窗口以外还有几个窗口
    //   一个窗口怎样才算？
    //     它有自己的标签（在某个组里；或者最小化了、标签暂时拿掉了）→ 算
    //     WindowTabs 还没见过它（例如它在别的桌面上，或者一直最小化着），并且它看得见：不是全透明，长宽都有 100 → 算
    //     其他 → 不算：不挂标签的衍生窗口、程序藏在后台的窗口
    //   例：Edge 开着两个窗口、两个标签 → 点其中一个的 × → 只关这一个
    //       微信在"衍生窗口不挂标签的程序"名单里，开着主窗口和看图窗口，只有一个标签 → 点 × → 微信退出
    func otherWindows(pid: pid_t, except: Set<CGWindowID>) -> Int {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &value) == .success,
              let list = value as? [AXUIElement] else { return 0 }
        var n = 0
        for e in list where axString(e, kAXSubroleAttribute) == kAXStandardWindowSubrole {
            var id: CGWindowID = 0
            guard _AXUIElementGetWindow(e, &id) == .success, !except.contains(id) else { continue }
            let tab = awayFrom[id] != nil || groups.contains { $0.members.contains(id) }
            let counts = tab || lastSeen[id] == nil && wins[id] == nil && looksReal(id)
            log("other window \(axString(e, kAXTitleAttribute) ?? "") tab=\(tab) counts=\(counts)")
            if counts { n += 1 }
        }
        return n
    }

    // 窗口看得见：不是全透明，长宽都有 100
    func looksReal(_ id: CGWindowID) -> Bool {
        guard let d = (CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [[String: Any]])?.first,
              let b = d[kCGWindowBounds as String] as? [String: Any], let r = CGRect(dictionaryRepresentation: b as CFDictionary) else { return false }
        return (d[kCGWindowAlpha as String] as? Double ?? 1) > 0 && r.width >= 100 && r.height >= 100
    }

    // 右键标签弹出的菜单
    func menu(for id: CGWindowID) -> NSMenu? {
        nameBox?.finish(save: true)
        guard let g = groups.first(where: { $0.members.contains(id) }), let i = g.members.firstIndex(of: id) else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        // "关闭其他标签""关闭右侧标签"都跳过固定成图标的标签，和浏览器一样；"关闭这一组"全关
        let others = g.members.filter { $0 != id && !isPinned($0) }
        let right = g.members[(i + 1)...].filter { !isPinned($0) }
        menu.addItem(ActionItem.make("关闭标签") { [weak self] in self?.closeTabs([id]) })
        menu.addItem(ActionItem.make("关闭其他标签", enabled: !others.isEmpty) { [weak self] in self?.closeTabs(others) })
        menu.addItem(ActionItem.make("关闭右侧标签", enabled: !right.isEmpty) { [weak self] in self?.closeTabs(right) })
        menu.addItem(ActionItem.make("关闭这一组") { [weak self] in self?.closeTabs(g.members) })
        menu.addItem(.separator())
        menu.addItem(ActionItem.make("重命名标签") { [weak self] in
            // 等菜单完全收起来再放输入框
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { MainActor.assumeIsolated { self?.renameInPlace(id) } }
        })
        menu.addItem(ActionItem.make("恢复原名", enabled: customNames[id] != nil) { [weak self] in
            self?.customNames[id] = nil
            self?.rememberPinnedName(id)
            self?.tick()
        })
        menu.addItem(ActionItem.make(isPinned(id) ? "取消固定" : "固定成图标") { [weak self] in self?.togglePinned(id) })
        menu.addItem(.separator())
        menu.addItem(ActionItem.make("从组里拆出来", enabled: g.members.count > 1) { [weak self] in self?.detach(id) })
        return menu
    }

    // 按住 ⌘ 点标签，或者右键选"重命名标签"：标签变成输入框，现在的名字全选着，直接打字就是新名字
    func renameInPlace(_ id: CGWindowID) {
        nameBox?.finish(save: true)
        guard let g = groups.first(where: { $0.members.contains(id) }), let r = g.panel.bar.nameRect(id) else { return }
        let old = title(id)
        g.panel.bar.hideTip()   // 收起标签下面显示着的旧名字
        log("rename in place \(old) at \(r)")
        nameBox = NameBox(id, name: old, icon: icon(id), frame: r) { [weak self] text in
            guard let self else { return }
            self.nameBox = nil
            self.stripTap.setNameBox(nil)
            guard let text else { return }
            let name = text.trimmingCharacters(in: .whitespaces)
            if name == old { return }   // 没改：窗口自己的标题以后变了，标签照样跟着变
            self.customNames[id] = name.isEmpty ? nil : name
            self.rememberPinnedName(id)
            log("rename -> \(name)")
            self.tick()
        }
        stripTap.setNameBox(CGRect(x: r.minX, y: primaryHeight() - r.maxY, width: r.width, height: r.height))
    }

    // 从组里拆出来：窗口单独成组，摆在组的位置往右下错开 40 像素的地方
    func detach(_ id: CGWindowID) {
        guard let src = groups.first(where: { $0.members.contains(id) }), src.members.count > 1,
              let w = wins[id], let e = ax.element(w), let f = src.frame else { return }
        log("detach by menu \(title(id))")
        src.members.removeAll { $0 == id }
        if src.active == id { src.active = nil }
        let g = makeGroup([id])
        // 往右下错开 40；超出屏幕（或伸到程序坞下面）时：能改大小的窗口缩小到刚好放得下，不能改的往回挪
        var to = f.offsetBy(dx: 40, dy: 40)
        if let sc = NSScreen.screens.first(where: { $0.frame.contains(NSPoint(x: f.midX, y: primaryHeight() - f.midY)) }) {
            let right = sc.visibleFrame.maxX, bottom = primaryHeight() - sc.visibleFrame.minY
            if ax.isResizable(w), right - to.minX >= 300, bottom - to.minY >= 200 {
                to.size = CGSize(width: min(to.width, right - to.minX), height: min(to.height, bottom - to.minY))
            } else {
                to.origin.x = max(sc.visibleFrame.minX, min(to.minX, right - to.width))
                to.origin.y = max(f.minY, min(to.minY, bottom - to.height))
            }
        }
        g.frame = to
        groups.append(g)
        if let gf = g.frame { axSetFrame(e, gf) }
        axRaise(e, pid: w.pid)
        g.quietUntil = Date().addingTimeInterval(0.6)
        tick()
    }

    // 把各组的情况写进 /tmp/windowtabs-state.json，测试脚本靠它找标签的位置
    func writeState() {
        var out: [[String: Any]] = []
        for g in groups {
            var tabs: [[String: Any]] = []
            let tw = g.panel.bar.tabWidth
            let bar = g.panel.bar
            for (i, id) in g.members.enumerated() {
                let wf = wins[id]?.frame ?? .zero
                tabs.append([
                    "title": title(id),
                    "shown": wins[id] != nil,
                    "win": [Double(wf.minX), Double(wf.minY), Double(wf.width), Double(wf.height)],
                    "x": Double(g.barRect.minX + bar.tabX(i)), "y": Double(g.barRect.minY),
                    "w": Double(TabBarView.width(fixedWidth(id), tw)), "h": Double(g.barRect.height),
                    "pinned": isPinned(id),
                ])
            }
            var frame: [String: Double] = [:]
            if let a = g.active, let fw = wins[a] {
                frame = ["x": fw.frame.minX, "y": fw.frame.minY, "w": fw.frame.width, "h": fw.frame.height]
            }
            // 标签栏实际停在哪（左上角为原点），用来核对系统有没有把它挪走
            let pf = g.panel.frame
            let panel = [Double(pf.minX), Double(primaryHeight() - pf.maxY), Double(pf.width), Double(pf.height)]
            // 组自己记的位置和大小（点标签时窗口被摆到这里）
            let gf = g.frame ?? .zero
            let group = [Double(gf.minX), Double(gf.minY), Double(gf.width), Double(gf.height)]
            out.append(["active": g.active.map { title($0) } ?? "", "tabs": tabs, "frame": frame, "group": group, "panel": panel, "visible": g.panel.isVisible])
        }
        guard let data = try? JSONSerialization.data(withJSONObject: ["groups": out], options: [.sortedKeys, .prettyPrinted]),
              let s = String(data: data, encoding: .utf8), s != lastState else { return }
        lastState = s
        try? s.write(toFile: "/tmp/windowtabs-state.json", atomically: true, encoding: .utf8)
    }
}

// MARK: - 程序入口：菜单栏图标 + 申请辅助功能权限

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var listMenu: NSMenu?
    var derivedMenu: NSMenu?

    // 每次打开"不挂标签的程序"或"衍生窗口不挂标签的程序"时，按对应的名单重新列一遍
    func menuNeedsUpdate(_ menu: NSMenu) {
        let c = controller
        if menu === listMenu {
            fill(menu, list: c.noAutoJoin) { c.toggleNoAutoJoin($0) }
        } else if menu === derivedMenu {
            fill(menu, list: c.noTabDerived) { c.toggleNoTabDerived($0) }
        }
    }

    // 把名单 list 列进菜单 menu：
    //   上面：已经在名单里的程序，打勾；点一下就从名单里去掉
    //   中间：正在运行、不在名单里的程序；点一下加进名单
    //   最下面："选择其他程序…"，在"应用程序"文件夹里挑一个加进名单
    // 点了哪个程序，就用这个程序的编号调用 toggle
    func fill(_ menu: NSMenu, list: [String], toggle: @escaping (String) -> Void) {
        menu.removeAllItems()
        menu.autoenablesItems = false
        func name(_ id: String) -> String {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
            }
            return id
        }
        func icon(_ id: String) -> NSImage? {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
            let img = NSWorkspace.shared.icon(forFile: url.path)
            img.size = NSSize(width: 16, height: 16)
            return img
        }
        for id in list {
            let item = ActionItem.make(name(id)) { toggle(id) }
            item.state = .on
            item.image = icon(id)
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let header = NSMenuItem(title: "正在运行的程序（点一下加进列表）", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        let running = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil && !list.contains($0.bundleIdentifier!) }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
        for app in running {
            let id = app.bundleIdentifier!
            let item = ActionItem.make(app.localizedName ?? id) { toggle(id) }
            if let img = app.icon?.copy() as? NSImage { img.size = NSSize(width: 16, height: 16); item.image = img }
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(ActionItem.make("选择其他程序…") {
            NSApp.activate(ignoringOtherApps: true)
            let panel = NSOpenPanel()
            panel.directoryURL = URL(fileURLWithPath: "/Applications")
            panel.allowedContentTypes = [.applicationBundle]
            panel.allowsMultipleSelection = true
            panel.prompt = "加进列表"
            if panel.runModal() == .OK {
                for url in panel.urls {
                    if let id = Bundle(url: url)?.bundleIdentifier, !list.contains(id) { toggle(id) }
                }
            }
        })
    }

    let controller: Controller
    var status: NSStatusItem?

    override init() {
        controller = Controller()
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 问别的程序（窗口在哪、把窗口提到最前）最多等 0.3 秒；系统默认等 6 秒，那个程序一忙，所有标签栏都跟着卡住
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.3)
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "rectangle.stack", accessibilityDescription: "WindowTabs")
        let menu = NSMenu()
        menu.autoenablesItems = false
        // 没有辅助功能权限时：菜单栏图标换成三角感叹号，菜单最上面多一行，点了打开「系统设置」的辅助功能页
        //   有权限时：图标是叠在一起的方块，这一行藏起来
        let trustItem = ActionItem.make("没有辅助功能权限：点这里打开设置") {
            if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(u) }
        }
        trustItem.isHidden = true
        menu.addItem(trustItem)
        controller.onTrustChange = { [weak item, weak trustItem] ok in
            item?.button?.image = NSImage(systemSymbolName: ok ? "rectangle.stack" : "exclamationmark.triangle",
                                          accessibilityDescription: ok ? "WindowTabs" : "WindowTabs 没有辅助功能权限")
            trustItem?.isHidden = ok
        }
        let joinItem = ActionItem.make("新打开的程序加入当前组") {}
        joinItem.state = controller.autoJoin ? .on : .off
        joinItem.handler = { [weak self, weak joinItem] in
            guard let self else { return }
            self.controller.autoJoin.toggle()
            joinItem?.state = self.controller.autoJoin ? .on : .off
        }
        menu.addItem(joinItem)
        let quitItem = ActionItem.make("点标签上的 × 时退出程序") {}
        quitItem.state = controller.quitOnTabClose ? .on : .off
        quitItem.handler = { [weak self, weak quitItem] in
            guard let self else { return }
            self.controller.quitOnTabClose.toggle()
            quitItem?.state = self.controller.quitOnTabClose ? .on : .off
        }
        menu.addItem(quitItem)
        let dockItem = ActionItem.make("点程序坞图标切换显示和隐藏") {}
        dockItem.state = controller.dockToggle ? .on : .off
        dockItem.handler = { [weak self, weak dockItem] in
            guard let self else { return }
            self.controller.dockToggle.toggle()
            dockItem?.state = self.controller.dockToggle ? .on : .off
        }
        menu.addItem(dockItem)
        let listItem = NSMenuItem(title: "不挂标签的程序", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        sub.delegate = self
        listItem.submenu = sub
        menu.addItem(listItem)
        listMenu = sub
        let derivedItem = NSMenuItem(title: "衍生窗口不挂标签的程序", action: nil, keyEquivalent: "")
        let derivedSub = NSMenu()
        derivedSub.delegate = self
        derivedItem.submenu = derivedSub
        menu.addItem(derivedItem)
        derivedMenu = derivedSub
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 WindowTabs", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        status = item

        let trusted = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        log("start trusted=\(trusted)")
        controller.start()
        controller.startDockWatch()
        controller.startStripTap()
        registerHotKeys(controller)
        startCmdWTap()
    }
}

@main
@MainActor
enum Main {
    static var delegate: AppDelegate?

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let d = AppDelegate()
        delegate = d
        app.delegate = d
        app.run()
    }
}

// 拖动时跟着鼠标走的半透明标签：系统默认会把窗口挡在菜单栏下面，拖到屏幕最顶上时标签就对不准鼠标；原样保留程序给的位置
// 改名用的输入框：盖在标签上的一个小窗口，能接收打字，但不会把 WindowTabs 叫到最前面，正在用的程序还在最前面
//   回车 → 用新名字；esc → 不改；点别的地方 → 用新名字；清空再回车 → 恢复原名
final class NameBox: NSPanel, NSTextFieldDelegate {
    let id: CGWindowID                          // 给哪个窗口的标签改名
    let field = NSTextField()
    private var done: ((String?) -> Void)?      // 结束时调用一次：传入新名字；不改时传入 nil

    init(_ id: CGWindowID, name: String, icon: NSImage?, frame: NSRect, done: @escaping (String?) -> Void) {
        self.id = id
        self.done = done
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        level = NSWindow.Level(rawValue: Controller.bandLevel.rawValue + 1)
        let back = NSView(frame: NSRect(origin: .zero, size: frame.size))
        back.wantsLayer = true
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        back.layer?.backgroundColor = NSColor(white: dark ? 0.12 : 1, alpha: 1).cgColor
        back.layer?.cornerRadius = 6
        back.layer?.borderWidth = 2
        back.layer?.borderColor = NSColor.controlAccentColor.cgColor
        // 左边照样放程序的图标，图标和名字的位置都和标签上的一样；没有图标时名字从最左边开始
        var x: CGFloat = 6
        if let icon {
            let pic = NSImageView(frame: NSRect(x: 7, y: (frame.height - 16) / 2, width: 16, height: 16))
            pic.imageScaling = .scaleProportionallyUpOrDown
            pic.image = icon
            back.addSubview(pic)
            x = 26
        }
        field.frame = NSRect(x: x, y: (frame.height - 16) / 2, width: frame.width - x - 6, height: 16)
        field.font = .systemFont(ofSize: 12)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.stringValue = name
        field.delegate = self
        back.addSubview(field)
        contentView = back
        makeKeyAndOrderFront(nil)
        field.selectText(nil)
    }

    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    // 正在用输入法拼字，还没选字
    var composing: Bool { (field.currentEditor() as? NSTextView)?.hasMarkedText() ?? false }

    func finish(save: Bool) {
        guard let d = done else { return }
        done = nil
        let name = field.stringValue
        orderOut(nil)
        d(save ? name : nil)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.insertNewline(_:)): finish(save: true)
        case #selector(NSResponder.cancelOperation(_:)): finish(save: false)
        default: return false
        }
        return true
    }

    override func resignKey() {
        super.resignKey()
        finish(save: true)
    }

    // WindowTabs 没有"编辑"菜单，⌘A ⌘C ⌘V ⌘X ⌘Z 要自己接
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command, let t = field.currentEditor() else {
            return super.performKeyEquivalent(with: event)
        }
        switch event.charactersIgnoringModifiers {
        case "a": t.selectAll(nil)
        case "c": t.copy(nil)
        case "v": t.paste(nil)
        case "x": t.cut(nil)
        case "z": t.undoManager?.undo()
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }
}

final class GhostPanel: NSPanel {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}
