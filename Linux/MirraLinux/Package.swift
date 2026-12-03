// swift-tools-version: 6.0
import PackageDescription

// Mirra for Ubuntu/Linux. The Android engine is the SAME AndroidMonitorCore the macOS
// app uses (path dependency, so both platforms share one implementation). Only the
// Apple-only pieces are swapped for Linux equivalents (ffmpeg video tools, Process-based
// decoder). The UI is GTK4 + libadwaita through a small C bridge, so the app is a native
// Linux desktop app with no Swift-GTK package dependency.

// NOTE: the manifest must not spawn subprocesses (e.g. pkg-config) — SwiftPM evaluates
// it in a sandbox where that deadlocks on Linux. The include paths below are the standard
// Ubuntu 24.04 ones (also what the CI docker image installs); x86_64 differs only in the
// /usr/lib/<arch>/ include dirs, so both triples are listed.
let gtkIncludeFlags: [String] = {
    let archs = ["aarch64-linux-gnu", "x86_64-linux-gnu"]
    var flags: [String] = ["-pthread"]
    for arch in archs {
        flags += [
            "-I/usr/lib/\(arch)/glib-2.0/include",
            "-I/usr/lib/\(arch)/graphene-1.0/include",
        ]
    }
    return flags + [
        "-I/usr/include/gtk-4.0", "-I/usr/include/pango-1.0", "-I/usr/include/glib-2.0",
        "-I/usr/include/harfbuzz", "-I/usr/include/freetype2", "-I/usr/include/libpng16",
        "-I/usr/include/libmount", "-I/usr/include/blkid", "-I/usr/include/fribidi",
        "-I/usr/include/cairo", "-I/usr/include/pixman-1", "-I/usr/include/gdk-pixbuf-2.0",
        "-I/usr/include/webp", "-I/usr/include/graphene-1.0", "-I/usr/include/libadwaita-1",
        "-I/usr/include/appstream",
    ]
}()

let package = Package(
    name: "MirraLinux",
    dependencies: [
        .package(path: "../../AndroidMonitor"),
    ],
    targets: [
        .target(
            name: "CGtkBridge",
            path: "Sources/CGtkBridge",
            publicHeadersPath: "include",
            cSettings: [
                .unsafeFlags(gtkIncludeFlags + ["-Wno-deprecated-declarations"]),
            ],
            linkerSettings: [
                .linkedLibrary("gtk-4"),
                .linkedLibrary("adwaita-1"),
                .linkedLibrary("gobject-2.0"),
                .linkedLibrary("glib-2.0"),
                .linkedLibrary("gio-2.0"),
                .linkedLibrary("cairo"),
            ]
        ),
        .executableTarget(
            name: "MirraLinux",
            dependencies: [
                .product(name: "AndroidMonitorCore", package: "AndroidMonitor"),
                "CGtkBridge",
            ],
            path: "Sources/MirraLinux",
            swiftSettings: [
                // Swift 5 language mode: GTK objects are confined to the main thread by
                // convention and the C bridge cannot express Sendable, so strict Swift 6
                // checking cannot hold here.
                .swiftLanguageMode(.v5),
                // The importer needs the GTK header paths too, to build the CGtkBridge
                // module map (gtkbriage.h includes gtk/gtk.h).
                .unsafeFlags(gtkIncludeFlags.flatMap { ["-Xcc", $0] }),
            ],
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "$ORIGIN/../lib"]),
            ]
        ),
        .testTarget(
            name: "MirraLinuxTests",
            dependencies: ["MirraLinux"],
            path: "Tests/MirraLinuxTests",
            swiftSettings: [
                // Same as the executable: importing MirraLinux pulls in the CGtkBridge
                // module map, which needs the GTK header paths.
                .swiftLanguageMode(.v5),
                .unsafeFlags(gtkIncludeFlags.flatMap { ["-Xcc", $0] }),
            ]
        ),
    ]
)
