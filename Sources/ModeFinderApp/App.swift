import SwiftUI
import ModeCore
import AppCore

@main enum Start { static func main() { Machine.host = MacHost(); if #available(macOS 14, *), !Old.pretend { ModeFinderApp.main() } else { OlderApp.main() } } }

/// Everything that lives as long as the app.
final class Whole: ObservableObject {
    let prefs = Prefs.shared, model = Model(), desk = Desk(), known = KnownModel(), updater = Updater.shared
    func begin() { Photos.start(model, desk); updater.before = { [weak model] in if let model, model.recording != nil { model.record() } }; updater.start() }
}
@available(macOS 14, *) struct ModeFinderApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    @StateObject var all = Whole()
    @StateObject var prefs = Prefs.shared
    var body: some Scene {
        // changing language redraws everything: the state lives outside the views and is not lost
        Window("SDRosetta", id: "main") { MainView(model: all.model, kiwi: all.model.kiwi, prefs: prefs, desk: all.desk).id(prefs.language).onAppear { all.begin() } }
            .defaultSize(width: 1120, height: 720)
            .windowToolbarStyle(.unified(showsTitle: false))       // the space is needed for the controls: Listen must always be visible
            .commands { Menus(prefs: prefs, model: all.model, desk: all.desk, updater: all.updater) }
        Window(tr(.known), id: KnownWindow.id) { KnownWindow(known: all.known, model: all.model, kiwi: all.model.kiwi).id(prefs.language) }
            .defaultSize(width: 500, height: 620)
        Settings { SettingsView(model: all.model, prefs: prefs, desk: all.desk, kiwi: all.model.kiwi, updater: all.updater).id(prefs.language) }
    }
}
/// macOS 12 and 13, which have no single windows: a group that never opens a second one, and the known frequencies in a window made by hand.
struct OlderApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    @StateObject var all = Whole()
    @StateObject var prefs = Prefs.shared
    var body: some Scene {
        WindowGroup("SDRosetta", id: "main") { MainView(model: all.model, kiwi: all.model.kiwi, prefs: prefs, desk: all.desk).id(prefs.language).onAppear { first(); all.begin() } }
            .handlesExternalEvents(matching: [])
            .windowToolbarStyle(.unified(showsTitle: false))
            .commands { Menus(prefs: prefs, model: all.model, desk: all.desk, updater: all.updater) }
        Settings { SettingsView(model: all.model, prefs: prefs, desk: all.desk, kiwi: all.model.kiwi, updater: all.updater).id(prefs.language) }
    }
    private func first() {
        let w = { NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true } }
        if !UserDefaults.standard.bool(forKey: "sized") { UserDefaults.standard.set(true, forKey: "sized"); DispatchQueue.main.async { w()?.setContentSize(NSSize(width: 1120, height: 720)); w()?.center() } }
        var panel: NSWindow?
        KnownButton.show = { [known = all.known, model = all.model] in
            let p = panel ?? NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 620), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            if panel == nil { p.isReleasedWhenClosed = false; p.center(); panel = p }
            p.title = tr(.known); p.contentView = NSHostingView(rootView: KnownWindow(known: known, model: model, kiwi: model.kiwi)); p.makeKeyAndOrderFront(nil)
        }
    }
}
struct Menus: Commands {
    @ObservedObject var prefs: Prefs
    @ObservedObject var model: Model
    @ObservedObject var desk: Desk
    @ObservedObject var updater: Updater
    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button(tr(.about)) { About.show() }
            Button(tr(.updLook)) { updater.look(asked: true) }.disabled(updater.state == .checking || updater.state == .loading || updater.state == .installing)
        }
        CommandGroup(replacing: .newItem) {
            Button(tr(.menuOpen)) { model.openFile() }.keyboardShortcut("o")
            Divider()
            Button(tr(.menuSave)) { model.export() }.keyboardShortcut("s")
            Button(tr(.menuAdif)) { model.book.export() }.keyboardShortcut("e")
            Button(tr(.menuClips)) { model.openClips() }
            Button(tr(.menuRecords)) { model.showRecordings() }
        }
        CommandGroup(replacing: .help) { Button(tr(.helpGuide)) { NSWorkspace.shared.open(URL(string: "https://github.com/netrace/sdrosetta#readme")!) } }
        CommandGroup(before: .toolbar) {
            ForEach(Array(Page.allCases.enumerated()), id: \.1) { i, p in Button(p.title) { desk.sel = .page(p) }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)"))) }
            Divider()
            Button(prefs.showBook ? tr(.hideStations) : tr(.showStations)) { prefs.showBook.toggle() }.keyboardShortcut("0", modifiers: [.command, .option])
            Toggle(tr(.showUnknown), isOn: $model.showUnknown)
            Divider()
        }
        CommandMenu(tr(.menuRadio)) {
            Button(model.active ? tr(.stop) : tr(.listen)) { model.toggle() }.keyboardShortcut("r")
            Button(model.recording == nil ? tr(.record) : tr(.recordStop)) { model.record() }.keyboardShortcut("r", modifiers: [.command, .shift]).disabled(!model.active)
            Button(tr(.menuClear)) { model.reset() }.keyboardShortcut("k", modifiers: [.command, .shift])
            Divider()
            Button(tr(.menuTune)) { model.showKiwi() }.keyboardShortcut("k")
            KnownButton().keyboardShortcut("f", modifiers: [.command, .shift])
            Button(tr(.stepUp)) { model.step(1) }.keyboardShortcut(.upArrow, modifiers: [.command, .option]).disabled(!model.onKiwi && !model.cat.on)
            Button(tr(.stepDown)) { model.step(-1) }.keyboardShortcut(.downArrow, modifiers: [.command, .option]).disabled(!model.onKiwi && !model.cat.on)
            Toggle(tr(.monitor), isOn: $model.soundOn).keyboardShortcut("m", modifiers: [.command, .shift])
        }
    }
}
/// Author, version and licences.
enum About {
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }
    static func open(_ n: String) { if let u = Bundle.main.url(forResource: n, withExtension: "txt") { NSWorkspace.shared.open(u) } }
    static func show() {
        let p = NSMutableParagraphStyle(); p.alignment = .center
        let t = NSAttributedString(string: tr(.madeBy) + "\n\n" + tr(.freeSoftware), attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor, .paragraphStyle: p])
        NSApp.orderFrontStandardAboutPanel(options: [.credits: t]); Old.activate()
    }
}
final class Delegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) { Prefs.shared.useLook() }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
}
