import SwiftUI

/// macOS 12 and 13: stand-ins for the parts of SwiftUI that arrived with macOS 14. From 14 on the system's own are used, exactly as before.
/// In test copies `--old` uses the stand-ins on any macOS, to look at them here.
enum Old {
    static let pretend = CommandLine.arguments.contains("--old") && Bundle.main.bundleIdentifier != "local.modefinder"
    static func activate() { if #available(macOS 14, *) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps: true) } }
    /// Symbols added after macOS 12 would be drawn as nothing.
    static func icon(_ new: String, _ old: String) -> String { if #available(macOS 13, *), !pretend { return new } else { return old } }
}
enum Edge2 { case bottom, trailing }
enum Press { case up, down, space
    var code: UInt16 { switch self { case .up: 126; case .down: 125; case .space: 49 } }
}

extension View {
    /// `onChange` without arguments; with `initial` also when the view appears.
    @ViewBuilder func changed<V: Equatable>(of v: V, initial: Bool = false, _ f: @escaping () -> Void) -> some View {
        if #available(macOS 14, *), !Old.pretend { onChange(of: v, initial: initial) { f() } }
        else { onChange(of: v) { _ in f() }.onAppear { if initial { f() } } }
    }
    /// A key pressed while this view has the keyboard; the function says whether it was used.
    @ViewBuilder func pressed(_ k: Press, _ f: @escaping () -> Bool) -> some View {
        if #available(macOS 14, *), !Old.pretend { onKeyPress(k == .up ? .upArrow : k == .down ? .downArrow : .space) { f() ? .handled : .ignored } }
        else { background(KeyEar(key: k, act: f)) }
    }
    @ViewBuilder func groupedForm() -> some View {
        if #available(macOS 14, *), !Old.pretend { formStyle(.grouped) } else { padding(20).frame(maxWidth: .infinity, alignment: .leading) }
    }
    @ViewBuilder func clearList() -> some View { if #available(macOS 13, *), !Old.pretend { scrollContentBackground(.hidden) } else { self } }
    /// Where the pointer is, nil outside.
    @ViewBuilder func pointing(_ f: @escaping (CGPoint?) -> Void) -> some View {
        if #available(macOS 13, *), !Old.pretend { onContinuousHover { if case .active(let q) = $0 { f(q) } else { f(nil) } } } else { background(PointerEar(told: f)) }
    }
    /// Clicks with their place: `last` gives the pointer's place where the system does not tell it.
    @ViewBuilder func clicked(_ n: Int, last: @escaping () -> CGPoint?, _ f: @escaping (CGPoint) -> Void) -> some View {
        if #available(macOS 13, *), !Old.pretend { simultaneousGesture(SpatialTapGesture(count: n).onEnded { f($0.location) }) }
        else { simultaneousGesture(TapGesture(count: n).onEnded { if let p = last() { f(p) } }) }
    }
}

/// Title on the left, contents on the right, in a form.
struct Line<C: View>: View {
    let title: String, content: C
    init(_ t: String, @ViewBuilder _ c: () -> C) { title = t; content = c() }
    var body: some View {
        if #available(macOS 14, *), !Old.pretend { LabeledContent(title) { content } } else { HStack { Text(title); Spacer(minLength: 12); content } }
    }
}
/// A scrolling view that starts from its end and stays there while new contents arrive, unless the user has gone back.
struct Tail<C: View>: View {
    let side: Edge2, content: C
    init(_ s: Edge2 = .bottom, @ViewBuilder _ c: () -> C) { side = s; content = c() }
    var body: some View {
        if #available(macOS 14, *), !Old.pretend { ScrollView(side == .bottom ? .vertical : .horizontal) { content }.defaultScrollAnchor(side == .bottom ? .bottom : .trailing) }
        else { ScrollView(side == .bottom ? .vertical : .horizontal) { content.background(Follower(side: side)) } }
    }
}
/// Opens the settings.
struct SettingsButton<C: View>: View {
    let before: () -> Void, label: C
    init(before: @escaping () -> Void, @ViewBuilder label: () -> C) { self.before = before; self.label = label() }
    var body: some View {
        if #available(macOS 14, *), !Old.pretend { SettingsLink { label }.simultaneousGesture(TapGesture().onEnded { before() }) }
        else { Button { before(); NSApp.sendAction(Selector((ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 13 ? "showSettingsWindow:" : "showPreferencesWindow:")), to: nil, from: nil) } label: { label } }
    }
}
/// Pieces in a row, going to a new line when there is no more room.
struct Flowing<C: View>: View {
    let content: C
    init(@ViewBuilder _ c: () -> C) { content = c() }
    var body: some View {
        if #available(macOS 13, *), !Old.pretend { Flow { content } } else { LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 5, alignment: .leading)], alignment: .leading, spacing: 5) { content } }
    }
}

// MARK: AppKit side

private struct KeyEar: NSViewRepresentable {
    let key: Press, act: () -> Bool
    final class Ear: NSView {
        var key = Press.up, act: () -> Bool = { false }; private var monitor: Any?
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            stop(); guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
                guard let self, let w = self.window, e.window === w, e.keyCode == self.key.code, e.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty, var v = w.firstResponder as? NSView else { return e }
                // while typing, the keyboard belongs to the window's editor: the field is behind it
                if let t = v as? NSTextView { guard t.isFieldEditor, let f = t.delegate as? NSView, self.key != .space else { return e }; v = f }
                let r = v.convert(v.visibleRect, to: nil), me = self.convert(self.bounds, to: nil)
                return me.insetBy(dx: -4, dy: -4).contains(NSPoint(x: r.midX, y: r.midY)) && self.act() ? nil : e
            }
        }
        func stop() { if let m = monitor { NSEvent.removeMonitor(m) }; monitor = nil }
        deinit { stop() }
    }
    func makeNSView(context: Context) -> Ear { Ear() }
    func updateNSView(_ v: Ear, context: Context) { v.key = key; v.act = act }
}
private struct PointerEar: NSViewRepresentable {
    let told: (CGPoint?) -> Void
    final class Ear: NSView {
        var told: (CGPoint?) -> Void = { _ in }
        override var isFlipped: Bool { true }
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        override func updateTrackingAreas() {
            super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
        }
        override func mouseMoved(with e: NSEvent) { told(convert(e.locationInWindow, from: nil)) }
        override func mouseEntered(with e: NSEvent) { mouseMoved(with: e) }
        override func mouseExited(with e: NSEvent) { told(nil) }
    }
    func makeNSView(context: Context) -> Ear { Ear() }
    func updateNSView(_ v: Ear, context: Context) { v.told = told }
}
private struct Follower: NSViewRepresentable {
    let side: Edge2
    final class Eye: NSView {
        var side = Edge2.bottom; private var stuck = true, ears: [NSObjectProtocol] = []
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            forget(); guard window != nil else { return }
            DispatchQueue.main.async { [weak self] in self?.hook() }
        }
        private func hook() {
            guard ears.isEmpty, let s = enclosingScrollView, let d = s.documentView else { return }
            d.postsFrameChangedNotifications = true; s.contentView.postsBoundsChangedNotifications = true; s.contentView.postsFrameChangedNotifications = true
            for (n, o) in [(NSView.frameDidChangeNotification, d), (NSView.frameDidChangeNotification, s.contentView)] {
                ears.append(NotificationCenter.default.addObserver(forName: n, object: o, queue: nil) { [weak self] _ in DispatchQueue.main.async { self?.go() } })
            }
            // only the user's own scrolling lets go of the end
            ears.append(NotificationCenter.default.addObserver(forName: NSScrollView.didLiveScrollNotification, object: s, queue: nil) { [weak self] _ in self?.look() })
            go()
        }
        private func end(_ s: NSScrollView, _ d: NSView) -> NSPoint {
            let c = s.contentView.bounds.size
            return side == .trailing ? NSPoint(x: max(0, d.frame.width - c.width), y: s.contentView.bounds.minY) : NSPoint(x: 0, y: d.isFlipped ? max(0, d.frame.height - c.height) : 0)
        }
        private func look() {
            guard let s = enclosingScrollView, let d = s.documentView else { return }
            let e = end(s, d), o = s.contentView.bounds.origin; stuck = abs(e.x - o.x) < 24 && abs(e.y - o.y) < 24
        }
        private func go() {
            guard stuck, let s = enclosingScrollView, let d = s.documentView else { return }
            s.contentView.scroll(to: end(s, d)); s.reflectScrolledClipView(s.contentView)
        }
        private func forget() { ears.forEach(NotificationCenter.default.removeObserver); ears = [] }
        deinit { forget() }
    }
    func makeNSView(context: Context) -> Eye { let e = Eye(); e.side = side; return e }
    func updateNSView(_ v: Eye, context: Context) { v.side = side }
}
