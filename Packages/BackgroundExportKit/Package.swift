// swift-tools-version: 5.9

import PackageDescription

// Background daily export (#560, docs/background-export-v1.md). P1 adds only the pure due policy;
// the application coordinator, queue and transfer arrive in P2.
let package = Package(
    name: "BackgroundExportKit",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "BackgroundExportDomain", targets: ["BackgroundExportDomain"])
    ],
    targets: [
        .target(name: "BackgroundExportDomain"),
        .testTarget(
            name: "BackgroundExportDomainTests",
            dependencies: ["BackgroundExportDomain"]
        )
    ],
    swiftLanguageVersions: [.v5]
)
