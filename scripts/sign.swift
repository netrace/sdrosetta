// Signs the DMGs for the built-in updater (Ed25519). The private key lives only on the author's Mac, outside the repository.
//   swift scripts/sign.swift key            creates the key if missing, prints the public half
//   swift scripts/sign.swift sign FILE      writes FILE.sig
//   swift scripts/sign.swift check FILE KEY verifies FILE.sig with the public key
import CryptoKit
import Foundation
let a = CommandLine.arguments, fm = FileManager.default
func stop(_ s: String) -> Never { FileHandle.standardError.write(Data((s + "\n").utf8)); exit(1) }
let place = ProcessInfo.processInfo.environment["SDROSETTA_KEY"].map { URL(fileURLWithPath: $0) } ?? fm.homeDirectoryForCurrentUser.appendingPathComponent(".config/sdrosetta/release.key")
func load() -> Curve25519.Signing.PrivateKey {
    guard let d = try? Data(contentsOf: place), let k = try? Curve25519.Signing.PrivateKey(rawRepresentation: d) else { stop("no signing key in \(place.path)") }
    return k
}
switch a.dropFirst().first {
case "key":
    if !fm.fileExists(atPath: place.path) {
        try fm.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard fm.createFile(atPath: place.path, contents: Curve25519.Signing.PrivateKey().rawRepresentation, attributes: [.posixPermissions: 0o600]) else { stop("cannot write \(place.path)") }
    }
    print(load().publicKey.rawRepresentation.base64EncodedString())
case "sign" where a.count == 3:
    let f = URL(fileURLWithPath: a[2]), s = try load().signature(for: Data(contentsOf: f))
    try Data(s.base64EncodedString().utf8).write(to: f.appendingPathExtension("sig"))
case "check" where a.count == 4:
    let f = URL(fileURLWithPath: a[2]), t = try String(contentsOf: f.appendingPathExtension("sig"), encoding: .utf8)
    guard let s = Data(base64Encoded: t.trimmingCharacters(in: .whitespacesAndNewlines)), let r = Data(base64Encoded: a[3]), let k = try? Curve25519.Signing.PublicKey(rawRepresentation: r),
          k.isValidSignature(s, for: try Data(contentsOf: f)) else { stop("wrong signature: the app would refuse this file") }
    print("signature ok")
default: stop("key | sign FILE | check FILE KEY")
}
