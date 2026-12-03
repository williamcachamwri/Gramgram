// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Gramgram",
    platforms: [
        .macOS("26.0")
    ],
    products: [
        .executable(name: "Gramgram", targets: ["Gramgram"])
    ],
    dependencies: [
        .package(url: "https://github.com/airbnb/lottie-ios.git", from: "4.5.0"),
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.7.0")
    ],
    targets: [
        .binaryTarget(
            name: "TDLibFramework",
            path: ".Frameworks/TDLibFramework.xcframework"
        ),
        .target(
            name: "CTDesktopBridge",
            dependencies: ["TDLibFramework"],
            path: "Sources/CTDesktopBridge",
            publicHeadersPath: "include",
            cxxSettings: [
                .unsafeFlags(["-std=c++20"])
            ],
            linkerSettings: [
                .linkedLibrary("z"),
                .linkedLibrary("c++")
            ]
        ),
        .executableTarget(
            name: "Gramgram",
            dependencies: [
                "CTDesktopBridge",
                "TDLibFramework",
                .product(name: "Lottie", package: "lottie-ios"),
                .product(name: "Sparkle", package: "Sparkle")
            ],
            path: "Sources/Gramgram",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ],
            linkerSettings: [
                .linkedLibrary("z"),
                .linkedLibrary("c++")
            ]
        ),
        .testTarget(
            name: "GramgramTests",
            dependencies: ["Gramgram"],
            path: "Tests/GramgramTests",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ],
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@loader_path/../../.."])
            ]
        )
    ]
)
