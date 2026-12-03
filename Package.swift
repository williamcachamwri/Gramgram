// swift-tools-version: 6.0
import Foundation
import PackageDescription

let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path
let tgcallsInstall = "\(packageRoot)/.tools/tgcalls/install"
let tgcallsRoot = "\(packageRoot)/.tools/tgcalls/tgcalls"
let hasTgCalls = FileManager.default.fileExists(atPath: "\(tgcallsInstall)/lib/libtgcalls.a")
    && FileManager.default.fileExists(atPath: "\(tgcallsInstall)/lib/libtg_owt.a")
let brewPrefix = FileManager.default.fileExists(atPath: "/opt/homebrew/opt") ? "/opt/homebrew" : "/usr/local"

let tgCallsFrameworks: [LinkerSetting] = [
    .linkedFramework("AppKit"),
    .linkedFramework("Foundation"),
    .linkedFramework("AVFoundation"),
    .linkedFramework("AudioToolbox"),
    .linkedFramework("CoreAudio"),
    .linkedFramework("CoreMedia"),
    .linkedFramework("CoreMediaIO"),
    .linkedFramework("CoreVideo"),
    .linkedFramework("VideoToolbox"),
    .linkedFramework("Metal"),
    .linkedFramework("MetalKit"),
    .linkedFramework("QuartzCore"),
    .linkedFramework("CoreGraphics"),
    .linkedFramework("IOSurface"),
    .linkedFramework("IOKit"),
    .linkedFramework("Security"),
    .linkedFramework("SystemConfiguration"),
    .linkedFramework("ApplicationServices"),
    .linkedFramework("ScreenCaptureKit")
]

let tgCallsLinkerFlags: [String] = [
    "-Xlinker", "-ObjC",
    "\(tgcallsInstall)/lib/libtgcalls.a",
    "\(tgcallsInstall)/lib/libtg_owt.a",
    "-L\(brewPrefix)/opt/openssl@3/lib", "-lssl", "-lcrypto",
    "-L\(brewPrefix)/opt/ffmpeg@8/lib", "-lavcodec", "-lavformat", "-lavutil", "-lswresample", "-lswscale",
    "-L\(brewPrefix)/opt/opus/lib", "-lopus",
    "-L\(brewPrefix)/opt/openh264/lib", "-lopenh264",
    "-L\(brewPrefix)/opt/libvpx/lib", "-lvpx",
    "-L\(brewPrefix)/opt/jpeg-turbo/lib", "-ljpeg",
    "-Xlinker", "-rpath", "-Xlinker", "\(brewPrefix)/lib",
    "-Xlinker", "-rpath", "-Xlinker", "\(brewPrefix)/opt/ffmpeg@8/lib",
    "-Xlinker", "-rpath", "-Xlinker", "\(brewPrefix)/opt/openssl@3/lib",
    "-Xlinker", "-rpath", "-Xlinker", "\(brewPrefix)/opt/openh264/lib",
    "-Xlinker", "-rpath", "-Xlinker", "\(brewPrefix)/opt/opus/lib",
    "-Xlinker", "-rpath", "-Xlinker", "\(brewPrefix)/opt/libvpx/lib",
    "-Xlinker", "-rpath", "-Xlinker", "\(brewPrefix)/opt/jpeg-turbo/lib"
]

var packageTargets: [Target] = [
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
    )
]

if hasTgCalls {
    packageTargets.append(
        .target(
            name: "CTgCallsBridge",
            path: "Sources/CTgCallsBridge",
            publicHeadersPath: "include",
            cxxSettings: [
                .unsafeFlags([
                    "-std=c++20",
                    "-fobjc-arc",
                    "-DNDEBUG",
                    "-DWEBRTC_POSIX",
                    "-DWEBRTC_MAC",
                    "-DWEBRTC_DUMMY_AUDIO_BUILD",
                    "-DTGCALLS_USE_STD_OPTIONAL",
                    "-DWEBRTC_ENABLE_PROTOBUF=0",
                    "-DWEBRTC_APM_DEBUG_DUMP=0",
                    "-DWEBRTC_USE_BUILTIN_ISAC_FLOAT",
                    "-DWEBRTC_OPUS_VARIABLE_COMPLEXITY=0",
                    "-DWEBRTC_OPUS_SUPPORT_120MS_PTIME=1",
                    "-DWEBRTC_EXCLUDE_BUILT_IN_SSL_ROOT_CERTS",
                    "-DWEBRTC_INCLUDE_INTERNAL_AUDIO_DEVICE",
                    "-DWEBRTC_USE_H264",
                    "-DWEBRTC_LIBRARY_IMPL",
                    "-DWEBRTC_NON_STATIC_TRACE_EVENT_HANDLERS=1",
                    "-DWEBRTC_HAVE_DCSCTP",
                    "-DWEBRTC_HAVE_SCTP",
                    "-DNO_MAIN_THREAD_WRAPPING",
                    "-DHAVE_WEBRTC_VIDEO",
                    "-DRTC_ENABLE_H265",
                    "-DRTC_ENABLE_VP9",
                    "-DRTC_DISABLE_TRACE_EVENTS",
                    "-DBWE_TEST_LOGGING_COMPILE_TIME_ENABLE=0",
                    "-Wno-deprecated-declarations",
                    "-Wno-deprecated-builtins",
                    "-Wno-ambiguous-reversed-operator",
                    "-I\(tgcallsRoot)",
                    "-I\(tgcallsRoot)/tgcalls",
                    "-I\(tgcallsInstall)/include/tg_owt",
                    "-I\(tgcallsInstall)/include/tg_owt/sdk/objc",
                    "-I\(tgcallsInstall)/include/tg_owt/sdk/objc/base",
                    "-I\(tgcallsInstall)/include/tg_owt/sdk/objc/components/video_codec",
                    "-I\(tgcallsInstall)/include/tg_owt/third_party/abseil-cpp",
                    "-I\(tgcallsInstall)/include/tg_owt/third_party/libyuv/include"
                ])
            ],
            linkerSettings: [
                .linkedLibrary("z"),
                .linkedLibrary("c++")
            ] + tgCallsFrameworks + [.unsafeFlags(tgCallsLinkerFlags)]
        )
    )
}

var appDependencies: [Target.Dependency] = [
    "CTDesktopBridge",
    "TDLibFramework",
    .product(name: "Lottie", package: "lottie-ios"),
    .product(name: "Sparkle", package: "Sparkle")
]
var appSwiftSettings: [SwiftSetting] = [
    .swiftLanguageMode(.v6)
]
var appLinkerSettings: [LinkerSetting] = [
    .linkedLibrary("z"),
    .linkedLibrary("c++")
]

if hasTgCalls {
    appDependencies.append("CTgCallsBridge")
    appSwiftSettings.append(.define("GRAMGRAM_HAS_TGCALLS"))
}

packageTargets.append(
    .executableTarget(
        name: "Gramgram",
        dependencies: appDependencies,
        path: "Sources/Gramgram",
        swiftSettings: appSwiftSettings,
        linkerSettings: appLinkerSettings
    )
)

packageTargets.append(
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
)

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
    targets: packageTargets
)
