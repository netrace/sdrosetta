import Foundation

/// A decoded content, of any mode except FT8/FT4 (`FtMessage`) and HFDL (`HfdlMessage`).
/// The same `id` can return with more text: the message is long and still arriving, the row must be replaced.
public struct Reading: Sendable, Equatable, Identifiable {
    public let id: Int
    public let mode: String
    public let start: Double               // seconds of listening
    public let freq: Double                // audio Hz
    public let snr: Int?                   // in 2.5 kHz
    public var text: String
    public var from: String?, to: String?, grid: String?
    public var power: Int?                 // declared dBm (WSPR)
    public var detail = ""                 // category of the call, …
    public var checked = true              // the error check matched
    public var done = true                 // false: the message continues
    public var ended = false               // over, and the station had finished its last word
    public var twice = false               // a callsign counts only if it is there at least twice
    public var forced = false              // read in a band and with a mode chosen by the user
}

/// An image that grows row by row: same `id`, increasing `rows`.
public struct RadioImage: Sendable, Equatable, Identifiable {
    public let id: Int
    public let mode: String
    public var start: Double               // seconds of listening
    public var width: Int, height: Int     // `height`: expected rows; in fax it grows
    public var rows: Int                   // rows already done from the top
    public var color: Bool
    public var pixels: [UInt8]             // RGB by rows (grey if `color` is false: one byte per point)
    public var done = false
}
