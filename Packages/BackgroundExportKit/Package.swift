// swift-tools-version: 5.9

import PackageDescription

// Background daily export (#560, docs/background-export-v1.md and docs/background-export-v1-p2.md).
// The pure domain, the application ports and coordinator, and the XCTest-free port contract suites
// (P2 gate D11), and the file queue on real files (D13).
let package = Package(
    name: "BackgroundExportKit",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "BackgroundExportDomain", targets: ["BackgroundExportDomain"]),
        .library(name: "BackgroundExportApplication", targets: ["BackgroundExportApplication"]),
        .library(name: "BackgroundExportFileQueue", targets: ["BackgroundExportFileQueue"]),
        .library(name: "BackgroundExportPortContracts", targets: ["BackgroundExportPortContracts"])
    ],
    targets: [
        .target(name: "BackgroundExportDomain"),
        .target(name: "BackgroundExportApplication", dependencies: ["BackgroundExportDomain"]),
        .target(name: "BackgroundExportFileQueue", dependencies: ["BackgroundExportApplication", "BackgroundExportDomain"]),
        .target(name: "BackgroundExportPortContracts", dependencies: ["BackgroundExportApplication", "BackgroundExportDomain"]),
        .testTarget(
            name: "BackgroundExportDomainTests",
            dependencies: ["BackgroundExportDomain"]
        ),
        .testTarget(
            name: "BackgroundExportApplicationTests",
            dependencies: ["BackgroundExportApplication", "BackgroundExportDomain", "BackgroundExportPortContracts"]
        ),
        .testTarget(
            name: "BackgroundExportFileQueueTests",
            dependencies: ["BackgroundExportFileQueue", "BackgroundExportApplication", "BackgroundExportDomain", "BackgroundExportPortContracts"],
            exclude: ["Fixtures"]
        )
    ],
    swiftLanguageVersions: [.v5]
)
