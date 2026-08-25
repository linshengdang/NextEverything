// swift-tools-version: 5.10

import PackageDescription

let package = Package(
    name: "NextEveryThing",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "SwiftFindCore", targets: ["SwiftFindCore"]),
        .executable(name: "NextEveryThing", targets: ["NextEveryThing"])
    ],
    targets: [
        .target(
            name: "SwiftFindCore",
            linkerSettings: [
                .linkedLibrary("sqlite3"),
                .linkedFramework("CoreServices")
            ]
        ),
        .executableTarget(
            name: "NextEveryThing",
            dependencies: ["SwiftFindCore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "SwiftFindCoreTests",
            dependencies: ["SwiftFindCore"]
        )
    ]
)
