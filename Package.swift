// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Porthole",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "Porthole", targets: ["Porthole"]),
        .executable(name: "PortholeHelper", targets: ["PortholeHelper"]),
    ],
    targets: [
        .target(
            name: "CEFShim",
            path: "Sources/CEFShim",
            exclude: ["cef/LICENSE.txt"],
            publicHeadersPath: "include",
            cSettings: [
                .headerSearchPath("cef"),
            ]
        ),
        .executableTarget(
            name: "PortholeHelper",
            path: "Sources/PortholeHelper",
            cSettings: [
                .headerSearchPath("../CEFShim/cef"),
            ]
        ),
        .executableTarget(
            name: "Porthole",
            dependencies: ["CEFShim"],
            path: "Sources/Porthole"
        ),
    ]
)
