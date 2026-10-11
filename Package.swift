// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "Pulse", platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Pulse", targets: ["Pulse"]),
        .executable(name: "PulseProbe", targets: ["PulseProbe"]),
    ],
    targets: [
        .target(
            name: "HardwareBridge", cSettings: [.unsafeFlags(["-fobjc-arc"])],
            linkerSettings: [
                .linkedFramework("IOKit"), .linkedFramework("Foundation"),
                .linkedLibrary("sqlite3"),
            ]),
        .target(
            name: "PulseCore", dependencies: ["HardwareBridge"],
            linkerSettings: [.linkedFramework("CoreWLAN"), .linkedFramework("DiskArbitration")]),
        .executableTarget(name: "Pulse", dependencies: ["PulseCore"]),
        .executableTarget(name: "PulseProbe", dependencies: ["PulseCore"]),
        .testTarget(name: "PulseCoreTests", dependencies: ["PulseCore"]),
        .testTarget(name: "PulsePresentationTests", dependencies: ["Pulse"]),
    ])
