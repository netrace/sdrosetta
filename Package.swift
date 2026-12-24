// swift-tools-version:5.9
import PackageDescription

let fast: [SwiftSetting] = [.unsafeFlags(["-Ounchecked"], .when(configuration: .release))]
let package = Package(
    name: "CWDecoder",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "CWCore", swiftSettings: fast),
        .executableTarget(name: "cwbench", dependencies: ["CWCore"], swiftSettings: fast),
        .executableTarget(name: "CWDecoderApp", dependencies: ["CWCore"]),
        // Riconoscitore di modi digitali: app separata, riusa il motore CW
        .target(name: "ModeCore", dependencies: ["CWCore"], swiftSettings: fast),
        .executableTarget(name: "modebench", dependencies: ["ModeCore"], swiftSettings: fast),
        .executableTarget(name: "ModeFinderApp", dependencies: ["ModeCore", "SpotCore"]),
        // Invio dei nominativi sentiti a PSKReporter e WSPRnet, con il suo banco (server finto su localhost)
        .target(name: "SpotCore"),
        .executableTarget(name: "spotbench", dependencies: ["SpotCore"]),
    ]
)
