import SwiftUI
import UniformTypeIdentifiers
import ModeCore
import AppCore

struct CatSettings: View {
    @ObservedObject var cat: CatModel
    var body: some View {
        Form {
            Section {
                Toggle(tr(.catOn), isOn: $cat.on)
                Picker(tr(.catModel), selection: $cat.setup.model) {
                    Text(tr(.choose)).tag("")
                    ForEach(["Icom", "Yaesu", "Kenwood", "Elecraft", "Hamlib", "OmniRig"], id: \.self) { k in
                        let l = cat.models.filter { $0.maker == k }
                        if !l.isEmpty { Section(k == "OmniRig" ? tr(.catFiles) : k) { ForEach(l) { Text(core($0.name)).tag($0.id) } } }
                    }
                }
                Line(tr(.catOther)) { Button(tr(.catAdd)) { cat.add() } }
                if let f = cat.fault { Label(f, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.warn) }
            } footer: { note(tr(.catNote)) }
            if let m = cat.model {
                Section {
                    if case .net = m.family { TextField(tr(.catHost), text: $cat.setup.host, prompt: Text(verbatim: "127.0.0.1:4532")) }
                    else {
                        Picker(tr(.catPort), selection: $cat.setup.port) {
                            Text(tr(.choose)).tag("")
                            if !cat.setup.port.isEmpty, !cat.ports.contains(cat.setup.port) { Text(cat.setup.port.replacingOccurrences(of: "cu.", with: "")).tag(cat.setup.port) }
                            ForEach(cat.ports, id: \.self) { Text($0.replacingOccurrences(of: "cu.", with: "")).tag($0) }
                        }
                        Picker(tr(.catSpeed), selection: $cat.setup.baud) { Text(tr(.catUsual, m.baud)).tag(0); ForEach([1200, 2400, 4800, 9600, 19200, 38400, 57600, 115200], id: \.self) { Text(verbatim: "\($0)").tag($0) } }
                        if let a = m.address { Picker(tr(.catCiv), selection: $cat.setup.address) { Text(tr(.catFactory, String(format: "%02X", a))).tag(0); ForEach(1..<0xE0, id: \.self) { Text(verbatim: String(format: "%02X", $0)).tag($0) } } }
                        Picker(tr(.catStops), selection: $cat.setup.twoStops) { Text(verbatim: "1").tag(false); Text(verbatim: "2").tag(true) }
                        Toggle(tr(.catLines), isOn: $cat.setup.lines)
                    }
                    if cat.on { Line(tr(.catState)) { CatLight(cat: cat, words: true) } }
                } footer: { if case .net = m.family { note(tr(.catNet)) } else { note(tr(.catLinesNote)) } }
            }
        }.groupedForm().fixedSize(horizontal: false, vertical: true)
            .onAppear { cat.refresh() }
            .changed(of: cat.setup.model) { cat.setup.twoStops = cat.model?.twoStops ?? false; cat.setup.address = 0; cat.setup.baud = 0 }
            .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in cat.refresh() }
    }
    private func note(_ s: String) -> some View { Text(s).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading) }
}
/// State of the connection: never by colour alone.
struct CatLight: View {
    @ObservedObject var cat: CatModel; var words = false
    var body: some View {
        let bad = if case .failed = cat.state { true } else { false }
        HStack(spacing: 5) {
            Image(systemName: cat.live ? "checkmark.circle.fill" : bad ? "exclamationmark.triangle.fill" : "circle.dotted").foregroundStyle(cat.live ? Color.good : bad ? Color.warn : .secondary)
            if words { Text(cat.word).multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true) } else { Text(verbatim: "CAT") }
        }.help(cat.word).accessibilityElement(children: .ignore).accessibilityLabel("CAT: " + cat.word)
    }
}
