import Foundation

public struct FanOutTarget: Sendable, Equatable, Identifiable {
    public let serial: String
    public let width: Int
    public let height: Int
    public var id: String { serial }
    public init(serial: String, width: Int, height: Int) { self.serial = serial; self.width = width; self.height = height }
}

/// Input done on one phone, in screen-relative terms (0…1 from the top-left) so it can be replayed on phones of other sizes.
public enum FanOutAction: Sendable, Equatable {
    case tap(x: Double, y: Double)
    case swipe(x1: Double, y1: Double, x2: Double, y2: Double, durationMs: Int)
    case keys([Int])
}

public enum InputFanOut {
    /// The `adb shell` arguments that replay `action` on `target`.
    public static func command(for action: FanOutAction, on target: FanOutTarget) -> [String] {
        func px(_ v: Double, _ size: Int) -> String { String(Int((min(max(v, 0), 1) * Double(max(size - 1, 1))).rounded())) }
        switch action {
        case .tap(let x, let y):
            return ["shell", "input", "tap", px(x, target.width), px(y, target.height)]
        case .swipe(let x1, let y1, let x2, let y2, let ms):
            return ["shell", "input", "swipe", px(x1, target.width), px(y1, target.height), px(x2, target.width), px(y2, target.height), String(min(max(ms, 50), 2_000))]
        case .keys(let codes):
            return ["shell", "input", "keyevent"] + codes.filter { $0 > 0 && $0 < 400 }.map(String.init)
        }
    }

    /// `(w, h)` from `wm size` output, honouring an override.
    public static func parseSize(_ output: String) -> (Int, Int)? {
        var physical: (Int, Int)?, override: (Int, Int)?
        for line in output.split(separator: "\n") {
            let nums = line.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
            guard nums.count >= 2 else { continue }
            if line.contains("Override") { override = (nums[0], nums[1]) } else if line.contains("Physical") { physical = (nums[0], nums[1]) }
        }
        return override ?? physical
    }
}
