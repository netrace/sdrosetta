import SwiftUI
import AppCore
import CryptoKit
import Security

/// Updates from the GitHub releases. Looking asks only for the list of versions and sends nothing about the user;
/// installing happens when the app is closed, or on a click, and only if the DMG carries the author's signature (`scripts/sign.swift`).
final class Updater: ObservableObject {
    static let shared = Updater()
    static let publicKey = "A3+b2FGm/5OgDDALBiyaJXTYdqnprNxImzIQ0FCJJr4="
    enum State: Equatable { case idle, checking, found, loading, installing, ready, failed(String) }
    struct Release { var version: String, page: URL, dmg: URL?, sig: URL? }
    @Published private(set) var state = State.idle
    @Published private(set) var release: Release?
    @Published private(set) var progress = 0.0
    @Published var auto: Bool { didSet { d.set(auto, forKey: "updateAuto") } }
    /// New versions are fetched by themselves and installed when the app is closed.
    @Published var silent: Bool { didSet { d.set(silent, forKey: "updateSilent"); if silent, state == .found { prepare() } else if !silent, state == .ready { drop(); state = .found } } }
    /// Fetching without a word: nothing is shown until it is ready.
    @Published private(set) var quiet = false
    /// The new app, checked, on the same disk as this one.
    private var fresh: URL?, closing: NSObjectProtocol?
    private let d = UserDefaults.standard
    private var timer: Timer?, watch: NSKeyValueObservation?
    private static let id = Bundle.main.bundleIdentifier ?? ""
    /// Test copies ask only a local server, and only if told to.
    private static let test: URL? = {
        let a = CommandLine.arguments
        guard id.hasPrefix("local.modefinder.prova."), let i = a.firstIndex(of: "--update-feed"), i + 1 < a.count, let u = URL(string: a[i + 1]), u.host == "127.0.0.1" else { return nil }
        return u
    }()
    private static let feed = test ?? (id == "local.modefinder" ? URL(string: "https://api.github.com/repos/netrace/sdrosetta/releases/latest") : nil)
    /// Closes what is open (a recording) before the app quits.
    var before: (() -> Void)?
    private static let largest = 200_000_000

    private init() { auto = d.object(forKey: "updateAuto") as? Bool ?? true; silent = d.object(forKey: "updateSilent") as? Bool ?? true }

    /// Looks by itself once a day, also when the app stays open for days.
    func start() {
        guard Self.feed != nil, timer == nil else { return }
        closing = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in self?.closed() }
        DispatchQueue.main.asyncAfter(deadline: .now() + (Self.test == nil ? 5 : 0.5)) { self.daily() }
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in self?.daily() }
    }
    private func daily() {
        guard auto, state == .idle, abs(Date().timeIntervalSince(d.object(forKey: "updateLast") as? Date ?? .distantPast)) > 86400 else { return }
        look(asked: false)
    }
    /// `asked`: the user wants an answer even if there is nothing new.
    func look(asked: Bool) {
        switch state { case .checking, .loading, .installing, .ready: return; default: break }
        guard let u = Self.feed else { return }
        state = .checking
        var q = URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        q.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept"); q.setValue("SDRosetta", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: q) { data, r, _ in
            let good = (r as? HTTPURLResponse)?.statusCode == 200, found = good ? data.flatMap(Self.read) : nil
            DispatchQueue.main.async { self.answer(found, asked) }
        }.resume()
    }
    private func answer(_ r: Release?, _ asked: Bool) {
        guard let r else { state = .idle; if asked { Self.say(tr(.updNoAnswer), tr(.updNoAnswerText)) }; return }
        d.set(Date(), forKey: "updateLast")
        guard Self.newer(r.version, About.version) else { state = .idle; if asked { Self.say(tr(.updNone), tr(.updNoneText, About.version)) }; return }
        if !asked, d.string(forKey: "updateSkipped") == r.version { state = .idle; return }
        release = r; state = .found
        if Self.test != nil, CommandLine.arguments.contains("--update-now") { install() } else if silent { prepare() }
    }
    /// Not now: silent until the next version.
    func skip() { if let r = release { d.set(r.version, forKey: "updateSkipped") }; drop(); release = nil; state = .idle }
    func news() { if let r = release { NSWorkspace.shared.open(r.page) } }

    private static func read(_ data: Data) -> Release? {
        struct Asset: Decodable { var name: String, browser_download_url: String }
        struct Answer: Decodable { var tag_name: String, assets: [Asset] }
        guard let a = try? JSONDecoder().decode(Answer.self, from: data) else { return nil }
        let v = a.tag_name.hasPrefix("v") ? String(a.tag_name.dropFirst()) : a.tag_name
        guard !v.isEmpty, v.allSatisfy({ $0.isASCII && $0.isNumber || $0 == "." }), let page = URL(string: "https://github.com/netrace/sdrosetta/releases/tag/v\(v)") else { return nil }
        func file(_ n: String) -> URL? {
            a.assets.first { $0.name == n }.flatMap { URL(string: $0.browser_download_url) }.flatMap { $0.scheme == "https" || test != nil && $0.host == "127.0.0.1" ? $0 : nil }
        }
        return Release(version: v, page: page, dmg: file("SDRosetta-\(v).dmg"), sig: file("SDRosetta-\(v).dmg.sig"))
    }
    /// 2.10 comes after 2.9, and 2.4 is the same as 2.4.0.
    static func newer(_ a: String, _ b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) { let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0; if p != q { return p > q } }
        return false
    }

    // MARK: installing

    /// The app can replace itself only where it can write, and not while it runs from the DMG or from the copy macOS makes of a quarantined app.
    private var replaceable: Bool {
        let u = Bundle.main.bundleURL, p = u.path
        return !p.contains("/AppTranslocation/") && !p.hasPrefix("/Volumes/") && FileManager.default.isWritableFile(atPath: u.deletingLastPathComponent().path) && FileManager.default.isWritableFile(atPath: p)
    }
    func install() {
        guard let r = release else { return }
        switch state { case .found, .failed, .ready: break; default: return }
        guard replaceable, let dmg = r.dmg, let sig = r.sig else { news(); return }
        if state == .ready { do { try swap(); relaunch(Bundle.main.bundleURL) } catch { drop(); state = .failed((error as? Problem)?.text ?? error.localizedDescription) }; return }
        fetch(dmg, sig, r)
    }
    /// Fetches and checks the new version without a word; whatever goes wrong, it is simply offered as before. One attempt at installing a version by itself: after that the user decides.
    private func prepare() {
        guard let r = release, state == .found, replaceable, let dmg = r.dmg, let sig = r.sig, d.string(forKey: "updateTried") != r.version else { return }
        quiet = true; fetch(dmg, sig, r)
    }
    /// The app is closing.
    private func closed() {
        guard state == .ready, silent, let r = release else { return }
        d.set(r.version, forKey: "updateTried"); try? swap()
    }
    /// The exchange is a single step: either the old app is there or the new one.
    private func swap() throws {
        guard let f = fresh, Self.whole(f) else { throw Problem(text: tr(.updBad)) }
        _ = try FileManager.default.replaceItemAt(Bundle.main.bundleURL, withItemAt: f); drop()
    }
    private func drop() { if let f = fresh { try? FileManager.default.removeItem(at: f.deletingLastPathComponent()) }; fresh = nil }
    private func fetch(_ dmg: URL, _ sig: URL, _ r: Release) {
        state = .loading; progress = 0; let free = !quiet
        // by itself never on a connection the user pays for by the amount, or has asked to spare
        func ask(_ u: URL) -> URLRequest { var q = URLRequest(url: u); q.allowsExpensiveNetworkAccess = free; q.allowsConstrainedNetworkAccess = free; return q }
        URLSession.shared.dataTask(with: ask(sig)) { s, a, _ in
            guard (a as? HTTPURLResponse)?.statusCode == 200, let s, s.count < 1000 else { self.fail(tr(.updNoLoad)); return }
            let t = URLSession.shared.downloadTask(with: ask(dmg)) { f, a, _ in
                guard (a as? HTTPURLResponse)?.statusCode == 200, let f else { self.fail(tr(.updNoLoad)); return }
                do { try self.put(f, s, r) } catch let e as Problem { self.fail(e.text) } catch { self.fail(error.localizedDescription) }
            }
            self.watch = t.progress.observe(\.fractionCompleted) { p, _ in let v = p.fractionCompleted; DispatchQueue.main.async { self.progress = v } }
            t.resume()
        }.resume()
    }
    private struct Problem: Error { var text: String }
    private func fail(_ s: String) { DispatchQueue.main.async { if self.quiet { self.quiet = false; self.state = .found } else { self.state = .failed(s) } } }

    /// Off the main thread. The installed app is touched only by the last step, once everything has been checked.
    private func put(_ file: URL, _ sig: Data, _ r: Release) throws {
        let fm = FileManager.default, here = Bundle.main.bundleURL
        guard (try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? .max) < Self.largest else { throw Problem(text: tr(.updBad)) }
        let bytes = try Data(contentsOf: file)
        guard let k = Data(base64Encoded: Self.publicKey).flatMap({ try? Curve25519.Signing.PublicKey(rawRepresentation: $0) }),
              let s = Data(base64Encoded: String(decoding: sig, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)), k.isValidSignature(s, for: bytes) else { throw Problem(text: tr(.updBad)) }
        DispatchQueue.main.async { if !self.quiet { self.state = .installing } }
        // on the same disk as the app, so that the exchange is a single step
        let work = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: here, create: true)
        var kept = false; defer { if !kept { try? fm.removeItem(at: work) } }
        // what was checked is what gets opened: not the file again
        let image = work.appendingPathComponent("update.dmg"), disk = work.appendingPathComponent("disk"), fresh = work.appendingPathComponent(here.lastPathComponent)
        try bytes.write(to: image); try fm.createDirectory(at: disk, withIntermediateDirectories: true)
        guard Self.run("/usr/bin/hdiutil", ["attach", "-quiet", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", disk.path, image.path]) else { throw Problem(text: tr(.updBad)) }
        do { defer { _ = Self.run("/usr/bin/hdiutil", ["detach", "-quiet", "-force", disk.path]) }
            try fm.copyItem(at: disk.appendingPathComponent("SDRosetta.app"), to: fresh)
        }
        guard let b = Bundle(url: fresh), b.bundleIdentifier == Self.id, b.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == r.version,
              Self.newer(r.version, About.version), Self.whole(fresh) else { throw Problem(text: tr(.updBad)) }
        if let least = b.object(forInfoDictionaryKey: "LSMinimumSystemVersion") as? String {
            let v = ProcessInfo.processInfo.operatingSystemVersion
            if Self.newer(least, "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)") { throw Problem(text: tr(.updOldMac, least)) }
        }
        try? fm.removeItem(at: image); kept = true
        DispatchQueue.main.async {
            self.fresh = fresh
            guard self.quiet else { do { try self.swap(); self.relaunch(here) } catch { self.drop(); self.fail((error as? Problem)?.text ?? error.localizedDescription) }; return }
            self.quiet = false; self.d.removeObject(forKey: "updateLast")
            if self.silent { self.state = .ready } else { self.drop(); self.state = .found }
        }
    }
    /// Every file of the app matches its seal.
    private static func whole(_ u: URL) -> Bool {
        var c: SecStaticCode?
        guard SecStaticCodeCreateWithPath(u as CFURL, [], &c) == errSecSuccess, let c else { return false }
        return SecStaticCodeCheckValidity(c, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate), nil) == errSecSuccess
    }
    private static func run(_ tool: String, _ args: [String]) -> Bool {
        let p = Process(); p.executableURL = URL(fileURLWithPath: tool); p.arguments = args; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return false }
        p.waitUntilExit(); return p.terminationStatus == 0
    }
    /// A small helper waits for this process to end, then opens the new app.
    private func relaunch(_ app: URL) {
        before?()
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; exec /usr/bin/open \"$2\"", "sh", String(ProcessInfo.processInfo.processIdentifier), app.path]
        try? p.run(); DispatchQueue.main.asyncAfter(deadline: .now() + 1) { NSApp.terminate(nil) }
    }
    private static func say(_ t: String, _ s: String) { let a = NSAlert(); a.messageText = t; a.informativeText = s; Old.activate(); a.runModal() }
}

/// The strip at the top of the window when there is a new version.
struct UpdateBar: View {
    @ObservedObject var up: Updater
    @ObservedObject var model: Model
    var body: some View {
        if let r = up.release, !up.quiet {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.down.circle.fill").foregroundStyle(Color.accentColor)
                    switch up.state {
                    case .loading: Text(tr(.updLoading, r.version)); ProgressView(value: up.progress).frame(maxWidth: 180).accessibilityLabel(tr(.updLoading, r.version)); Spacer(minLength: 0)
                    case .installing: Text(tr(.updInstalling)); ProgressView().controlSize(.small); Spacer(minLength: 0)
                    default:
                        if case .failed(let why) = up.state { Text(why).foregroundStyle(Color.warn).lineLimit(2) } else { Text(up.state == .ready ? tr(.updReady, r.version) : tr(.updFound, r.version, About.version)).lineLimit(1) }
                        Spacer(minLength: 0)
                        Button(tr(.updNews)) { up.news() }
                        Button(tr(.updInstall)) { up.install() }.buttonStyle(.borderedProminent).disabled(model.recording != nil).help(model.recording != nil ? tr(.updRecording) : tr(up.state == .ready ? .updReadyHelp : .updInstallHelp))
                        Button { up.skip() } label: { Image(systemName: "xmark") }.buttonStyle(.borderless).help(tr(.updSkip)).accessibilityLabel(tr(.updSkip))
                    }
                }.padding(.horizontal, 12).padding(.vertical, 6)
                Divider()
            }.background(Color.accentColor.opacity(0.1))
        }
    }
}
