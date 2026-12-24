import SwiftUI
import CWCore

@main struct CWDecoderApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    @StateObject var model = Model()
    var body: some Scene {
        Window("CW Decoder", id: "main") { ContentView(model: model, waterfall: model.waterfall) }
            .defaultSize(width: 860, height: 600)
            .commands {
                CommandGroup(replacing: .newItem) {
                    Button("Decodifica file audio…") { model.openFile() }.keyboardShortcut("o")
                    Button("Salva testo…") { model.export() }.keyboardShortcut("s")
                }
            }
    }
}
final class Delegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
}

struct ContentView: View {
    @ObservedObject var model: Model
    @ObservedObject var waterfall: Waterfall

    var body: some View {
        VStack(spacing: 0) {
            controls.padding(12)
            spectrum.frame(height: 150)
            readouts.padding(.horizontal, 12).padding(.vertical, 8)
            Divider()
            output
            Divider()
            footer.padding(12)
        }
        .frame(minWidth: 720, minHeight: 460)
    }

    private var active: Bool { model.listening || model.fileName != nil }

    private var controls: some View {
        HStack(spacing: 12) {
            Picker("Ingresso", selection: $model.deviceID) {
                if !model.devices.contains(where: { $0.id == model.deviceID }) { Text("— scegli —").tag(model.deviceID) }
                ForEach(model.devices) { Text($0.name).tag($0.id) }
            }.frame(maxWidth: 340)
            Picker("Canale", selection: $model.channel) {
                ForEach(ChannelChoice.allCases) { Text($0.rawValue).tag($0) }
            }.frame(width: 160)
            Spacer()
            Button(active ? "Ferma" : "Ascolta") { model.toggle() }
                .keyboardShortcut("r").buttonStyle(.borderedProminent).tint(active ? .red : .accentColor)
        }
    }

    private var spectrum: some View {
        GeometryReader { g in
            let lo = CWDecoder.spectrumLow, hi = CWDecoder.spectrumHigh, w = g.size.width
            let x = { (f: Double) in (f - lo) / (hi - lo) * w }
            ZStack(alignment: .topLeading) {
                Color(red: 0.03, green: 0.03, blue: 0.08)
                if let i = waterfall.image { Image(decorative: i, scale: 1).resizable() }
                ForEach([400, 600, 800, 1000, 1200, 1400], id: \.self) { f in
                    Text("\(f)").font(.caption2.monospacedDigit()).foregroundStyle(.white.opacity(0.7))
                        .position(x: x(Double(f)), y: g.size.height - 9)
                }
                if active, let t = model.status.tone {
                    Rectangle().fill(model.locked == nil ? Color.white : .orange).frame(width: 1).offset(x: x(t))
                    Text(model.locked == nil ? "AUTO" : "FISSO").font(.caption2.bold())
                        .foregroundStyle(model.locked == nil ? Color.white : .orange).offset(x: x(t) + 5, y: 4)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { p in model.locked = min(hi, max(lo, lo + p.x / w * (hi - lo))) }
        }
        .help("Clicca su una traccia per fissare quel segnale")
        .accessibilityLabel("Cascata dello spettro audio")
    }

    private var readouts: some View {
        HStack(spacing: 22) {
            Circle().fill(active && model.status.key > 0.6 ? Color.green : Color.secondary.opacity(0.3)).frame(width: 12, height: 12)
            value("Tono", model.status.tone.map { String(format: "%.0f Hz", $0) })
            value("Velocità", model.status.wpm > 0 ? String(format: "%.0f WPM", model.status.wpm) : nil)
            value("SNR (2,5 kHz)", model.status.tone != nil ? String(format: "%+.0f dB", model.status.snr) : nil)
            value("Livello", active ? String(format: "%.0f dB", model.levelDB) : nil, warn: active && model.levelDB > -1)
            Spacer()
            if model.locked != nil { Button("Tono automatico") { model.locked = nil } }
            Button("Riaggancia") { model.relock() }.disabled(!active).help("Dimentica il segnale attuale e cercane uno")
        }
    }
    private func value(_ name: String, _ v: String?, warn: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.caption).foregroundStyle(.secondary)
            Text(v ?? "–").font(.title3.monospacedDigit()).foregroundStyle(warn ? Color.red : .primary)
        }
    }

    private var output: some View {
        ScrollViewReader { proxy in
            ScrollView {
                Group {
                    if model.text.isEmpty && model.status.tentative.isEmpty {
                        Text(active ? "In ascolto… cerco un segnale CW" : "Scegli l'ingresso collegato alla radio e premi Ascolta")
                            .foregroundStyle(.secondary).font(.title3)
                    } else {
                        (Text(model.text) + Text(model.status.tentative).foregroundColor(.secondary))
                            .font(.system(size: model.fontSize, design: .monospaced)).textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(14)
                Color.clear.frame(height: 1).id("end")
            }
            .onChange(of: model.text) { proxy.scrollTo("end", anchor: .bottom) }
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let m = model.message { Label(m, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            else if let f = model.fileName { Label("Lettura di \(f)", systemImage: "waveform") }
            HStack(spacing: 14) {
                Text("Sensibilità")
                Slider(value: $model.sensitivity, in: 0...1).frame(width: 130)
                    .help("Più alta: segnali più deboli, ma più caratteri fantasma")
                Toggle("Noise blanker", isOn: $model.blanker).help("Taglia gli impulsi brevi (QRN, accensioni)")
                Stepper("Testo", value: $model.fontSize, in: 12...48, step: 2)
                Spacer()
                Button("Copia") { model.copy() }.disabled(model.text.isEmpty)
                Button("Salva…") { model.export() }.disabled(model.text.isEmpty)
                Button("Cancella") { model.clear() }.disabled(model.text.isEmpty)
            }
        }
    }
}
