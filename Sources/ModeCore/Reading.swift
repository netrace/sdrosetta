import Foundation

/// Un contenuto letto, di qualsiasi modo salvo FT8/FT4 (`FtMessage`) e HFDL (`HfdlMessage`).
/// Lo stesso `id` può tornare con più testo: il messaggio è lungo e sta ancora arrivando, la riga va sostituita.
public struct Reading: Sendable, Equatable, Identifiable {
    public let id: Int
    public let mode: String
    public let start: Double               // secondi di ascolto
    public let freq: Double                // Hz audio
    public let snr: Int?                   // in 2,5 kHz
    public var text: String
    public var from: String?, to: String?, grid: String?
    public var power: Int?                 // dBm dichiarati (WSPR)
    public var detail = ""                 // categoria della chiamata, …
    public var checked = true              // il controllo d'errore è tornato
    public var done = true                 // falso: il messaggio continua
    public var forced = false              // letto in una banda e con un modo scelti dall'utente
}

/// Un'immagine che cresce riga per riga: stesso `id`, `rows` che aumenta.
public struct RadioImage: Sendable, Equatable, Identifiable {
    public let id: Int
    public let mode: String
    public var start: Double               // secondi di ascolto
    public var width: Int, height: Int     // `height`: righe previste; nel fax cresce
    public var rows: Int                   // righe già pronte dall'alto
    public var color: Bool
    public var pixels: [UInt8]             // RGB per righe (grigio se `color` è falso: un byte per punto)
    public var done = false
}
