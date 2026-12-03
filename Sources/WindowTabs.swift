// WindowTabs for Mac
// 给屏幕上每个窗口的头顶挂一排标签；把一个窗口的标签拖到另一个窗口的标签上，
// 两个窗口就叠在同一个位置、共用一排标签；点哪个标签，哪个窗口就到最前面。
//
// 程序每 0.1 秒做一次 tick()，按时间顺序：
//   1. scan() 列出屏幕上所有普通窗口（位置、大小、前后顺序）
//   2. 已经关掉的窗口从它所在的组里删掉；新出现的窗口各自成为只有一个成员的组
//   3. 每个组只有一个窗口（active）摆在组的位置上，其余窗口挪到屏幕右下角藏起来；
//      点哪个标签，哪个窗口就摆回组的位置上
//   4. 把这个组的标签栏放到 active 窗口头顶

import Cocoa
import ApplicationServices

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
    if let v = AXValueCreate(.cgPoint, &origin) { AXUIElementSetAttributeValue(e, kAXPositionAttribute as CFString, v) }
    if let v = AXValueCreate(.cgSize, &size) { AXUIElementSetAttributeValue(e, kAXSizeAttribute as CFString, v) }
    // 先改大小可能把窗口推出屏幕边缘被系统挪回来，所以位置再设一次
    if let v = AXValueCreate(.cgPoint, &origin) { AXUIElementSetAttributeValue(e, kAXPositionAttribute as CFString, v) }
}

func axSetOrigin(_ e: AXUIElement, _ p: CGPoint) {
    var origin = p
    if let v = AXValueCreate(.cgPoint, &origin) { AXUIElementSetAttributeValue(e, kAXPositionAttribute as CFString, v) }
}

func axRaise(_ e: AXUIElement, pid: pid_t) {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    AXUIElementSetAttributeValue(e, kAXMainAttribute as CFString, kCFBooleanTrue)
    AXUIElementPerformAction(e, kAXRaiseAction as CFString)
}

@MainActor
final class AXCache {
    private var elements: [CGWindowID: AXUIElement] = [:]
    private var standard: [CGWindowID: Bool] = [:]
    private var missedAt: [CGWindowID: Date] = [:]

    // 按窗口编号找到辅助功能接口里的窗口对象；找不到时 2 秒内不再重找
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
        let s = axString(e, kAXSubroleAttribute) == kAXStandardWindowSubrole
        standard[w.id] = s
        return s
    }

    func keepOnly(_ ids: Set<CGWindowID>) {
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
}

@MainActor
final class TabBarView: NSView {
    var items: [TabItem] = [] { didSet { needsDisplay = true } }
    var tabWidth: CGFloat = 160 { didSet { needsDisplay = true } }
    var onClick: ((CGWindowID) -> Void)?
    var onDrop: ((CGWindowID, NSPoint) -> Void)?
    var onDragMove: ((CGWindowID, NSPoint) -> Void)?

    private var downIndex: Int?
    private var downPoint = NSPoint.zero
    private var dragging = false
    private var ghost: NSPanel?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func tabRect(_ i: Int) -> NSRect {
        NSRect(x: CGFloat(i) * tabWidth, y: 0, width: tabWidth - 2, height: bounds.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        for (i, item) in items.enumerated() {
            let r = tabRect(i)
            let path = NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6)
            let fill = item.active ? NSColor(white: 0.97, alpha: 1) : NSColor(white: 0.80, alpha: 1)
            fill.setFill()
            path.fill()
            NSRect(x: r.minX, y: r.minY, width: r.width, height: r.height / 2).fill()  // 下边两个角做成直角
            NSColor(white: 0.55, alpha: 1).setStroke()
            path.lineWidth = 0.5
            path.stroke()

            var textX = r.minX + 8
            if let icon = item.icon {
                icon.draw(in: NSRect(x: r.minX + 7, y: r.midY - 8, width: 16, height: 16))
                textX = r.minX + 28
            }
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingTail
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 12, weight: item.active ? .semibold : .regular),
                .foregroundColor: NSColor.black,
                .paragraphStyle: style,
            ]
            let textRect = NSRect(x: textX, y: r.midY - 8, width: max(0, r.maxX - 8 - textX), height: 16)
            (item.title as NSString).draw(in: textRect, withAttributes: attrs)
        }
    }

    private func index(at p: NSPoint) -> Int? {
        let i = Int(p.x / tabWidth)
        return (i >= 0 && i < items.count) ? i : nil
    }

    // 按下标签后，每 0.02 秒看一次鼠标：
    //   鼠标键还按着，且离按下的位置超过 4 像素 → 算拖动，半透明标签跟着鼠标走
    //   鼠标键松开了 → 拖动过就算"放下"（交给 onDrop），没拖动过就算"点击"（交给 onClick）
    // 不靠系统发来的"拖动""松开"消息，这些消息在有的 macOS 版本里发不到不在前台的程序
    private var tracker: Timer?

    override func mouseDown(with event: NSEvent) {
        downIndex = index(at: convert(event.locationInWindow, from: nil))
        downPoint = NSEvent.mouseLocation
        dragging = false
        log("mouseDown index=\(downIndex.map(String.init) ?? "nil")")
        tracker?.invalidate()
        let t = Timer(timeInterval: 0.02, target: self, selector: #selector(track), userInfo: nil, repeats: true)
        RunLoop.main.add(t, forMode: .common)
        tracker = t
    }

    override func mouseDragged(with event: NSEvent) { track() }

    override func mouseUp(with event: NSEvent) { finish() }

    @objc private func track() {
        guard let i = downIndex, i < items.count else { return }
        if NSEvent.pressedMouseButtons & 1 == 0 { finish(); return }
        let now = NSEvent.mouseLocation
        if !dragging, hypot(now.x - downPoint.x, now.y - downPoint.y) > 4 {
            dragging = true
            showGhost(items[i])
        }
        ghost?.setFrameOrigin(NSPoint(x: now.x - 30, y: now.y - bounds.height / 2))
        if dragging { onDragMove?(items[i].id, now) }
    }

    private func finish() {
        tracker?.invalidate()
        tracker = nil
        defer { downIndex = nil; dragging = false }
        guard let i = downIndex, i < items.count else { return }
        let id = items[i].id
        log("finish dragging=\(dragging)")
        if dragging {
            ghost?.orderOut(nil)
            ghost = nil
            onDrop?(id, NSEvent.mouseLocation)
        } else {
            onClick?(id)
        }
    }

    // 拖动时跟着鼠标走的半透明标签
    private func showGhost(_ item: TabItem) {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: tabWidth, height: bounds.height),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.ignoresMouseEvents = true
        panel.alphaValue = 0.85
        let view = TabBarView(frame: NSRect(x: 0, y: 0, width: tabWidth, height: bounds.height))
        view.tabWidth = tabWidth
        view.items = [TabItem(id: item.id, title: item.title, icon: item.icon, active: true)]
        panel.contentView = view
        panel.orderFront(nil)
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
        collectionBehavior = [.managed, .ignoresCycle, .fullScreenAuxiliary]
        contentView = bar
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

// MARK: - 组：共用一排标签的几个窗口
// 只有 active 这个窗口摆在组的位置（frame）上；其余窗口挪到屏幕右下角藏起来。
// 这样拖动 active 窗口时，没有别的窗口需要跟着走。

@MainActor
final class Group {
    var members: [CGWindowID]
    var active: CGWindowID?          // 摆在组的位置上、显示出来的那个窗口；新建的组里是唯一的成员
    var frame: CGRect?               // 组的位置和大小，左上角为原点；跟着 active 窗口的位置和大小走
    var quietUntil = Date.distantPast // 程序自己刚换过 active 窗口；到这个时间之前，不根据窗口前后顺序再换
    var parkedAt: [CGWindowID: Date] = [:]  // 每个藏起来的窗口上次被挪去右下角的时间
    var barRect = CGRect.zero        // 标签栏的位置，左上角为原点
    var lastOrder: (CGWindowID, Int)?
    let panel: TabBarPanel

    init(_ members: [CGWindowID]) {
        self.members = members
        active = members.first
        panel = TabBarPanel()
    }
}

// MARK: - 主控制

@MainActor
final class Controller: NSObject {
    let ax: AXCache
    var groups: [Group] = []
    var wins: [CGWindowID: Win] = [:]
    var titles: [CGWindowID: (String, Date)] = [:]
    var roomTries: [CGWindowID: Int] = [:]   // 每个窗口被往下挪过几次
    var lastState = ""
    let myPid = getpid()
    let tabHeight: CGFloat = 26
    var timer: Timer?
    let highlight: NSPanel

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
        let t = Timer(timeInterval: 0.1, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func scan() -> [CGWindowID: Win] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return [:] }
        var out: [CGWindowID: Win] = [:]
        var z = 0
        for d in list {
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

    @objc func tick() {
        guard AXIsProcessTrusted() else { return }
        wins = scan()
        ax.keepOnly(Set(wins.keys))
        roomTries = roomTries.filter { wins[$0.key] != nil }

        for g in groups { g.members.removeAll { wins[$0] == nil } }
        for g in groups where g.members.isEmpty { g.panel.orderOut(nil) }
        groups.removeAll { $0.members.isEmpty }

        let known = Set(groups.flatMap { $0.members })
        for id in wins.keys.sorted() where !known.contains(id) { groups.append(makeGroup([id])) }

        for g in groups { update(g) }
        writeState()
    }

    func makeGroup(_ members: [CGWindowID]) -> Group {
        let g = Group(members)
        g.frame = members.first.flatMap { wins[$0]?.frame }
        g.panel.bar.onClick = { [weak self] id in self?.focus(id) }
        g.panel.bar.onDragMove = { [weak self] id, point in self?.hover(id, at: point) }
        g.panel.bar.onDrop = { [weak self] id, point in self?.drop(id, at: point) }
        return g
    }

    // 每次 tick() 对每个组按顺序做：
    //   1. active 窗口被关掉了？ → 组里第一个窗口成为 active，摆到组的位置上
    //   2. 别的组员跑到了 active 窗口前面（例如在程序坞里点了它的程序）？ → 它成为 active，摆到组的位置上
    //   3. active 窗口被移动或缩放过？ → 组的位置跟着改
    //   4. 不是 active 的组员还没在右下角？ → 挪过去（同一个窗口 1 秒内只挪一次）
    //   5. 把标签栏放到 active 窗口头顶
    func update(_ g: Group) {
        let ms = g.members.compactMap { wins[$0] }
        guard let first = ms.first else { return }
        let quiet = Date() < g.quietUntil

        if g.active.flatMap({ wins[$0] }) == nil || !g.members.contains(g.active!) {
            show(g, first.id, raise: false)
            return
        }
        guard let front = wins[g.active!] else { return }

        if !quiet, let other = ms.filter({ $0.id != front.id }).min(by: { $0.z < $1.z }), other.z < front.z {
            log("came to front \(title(other.id))")
            show(g, other.id, raise: false)
            return
        }

        if !quiet, g.frame != front.frame, !isParked(front.frame) { g.frame = front.frame }

        if !quiet {
            for m in ms where m.id != front.id && !isParked(m.frame) {
                if let t = g.parkedAt[m.id], Date().timeIntervalSince(t) < 1 { continue }
                park(m)
                g.parkedAt[m.id] = Date()
            }
        }
        layoutBar(g, front: front)
    }

    // 把窗口 id 摆到组的位置上、成为 active；原来的 active 窗口挪去右下角
    func show(_ g: Group, _ id: CGWindowID, raise: Bool) {
        guard let w = wins[id], let e = ax.element(w) else { return }
        let old = g.active
        if let f = g.frame { axSetFrame(e, f) } else { g.frame = w.frame }
        if raise { axRaise(e, pid: w.pid) }
        g.active = id
        g.quietUntil = Date().addingTimeInterval(0.6)
        if let o = old, o != id, g.members.contains(o), let ow = wins[o] {
            park(ow)
            g.parkedAt[o] = Date()
        }
    }

    // 右下角：窗口左上角放在屏幕可用区域右下角往里 1 像素的地方，整个窗口几乎都在屏幕外
    func parkPoint() -> CGPoint {
        guard let s = NSScreen.screens.first else { return .zero }
        let vf = s.visibleFrame
        return CGPoint(x: vf.maxX - 1, y: primaryHeight() - vf.minY - 1)
    }

    func isParked(_ f: CGRect) -> Bool {
        let p = parkPoint()
        return f.minX >= p.x - 150 && f.minY >= p.y - 150
    }

    func park(_ w: Win) {
        guard let e = ax.element(w) else { return }
        axSetOrigin(e, parkPoint())
    }

    // 退出时：藏起来的窗口都摆回组的位置上
    func restoreAll() {
        for g in groups {
            guard let f = g.frame else { continue }
            for id in g.members where id != g.active {
                if let w = wins[id], let e = ax.element(w) { axSetFrame(e, f) }
            }
        }
    }

    // 标签栏总是放在当前窗口的正上方，不压窗口自己的内容：
    //   窗口上方有空位？
    //     有 → 标签栏放在窗口上方
    //     没有（例如窗口贴着菜单栏），且这个窗口被挪过不到 3 次 → 把窗口往下挪一个标签的高度、
    //       高度减少同样多，腾出空位；下一次 tick() 再放标签栏
    //     没有，且已经挪过 3 次还是没空位（例如全屏窗口挪不动） → 不显示标签栏
    //   例：Edge 窗口顶边贴着菜单栏下沿（y = 25）→ 窗口被挪到 y = 51、高度少 26 → 标签栏放在 y = 25 到 51 之间
    func layoutBar(_ g: Group, front: Win) {
        let f = front.frame
        let top = visibleTop(of: f)
        if f.minY - tabHeight >= top - 1 {
            roomTries[front.id] = 0
        } else {
            let tries = roomTries[front.id, default: 0]
            g.panel.orderOut(nil)
            g.lastOrder = nil
            g.barRect = .zero
            if tries < 3, let e = ax.element(front) {
                roomTries[front.id] = tries + 1
                let newTop = top + tabHeight
                let moved = CGRect(x: f.minX, y: newTop, width: f.width, height: max(100, f.maxY - newTop))
                log("make room \(title(front.id)) \(f) -> \(moved)")
                axSetFrame(e, moved)
            }
            return
        }

        let n = CGFloat(g.members.count)
        let tabW = floor(min(200, max(60, max(80, f.width - 12) / n)))
        let rect = CGRect(x: f.minX + 6, y: f.minY - tabHeight, width: tabW * n, height: tabHeight)
        g.barRect = rect

        let items = g.members.map { id in
            TabItem(id: id, title: title(id), icon: icon(id), active: id == front.id)
        }
        let bar = g.panel.bar
        if bar.tabWidth != tabW { bar.tabWidth = tabW }
        if bar.items != items { bar.items = items }
        let r = toAppKit(rect)
        if g.panel.frame != r { g.panel.setFrame(r, display: true) }

        // 标签栏只比自己的窗口高一层：被别的窗口挡住时，标签栏也一起被挡住
        if !g.panel.isVisible || g.lastOrder?.0 != front.id || g.lastOrder?.1 != front.z {
            g.panel.order(.above, relativeTo: Int(front.id))
            g.lastOrder = (front.id, front.z)
        }
    }

    // 窗口所在屏幕上，菜单栏下沿的 y 值（左上角为原点）
    func visibleTop(of f: CGRect) -> CGFloat {
        let center = NSPoint(x: f.midX, y: primaryHeight() - f.midY)
        let screen = NSScreen.screens.first { $0.frame.contains(center) } ?? NSScreen.main
        guard let s = screen else { return 0 }
        return primaryHeight() - s.visibleFrame.maxY
    }

    func title(_ id: CGWindowID) -> String {
        if let cached = titles[id], Date().timeIntervalSince(cached.1) < 1 { return cached.0 }
        var t = ""
        if let w = wins[id], let e = ax.element(w) { t = axString(e, kAXTitleAttribute) ?? "" }
        if t.isEmpty, let w = wins[id] { t = NSRunningApplication(processIdentifier: w.pid)?.localizedName ?? "窗口" }
        titles[id] = (t, Date())
        return t
    }

    func icon(_ id: CGWindowID) -> NSImage? {
        guard let w = wins[id] else { return nil }
        return NSRunningApplication(processIdentifier: w.pid)?.icon
    }

    // 点标签：这个标签的窗口摆到组的位置上、提到最前面；原来显示的窗口挪去右下角
    func focus(_ id: CGWindowID) {
        guard let g = groups.first(where: { $0.members.contains(id) }), let w = wins[id], let e = ax.element(w) else { return }
        log("click \(title(id))")
        if g.active == id { axRaise(e, pid: w.pid) } else { show(g, id, raise: true) }
        tick()
    }

    // 落点在哪个组上：别的组的标签栏上，或那个组 active 窗口的标题栏上；几个组都符合时取最靠前的
    func target(for id: CGWindowID, at p: CGPoint) -> Group? {
        var best: (Group, Int)?
        for g in groups where !g.members.contains(id) {
            guard let a = g.active, let fw = wins[a] else { continue }
            let titleBar = CGRect(x: fw.frame.minX, y: fw.frame.minY, width: fw.frame.width, height: 32)
            if g.barRect.insetBy(dx: -8, dy: -8).contains(p) || titleBar.contains(p) {
                if best == nil || fw.z < best!.1 { best = (g, fw.z) }
            }
        }
        return best?.0
    }

    // 拖着标签移动时：经过哪个组，就给那个组的窗口和标签栏罩上蓝色；没经过任何组就收起蓝色
    func hover(_ id: CGWindowID, at point: NSPoint) {
        guard let g = target(for: id, at: toTopLeft(point)), let a = g.active, let fw = wins[a] else {
            highlight.orderOut(nil)
            return
        }
        let r = toAppKit(fw.frame.union(g.barRect))
        if highlight.frame != r { highlight.setFrame(r, display: true) }
        if !highlight.isVisible { highlight.orderFront(nil) }
    }

    // 松开拖动的标签：
    //   落点在别的组上？
    //     是 → 被拖的窗口加入那个组，摆到那个组的位置上、提到最前；那个组原来显示的窗口挪去右下角
    //     否，且被拖的窗口原来在多窗口的组里 → 它离开原来的组，单独成组，摆到落点下方
    //     否，且被拖的窗口原来就单独一组 → 窗口挪到落点下方
    //   被拖的窗口原来是它那个组显示的窗口、组里还有别的窗口时 → 组里第一个窗口摆回组的位置上
    func drop(_ id: CGWindowID, at point: NSPoint) {
        highlight.orderOut(nil)
        guard let src = groups.first(where: { $0.members.contains(id) }),
              let w = wins[id], let e = ax.element(w) else { return }
        let p = toTopLeft(point)
        let size = src.frame?.size ?? w.frame.size
        let target = target(for: id, at: p)

        if target == nil && src.members.count == 1 {
            log("move \(title(id)) drop=\(p)")
            axSetOrigin(e, CGPoint(x: p.x - 30, y: p.y + tabHeight / 2))
            axRaise(e, pid: w.pid)
            tick()
            return
        }

        src.members.removeAll { $0 == id }
        src.parkedAt[id] = nil
        if src.active == id, let next = src.members.first { show(src, next, raise: false) }

        if let t = target {
            log("join \(title(id)) -> \(t.active.map { title($0) } ?? "")")
            t.members.append(id)
            show(t, id, raise: true)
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

    // 把各组的情况写进 /tmp/windowtabs-state.json，测试脚本靠它找标签的位置
    func writeState() {
        var out: [[String: Any]] = []
        for g in groups {
            var tabs: [[String: Any]] = []
            let tw = g.panel.bar.tabWidth
            for (i, id) in g.members.enumerated() {
                tabs.append([
                    "title": title(id),
                    "x": Double(g.barRect.minX + CGFloat(i) * tw), "y": Double(g.barRect.minY),
                    "w": Double(tw), "h": Double(g.barRect.height),
                ])
            }
            var frame: [String: Double] = [:]
            if let a = g.active, let fw = wins[a] {
                frame = ["x": fw.frame.minX, "y": fw.frame.minY, "w": fw.frame.width, "h": fw.frame.height]
            }
            out.append(["active": g.active.map { title($0) } ?? "", "tabs": tabs, "frame": frame])
        }
        guard let data = try? JSONSerialization.data(withJSONObject: ["groups": out], options: [.sortedKeys, .prettyPrinted]),
              let s = String(data: data, encoding: .utf8), s != lastState else { return }
        lastState = s
        try? s.write(toFile: "/tmp/windowtabs-state.json", atomically: true, encoding: .utf8)
    }
}

// MARK: - 程序入口：菜单栏图标 + 申请辅助功能权限

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let controller: Controller
    var status: NSStatusItem?

    override init() {
        controller = Controller()
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "rectangle.stack", accessibilityDescription: "WindowTabs")
        let menu = NSMenu()
        menu.addItem(withTitle: "退出 WindowTabs", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        status = item

        let trusted = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        log("start trusted=\(trusted)")
        controller.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.restoreAll()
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
