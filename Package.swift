// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DockClickHideTool",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "DockClickHideTool", targets: ["DockClickHideTool"])
    ],
    targets: [
        .executableTarget(
            name: "DockClickHideTool",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("IOKit")
            ]
        )
    ],
    swiftLanguageModes: [.v5]
)
