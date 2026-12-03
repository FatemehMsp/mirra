import Foundation
import AndroidMonitorCore

/// Decodes the device's `screenrecord` H.264 stream to RGBA frames with ffmpeg — the Linux
/// counterpart of the macOS VideoToolbox decoder.
///
/// Data path: adb stream -> [probe for SPS to learn the frame size] -> ffmpeg stdin;
/// ffmpeg stdout -> fixed-size RGBA frames -> onFrame. Dimensions come from the stream's
/// SPS (H264SPS), so no `wm size` round-trip is needed and rotation is picked up.
public final class MirrorEngine: @unchecked Sendable {

    public struct Frame: Sendable {
        public let width: Int
        public let height: Int
        public let rgba: Data
    }

    private var decoder: Process?
    private var running = false
    private let lock = NSLock()

    private let dimensionsLock = NSLock()
    private var dimensionsStorage = (width: 0, height: 0)

    /// Called for every decoded frame, on a background thread.
    public var onFrame: ((Frame) -> Void)?

    public init() {}

    public var isRunning: Bool {
        lock.lock(); defer { lock.unlock() }
        return running
    }

    public func start(adb: any ADBServing & Sendable, serial: String, bitRateMbps: Int = 8) {
        stop()
        guard let ffmpeg = LinuxTools.ffmpeg else { return }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: ffmpeg)
        process.arguments = [
            "-hide_banner", "-loglevel", "error",
            "-fflags", "nobuffer", "-flags", "low_delay",
            "-f", "h264", "-i", "pipe:0",
            "-f", "rawvideo", "-pix_fmt", "rgba", "pipe:1",
        ]
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return }

        lock.lock()
        self.decoder = process
        self.running = true
        lock.unlock()

        let writerHandle = input.fileHandleForWriting
        let readerHandle = output.fileHandleForReading

        // Pump adb H.264 -> ffmpeg, probing the same bytes for the SPS dimensions.
        Thread.detachNewThread { [weak self] in
            let semaphore = DispatchSemaphore(value: 0)
            Task {
                var probe = Data()
                var probed = false
                do {
                    for try await chunk in adb.stream(serial: serial, arguments: [
                        "exec-out", "screenrecord", "--output-format=h264",
                        "--bit-rate", String(bitRateMbps * 1_000_000), "-",
                    ]) {
                        if !probed {
                            probe.append(chunk)
                            if let size = H264SPS.dimensions(inAnnexB: probe) {
                                self?.setDimensions(width: size.width, height: size.height)
                                probed = true
                            } else if probe.count > 2_000_000 {
                                probed = true // give up probing rather than guessing a size
                            }
                        }
                        try writerHandle.write(contentsOf: chunk)
                    }
                } catch {}
                try? writerHandle.close()
                semaphore.signal()
            }
            semaphore.wait()
            self?.stop()
        }

        // Read ffmpeg's raw RGBA output and cut it into whole frames.
        Thread.detachNewThread { [weak self] in
            var framer = RGBAFramer()
            while true {
                let chunk = readerHandle.readData(ofLength: 4 * 1024 * 1024)
                if chunk.isEmpty { break }
                guard let self else { break }
                if framer.frameSize == 0 {
                    let size = self.dimensions
                    if size.width == 0 { continue }
                    framer.setDimensions(width: size.width, height: size.height)
                }
                for frame in framer.append(chunk) {
                    self.onFrame?(frame)
                }
            }
            self?.stop()
        }
    }

    private var dimensions: (width: Int, height: Int) {
        dimensionsLock.lock(); defer { dimensionsLock.unlock() }
        return dimensionsStorage
    }

    private func setDimensions(width: Int, height: Int) {
        dimensionsLock.lock()
        dimensionsStorage = (width, height)
        dimensionsLock.unlock()
    }

    public func stop() {
        lock.lock()
        let process = decoder
        decoder = nil
        running = false
        lock.unlock()
        if let process, process.isRunning { process.terminate() }
    }

    deinit { stop() }
}
