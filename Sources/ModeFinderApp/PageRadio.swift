import SwiftUI
import WebKit
import ModeCore
import AppCore

/// Listens to a WebSDR through its own web page, shown in a window: the page is the original one and does all the receiving,
/// SDRosetta only takes the sound it plays, as a virtual audio cable would. This is on purpose: the author of WebSDR does not allow
/// its audio code to be reused or its protocol to be rebuilt, and suggests feeding the page's sound to a decoding program.
final class PageRadio: NSObject, PageSource, WKNavigationDelegate, WKScriptMessageHandler, WKUIDelegate, NSWindowDelegate {
    var onSamples: (([Float], Double) -> Void)?, onState: ((KiwiSource.State) -> Void)?
    /// The user tuned on the page itself.
    var onTune: ((KiwiTune) -> Void)?
    /// The user closed the page.
    var onClosed: (() -> Void)?
    let smeter = -127.0
    private let queue: DispatchQueue
    // everything below only on the main thread
    private var window: NSWindow?, web: WKWebView?, tune = KiwiTune(), timer: Timer?, state = KiwiSource.State.off, heard = Date.distantPast, opened = Date(), settled = Date.distantPast
    init(queue: DispatchQueue) { self.queue = queue }

    func start(_ t: KiwiTune) { DispatchQueue.main.async { self.open(t) } }
    func stop() { DispatchQueue.main.async { self.close() } }
    func retune(_ t: KiwiTune) { DispatchQueue.main.async { self.move(t) } }

    /// Copies what goes to the loudspeaker and leaves the page silent: SDRosetta plays it, filtered, if the user wants.
    private static let tap = """
    (function(){
      var N=window.AudioNode; if(!N||N.prototype.sdrosetta) return; N.prototype.sdrosetta=true;
      var link=N.prototype.connect, taps=new WeakMap();
      function tap(c){
        var t=taps.get(c); if(t) return t;
        t=c.createScriptProcessor(4096,1,1); taps.set(c,t);
        t.onaudioprocess=function(e){
          var x=e.inputBuffer.getChannelData(0), n=x.length, b=new Uint8Array(2*n), s='';
          for(var i=0;i<n;i++){ var v=Math.max(-32768,Math.min(32767,Math.round(x[i]*32767))); b[2*i]=v&255; b[2*i+1]=(v>>8)&255; }
          for(var k=0;k<b.length;k+=4096) s+=String.fromCharCode.apply(null,b.subarray(k,k+4096));
          window.webkit.messageHandlers.sound.postMessage([c.sampleRate,btoa(s)]);
        };
        link.call(t,c.destination); return t;
      }
      N.prototype.connect=function(d,o){
        if(d instanceof AudioDestinationNode){ link.call(this,tap(this.context),o||0); return d; }
        return link.apply(this,arguments);
      };
    })();
    """
    /// In CW the page is put in USB 700 Hz below, as for the other receivers.
    private static func asked(_ t: KiwiTune) -> (kHz: Double, mode: String) {
        switch t.mode { case .cw: (t.kHz - KiwiTune.cwTone / 1000, "usb"); case .usb: (t.kHz, "usb"); case .lsb: (t.kHz, "lsb"); case .am: (t.kHz, "am"); case .fm: (t.kHz, "fm") }
    }
    /// `?tune=` is the way offered by WebSDR to choose frequency and mode from outside.
    static func address(_ t: KiwiTune) -> URL? {
        guard let b = t.base, var c = URLComponents(url: b, resolvingAgainstBaseURL: false) else { return nil }
        let a = asked(t); c.queryItems = [URLQueryItem(name: "tune", value: String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), a.kHz) + a.mode)]
        return c.url
    }
    private func open(_ t: KiwiTune) {
        close(); tune = t
        guard let u = Self.address(t) else { set(.failed("Indirizzo del ricevitore non valido")); return }
        let c = WKWebViewConfiguration(); c.mediaTypesRequiringUserActionForPlayback = []; c.websiteDataStore = .nonPersistent()
        if #available(macOS 14, *) { c.preferences.inactiveSchedulingPolicy = .none }                                        // behind other windows it must keep playing
        c.userContentController.addUserScript(WKUserScript(source: Self.tap, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        c.userContentController.add(Weak(self), name: "sound")
        let v = WKWebView(frame: NSRect(x: 0, y: 0, width: 1060, height: 700), configuration: c); v.navigationDelegate = self; v.uiDelegate = self
        let w = NSWindow(contentRect: v.frame, styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        w.contentView = v; w.isReleasedWhenClosed = false; w.delegate = self; w.title = "WebSDR · " + t.name; w.setFrameAutosaveName("websdr")
        web = v; window = w; w.orderFront(nil)
        opened = Date(); heard = .distantPast; settled = Date().addingTimeInterval(6); set(.connecting)
        v.load(URLRequest(url: u, timeoutInterval: 20))
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.look() }
    }
    private func close() {
        timer?.invalidate(); timer = nil
        web?.configuration.userContentController.removeAllScriptMessageHandlers(); web?.stopLoading(); web?.loadHTMLString("", baseURL: nil); web = nil
        window?.delegate = nil; window?.close(); window = nil; set(.off)
    }
    private func move(_ t: KiwiTune) {
        guard let web else { return }
        if t.url != tune.url { open(t); return }
        let old = tune; tune = t; let a = Self.asked(t), b = Self.asked(old)
        guard a != b else { return }
        settled = Date().addingTimeInterval(3)
        if a.mode == b.mode {       // same as typing in the page's frequency box and pressing Return
            web.evaluateJavaScript("(function(){var f=document.freqform;if(!f||!f.frequency)return false;f.frequency.value='\(String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), a.kHz))';f.requestSubmit?f.requestSubmit():f.onsubmit();return true})()") { [weak self] r, _ in
                if r as? Bool != true { self?.reload() }
            }
        } else { reload() }
    }
    private func reload() { settled = Date().addingTimeInterval(6); if let u = Self.address(tune) { web?.load(URLRequest(url: u, timeoutInterval: 20)) } }
    /// Every second: is there sound, and has the user tuned on the page? Without this the log would carry a wrong frequency.
    private func look() {
        let silent = Date().timeIntervalSince(heard)
        if state == .connecting, Date().timeIntervalSince(opened) > 15 { set(.waiting("La pagina del WebSDR non suona ancora: se mostra un pulsante per avviare l'audio, premilo")) }
        else if state == .on, silent > 10 { set(.waiting("La pagina del WebSDR non suona più: guarda che cosa dice la sua finestra")) }
        guard Date() > settled else { return }
        web?.evaluateJavaScript("(function(){var f=document.freqform;return f&&f.frequency?[String(f.frequency.value),String(window.mode||'')]:null})()") { [weak self] r, _ in
            guard let self, Date() > settled, let l = r as? [String], l.count == 2, let k = Double(l[0].trimmingCharacters(in: .whitespaces)) else { return }
            let a = Self.asked(tune), m: KiwiMode? = switch l[1].uppercased() { case "USB": .usb; case "LSB": .lsb; case "CW": .cw; case "AM", "AMSYNC", "1": .am; case "FM": .fm; default: nil }
            let same = m == nil || m?.rawValue.lowercased() == a.mode || (m == .fm && a.mode == "fm")
            if abs(k - a.kHz) < 0.02, same { return }
            tune.kHz = k; if let m, !same || tune.mode == .cw { tune.mode = m }
            onTune?(tune)
        }
    }
    private func set(_ s: KiwiSource.State) { if s != state { state = s; onState?(s) } }

    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        guard web != nil, let l = m.body as? [Any], l.count == 2, let r = (l[0] as? NSNumber)?.doubleValue, r > 7000, r < 200_000, let s = l[1] as? String, let d = Data(base64Encoded: s) else { return }
        let b = [UInt8](d), x = (0..<b.count / 2).map { Float(Int16(bitPattern: UInt16(b[2 * $0 + 1]) << 8 | UInt16(b[2 * $0]))) / 32768 }
        guard x.contains(where: { $0 != 0 }) else { return }                                    // before the stream starts the page plays zeros
        heard = Date(); set(.on)
        queue.async { self.onSamples?(x, r) }
    }
    func webView(_ v: WKWebView, didFail n: WKNavigation!, withError e: Error) { failed(e) }
    func webView(_ v: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { failed(e) }
    private func failed(_ e: Error) { guard web != nil, (e as NSError).code != NSURLErrorCancelled else { return }; let m = e.localizedDescription; close(); set(.failed("WebSDR non raggiungibile: \(m)")) }
    /// Links to other sites go to the browser: this window is only the receiver.
    func webView(_ v: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures f: WKWindowFeatures) -> WKWebView? {
        if a.navigationType == .linkActivated, let u = a.request.url, ["http", "https"].contains(u.scheme) { NSWorkspace.shared.open(u) }
        return nil
    }
    func windowWillClose(_ n: Notification) { window?.delegate = nil; onClosed?() }
    /// The web view keeps its message handler alive: this breaks the circle.
    private final class Weak: NSObject, WKScriptMessageHandler {
        weak var to: PageRadio?
        init(_ t: PageRadio) { to = t }
        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { to?.userContentController(c, didReceive: m) }
    }
}
