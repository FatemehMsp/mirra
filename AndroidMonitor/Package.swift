// swift-tools-version: 6.0
import PackageDescription

// The same Core serves the macOS app (Xcode target) and the Linux/Ubuntu app
// (Linux/MirraLinux). Apple-only sources are excluded from the Linux build; their
// Linux equivalents live in Linux/MirraLinux/Sources (e.g. ffmpeg-based video tools).
let appleOnlySources = [
    "Media/VideoTools.swift",
    "ScreenRecord/ScreenRecordingStitcher.swift",
    "ScreenRecord/TouchMarkerRenderer.swift",
    "Update/UpdateService.swift",
    "IOS/USBMuxPortForwarder.swift",
]
#if os(Linux)
let coreExcluded = appleOnlySources
#else
let coreExcluded: [String] = []
#endif

let package = Package(
    name: "AndroidMonitor",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "AndroidMonitorCore", targets: ["AndroidMonitorCore"])
    ],
    targets: [
        .target(name: "AndroidMonitorCore", exclude: coreExcluded),
        .testTarget(
            name: "AndroidMonitorCoreTests",
            dependencies: ["AndroidMonitorCore"],
            path: "Tests/AndroidMonitorTests",
            exclude: {
                #if os(Linux)
                ["UpdateServiceTests.swift", "WDASetupTests.swift"]
                #else
                []
                #endif
            }()
        )
    ]
)

