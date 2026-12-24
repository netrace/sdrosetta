import SwiftUI
import ModeCore

@main struct ModeFinderApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    @StateObject var model = Model()
    var body: some Scene {
        Window("Mode Finder", id: "main") { ContentView(model: model, waterfall: model.waterfall, kiwi: model.kiwi) }
            .defaultSize(width: 960, height: 680)
            .commands {
                CommandGroup(replacing: .newItem) {
                    Button("Analizza file audio…") { model.openFile() }.keyboardShortcut("o")
                    Button("Salva elenco…") { model.export() }.keyboardShortcut("s")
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
    @ObservedObject var kiwi: KiwiModel

    var body: some View {
        VStack(spacing: 0) {
            controls.padding(12)
            spectrum.frame(height: 220)
            Lower(model: model, air: model.air, book: model.book, ft: model.ft) { list }
            Divider()
            footer.padding(12)
        }
        .frame(minWidth: 780, minHeight: 520)
        .alert("Che modo è?", isPresented: Binding(get: { model.renaming != nil }, set: { if !$0 { model.renaming = nil } })) {
            TextField("per esempio VARA HF", text: $model.newName)
            Button("Salva") { if let s = model.renaming { model.rename(s, model.newName) }; model.renaming = nil }
            Button("Annulla", role: .cancel) { model.renaming = nil }
        } message: { Text("Lo spezzone audio resta sul tuo Mac con il nome che scrivi.") }
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Picker("Ingresso", selection: $model.deviceID) {
                if !model.onKiwi, !model.devices.contains(where: { $0.id == model.deviceID }) { Text("— scegli —").tag(model.deviceID) }
                ForEach(model.devices) { Text($0.name).tag($0.id) }
                Divider()
                Text("KiwiSDR (radio via Internet)").tag(Model.kiwiID)
            }.frame(maxWidth: 340)
            if model.onKiwi {
                Button { kiwi.open.toggle() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "antenna.radiowaves.left.and.right")
                        Text(kiwi.tune.url.isEmpty ? "Scegli il ricevitore…" : "\(kiwi.tune.label) · \(kiwi.tune.name)").lineLimit(1).truncationMode(.tail)
                        Image(systemName: "chevron.down").font(.caption)
                    }
                }.frame(maxWidth: 320).help("Ricevitore, frequenza, modo e filtro")
                .popover(isPresented: $kiwi.open, arrowEdge: .bottom) { KiwiPanel(kiwi: kiwi, model: model) }
            } else {
                Picker("Canale", selection: $model.channel) {
                    ForEach(ChannelChoice.allCases) { Text($0.rawValue).tag($0) }
                }.frame(width: 160)
            }
            Spacer()
            if model.onKiwi, model.linked { Text(String(format: "%.0f dBm", model.smeter)).monospacedDigit().foregroundStyle(.secondary).help("Forza del segnale all'antenna del KiwiSDR").fixedSize() }
            Text(model.active ? String(format: "%.0f dB", model.levelDB) : "–").monospacedDigit()
                .foregroundStyle(model.active && model.levelDB > -1 ? Color.red : .secondary).help("Livello di ingresso")
            Button(model.active ? "Ferma" : "Ascolta") { model.toggle() }
                .keyboardShortcut("r").buttonStyle(.borderedProminent).tint(model.active ? .red : .accentColor)
        }
    }

    /// Etichette disposte su più righe quando i segnali sono vicini.
    private func lanes(_ s: [Signal], _ x: (Double) -> Double) -> [(Signal, Int)] {
        var end = [Double](), out: [(Signal, Int)] = []
        for g in s.sorted(by: { $0.hit.lo < $1.hit.lo }) {
            let a = x(g.hit.lo), w = Double(g.hit.mode.count) * 7 + 14
            let k = end.firstIndex { $0 < a } ?? end.count
            if k == end.count { end.append(0) }
            end[k] = max(a + w, x(g.hit.hi)); out.append((g, k))
        }
        return out
    }

    private var spectrum: some View {
        GeometryReader { g in
            let lo = ModeDetector.specLow, hi = ModeDetector.specHigh, w = g.size.width
            let x = { (f: Double) in (f - lo) / (hi - lo) * w }
            let live = model.visible.filter { model.isActive($0) && !$0.hit.mode.hasPrefix("Portante") }
            ZStack(alignment: .topLeading) {
                Color(red: 0.03, green: 0.03, blue: 0.08)
                if let i = waterfall.image { Image(decorative: i, scale: 1).resizable() }
                ForEach([500, 1000, 1500, 2000, 2500, 3000], id: \.self) { f in
                    Text("\(f)").font(.caption2.monospacedDigit()).foregroundStyle(.white.opacity(0.7)).position(x: x(Double(f)), y: g.size.height - 9)
                }
                ForEach(lanes(live, x), id: \.0.id) { s, k in
                    let c = s.hit.certainty.color, spots = s.others.isEmpty ? [s.hit.lo] : s.others
                    ForEach(spots, id: \.self) { f in
                        Rectangle().fill(c.opacity(0.18)).overlay(Rectangle().stroke(c, lineWidth: 1))
                            .frame(width: max(3, x(f + s.hit.hi - s.hit.lo) - x(f)), height: g.size.height - 22).offset(x: x(f))
                    }
                    Text(s.hit.mode).font(.caption.bold()).foregroundStyle(.white).padding(.horizontal, 4).padding(.vertical, 1)
                        .background(Color.black.opacity(0.75)).overlay(Rectangle().fill(c).frame(height: 2), alignment: .top)
                        .fixedSize().offset(x: min(x(spots[0]), w - Double(s.hit.mode.count) * 7 - 12), y: 4 + Double(k) * 20)
                }
            }
            .clipped()
        }
        .accessibilityLabel("Cascata dello spettro audio con i segnali riconosciuti")
    }

    private var list: some View {
        let v = model.visible
        return Group {
            if v.isEmpty {
                Text(model.listening && model.onKiwi && !model.linked ? "Mi collego al KiwiSDR…" : model.active ? "In ascolto… servono 6-10 secondi per riconoscere un modo, di più per FT8, WSPR e simili" : "Scegli l'ingresso collegato alla radio e premi Ascolta")
                    .foregroundStyle(.secondary).font(.title3).multilineTextAlignment(.center).padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(v) { s in row(s).opacity(model.isActive(s) ? 1 : 0.5) }.listStyle(.inset)
            }
        }
    }
    private func row(_ s: Signal) -> some View {
        let h = s.hit, bw = Int((h.hi - h.lo).rounded())
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: h.certainty.icon).foregroundStyle(h.certainty.color).font(.title3).help(h.certainty.label)
                .accessibilityLabel(h.certainty.label)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(h.mode).font(.headline)
                    if let n = model.names[s.id] { Text("per te: \(n)").font(.caption.bold()).foregroundStyle(.blue) }
                    if s.count > 1 { Text("\(s.count) frequenze").font(.caption).foregroundStyle(.secondary) }
                }
                Text([h.certainty.label, h.detail].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                if !s.qso.isEmpty { qso(s.qso) }
                if let g = s.hell, let c = hellCG(g) { hell(g, c) }
                if !s.log.isEmpty {
                    Text(s.log.suffix(115).replacingOccurrences(of: "\n", with: " ")).font(.system(.body, design: .monospaced)).lineLimit(2).textSelection(.enabled)
                }
            }
            Spacer()
            Button { model.newName = model.names[s.id] ?? ""; model.renaming = s } label: { Image(systemName: "tag") }
                .buttonStyle(.borderless).help("Dai il nome giusto a questo segnale e conserva lo spezzone").accessibilityLabel("Dai un nome al segnale")
            VStack(alignment: .trailing, spacing: 1) {
                Text("\(Int(h.center.rounded())) Hz").monospacedDigit()
                if let r = model.tuned?.radio(h.center) { Text(String(format: "%.2f kHz", r)).font(.caption.monospacedDigit()).foregroundStyle(.secondary).help("Frequenza radio del centro del segnale") }
            }.frame(width: 80, alignment: .trailing)
            Text("±\(max(1, bw / 2))").monospacedDigit().foregroundStyle(.secondary).frame(width: 50, alignment: .trailing).help("Mezza larghezza di banda in Hz")
            Text(h.snr.isFinite ? String(format: "%+.0f dB", h.snr) : "").monospacedDigit().frame(width: 60, alignment: .trailing).help("SNR stimato in 2,5 kHz")
            Text(model.isActive(s) ? "ora" : ago(model.time - s.last)).font(.caption).foregroundStyle(.secondary).frame(width: 60, alignment: .trailing)
        }.padding(.vertical, 3)
    }
    private func hellCG(_ g: HellImage) -> CGImage? {
        guard let p = CGDataProvider(data: Data(g.pixels) as CFData) else { return nil }
        return CGImage(width: g.width, height: g.height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: g.width, space: CGColorSpaceCreateDeviceGray(),
                       bitmapInfo: CGBitmapInfo(rawValue: 0), provider: p, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
    /// Il Feld Hell si legge a occhio: si mostra il disegno, con la parte più recente in vista.
    private func hell(_ g: HellImage, _ c: CGImage) -> some View {
        ScrollView(.horizontal) {
            Image(decorative: c, scale: 1).resizable().interpolation(.medium).frame(width: CGFloat(g.width) * 2, height: CGFloat(g.height) * 1.1)
        }
        .defaultScrollAnchor(.trailing).frame(maxWidth: CGFloat(g.width) * 2).background(.white).clipShape(RoundedRectangle(cornerRadius: 4))
        .accessibilityLabel("Testo Feld Hell disegnato").help("Le righe sono doppie: leggi quella intera. Clic destro per copiare")
        .contextMenu { Button("Copia immagine") { NSPasteboard.general.clearContents(); NSPasteboard.general.writeObjects([NSImage(cgImage: c, size: NSSize(width: g.width * 2, height: g.height * 2))]) } }
    }
    /// Dati letti dal testo: ipotesi, il testo originale è subito sotto.
    private func qso(_ q: Qso) -> some View {
        HStack(spacing: 6) {
            ForEach([("Da", q.from), ("A", q.to), ("Nome", q.name), ("QTH", q.qth), ("RST", q.rst)].filter { $0.1 != nil }, id: \.0) { k, v in
                HStack(spacing: 3) { Text(k).foregroundStyle(.secondary); Text(v!).bold() }
                    .font(.caption).padding(.horizontal, 6).padding(.vertical, 2).background(Color.accentColor.opacity(0.15), in: Capsule())
            }
        }.help("Letto automaticamente dal testo: può contenere errori")
    }
    private func ago(_ t: Double) -> String { t < 60 ? "\(Int(t)) s fa" : "\(Int(t / 60)) min fa" }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let m = model.message { Label(m, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            else if model.active, model.passband > 0, model.passband < 1200, !(model.onKiwi && model.tuned?.mode == .cw) {
                Label("La radio lascia passare solo \(Int(model.passband / 10) * 10) Hz circa: per i modi digitali apri il filtro a 2,4-3 kHz", systemImage: "line.3.horizontal.decrease.circle").foregroundStyle(.orange)
            }
            else if let p = model.clipProblem { Label(p, systemImage: "externaldrive.badge.exclamationmark").foregroundStyle(.orange) }
            else if let f = model.fileName { Label("Lettura di \(f)", systemImage: "waveform") }
            HStack(spacing: 14) {
                Toggle("Mostra anche i segnali sconosciuti", isOn: $model.showUnknown)
                Toggle("Salva spezzoni", isOn: $model.saveClips)
                    .help("Conserva sul Mac un esempio di 20 secondi o più per ogni modo, sconosciuti compresi, al massimo ogni 10 minuti. Tetto: 500 MB")
                Button(model.clipInfo.isEmpty ? "Cartella" : "Cartella (\(model.clipInfo))") { model.openClips() }
                Spacer()
                Button("Apri file…") { model.openFile() }
                Button("Salva elenco…") { model.export() }.disabled(model.visible.isEmpty)
                Button("Azzera") { model.reset() }.disabled(model.signals.isEmpty)
            }
        }
    }
}

/// Elenco dei segnali e, sotto, ciò che contengono.
struct Lower<L: View>: View {
    @ObservedObject var model: Model
    @ObservedObject var air: AirBook
    @ObservedObject var book: StationBook
    @ObservedObject var ft: FtBook
    @ViewBuilder var list: L
    var body: some View {
        let planes = !air.log.isEmpty, voice = !model.spoken.isEmpty || model.hearingVoice || !book.list.isEmpty || !ft.rows.isEmpty, both = planes && voice
        let show = planes && (model.showAir || !voice)
        list.frame(minHeight: 60, maxHeight: show || !ft.rows.isEmpty ? 96 : .infinity)
        if planes {
            Divider()
            HStack {
                if both { Picker("Contenuto", selection: $model.showAir) { Text("Testi e nominativi").tag(false); Text("Aerei").tag(true) }.pickerStyle(.segmented).labelsHidden().frame(width: 260) }
                Spacer()
                if show { Button("Svuota registro aerei") { model.clearAir() }.controlSize(.small) }
            }.padding(.horizontal, 12).padding(.vertical, 5)
        }
        if show { AirPanel(air: air, tuned: model.tuned?.kHz, tune: model.onKiwi ? { k in model.kiwi.apply(KiwiModel.Preset(name: "HFDL", kHz: k)); if !model.listening { model.listen() } } : nil).frame(minHeight: 130, maxHeight: .infinity) } else { Texts(model: model, book: book, ft: ft) }
    }
}

/// Sotto l'elenco dei segnali: testi ricevuti a sinistra, nominativi a destra.
struct Texts: View {
    @ObservedObject var model: Model
    @ObservedObject var book: StationBook
    @ObservedObject var ft: FtBook
    var body: some View {
        let digital = !ft.rows.isEmpty, left = digital || !model.spoken.isEmpty || model.hearingVoice, right = !book.list.isEmpty
        if left || right {
            Divider()
            HStack(alignment: .top, spacing: 12) {
                if digital { FtPanel(ft: ft).frame(maxWidth: .infinity) } else if left { transcript.frame(maxWidth: .infinity) }
                if left, right { Divider() }
                if right { StationPanel(book: book).frame(maxWidth: left ? 330 : .infinity) }
            }.padding(.horizontal, 12).padding(.vertical, 8).frame(minHeight: 200, maxHeight: digital ? .infinity : 200)
        }
    }
    private var transcript: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Label("Voce trascritta", systemImage: "text.bubble").font(.headline)
                Picker("Lingua", selection: $model.speech) {
                    Text("Italiano o inglese").tag("auto")
                    ForEach(SpeechWriter.languages.filter { model.speechLanguages.contains($0.0) }, id: \.0) { Text($0.1).tag($0.0) }
                    Divider(); Text("Non trascrivere").tag("off")
                }.labelsHidden().frame(width: 170).help("Lingua del parlato. La trascrizione avviene sul Mac")
                Text("automatica, in grigio le parole incerte").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Button("Copia") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(model.spokenText, forType: .string) }.disabled(model.spoken.isEmpty)
            }
            if model.spoken.isEmpty {
                Text(!SpeechWriter.supported || model.speechLanguages.isEmpty ? "macOS non ha una lingua pronta per la trascrizione: scaricala in Impostazioni di Sistema › Tastiera › Dettatura"
                     : model.speech == "off" ? "Trascrizione spenta" : "Sento parlare: il testo arriva a pezzi, ogni 10-20 secondi")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(model.spoken) { s in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(s.when).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                words(s.line).textSelection(.enabled)
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.defaultScrollAnchor(.bottom)
            }
        }
    }
    private func words(_ l: SpokenLine) -> Text {
        l.words.reduce(Text("")) { $0 + Text($1.text).foregroundColor($1.sure < 0.3 ? .secondary : .primary) }
    }
}
