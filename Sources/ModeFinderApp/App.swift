import SwiftUI
import ModeCore

@main struct ModeFinderApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    @StateObject var prefs = Prefs.shared
    @StateObject var model = Model()
    @StateObject var desk = Desk()
    @StateObject var known = KnownModel()
    @StateObject var updater = Updater.shared
    var body: some Scene {
        // changing language redraws everything: the state lives outside the views and is not lost
        Window("SDRosetta", id: "main") { MainView(model: model, kiwi: model.kiwi, prefs: prefs, desk: desk).id(prefs.language).onAppear {
                Photos.start(model, desk)
                updater.before = { [weak model] in if let model, model.recording != nil { model.record() } }; updater.start()
            } }
            .defaultSize(width: 1120, height: 720)
            .windowToolbarStyle(.unified(showsTitle: false))       // the space is needed for the controls: Listen must always be visible
            .commands {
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
        Window(tr(.known), id: KnownWindow.id) { KnownWindow(known: known, model: model, kiwi: model.kiwi).id(prefs.language) }
            .defaultSize(width: 500, height: 620)
        Settings { SettingsView(model: model, prefs: prefs, desk: desk, kiwi: model.kiwi, updater: updater).id(prefs.language) }
    }
}
/// Author, version and licences.
enum About {
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }
    static func open(_ n: String) { if let u = Bundle.main.url(forResource: n, withExtension: "txt") { NSWorkspace.shared.open(u) } }
    static func show() {
        let p = NSMutableParagraphStyle(); p.alignment = .center
        let t = NSAttributedString(string: tr(.madeBy) + "\n\n" + tr(.freeSoftware), attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor, .paragraphStyle: p])
        NSApp.orderFrontStandardAboutPanel(options: [.credits: t]); NSApp.activate()
    }
}
final class Delegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) { Prefs.shared.useLook() }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
}
