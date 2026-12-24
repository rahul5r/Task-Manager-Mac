// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "TaskManagerMac",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "TaskManagerMac", targets: ["TaskManagerMac"])
    ],
    targets: [
        .target(
            name: "IOReportBridge",
            publicHeadersPath: "include",
            linkerSettings: [
                .linkedLibrary("IOReport"),
                .linkedFramework("CoreFoundation"),
                .linkedFramework("IOKit")
            ]
        ),
        .executableTarget(
            name: "TaskManagerMac",
            dependencies: ["IOReportBridge"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("IOKit"),
                .linkedFramework("Metal"),
                .linkedFramework("SystemConfiguration"),
                .linkedFramework("CoreFoundation")
            ]
        )
    ]
)

