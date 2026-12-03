import Foundation

/// Locates the external binaries the Linux app depends on. In the AppImage they live next
/// to the executable (Resources/bin); from a plain build we fall back to the system PATH.
public enum LinuxTools {

    /// Directory of bundled helpers (Resources/bin), when running from an AppImage or package.
    public static var bundledBin: String? {
        let exe = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().path
        let candidates = [
            exe + "/bin",
            exe + "/../lib/mirra/bin",
        ]
        return candidates.first { FileManager.default.fileExists(atPath: $0 + "/ffmpeg") }
    }

    private static func which(_ name: String) -> String? {
        let paths = (ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin").split(separator: ":")
        for dir in paths {
            let candidate = String(dir) + "/" + name
            if FileManager.default.isExecutableFile(atPath: candidate) { return candidate }
        }
        return nil
    }

    public static func tool(_ name: String) -> String? {
        if let bundled = bundledBin, FileManager.default.isExecutableFile(atPath: bundled + "/" + name) {
            return bundled + "/" + name
        }
        return which(name)
    }

    public static var ffmpeg: String? { tool("ffmpeg") }
    public static var adb: String? { tool("adb") }

    /// Where the app picks adb from. Mirrors AppADB.url on macOS, with a clear fallback.
    public static var adbURL: URL {
        if let path = adb { return URL(fileURLWithPath: path) }
        return URL(fileURLWithPath: "/usr/bin/adb")
    }

    @discardableResult
    public static func run(_ executable: String, _ arguments: [String]) throws -> (status: Int32, output: Data) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, data)
    }
}
