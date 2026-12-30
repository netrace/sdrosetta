import SwiftUI
import ModeCore
import AppCore

/// Settings window (⌘,).
struct SettingsView: View {
    @ObservedObject var model: Model
    @ObservedObject var prefs: Prefs
    @ObservedObject var desk: Desk
    @ObservedObject var kiwi: KiwiModel
    @ObservedObject var updater = Updater.shared
    var body: some View {
        TabView(selection: $desk.tab) {
            general.tabItem { Label(tr(.tabGeneral), systemImage: "gearshape") }.tag(Desk.Tab.general)
            station.tabItem { Label(tr(.tabStation), systemImage: "antenna.radiowaves.left.and.right") }.tag(Desk.Tab.station)
            CatSettings(cat: model.cat).tabItem { Label(tr(.tabRig), systemImage: "cable.connector") }.tag(Desk.Tab.rig)
            listen.tabItem { Label(tr(.tabListen), systemImage: "waveform") }.tag(Desk.Tab.listen)
            clips.tabItem { Label(tr(.tabClips), systemImage: "recordingtape") }.tag(Desk.Tab.clips)
            spots.tabItem { Label(tr(.tabSpots), systemImage: "paperplane") }.tag(Desk.Tab.spots)
        }.frame(width: 540)
    }
    private func form<C: View>(@ViewBuilder _ c: () -> C) -> some View { Form { c() }.groupedForm().fixedSize(horizontal: false, vertical: true) }
    private func note(_ s: String) -> some View { Text(s).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading) }

    @ViewBuilder private func two(_ a: String, _ b: String) -> some View {
        if #available(macOS 14, *), !Old.pretend { Text(a); Text(b) } else { VStack(alignment: .leading, spacing: 2) { Text(a); Text(b).font(.callout).foregroundStyle(.secondary) } }
    }

    private var general: some View {
        form {
            Section {
                Picker(tr(.language), selection: $prefs.language) { ForEach(Lang.allCases) { Text($0.name).tag($0) } }
                Picker(tr(.look), selection: $prefs.look) { Text(tr(.lookAuto)).tag(Prefs.Look.auto); Text(tr(.lookLight)).tag(Prefs.Look.light); Text(tr(.lookDark)).tag(Prefs.Look.dark) }
            } footer: { note(tr(.languageNote)) }
            Section { Toggle(tr(.showUnknown), isOn: $model.showUnknown) }
            Section {
                Toggle(tr(.updAuto), isOn: $updater.auto)
                Line(tr(.updHave, About.version)) { Button(tr(.updLook)) { updater.look(asked: true) }.disabled(updater.state == .checking) }
            } footer: { note(tr(.updNote)) }
            Section {
                Line("SDRosetta \(About.version), \(tr(.madeBy))") { HStack { Button(tr(.creditsButton)) { About.open("Credits") }; Button(tr(.licenseButton)) { About.open("License") } } }
            } footer: { note(tr(.freeSoftware)) }
        }
    }

    private var station: some View {
        form {
            Section {
                checked(tr(.callsign), "IK1ABC", $prefs.call, prefs.callCheck, callText)
                    .changed(of: prefs.call) { let t = Check.tidyCall(prefs.call); if t != prefs.call { prefs.call = t } }
                checked(tr(.locator), "JN45ab", $prefs.grid, prefs.gridCheck, gridText)
                    .changed(of: prefs.grid) { let t = Check.tidyGrid(prefs.grid); if t != prefs.grid { prefs.grid = t } }
            } footer: { note(tr(.stationNote)) }
            Section {
                TextField(tr(.rig), text: $prefs.rig, prompt: Text("IC-7300"))
                TextField(tr(.antenna), text: $prefs.antenna, prompt: Text(tr(.antennaHint)))
            }
        }
    }
    private var callText: String {
        switch prefs.callCheck {
        case .empty: tr(.callEmpty)
        case .partial: tr(.callPartial)
        case .bad: tr(.callBad)
        case .good: SpokenCalls.country(prefs.call).map(core) ?? tr(.wellWritten)
        }
    }
    private var gridText: String {
        switch prefs.gridCheck {
        case .empty: tr(.gridEmpty)
        case .partial: tr(.gridPartial)
        case .bad: tr(.gridBad)
        case .good: Locator.center(prefs.grid).map { tr(.gridGood, num(abs($0.lat), 2) + "° " + ($0.lat < 0 ? "S" : "N"), num(abs($0.lon), 2) + "° " + ($0.lon < 0 ? tr(.west) : "E")) } ?? tr(.wellWritten)
        }
    }
    private func checked(_ name: String, _ hint: String, _ text: Binding<String>, _ c: Check, _ why: String) -> some View {
        VStack(alignment: .trailing, spacing: 4) {
            TextField(name, text: text, prompt: Text(hint)).autocorrectionDisabled()
            HStack(spacing: 4) {
                if c == .good { Image(systemName: "checkmark.circle.fill") } else if c == .bad { Image(systemName: "exclamationmark.triangle.fill") }
                Text(why)
            }.font(.callout).foregroundStyle(c == .good ? Color.good : c == .bad ? Color.warn : .secondary).accessibilityElement(children: .combine)
        }
    }

    private var listen: some View {
        form {
            Section(tr(.soundCard)) {
                InputPicker(model: model)
                ChannelPicker(model: model).disabled(model.onKiwi)
                Toggle(tr(.monitor), isOn: $model.playOn).help(tr(.monitorHelp))
            }
            Section(tr(.kiwiInput)) {
                Line(tr(.receiver)) {
                    HStack { Text(kiwi.tune.url.isEmpty ? tr(.noneChosen) : "\(kiwi.tune.name) · \(kiwi.tune.label)").lineLimit(1).truncationMode(.middle)
                        Button(tr(.chooseReceiver)) { model.showKiwi() } }
                }
                Toggle(tr(.monitor), isOn: $model.monitorOn).help(tr(.monitorHelp))
                Toggle(tr(.digitalVoice), isOn: $model.digitalOn).help(tr(.digitalVoiceHelp))
                Slider(value: $model.volume, in: 0...1) { Text(tr(.volume)) }
            }
            Section { SpeechPicker(model: model) } footer: { note(!SpeechWriter.supported ? tr(.noSpeechMac) : model.speechLanguages.isEmpty ? tr(.noSpeechText) : tr(.speechHelp)) }
        }
    }

    private var clips: some View {
        form {
            Section {
                Toggle(tr(.saveClips), isOn: $model.saveClips)
                Picker(tr(.clipsMax), selection: $prefs.clipsMax) {
                    ForEach([250, 500, 1000, 2000, 5000], id: \.self) { Text($0 < 1000 ? "\($0) MB" : "\($0 / 1000) GB").tag($0) }
                }.disabled(!model.saveClips)
            } footer: { note(tr(.clipsNote)) }
            Section {
                Line(tr(.clipsNow)) { HStack { Text(model.clipInfo.isEmpty ? tr(.none) : model.clipInfo); Button(tr(.openFolder)) { model.openClips() } } }
            }
        }
    }

    private var spots: some View {
        let missing = prefs.spotOn && (prefs.callCheck != .good || prefs.gridCheck != .good)
        return form {
            Section {
                Toggle(tr(.spotOn), isOn: $prefs.spotOn)
                if prefs.spotOn, !prefs.spotPsk, !prefs.spotWspr { Label(tr(.spotNoSite), systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.warn) }
                if missing {
                    HStack { Label(tr(.spotMissing), systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.warn); Spacer(); Button(tr(.goStation)) { desk.tab = .station } }
                }
            } footer: { note(tr(.spotNote)) }
            Section(tr(.sites)) {
                Toggle(isOn: $prefs.spotPsk) { two("PSK Reporter", tr(.pskNote)) }
                Toggle(isOn: $prefs.spotWspr) { two("WSPRnet", tr(.wsprNote)) }
            }.disabled(!prefs.spotOn)
            SpotState(link: model.spots, dial: model.dial, model: model)
        }
    }
}
