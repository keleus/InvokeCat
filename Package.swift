// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "InvokeCat",
    defaultLocalization: "zh-Hans",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "InvokeCat", targets: ["InvokeCat"])
    ],
    targets: [
        .target(
            name: "InvokeCatCore",
            path: "Sources/InvokeCatCore",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("IOKit")
            ]
        ),
        .executableTarget(
            name: "InvokeCat",
            dependencies: ["InvokeCatCore"],
            path: "Sources/InvokeCat",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("CoreLocation"),
                .linkedFramework("CoreWLAN"),
                .linkedFramework("CoreServices"),
                .linkedFramework("NaturalLanguage"),
                .linkedFramework("Security"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "InvokeCatCoreTests",
            dependencies: ["InvokeCatCore"],
            path: "Tests/InvokeCatCoreTests",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
