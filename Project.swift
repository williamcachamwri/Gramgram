import ProjectDescription

let project = Project(
    name: "Gramgram",
    organizationName: "Gramgram",
    packages: [
        .remote(url: "https://github.com/airbnb/lottie-ios.git", requirement: .upToNextMajor(from: "4.5.0")),
        .remote(url: "https://github.com/sparkle-project/Sparkle", requirement: .upToNextMajor(from: "2.7.0"))
    ],
    settings: .settings(
        base: [
            "SWIFT_VERSION": "6.0",
            "MACOSX_DEPLOYMENT_TARGET": "26.0",
            "CLANG_CXX_LANGUAGE_STANDARD": "gnu++20",
            "OTHER_LDFLAGS": ["$(inherited)", "-lz", "-lc++"]
        ]
    ),
    targets: [
        .target(
            name: "CTDesktopBridge",
            destinations: .macOS,
            product: .staticLibrary,
            bundleId: "app.gramgram.macos.bridge",
            deploymentTargets: .macOS("26.0"),
            sources: ["Sources/CTDesktopBridge/*.cpp"],
            headers: .headers(public: ["Sources/CTDesktopBridge/include/*.h"]),
            dependencies: [
                .xcframework(path: ".Frameworks/TDLibFramework.xcframework")
            ]
        ),
        .target(
            name: "Gramgram",
            destinations: .macOS,
            product: .app,
            bundleId: "app.gramgram.macos",
            deploymentTargets: .macOS("26.0"),
            infoPlist: .extendingDefault(with: [
                "CFBundleDisplayName": "Gramgram",
                "CFBundleName": "Gramgram",
                "CFBundleShortVersionString": "0.3.1",
                "CFBundleVersion": "9000301",
                "CFBundleIconName": "AppIcon",
                "LSApplicationCategoryType": "public.app-category.social-networking",
                "SUFeedURL": "https://raw.githubusercontent.com/williamcachamwri/Gramgram/main/appcast.xml",
                "SUPublicEDKey": "vT34hUF6aqwD+I0+vUn2wBM4msIKz8Xls23oX/y6m+g=",
                "SUEnableAutomaticChecks": true,
                "SUScheduledCheckInterval": 86400,
                "NSMicrophoneUsageDescription": "Gramgram uses your microphone to record Telegram voice messages.",
                "NSHumanReadableCopyright": "Copyright © 2026 Gramgram. Built over untouched Telegram Desktop backend."
            ]),
            sources: ["Sources/Gramgram/**/*.swift"],
            resources: ["Resources/**"],
            dependencies: [
                .target(name: "CTDesktopBridge"),
                .xcframework(path: ".Frameworks/TDLibFramework.xcframework"),
                .package(product: "Lottie"),
                .package(product: "Sparkle")
            ]
        )
    ]
)
