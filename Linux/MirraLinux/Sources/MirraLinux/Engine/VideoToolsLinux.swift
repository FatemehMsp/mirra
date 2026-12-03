import Foundation
import AndroidMonitorCore

/// Linux implementation of the same video tools the macOS app has: lossless trimming and
/// GIF export, driven by ffmpeg (bundled in the AppImage / required as a system package).
public enum VideoTools {

    public enum VideoToolsError: Error, LocalizedError {
        case badRange
        case noVideoTrack
        case exportFailed
        case gifFailed

        public var errorDescription: String? {
            switch self {
            case .badRange: return "The time range is empty"
            case .noVideoTrack: return "The file has no video track"
            case .exportFailed: return "Export failed"
            case .gifFailed: return "GIF export failed"
            }
        }
    }

    private static func runFFmpeg(_ arguments: [String]) throws {
        guard let exe = LinuxTools.ffmpeg else { throw VideoToolsError.exportFailed }
        let result = try LinuxTools.run(exe, arguments)
        guard result.status == 0 else {
            throw VideoToolsError.exportFailed
        }
    }

    /// Stream-copy trim: no re-encode, like AVAssetExportPresetPassthrough on macOS.
    public static func trim(source: URL, destination: URL, start: Double, end: Double) async throws {
        guard end > start else { throw VideoToolsError.badRange }
        try runFFmpeg([
            "-y", "-hide_banner", "-loglevel", "error",
            "-ss", String(start), "-to", String(end),
            "-i", source.path,
            "-c", "copy", "-movflags", "+faststart",
            destination.path,
        ])
    }

    /// GIF export via a palette, same parameters as the macOS version.
    public static func gif(source: URL, destination: URL, start: Double, end: Double,
                           width: Int, fps: Int) async throws {
        guard end > start else { throw VideoToolsError.badRange }
        guard let exe = LinuxTools.ffmpeg else { throw VideoToolsError.gifFailed }
        let palette = destination.deletingLastPathComponent()
            .appendingPathComponent("mirra-palette-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: palette) }
        let vf = "fps=\(fps),scale=\(width):-1:flags=lanczos"
        let base = ["-hide_banner", "-loglevel", "error", "-ss", String(start), "-to", String(end), "-i", source.path]
        let p1 = try LinuxTools.run(exe, base + ["-vf", vf + ",palettegen", "-y", palette.path])
        guard p1.status == 0 else { throw VideoToolsError.gifFailed }
        let p2 = try LinuxTools.run(exe, base + ["-i", palette.path, "-lavfi", vf + "[x];[x][1:v]paletteuse", "-y", destination.path])
        guard p2.status == 0 else { throw VideoToolsError.gifFailed }
    }
}
