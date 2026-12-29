import SwiftUI
import ModeCore

func copy(_ s: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(s, forType: .string) }

/// Title of a page with its controls on the right.
struct Header<C: View>: View {
    var title: String, note = ""
    @ViewBuilder var controls: C
    var body: some View {
        HStack(spacing: 10) {
            Text(title).font(.headline).lineLimit(1).fixedSize().accessibilityAddTraits(.isHeader)
            Text(note).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 0)
            controls
        }.controlSize(.small).padding(.horizontal, 14).frame(height: 40)
    }
}
/// Page still empty: says what will arrive there.
struct Empty: View {
    var icon: String, title: String, text: String
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 26)).foregroundStyle(.tertiary).accessibilityHidden(true)
            Text(title).font(.headline).foregroundStyle(.secondary)
            Text(text).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 340)
        }.padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: texts

/// The text of a signal: it stays even when the signal is no longer heard.
struct TextEntry: Identifiable, Equatable {
    var id: Int, mode: String, hz: Double, kHz: Double?, first: String, last: Double
    var text: String, qso: Qso, hell: HellImage?, certain: Bool
}
final class TextBook: ObservableObject {
    @Published private(set) var list: [TextEntry] = []
    func update(_ s: [Signal], kHz: (Double) -> Double?, stamp: (Double) -> String) {
        var l = list
        // Olivia has its own continuous reader: see `put`
        for g in s where (!g.log.isEmpty || g.hell != nil) && !Self.streamed(g.hit.mode) {
            if let i = l.firstIndex(where: { $0.id == g.id }) {
                l[i].text = g.log; l[i].qso = g.qso; l[i].hell = g.hell; l[i].last = g.last; l[i].mode = g.hit.mode
            } else { l.append(TextEntry(id: g.id, mode: g.hit.mode, hz: g.hit.center, kHz: kHz(g.hit.center), first: stamp(g.first), last: g.last, text: g.log, qso: g.qso, hell: g.hell, certain: g.hit.certainty == .verified)) }
        }
        if l.count > 200 { l.removeFirst(l.count - 200) }
        if l != list { list = l }
    }
    static func streamed(_ mode: String) -> Bool { Streamed.has(mode) }
    /// A growing text: same `id`, more characters.
    func put(_ r: Reading, kHz: Double?, first: String) {
        var q = Qso(); q.from = r.from; if r.forced { q = Qso.parse(String(r.text.suffix(260))) }
        if let i = list.firstIndex(where: { $0.id == r.id }) { list[i].mode = r.mode; list[i].hz = r.freq; list[i].text = r.text; list[i].qso = q }
        else { list.append(TextEntry(id: r.id, mode: r.mode, hz: r.freq, kHz: kHz, first: first, last: r.start, text: r.text, qso: q, hell: nil, certain: r.checked)) }
    }
    func clear() { list = [] }
    var text: String { list.map { "\($0.first)  \($0.mode)  \(num($0.hz)) Hz\n\($0.text)" }.joined(separator: "\n\n") }
}
struct TextsPage: View {
    @ObservedObject var texts: TextBook
    @ObservedObject var model: Model
    var slow = false          // on a NAVTEX frequency
    var body: some View {
        VStack(spacing: 0) {
            Header(title: tr(.texts), note: tr(.textsNote)) {
                Button { copy(texts.text) } label: { Image(systemName: "doc.on.doc") }.help(tr(.copyAll)).accessibilityLabel(tr(.copyAll)).disabled(texts.list.isEmpty)
            }
            if texts.list.isEmpty { Empty(icon: "text.alignleft", title: tr(slow ? .waitNavtex : .noTexts), text: tr(slow ? .waitNavtexText : .noTextsText)) }
            else {
                Divider()
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(texts.list.reversed()) { e in
                            VStack(alignment: .leading, spacing: 5) {
                                HStack(spacing: 8) {
                                    Text(core(e.mode)).font(.subheadline.bold())
                                    Text([e.first, e.kHz.map { num($0, 2) + " kHz" } ?? num(e.hz) + " Hz"].joined(separator: " · ")).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                    if model.signals.contains(where: { $0.id == e.id && model.isActive($0) }) { Text(tr(.receiving)).font(.caption).foregroundStyle(Color.good) }
                                    Spacer(minLength: 0)
                                    Button { copy(e.text) } label: { Image(systemName: "doc.on.doc") }.buttonStyle(.borderless).controlSize(.small).help(tr(.copyText)).accessibilityLabel(tr(.copyText))
                                }
                                QsoLine(q: e.qso)
                                if let g = e.hell { HellView(g: g) }
                                if !e.text.isEmpty { Text(e.text).font(.system(.body, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                            }.padding(.horizontal, 14).padding(.vertical, 10)
                            Divider()
                        }
                    }
                }
            }
        }
    }
}
/// Data read from the text: guesses, the original text is right below.
struct QsoLine: View {
    var q: Qso
    private var items: [(String, String)] {
        let all: [(String, String?)] = [(tr(.qsoFrom), q.from), (tr(.qsoTo), q.to), (tr(.qsoName), q.name), ("QTH", q.qth), ("RST", q.rst)]
        return all.compactMap { k, v in v.map { (k, $0) } }
    }
    var body: some View {
        if !q.isEmpty {
            HStack(spacing: 12) {
                ForEach(items, id: \.0) { k, v in HStack(spacing: 4) { Text(k).foregroundStyle(.secondary); Text(v).bold().textSelection(.enabled) } }
            }.font(.callout).help(tr(.qsoHelp))
        }
    }
}
/// Feld Hell is read by eye: the drawing is shown, with the latest part in view.
struct HellView: View {
    var g: HellImage
    private var cg: CGImage? {
        guard let p = CGDataProvider(data: Data(g.pixels) as CFData) else { return nil }
        return CGImage(width: g.width, height: g.height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: g.width, space: CGColorSpaceCreateDeviceGray(),
                       bitmapInfo: CGBitmapInfo(rawValue: 0), provider: p, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
    var body: some View {
        if let c = cg {
            Tail(.trailing) { Image(decorative: c, scale: 1).resizable().interpolation(.medium).frame(width: CGFloat(g.width) * 2, height: CGFloat(g.height) * 1.1) }
                .frame(maxWidth: CGFloat(g.width) * 2).background(.white).clipShape(RoundedRectangle(cornerRadius: 4))
                .accessibilityLabel(tr(.hellLabel)).help(tr(.hellHelp))
                .contextMenu { Button(tr(.copyImage)) { NSPasteboard.general.clearContents(); NSPasteboard.general.writeObjects([NSImage(cgImage: c, size: NSSize(width: g.width * 2, height: g.height * 2))]) } }
        }
    }
}

// MARK: voice

struct VoicePage: View {
    @ObservedObject var model: Model
    var body: some View {
        VStack(spacing: 0) {
            Header(title: tr(.voice), note: tr(.voiceNote)) {
                SpeechPicker(model: model).labelsHidden().frame(width: 150)
                Button { copy(model.spokenText) } label: { Image(systemName: "doc.on.doc") }.help(tr(.copyAll)).accessibilityLabel(tr(.copyAll)).disabled(model.spoken.isEmpty)
            }
            if model.spoken.isEmpty {
                let none = !SpeechWriter.supported || model.speechLanguages.isEmpty
                Empty(icon: "text.bubble", title: none ? tr(.noSpeech) : model.speech == "off" ? tr(.speechOff) : model.hearingVoice ? tr(.hearing) : tr(.noVoice),
                      text: !SpeechWriter.supported ? tr(.noSpeechMac) : none ? tr(.noSpeechText) : model.speech == "off" ? tr(.speechOffText) : tr(.noVoiceText))
            } else {
                Divider()
                Tail {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(model.spoken) { s in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(s.when).font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 60, alignment: .leading)
                                words(s.line).textSelection(.enabled)
                            }.accessibilityElement(children: .combine)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 10)
                }
            }
        }
    }
    private func words(_ l: SpokenLine) -> Text {
        l.words.reduce(Text("")) { $0 + Text($1.text).foregroundColor($1.sure < 0.3 ? .secondary : .primary) }
    }
}
struct SpeechPicker: View {
    @ObservedObject var model: Model
    var body: some View {
        Picker(tr(.speechLanguage), selection: $model.speech) {
            Text(tr(.speechAuto)).tag("auto")
            ForEach(SpeechWriter.languages.filter { model.speechLanguages.contains($0.0) }, id: \.0) { Text(core($0.1)).tag($0.0) }
            Divider(); Text(tr(.speechNone)).tag("off")
        }.help(tr(.speechHelp))
    }
}

// MARK: images

/// An SSTV or fax image, even half done. The engine sends it again with the same `id` and more rows.
struct Picture: Identifiable, Equatable {
    var id: Int, mode: String, when: String, kHz: Double?
    var width: Int, height: Int, rows: Int, color: Bool, pixels: [UInt8], done: Bool
    static func == (a: Picture, b: Picture) -> Bool { a.id == b.id && a.rows == b.rows && a.done == b.done && a.height == b.height }

    /// Rows not yet received stay out: what was not received is not drawn.
    var image: CGImage? {
        let n = color ? 3 : 1, h = min(rows, pixels.count / max(1, width * n))
        guard width > 0, h > 0, let p = CGDataProvider(data: Data(pixels[0..<(width * h * n)]) as CFData) else { return nil }
        return CGImage(width: width, height: h, bitsPerComponent: 8, bitsPerPixel: 8 * n, bytesPerRow: width * n, space: color ? CGColorSpace(name: CGColorSpace.sRGB)! : CGColorSpaceCreateDeviceGray(),
                       bitmapInfo: CGBitmapInfo(rawValue: 0), provider: p, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
final class ImageBook: ObservableObject {
    @Published private(set) var list: [Picture] = []
    @Published var picked: Int?          // nil = the last one
    @Published var problem: String?
    private(set) var total = 0
    func put(_ p: Picture) {
        if let i = list.firstIndex(where: { $0.id == p.id }) { list[i] = p } else { list.append(p); total += 1; if list.count > 40 { list.removeFirst() } }
    }
    func clear() { list = []; picked = nil; total = 0 }
    var current: Picture? { list.first { $0.id == picked } ?? list.last }
    func save(_ p: Picture) {
        let s = NSSavePanel(); s.allowedContentTypes = [.png]; s.nameFieldStringValue = "\(p.mode) \(p.when.replacingOccurrences(of: ":", with: "")).png"
        guard s.runModal() == .OK, let u = s.url, let c = p.image else { return }
        do {
            guard let d = NSBitmapImageRep(cgImage: c).representation(using: .png, properties: [:]) else { return }
            try d.write(to: u); problem = nil
        } catch { problem = error.localizedDescription }
    }
}
struct ImagesPage: View {
    @ObservedObject var images: ImageBook
    var body: some View {
        VStack(spacing: 0) {
            Header(title: tr(.images), note: images.current.map { p in core(p.mode) + (p.kHz.map { " · " + num($0, 1) + " kHz" } ?? "") + " · " + p.when } ?? "") {
                if let p = images.current {
                    Button { if let c = p.image { NSPasteboard.general.clearContents(); NSPasteboard.general.writeObjects([NSImage(cgImage: c, size: .zero)]) } } label: { Image(systemName: "doc.on.doc") }.help(tr(.copyImage)).accessibilityLabel(tr(.copyImage))
                    Button(tr(.saveImage)) { images.save(p) }
                }
            }
            if let p = images.current {
                Divider()
                if let e = images.problem { Text(e).font(.caption).foregroundStyle(Color.warn).padding(6) }
                if let c = p.image {
                    Image(decorative: c, scale: 1).resizable().interpolation(.medium).aspectRatio(contentMode: .fit)
                        .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityElement().accessibilityLabel(tr(.imageLabel, p.mode, p.when)).accessibilityAddTraits(.isImage)
                }
                if !p.done { ProgressView(value: Double(min(p.rows, p.height)), total: Double(max(1, p.height))) { Text(tr(.arriving, p.rows, p.height)).font(.caption) }.padding(.horizontal, 14).padding(.bottom, 8) }
                if images.list.count > 1 {
                    Divider()
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(images.list.reversed()) { q in
                                Button { images.picked = q.id == images.list.last?.id ? nil : q.id } label: {
                                    Group { if let c = q.image { Image(decorative: c, scale: 1).resizable().aspectRatio(contentMode: .fit) } else { Color.clear } }
                                        .frame(width: 84, height: 60).background(.quaternary)
                                        .overlay(Rectangle().stroke(q.id == p.id ? Color.accentColor : .clear, lineWidth: 2))
                                }.buttonStyle(.plain).help("\(q.mode) \(q.when)").accessibilityLabel(tr(.imageLabel, q.mode, q.when))
                            }
                        }.padding(8)
                    }.frame(height: 76)
                }
            } else { Empty(icon: "photo", title: tr(.noImages), text: tr(.noImagesText)) }
        }
    }
}

// MARK: one signal

struct SignalPage: View {
    @ObservedObject var model: Model
    @ObservedObject var desk: Desk
    var id: Int
    /// Modes that give one message per row, on the Messages page.
    static func asMessages(_ m: String) -> Bool {
        ["FT8", "FT4", "WSPR", "JT65", "JT9", "DSC", "ALE 2G", "SELCAL", "CHU", "Selcall HF", "IBP", "DMR", "C4FM", "D-STAR", "NXDN", "P25", "M17", "POCSAG", "AIS", "RS41", "M10", "M20", "DFM", "iMet", "VDL2", "LRPT", "FLEX", "dPMR", "TETRA", "EDACS", "MPT1327", "RDS", "UAT", "Inmarsat-C", "ARDOP", "MSK144", "ACARS", "ADS-B", "TPMS", "Sensore", "LoRa", "LoRaWAN", "LoRa APRS", "Meshtastic"].contains(m) || ["JS8", "FST4", "JT4", "Q65", "Packet"].contains { m.hasPrefix($0) }
    }
    /// The page where the content of a mode ends up, if it has one.
    static func home(_ m: String) -> Page? {
        if m == "HFDL" { return .air }; if asMessages(m) { return .messages }; if m.hasPrefix("FreeDV") || m.hasPrefix("Voce") { return .voice }
        if m.hasPrefix("SSTV") || m.hasPrefix("Meteofax") || m == "LRPT" { return .images }
        return Streamed.has(m) || ["CW", "RTTY", "PSK", "QPSK", "NAVTEX", "STANAG 4", "Feld Hell"].contains { m.hasPrefix($0) } ? .texts : nil
    }
    var body: some View {
        if let s = model.signals.first(where: { $0.id == id }) {
            VStack(spacing: 0) {
                Header(title: core(s.hit.mode), note: model.names[s.id].map { tr(.yourName, $0) } ?? "") {
                    Button(tr(.bandFrom1), systemImage: "arrow.left.and.right.square") { model.band.pick(s) }.help(tr(.bandFromHelp))
                    Button(tr(.nameSignal), systemImage: "tag") { model.newName = model.names[s.id] ?? ""; model.renaming = s }.help(tr(.nameHelp))
                }
                Divider()
                ScrollView { facts(s).padding(14).frame(maxWidth: .infinity, alignment: .leading) }
            }
        } else { Empty(icon: Old.icon("waveform.slash", "waveform"), title: tr(.signalGone), text: tr(.signalGoneText)) }
    }
    @ViewBuilder private func rows(_ s: Signal) -> some View {
        let h = s.hit
        fact(tr(.center), num(h.center) + " Hz")
        if let r = model.tuned?.radio(h.center) { fact(tr(.onAir), num(r, 2) + " kHz") }
        fact(tr(.width), num(max(1, h.hi - h.lo)) + " Hz")
        if h.snr.isFinite { fact("SNR", String(format: "%+.0f dB", h.snr) + " " + tr(.in25k)) }
        if s.count > 1 { fact(tr(.stationsHeard), "\(s.count)") }
        fact(tr(.lastHeard), model.isActive(s) ? tr(.now) : model.ago(s))
    }
    private func facts(_ s: Signal) -> some View {
        let h = s.hit
        return VStack(alignment: .leading, spacing: 14) {
            Label { Text([h.certainty.label, core(h.detail)].filter { !$0.isEmpty }.joined(separator: " · ")) } icon: { Image(systemName: h.certainty.icon).foregroundStyle(h.certainty.color) }
            if #available(macOS 13, *), !Old.pretend { Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 6) { rows(s) } }
            else { VStack(alignment: .leading, spacing: 6) { rows(s) } }
            if h.mode.hasPrefix("FreeDV") && h.detail == "voce decodificata" || ["DMR", "C4FM", "D-STAR", "NXDN", "P25", "M17", "dPMR"].contains(h.mode) { Toggle(tr(.digitalVoice), isOn: $model.digitalOn).toggleStyle(.switch).help(tr(.digitalVoiceHelp)) }
            if let k = usually(h) { Text(tr(.usually, k)).font(.callout).foregroundStyle(.secondary).help(tr(.usuallyHelp)) }
            QsoLine(q: s.qso)
            if let g = s.hell { HellView(g: g) }
            if !s.log.isEmpty { Text(s.log).font(.system(.body, design: .monospaced)).textSelection(.enabled) }
            // modes followed by a reader of their own keep their text among the texts
            if s.log.isEmpty, let e = model.texts.list.last(where: { $0.mode == h.mode && abs($0.hz - h.center) < max(100, h.hi - h.lo) }), !e.text.isEmpty {
                QsoLine(q: e.qso); Text(String(e.text.suffix(1500))).font(.system(.body, design: .monospaced)).textSelection(.enabled)
            }
            if let p = Self.home(h.mode) { Button(tr(p == .messages ? .seeMessages : p == .texts ? .seeTexts : p == .voice ? .seeVoice : p == .images ? .seeImages : .seePlanes)) { desk.sel = .page(p) } }
            // sure of the mode: the others stay at hand but out of the way
            if h.certainty == .verified, !s.likely.isEmpty { DisclosureGroup(tr(.likelyTitle)) { LikelyChips(pick: model.band, signal: s, active: model.active, titled: false).padding(.top, 6) }.foregroundStyle(.secondary) }
            else { LikelyChips(pick: model.band, signal: s, active: model.active) }
        }
    }
    /// What usually transmits here, if the KiwiSDR is near a known frequency.
    private func usually(_ h: Hit) -> String? {
        guard model.onKiwi, let t = model.tuned else { return nil }
        let l = KnownFrequency.near(t.radio(h.center) ?? t.kHz)
        return l.isEmpty ? nil : l.map { core($0.name) }.joined(separator: " · ")
    }
    @ViewBuilder private func fact(_ k: String, _ v: String) -> some View {
        if #available(macOS 13, *), !Old.pretend { GridRow { Text(k).foregroundStyle(.secondary); Text(v).monospacedDigit().textSelection(.enabled) } }
        else { HStack(spacing: 8) { Text(k).foregroundStyle(.secondary).frame(width: 118, alignment: .leading); Text(v).monospacedDigit().textSelection(.enabled) } }
    }
}
