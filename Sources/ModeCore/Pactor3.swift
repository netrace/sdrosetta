import Vectors
import Foundation

/// The text compression of PACTOR-2, 3 and 4: one plain Huffman tree and, for German and for English, sixteen trees chosen by the previous letter.
/// Trees and examples: SCS, "PACTOR-2/3/4 Advanced Data Compression", 2018.
enum PactorText {
    /// Entries in pairs (bit 0, bit 1): a letter in hexadecimal, or a dot = the next pair not used yet.
    private static let trees: [[Int]] = """
        ....20....65.......6e.6972.74...73..6461....756c.68..67.6d0d0a6f63......6266..7744.6b..7a.2e2c.....53.....4145.7076.3046..42.4349.54.4f...50...31.52....28294c4e.5a.4d.39.573579.32333436373848.4a55561c78.4b3f3d...71516a47.2d.3a.....212f...2a.222527.5f....262b3e40243c58.23...........59....3b5c..............5b5d7f7e7d7c7b605e1f1d1b191817161514131211101e0f0e0c0b090807060504030201001a
        ...20......64......65.......61.73....7775..627a69.4450.53.7641.6d.42.4d67...456e66.56.6b52..46..54.4b...4c68...474828.6c.436f31.0d..49576a10..72.5570..326336..2d5a.2b3435384f585b..74.16334e.39....71.374a........273078.............................................000102030405060708090a0b0c0e0f11121314151718191a1b1c1d1e1f212223242526292a2c2e2f3a3b3c3d3e3f4051595c5d5e5f60797b7c7d7e7f
        ....726e.69.20...73..6c.74..6d.....6862..67660d64.6375.6b...2c.2d78.717a.2e7717.70.656176..........296f.....................................................................................000102030405060708090a0b0c0e0f1011121314151618191a1b1c1d1e1f21222324252627282a2b2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606a797b7c7d7e7f
        ...20...67.64.65...74..6e.73.612e.752c69.7a.0d...6b.686f.66.6c.2d...6276.0f..77.10706d...293a72.......2763....................................................................................000102030405060708090a0b0c0e1112131415161718191a1b1c1d1e1f212223242526282a2b2f303132333435363738393b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606a7178797b7c7d7e7f
        ....656e..74..67.6373..6f6c.6d.72.76.20.6b..70.61.6264...68..0d.2d7a.66....1775.......2f6978........................................................................................000102030405060708090a0b0c0e0f1011121314151618191a1b1c1d1e1f2122232425262728292a2b2c2e303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606a7177797b7c7d7e7f
        ...20.....65....646f69.74.61.73...75.62666e..0d7a67.6d.63.6b772d.6c.2e680f2c..7210..70...29.............................................................................................000102030405060708090a0b0c0e1112131415161718191a1b1c1d1e1f21222324252627282a2b2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606a717678797b7c7d7e7f
        ...65.20...69..72..61...7a752e...742c732d.77.6f.0d.6c...66...70.1068..0f.626367.296e.6b6d7679...3a......27....................................................................................000102030405060708090a0b0c0e1112131415161718191a1b1c1d1e1f212223242526282a2b2f303132333435363738393b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f60646a71787b7c7d7e7f
        .....7420..65..6369736f..70...61.....0d2d.6775..7677.662c.62.2e.6b.79727a.6c..646d.686e....273a...........................................................................................000102030405060708090a0b0c0e0f101112131415161718191a1b1c1d1e1f21222324252628292a2b2f303132333435363738393b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606a71787b7c7d7e7f
        .65..6920...61.75.6c..72..0d.6f..77.2c2d.2e62...6e73...79....10686b767a...................................................................................................000102030405060708090a0b0c0e0f1112131415161718191a1b1c1d1e1f2122232425262728292a2b2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f60636466676a6d707174787b7c7d7e7f
        .....6e.756c.74.72...73.63.6d.62..206864..6b6717....7978.697a.0d66702e...2d....2f76...............................................................................................000102030405060708090a0b0c0e0f1011121314151618191a1b1c1d1e1f2122232425262728292a2b2c303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f6061656a6f71777b7c7d7e7f
        .6e.....73.7266...20.6d.637465..6c1767.2d..70.64...616b.626869..75....2c7a..................................................................................................000102030405060708090a0b0c0d0e0f1011121314151618191a1b1c1d1e1f2122232425262728292a2b2e2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606a6f71767778797b7c7d7e7f
        ..65...6c..69.74..6173.20.6f.75....63....64.6762.0d.0f2c2e..66702d....106e7277...3a6b7679...1729687a..........................................................................................000102030405060708090a0b0c0e11121314151618191a1b1c1d1e1f21222324252627282a2b2f303132333435363738393b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606a6d71787b7c7d7e7f
        ....6520.....7261.6e74.6c...69.6f...0d7375.77..0f2e.6d667a2c2d6b.62...67..103b64..................................................................................................000102030405060708090a0b0c0e1112131415161718191a1b1c1d1e1f2122232425262728292a2b2f303132333435363738393a3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f6063686a70717678797b7c7d7e7f
        ..65.20....73....74756c6972.616e..2e6b.0d.2c.62.2d..10...6d...66676f7a....................................................................................................000102030405060708090a0b0c0e0f1112131415161718191a1b1c1d1e1f2122232425262728292a2b2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606364686a7071767778797b7c7d7e7f
        ...20...69.61.656d....70.7574.0d0f73.....6f2d...62106c.66.172c566476.5767..2e3a...................................................................................................000102030405060708090a0b0c0e11121314151618191a1b1c1d1e1f2122232425262728292a2b2f303132333435363738393b3c3d3e3f404142434445464748494a4b4c4d4e4f50515253545558595a5b5c5d5e5f6063686a6b6e71727778797a7b7c7d7e7f
        .....6e..72...6d.646c67.63..74..7320.777a66.6870..622d...78.65.17.436b76..0d75..2c616f................................................................................................000102030405060708090a0b0c0e0f1011121314151618191a1b1c1d1e1f2122232425262728292a2b2e2f303132333435363738393a3b3c3d3e3f4041424445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f60696a71797b7c7d7e7f
        68..6b..65.6f..61.74.0d6c..6d..2e79.................................................................................................................000102030405060708090a0b0c0e0f101112131415161718191a1b1c1d1e1f202122232425262728292a2b2c2d2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606263646667696a6e70717273757677787a7b7c7d7e7f
        ....20....74....61....6f.69.7363...62.77..706d.64..660d.72.65..6c.506e6875.41...54.....443148..46..53.285276.4367.494d...32.42.27...35476b.456a71...56.384b79..334e51.345736394c4f55.....4a.2d........305a7a................2a2b................................000102030405060708090a0b0c0e0f101112131415161718191a1b1c1d1e1f212223242526292c2e2f373a3b3c3d3e3f4058595b5c5d5e5f60787b7c7d7e7f
        ..20....72..73.6e.64....61.636d.74.6c..76.65..712e.0d662c78.2d69797077...75.....67...62686f.27......293a............3f........................................................................000102030405060708090a0b0c0e0f101112131415161718191a1b1c1d1e1f212223242526282a2b2f303132333435363738393b3c3d3e404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606a6b7a7b7c7d7e7f
        ....20....6467.74.616573.63.6f....6c..6966.792d6e0d.2c75766b2e.............70.............................................................................................000102030405060708090a0b0c0e0f101112131415161718191a1b1c1d1e1f2122232425262728292a2b2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f6062686a6d717277787a7b7c7d7e7f
        ....6e..74.73.6f...67.636d.646c66.7265.76.61.6270.2d.6b..7a..2e...78.......68.............................................................................................000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f202122232425262728292a2b2c2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f60696a717577797b7c7d7e7f
        ...65..20..6f61.....74.6964796d72.73....2c.66.2e75..6c0d6b..62.2d6e..637677.67...70......27.........................................................................................000102030405060708090a0b0c0e0f101112131415161718191a1b1c1d1e1f21222324252628292a2b2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f60686a71787a7b7c7d7e7f
        ..68..20.69.65.6f..6172.73...75.7779..2c..6374.2e0d.6e2d6c...............2f646d707a...........................................................................................000102030405060708090a0b0c0e0f101112131415161718191a1b1c1d1e1f2122232425262728292a2b303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606266676a6b7176787b7c7d7e7f
        ..20.....746965......7368.2c6f7970.752e..0d.616d.6366.2d.77.6c.27.2f...29...................................................................................................000102030405060708090a0b0c0e0f101112131415161718191a1b1c1d1e1f212223242526282a2b303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606264676a6b6e717276787a7b7c7d7e7f
        ..20.65.69.....75...61.73.6f.772c2e..747964.0d42.2d72.76...6c..3a6a....296768.................................................................................................000102030405060708090a0b0c0e0f101112131415161718191a1b1c1d1e1f21222324252627282a2b2f303132333435363738393b3c3d3e3f4041434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606263666b6d6e7071787a7b7c7d7e7f
        .....6e..6c74.72.20.73...6364..697662.6d7075.6779..6b.0d78.2d...66....6a.......2c77...........................................................................................000102030405060708090a0b0c0e0f101112131415161718191a1b1c1d1e1f2122232425262728292a2b2e2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606165686f717a7b7c7d7e7f
        ......73.6c.74..726d.696e.64656367.6170..66.20622d..............................................................................................................000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f2122232425262728292a2b2c2e2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f60686a6b6f7175767778797a7b7c7d7e7f
        .....20.65..6c7969.6f61.73..75..74..64.2c0d72.2e.2d...622777.66676d......6376.................................................................................................000102030405060708090a0b0c0e0f101112131415161718191a1b1c1d1e1f21222324252628292a2b2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f60686a6b6e7071787a7b7c7d7e7f
        .65...612069.6f...72.7075......0d2e.2c.6d6e74.2d73.....6379.......................................................................................................000102030405060708090a0b0c0e0f101112131415161718191a1b1c1d1e1f2122232425262728292a2b2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f6062646667686a6b6c717677787a7b7c7d7e7f
        ..20....6e68.65.69.61..75..0d2e6f7472..6c.2c6779....272d73..........................................................................................................000102030405060708090a0b0c0e0f101112131415161718191a1b1c1d1e1f21222324252628292a2b2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f60626364666a6b6d70717677787a7b7c7d7e7f
        .....61656f..7020.69.756273..2e6d....2c..6e77.2d66..0d56..........................................................................................................000102030405060708090a0b0c0e0f101112131415161718191a1b1c1d1e1f2122232425262728292a2b2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f5051525354555758595a5b5c5d5e5f60636467686a6b6c7172747678797a7b7c7d7e7f
        ....6e..72..6620..64...6d75.77.746c.707673.63.62....67656f.2d.6978...2e61.2c.0d79...6b......68........................................................................................000102030405060708090a0b0c0e0f101112131415161718191a1b1c1d1e1f2122232425262728292a2b2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606a717a7b7c7d7e7f
        ...6f...686165.74....696b.7279.6c752063.0d2e...2d.............................................................................................................000102030405060708090a0b0c0e0f101112131415161718191a1b1c1d1e1f2122232425262728292a2b2c2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f60626466676a6d6e7071737677787a7b7c7d7e7f
        """.split { $0 == "\n" || $0 == " " }.map { row in
            var o: [Int] = [], next = 2, it = row.makeIterator()
            while let c = it.next() { if c == "." { o.append(next); next += 2 } else { o.append(-1 - Int(String([c, it.next()!]), radix: 16)!) } }
            return o
        }
    /// The sixteen letters that choose the next tree, in order.
    private static let before: [Int] = [32, 101, 110, 105, 114, 116, 115, 100, 97, 117, 108, 104, 103, 109, 111, 99]
    private static let high = Array("ÇüéâäàåçêëèïîìÄÅÉæÆôöòûùÿÖÜ¢£¥₧ƒáíóúñÑªº¿⌐¬½¼¡«»░▒▓│┤╡╢╖╕╣║╗╝╜╛┐└┴┬├─┼╞╟╚╔╩╦╠═╬╧╨╤╥╙╘╒╓╫╪┘┌█▄▌▐▀αßΓπΣσµτΦΘΩδ∞φε∩≡±≥≤⌠⌡÷≈°∙·√ⁿ²■\u{A0}")

    /// Data field → codes, still with run lengths and service blocks. `kind`: three bits of the status byte. Nil: reserved.
    static func codes(_ d: [UInt8], _ kind: Int) -> [Int]? {
        if kind == 0 { return d.filter { $0 != 0x1E }.map(Int.init) }
        if kind == 3 { return nil }
        let swap = [2, 5, 7].contains(kind), shift = kind < 4 ? nil : kind < 6 ? 0 : 16
        var o: [Int] = [], tree = 0, at = 0, raw = 0, left = 0
        for i in 0..<d.count * 8 {
            let bit = Int(d[i >> 3] >> (i & 7) & 1)
            if left > 0 { raw = raw >> 1 | bit << 6; left -= 1; if left == 0 { o.append(0x80 + raw) }; continue }
            at = trees[tree][at + bit]; guard at < 0 else { continue }
            let c = -1 - at; at = 0; tree = shift.flatMap { s in before.firstIndex(of: c).map { $0 + 1 + s } } ?? 0
            if c == 0x7F { left = 7; raw = 0 } else if c != 0x1E { o.append(swap && (c & 0x5F) > 0x40 && (c & 0x5F) < 0x5B ? c ^ 0x20 : c) }
        }
        return o
    }
    /// In place of the codes of a file.
    static let gap = -1
    /// Where one or more packets were lost: " … ".
    static let lost = -2
    /// Codes of consecutive packets → text. Runs and service blocks can start in one packet and end in the next.
    static func show(_ c: [Int]) -> String {
        var t = "", i = 0
        func put(_ v: Int, _ n: Int = 1) { let s: Character? = v == 13 ? "\n" : v >= 0x80 ? high[v - 0x80] : v >= 32 && v < 127 ? Character(UnicodeScalar(UInt8(v))) : nil; if let s { t += String(repeating: s, count: n) } }
        while i < c.count {
            if c[i] == gap { t += t.hasSuffix("\n") || t.isEmpty ? "[…]\n" : " […]\n"; i += 1 }
            else if c[i] == lost { t += " … "; i += 1 }
            else if c[i] == 0x1D { guard i + 2 < c.count else { break }; put(c[i + 1], c[i + 2] > 0x60 ? c[i + 2] - 0x60 : max(1, min(0x60, c[i + 2]))); i += 3 }
            else if c[i] == 0x1C { guard i + 1 < c.count else { break }; if c[i + 1] >= 0x60 { put(c[i + 1] - 0x60); i += 2 } else { while i < c.count, c[i] != 32 { i += 1 }; i += 1 } }
            else { put(c[i]); i += 1 }
        }
        return t
    }
}

/// PACTOR-3: up to 18 carriers every 120 Hz from 480 Hz, 100 symbols/s, six speeds, packets every 1.25 or 3.75 s, CRC-16.
/// Sources: ITU-R M.1798-1, annex 1 (carriers, headers, status byte) and, for what it leaves out (polynomials, order of the bits, whitening), the protocol notes of hfmodem by Saul St John (W9SSJ), CC BY 4.0.
/// What was found different on a real recording: the code does not start from zero nor end there, both ends are free, and the carrier order that follows from the header depends on the speed.
final class Pactor3Reader {
    static let mode = "PACTOR-3"
    static let sets: [[Int]] = [[5, 12], [3, 5, 7, 10, 12, 14], Array(2...15), Array(2...15), Array(1...16), Array(0...17)]
    static let swapped = [17, 16, 9, 10, 11, 12, 13, 14, 15, 2, 3, 4, 5, 6, 7, 8, 1, 0]
    private static let strides = [[0, 35, 69, 250, 563, 909], [0, 181, 321, 1122, 2407, 3876]]
    static let heads: [UInt32] = [0x1873174F, 0xFC0F6047, 0x0A4C7EA7, 0x09BCE11F, 0x8E67C43C, 0x7268A47B, 0x842BBA9B, 0x87DB2523, 0x4D55AA6A, 0xB15ACA2D, 0x4719D4CD, 0x44E94B75, 0x3CCD91A9, 0xC0C2F1EE, 0x3681EF0E, 0x357170B6]
    static let breakIn = 0xAD45A
    static let crc: [UInt16] = (0..<256).map { i in (0..<8).reduce(UInt16(i)) { c, _ in c & 1 == 1 ? c >> 1 ^ 0x8408 : c >> 1 } }
    static func right(_ f: [UInt8]) -> Bool { f.reduce(UInt16(0xFFFF)) { $0 >> 8 ^ crc[Int(($0 ^ UInt16($1)) & 255)] } == 0xF0B8 }
    /// Two bits → phase step.
    static func step(_ a: Int, _ b: Int) -> C { let r = Float(0.5).squareRoot(); return C(re: b == 1 ? r : -r, im: a == 1 ? -r : r) }
    /// Sixteen phase steps of a header: they alternate between the two carriers.
    static let steps: [[C]] = heads.map { h in
        let w = h & 0xFFF00FFF | (h >> 4 & 0xF000) | (h & 0xF000) << 4
        return (0..<16).map { i in let q = w >> UInt32(i / 4 * 8 + [2, 0, 6, 4][i % 4]); return step(Int(q & 1), Int(q >> 1 & 1)) }
    }
    static let pulse: [Float] = {
        let a = 0.5, v = (-240...240).map { k -> Double in
            let t = Double(k) / 80, d = 1 - 16 * a * a * t * t
            return abs(t) < 1e-9 ? 1 - a + 4 * a / .pi : abs(d) < 1e-6 ? a / 2.0.squareRoot() * ((1 + 2 / .pi) * sin(.pi / 4 / a) + (1 - 2 / .pi) * cos(.pi / 4 / a)) : (sin(.pi * t * (1 - a)) + 4 * a * t * cos(.pi * t * (1 + a))) / (.pi * t * d)
        }
        let s = v.reduce(0, +); return v.map { Float($0 / s) }
    }()
    /// Position in the air of each coded bit.
    static func order(_ level: Int, _ n: Int, _ long: Bool) -> [Int] {
        var o: [Int] = []; o.reserveCapacity(n)
        if level == 0 { let s = n / 16; var i = 0, w = 0; for _ in 0..<n { o.append(i); i += s; if i >= n { w += 1; i = w } } }
        else { let s = strides[long ? 1 : 0][level]; var i = n - s, w = i; for _ in 0..<n { o.append(i); i -= s; if i < 0 { w += 1; i = w } } }
        return o
    }
    /// Which of the two outputs of the code are sent, step by step.
    static func kept(_ level: Int) -> [(Bool, Bool)] {
        level < 4 ? [(true, true)] : level == 4 ? [(true, false), (true, true), (false, true)] : zip([0, 1, 0, 1, 1, 0, 1, 0], [1, 0, 1, 0, 1, 0, 1, 1]).map { ($0 == 1, $1 == 1) }
    }
    static func code(_ level: Int) -> (k: Int, a: Int, b: Int) { level == 0 ? (9, 0o753, 0o561) : (7, 0o117, 0o155) }

    /// Soft bits in transmission order (positive = 1) → field, if the CRC is right.
    static func field(_ v: [Float], _ level: Int, _ long: Bool) -> [UInt8]? {
        var s: [Float] = [], j = 0; let o = order(level, v.count, long), keep = kept(level)
        while j < v.count { for (a, b) in keep { if a { s.append(v[o[j]]); j += 1 } else { s.append(0) }; if b { s.append(v[o[j]]); j += 1 } else { s.append(0) } } }
        let n = s.count / 2, c = code(level), S = 1 << (c.k - 1)
        let sign = (0..<2 * S).map { (Float(($0 & c.a).nonzeroBitCount & 1) * 2 - 1, Float(($0 & c.b).nonzeroBitCount & 1) * 2 - 1) }
        var m = [Float](repeating: 0, count: S), next = m, from = [Bool](repeating: false, count: n * S)
        for t in 0..<n {
            let x = s[2 * t], y = s[2 * t + 1]
            for to in 0..<S {
                let a = to >> 1, b = a | S >> 1, u = a << 1 | to & 1, z = b << 1 | to & 1
                let p = m[a] + x * sign[u].0 + y * sign[u].1, r = m[b] + x * sign[z].0 + y * sign[z].1
                next[to] = max(p, r); from[t * S + to] = r > p
            }
            swap(&m, &next); if t & 255 == 255 { let k = m.max()!; for i in m.indices { m[i] -= k } }
        }
        var st = m.indices.max { m[$0] < m[$1] }!, f = [UInt8](repeating: 0, count: n / 8)
        for t in stride(from: n - 1, through: 0, by: -1) {
            if st & 1 == 1 { f[t >> 3] |= 1 << UInt8(t & 7) }
            st = st >> 1 | (from[t * S + st] ? S >> 1 : 0)
        }
        f.removeLast(); for i in f.indices { let k = crc[i / 2 & 255]; f[i] ^= UInt8(i & 1 == 0 ? k >> 8 : k & 255) }
        return right(f) ? f : nil
    }

    // MARK: listening
    private var x: [Float] = [], gone = 0, from = 0, id = 7_900_000
    private struct Session { let id: Int, start: Double, hz: Double; var last: Double, codes: [Int] = [], prev: [UInt8] = [], raw = false, level = 0, long = false, kind = 0, fresh = true, count = -1 }
    /// Agreement of the symbols of the last packet read.
    private var clear: Float = 0
    /// A packet with a weak header and weak symbols: a correct CRC happens by chance too, so it waits for another one.
    private var doubt: (at: Double, hz: Double, f: [UInt8], level: Int, long: Bool)?
    private var talk: Session?, told = ""

    /// Samples of one carrier through the pulse filter, at the given places (in samples; the pulse is centred there).
    private func carrier(_ f: Double, _ at: Int, _ step: Int, _ n: Int) -> [C] {
        let L = Self.pulse.count, h = L / 2, a = at - h, m = (n - 1) * step + L; guard a >= 0, a + m <= x.count else { return [] }
        var re = [Float](repeating: 0, count: m), im = re; let w = 2 * Double.pi * f / FS, turn = C(re: Float(cos(w)), im: Float(-sin(w))); var o = C(re: 1)
        for i in 0..<m { if i & 255 == 0 { let p = w * Double(i); o = C(re: Float(cos(p)), im: Float(-sin(p))) }; re[i] = x[a + i] * o.re; im[i] = x[a + i] * o.im; o = o * turn }
        return (0..<n).map { k in var z = C(); re.withUnsafeBufferPointer { vDSP_dotpr($0.baseAddress! + k * step, 1, Self.pulse, 1, &z.re, vDSP_Length(L)) }; im.withUnsafeBufferPointer { vDSP_dotpr($0.baseAddress! + k * step, 1, Self.pulse, 1, &z.im, vDSP_Length(L)) }; return z }
    }
    private struct Start { let at: Int, hz: Double, head: Int, first: Bool, lead: Int, q: Float, power: Float }
    static let whole = 80 * 332 + 400

    func push(_ new: [Float], now: Double) -> (hits: [Hit], reads: [Reading]) {
        x += new; let end = x.count - Self.whole; guard end > max(from, 320) else { return ([], []) }
        let time = { (i: Int) in now - Double(self.x.count - i) / FS }
        var got: [(at: Int, hz: Double, level: Int, long: Bool, f: [UInt8], sure: Bool, other: Bool)] = [], busy = max(from, 320)
        for s in search(max(from, 320), end).sorted(by: { $0.at < $1.at }) where s.at >= busy {
            if let r = s.head < 0 ? turnover(s) : packet(s) { got.append((s.at, s.hz, r.level, r.long, r.f, s.q > 0.9 || clear > 0.5, s.head < 0)); busy = s.at + 80 * (r.long ? 320 : 76) }
        }
        from = max(end, busy); let k = max(0, end - 800); if k > 0 { x.removeFirst(k); from -= k; gone += k }
        for g in got {
            let at = time(g.at - k), open = talk.map { at - $0.last < 30 && abs($0.hz - g.hz) < 40 } ?? false
            if !g.sure, !open {
                guard let d = doubt, at - d.at < 30, abs(d.hz - g.hz) < 15 else { doubt = (at, g.hz, g.f, g.level, g.long); continue }
                take(d.f, d.level, d.long, d.hz, d.at)
            }
            doubt = nil; take(g.f, g.level, g.long, g.hz, at, other: g.other)
        }
        guard var t = talk else { return ([], []) }
        if now - t.last > 60 { talk = nil; return ([], []) }
        guard t.fresh else { return ([], []) }; t.fresh = false; talk = t
        let c = Self.sets[t.level], names = ["ASCII", "Huffman", "Huffman", "compressione sconosciuta", "tedesco compresso", "tedesco compresso", "inglese compresso", "inglese compresso"]
        var h = Hit(mode: Self.mode, lo: 420 + 120 * Double(c.first!) + t.hz, hi: 540 + 120 * Double(c.last!) + t.hz, certainty: .verified, score: 3, detail: "livello \(t.level + 1), \(t.long ? "ciclo lungo" : "ciclo corto"), \(names[t.kind]), CRC corretto")
        let text = PactorText.show(t.codes); if t.raw { h.detail = "livello \(t.level + 1), \(t.long ? "ciclo lungo" : "ciclo corto"), dati binari, CRC corretto" }
        guard !text.isEmpty, text != told else { return ([h], []) }; told = text
        var r = Reading(id: t.id, mode: Self.mode, start: t.start, freq: 1500 + t.hz, snr: nil, text: String(text.suffix(6000)), from: Streamed.sender(text), to: nil, grid: nil)
        r.detail = h.detail; r.done = false; return ([h], [r])
    }
    private func take(_ f: [UInt8], _ level: Int, _ long: Bool, _ hz: Double, _ at: Double, other: Bool = false) {
        if talk == nil || at - talk!.last > 30 || abs(talk!.hz - hz) > 40 { id += 1; talk = Session(id: id, start: at, hz: hz, last: at) }
        let st = Int(f[f.count - 3]), body = Array(f.dropLast(3)), key = body + [UInt8(st & 3)], n = st & 3, fresh = talk!.count < 0
        // packets lost since the last one heard (ticket #6): the counter tells one to three, the time four or a multiple of four; a repetition after four cycles may be a new packet with three lost before it.
        // Whoever takes over has a counter of its own, and starts at the next cycle.
        let cycles = max(0, Int(((at - talk!.last) / (long ? 3.75 : 1.25)).rounded()) - 1), a = (n - talk!.count) & 3, again = key == talk!.prev
        // the same counter with other data sooner than that: as before #6, taken without a mark
        let gone = !fresh && (other ? cycles >= 1 : again || a == 0 ? cycles >= 3 : a >= 2 || cycles >= 4)
        talk!.last = at; talk!.level = level; talk!.long = long; talk!.kind = st >> 2 & 7; talk!.fresh = true; talk!.count = n
        if gone, let l = talk!.codes.last, l != PactorText.lost { talk!.codes.append(PactorText.lost) }
        guard !again else { return }; talk!.prev = key          // a repetition
        guard let c = PactorText.codes(body, st >> 2 & 7) else { return }
        if other, let l = talk!.codes.last, l != 13, l != PactorText.gap, !c.isEmpty { talk!.codes.append(13) }      // the other station takes over: its text is not the rest of the last word
        // files travel in the same packets as the text: a mark in their place
        let odd = c.filter { $0 < 28 && $0 != 10 && $0 != 13 && $0 != 9 || $0 == 0x7F || $0 > 0xA5 && $0 != 0xE1 }.count, raw = odd * (talk!.raw ? 20 : 7) > c.count || talk!.raw && c.isEmpty
        if raw, !talk!.raw { talk!.codes.append(PactorText.gap) }; talk!.raw = raw
        if !raw { talk!.codes += c }; if talk!.codes.count > 20_000 { talk!.codes.removeFirst(5000) }
    }

    /// Headers and break-ins starting between `a` and `z`: the two carriers that are always there, every 1.25 ms and 20 Hz.
    private func search(_ a: Int, _ z: Int) -> [Start] {
        let n = (z - a) / 10, all = n + 8 * 22 + 8; var found: [Start] = []; let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: 9) { g in
            let hz = Double(g - 4) * 20, one = self.carrier(1080 + hz, a - 40, 10, all), two = self.carrier(1920 + hz, a - 40, 10, all); guard !one.isEmpty, !two.isEmpty else { return }
            func diff(_ v: [C]) -> [C] { (0..<v.count - 8).map { v[$0 + 8] * v[$0].conj } }
            let p = diff(one), q = diff(two); var mine: [Start] = []
            for i in 4..<n {
                for lead in [-4, 0, 4] {
                    var u = [C](repeating: C(), count: 8), w = u, e: Float = 1e-20
                    for k in 0..<8 { u[k] = p[i + 8 * k + lead]; w[k] = q[i + 8 * k]; e += u[k].mag + w[k].mag }
                    for h in 0..<16 where (h >> 1 & 3 < 2) || lead == 0 {
                        for first in [true, false] {
                            var c = C(); for k in 0..<8 { c = c + u[k] * Self.steps[h][first ? 2 * k : 2 * k + 1].conj + w[k] * Self.steps[h][first ? 2 * k + 1 : 2 * k].conj }
                            let m = c.mag; if m > 0.82 * e { mine.append(Start(at: a - 40 + i * 10, hz: hz + Double(atan2(c.im, c.re)) / (2 * .pi) * 100, head: h, first: first, lead: lead, q: m / e, power: m)) }
                        }
                    }
                    if lead != 0 {
                        var c = C(), t: Float = 1e-20
                        for k in 0..<20 { let s = Self.breakIn >> k & 1 == 1 ? Self.step(0, 0) : Self.step(1, 1), v = p[i + 8 * k + lead], y = q[i + 8 * k]; c = c + (v + y) * s.conj; t += v.mag + y.mag }
                        if c.mag > 0.7 * t { mine.append(Start(at: a - 40 + i * 10, hz: hz + Double(atan2(c.im, c.re)) / (2 * .pi) * 100, head: -1, first: false, lead: lead, q: c.mag / t, power: c.mag)) }
                    }
                }
            }
            lock.lock(); found += mine; lock.unlock()
        }
        // several shifts and instants see the same packet; the headers resemble each other when shifted: a few of the best for each place
        var out: [Start] = []
        for s in found.sorted(by: { $0.power * $0.q > $1.power * $1.q }) where abs(s.hz) < 95 && !out.contains(where: { abs($0.at - s.at) < 200 && ($0.head < 0) == (s.head < 0) }) { out.append(s); if out.count > 60 { break } }
        return out
    }
    /// Phase steps of the data on the given tones: the best instant around the start, and the leftover rotation removed.
    private func cells(_ s: Start, _ tones: [Int], _ skip: Int, _ rows: Int, two: Bool, at d: Int) -> (z: [[C]], q: Float) {
        var o: [[C]] = [], sum = C()
        for t in tones {
            let v = carrier(480 + 120 * Double(t) + s.hz, s.at + d + skip * 80 + (t < 9 ? s.lead * 10 : 0), 80, rows + 1); guard !v.isEmpty else { return ([], 0) }
            let u = (0..<rows).map { (v[$0 + 1] * v[$0].conj).unit }; o.append(u)
            for a in u { let b = a * a; sum = sum + (two ? b * b : b) }
        }
        // the four phases to the fourth power all fall on -1, the two to the square on -i
        let r = two ? atan2(-sum.im, -sum.re) / 4 : atan2(sum.re, -sum.im) / 2, k = C(re: cos(r), im: -sin(r))
        return (o.map { $0.map { $0 * k } }, sum.mag / Float(rows * tones.count))
    }
    private func packet(_ s: Start) -> (level: Int, long: Bool, f: [UInt8])? {
        let long = s.head >= 8, base = s.head >> 1 & 3, rows = long ? 320 : 72, level = base < 2 && s.lead == 0 ? base + 4 : base, two = level > 2
        let some = Array(Self.sets[level].prefix(6)), when = [-20, -10, -5, 0, 5, 10, 15, 20, 25].map { d in (d, cells(s, some, 8, min(rows, 72), two: two, at: d).q) }.max { $0.1 < $1.1 }!
        guard when.1 > (two ? 0.08 : 0.3) else { return nil }
        for d in [when.0, when.0 - 5, when.0 + 5] {
            for turned in level < 2 ? [s.first, !s.first] : [!s.first] {
                let g = cells(s, Self.sets[level].map { turned ? Self.swapped[$0] : $0 }, 8, rows, two: two, at: d); guard !g.z.isEmpty else { return nil }
                clear = g.q
                if let f = Self.field(Self.soft(g.z, rows, level), level, long) { return (level, long, f) }
            }
        }
        return nil
    }
    private static func soft(_ z: [[C]], _ rows: Int, _ level: Int) -> [Float] {
        (0..<rows).flatMap { r in z.flatMap { c -> [Float] in let v = c[r]; if level > 2 { return [-v.im, v.re] }; let a = (v.im - v.re) * 0.7071; return [level == 0 ? -a : a] } }
    }
    /// A break-in: the control signal, four symbols and a short frame of level 1.
    private func turnover(_ s: Start) -> (level: Int, long: Bool, f: [UInt8])? {
        for d in [0, 10, -10, 20] { for turned in [false, true] {
            let g = cells(s, turned ? [12, 5] : [5, 12], 24, 56, two: false, at: d); guard g.q > 0.3 else { continue }; clear = g.q
            if let f = Self.field(Self.soft(g.z, 56, 0), 0, false) { return (0, false, f) }
        } }
        return nil
    }
}
