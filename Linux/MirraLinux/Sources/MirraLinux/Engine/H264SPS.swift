import Foundation
import AndroidMonitorCore

/// Extracts the coded pixel dimensions from an H.264 SPS NAL unit. Linux-only helper: the
/// macOS app gets dimensions from the decoded CMSampleBuffer instead. SPS parsing lets the
/// mirror start without a separate `wm size` round-trip and handles rotation correctly.
public enum H264SPS {

    /// Returns (width, height) in pixels, or nil if the data is not a parseable SPS.
    public static func dimensions(nal: Data) -> (width: Int, height: Int)? {
        let bytes = [UInt8](nal)
        guard bytes.count > 8, bytes[0] & 0x1F == 7 else { return nil }
        // Skip NAL header, profile_idc, constraint flags, level_idc.
        var reader = BitReader(bytes: Array(bytes[4...]))
        _ = reader.ue() // seq_parameter_set_id
        // Handle high profiles which add chroma_format_idc etc. before log2_max_frame_num.
        let profileIDC = bytes[1]
        if [100, 110, 122, 244, 44, 83, 86, 118, 128, 138, 139, 134].contains(profileIDC) {
            let chroma = reader.ue()
            if chroma == 3 { _ = reader.bit() }
            _ = reader.ue() // bit_depth_luma_minus8
            _ = reader.ue() // bit_depth_chroma_minus8
            _ = reader.bit() // qpprime_y_zero_transform_bypass
            if reader.bit() == 1 { // seq_scaling_matrix_present
                for i in 0..<(chroma == 3 ? 12 : 8) where reader.bit() == 1 {
                    skipScalingList(&reader, size: i < 6 ? 16 : 64)
                }
            }
        }
        _ = reader.ue() // log2_max_frame_num_minus4
        let picOrderCntType = reader.ue()
        if picOrderCntType == 0 {
            _ = reader.ue()
        } else if picOrderCntType == 1 {
            _ = reader.bit()
            _ = reader.se()
            _ = reader.se()
            let count = reader.ue()
            for _ in 0..<count { _ = reader.se() }
        }
        _ = reader.ue() // max_num_ref_frames
        _ = reader.bit() // gaps_in_frame_num_value_allowed
        let picWidthInMbs = reader.ue() + 1
        let picHeightInMapUnits = reader.ue() + 1
        let frameMbsOnly = reader.bit()
        if frameMbsOnly == 0 { _ = reader.bit() } // mb_adaptive_frame_field_flag
        _ = reader.bit() // direct_8x8_inference_flag
        var cropLeft = 0, cropRight = 0, cropTop = 0, cropBottom = 0
        if reader.bit() == 1 { // frame_cropping
            cropLeft = Int(reader.ue())
            cropRight = Int(reader.ue())
            cropTop = Int(reader.ue())
            cropBottom = Int(reader.ue())
        }
        var width = Int(picWidthInMbs) * 16
        var height = Int(picHeightInMapUnits) * 16 * (2 - Int(frameMbsOnly))
        width -= (cropLeft + cropRight) * 2
        height -= (cropTop + cropBottom) * (2 - Int(frameMbsOnly)) * 2
        guard width > 0, height > 0 else { return nil }
        return (width, height)
    }

    /// First SPS dimensions found in an Annex-B buffer (searches the NAL units present).
    public static func dimensions(inAnnexB data: Data) -> (width: Int, height: Int)? {
        var parser = AnnexBParser()
        for unit in parser.append(data) + parser.finish() {
            if let size = dimensions(nal: unit) { return size }
        }
        return nil
    }

    private static func skipScalingList(_ reader: inout BitReader, size: Int) {
        var lastScale = 8, nextScale = 8
        for _ in 0..<size {
            if nextScale != 0 {
                nextScale = (lastScale + Int(reader.se()) + 256) % 256
            }
            lastScale = nextScale == 0 ? lastScale : nextScale
        }
    }

    /// Exp-Golomb bit reader with emulation-prevention (00 00 03 -> 00 00) removal.
    struct BitReader {
        private let bytes: [UInt8]
        private var bitIndex = 0

        init(bytes: [UInt8]) {
            var cleaned: [UInt8] = []
            cleaned.reserveCapacity(bytes.count)
            var zeros = 0
            for b in bytes {
                if zeros == 2 && b == 3 { zeros = 0; continue }
                cleaned.append(b)
                zeros = b == 0 ? zeros + 1 : 0
            }
            self.bytes = cleaned
        }

        mutating func bit() -> UInt32 {
            guard bitIndex < bytes.count * 8 else { return 0 }
            let byte = bytes[bitIndex / 8]
            let value = UInt32((byte >> UInt8(7 - (bitIndex % 8))) & 1)
            bitIndex += 1
            return value
        }

        mutating func bits(_ count: Int) -> UInt32 {
            var value: UInt32 = 0
            for _ in 0..<count { value = (value << 1) | bit() }
            return value
        }

        mutating func ue() -> UInt32 {
            var zeros = 0
            while bit() == 0, zeros < 32 { zeros += 1 }
            guard zeros > 0 else { return 0 }
            return (1 << UInt32(zeros)) - 1 + bits(zeros)
        }

        mutating func se() -> Int32 {
            let value = Int32(ue())
            return value % 2 == 0 ? -(value / 2) : (value + 1) / 2
        }
    }
}

/// Reassembles raw RGBA byte stream into fixed-size frames once the dimensions are known.
public struct RGBAFramer {
    public private(set) var width = 0
    public private(set) var height = 0
    private var buffer = Data()

    public init() {}

    public mutating func setDimensions(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    public var frameSize: Int { width * height * 4 }

    public mutating func append(_ data: Data) -> [MirrorEngine.Frame] {
        buffer.append(data)
        var frames: [MirrorEngine.Frame] = []
        guard frameSize > 0 else { return frames }
        while buffer.count >= frameSize {
            let rgba = buffer.prefix(frameSize)
            frames.append(MirrorEngine.Frame(width: width, height: height, rgba: rgba))
            buffer.removeFirst(frameSize)
        }
        return frames
    }
}
