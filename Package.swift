// swift-tools-version:5.9
import PackageDescription
import Foundation

// PORTABLE=1 tries on the Mac the functions written for the systems without Apple's libraries
let portable: [SwiftSetting] = ProcessInfo.processInfo.environment["PORTABLE"] != nil ? [.define("PORTABLE")] : []
let fast: [SwiftSetting] = [.unsafeFlags(["-Ounchecked"], .when(configuration: .release))] + portable
let package = Package(
    name: "ModeFinder",
    platforms: [.macOS(.v12), .iOS(.v17)],
    // used by the iPhone app, which lives in its own repository
    products: [.library(name: "ModeCore", targets: ["ModeCore"]), .library(name: "SpotCore", targets: ["SpotCore"])],
    targets: [
        .target(name: "Observing", swiftSettings: portable), .target(name: "CVectors"), .target(name: "CSystem"),
        .target(name: "Vectors", dependencies: ["CVectors"], swiftSettings: fast),
        .target(name: "CWCore", dependencies: ["Vectors"], swiftSettings: fast),
        .executableTarget(name: "cwbench", dependencies: ["CWCore"], swiftSettings: fast),
        .target(name: "ModeCore", dependencies: ["CWCore", "CSystem", "Vectors"], swiftSettings: fast),
        .executableTarget(name: "modebench", dependencies: ["ModeCore", "CSystem"], swiftSettings: fast),
        // everything the app does apart from drawing it: listening, lists, tuning, settings, texts. No Apple interface in here
        .target(name: "AppCore", dependencies: ["ModeCore", "SpotCore", "Observing"], swiftSettings: portable),
        .executableTarget(name: "corebench", dependencies: ["AppCore", "ModeCore"]),
        // the whole app without a window, for a window in another language: see Sources/engine/main.swift
        .executableTarget(name: "engine", dependencies: ["AppCore", "ModeCore", "SpotCore", "CSystem"], swiftSettings: portable),
        .executableTarget(name: "ModeFinderApp", dependencies: ["AppCore", "ModeCore", "SpotCore"]),
        // Reporting of heard callsigns to PSKReporter and WSPRnet, with its bench (fake server on localhost)
        .target(name: "SpotCore", dependencies: ["CSystem"]),
        .executableTarget(name: "spotbench", dependencies: ["SpotCore"]),
    ]
)
