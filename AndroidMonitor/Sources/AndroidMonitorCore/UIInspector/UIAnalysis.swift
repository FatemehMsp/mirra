import Foundation

/// Copy-ready selectors for a captured element, for UiAutomator, Espresso and Compose tests.
public enum SelectorFormat: String, CaseIterable, Sendable, Identifiable {
    case uiAutomator = "UiAutomator", espresso = "Espresso", compose = "Compose"
    public var id: String { rawValue }

    /// The best selector available for `node` in this framework, or nil if it has no usable handle.
    public func selector(for node: UINode) -> String? {
        let id = node.resourceId, short = node.shortId
        switch self {
        case .uiAutomator:
            if !id.isEmpty { return "new UiSelector().resourceId(\(Self.quote(id)))" }
            if !node.text.isEmpty { return "new UiSelector().text(\(Self.quote(node.text)))" }
            if !node.contentDescription.isEmpty { return "new UiSelector().description(\(Self.quote(node.contentDescription)))" }
        case .espresso:
            if !short.isEmpty, id.contains(":id/") { return "onView(withId(R.id.\(short)))" }
            if !node.text.isEmpty { return "onView(withText(\(Self.quote(node.text))))" }
            if !node.contentDescription.isEmpty { return "onView(withContentDescription(\(Self.quote(node.contentDescription))))" }
        case .compose:
            if !id.isEmpty, !id.contains(":id/") { return "onNodeWithTag(\(Self.quote(id)))" }
            if !node.text.isEmpty { return "onNodeWithText(\(Self.quote(node.text)))" }
            if !node.contentDescription.isEmpty { return "onNodeWithContentDescription(\(Self.quote(node.contentDescription)))" }
        }
        return nil
    }

    static func quote(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "\n", with: "\\n") + "\""
    }
}

public struct AccessibilityIssue: Sendable, Equatable, Identifiable {
    public enum Kind: String, Sendable { case missingLabel = "Missing label", smallTarget = "Small touch target" }
    public let node: Int
    public let kind: Kind
    public let message: String
    public var id: String { "\(node)-\(kind.rawValue)" }
}

public enum AccessibilityAudit {
    /// Minimum recommended touch target (Material / WCAG 2.2 AA is 24, Android guidance is 48).
    public static let minimumTargetDp = 48.0

    /// Findings for clickable elements: no accessible name, or a target smaller than 48 dp.
    /// `density` is dots per inch (e.g. 420); contrast cannot be judged from a hierarchy dump.
    public static func run(_ roots: [UINode], density: Int) -> [AccessibilityIssue] {
        let scale = Double(max(density, 80)) / 160
        var issues: [AccessibilityIssue] = []
        func visit(_ node: UINode) {
            if node.clickable, node.enabled {
                let hasName = !node.text.isEmpty || !node.contentDescription.isEmpty || node.children.contains { !$0.text.isEmpty || !$0.contentDescription.isEmpty }
                if !hasName {
                    issues.append(.init(node: node.id, kind: .missingLabel, message: "\(node.shortClass) \(node.shortId.isEmpty ? "" : "“\(node.shortId)” ")is clickable but has no text or content description"))
                }
                if let b = node.bounds, b.width > 0, b.height > 0 {
                    let w = Double(b.width) / scale, h = Double(b.height) / scale
                    if w < minimumTargetDp || h < minimumTargetDp {
                        issues.append(.init(node: node.id, kind: .smallTarget, message: "\(node.title) is \(Int(w))×\(Int(h)) dp (recommended ≥ 48×48)"))
                    }
                }
            }
            node.children.forEach(visit)
        }
        roots.forEach(visit)
        return issues
    }
}

public enum DensityParser {
    /// The override density only (nil when the physical density is in use).
    public static func parseOverride(_ output: String) -> Int? {
        output.split(separator: "\n").first { $0.contains("Override") }.flatMap { $0.split(whereSeparator: { !$0.isNumber }).first }.flatMap { Int($0) }
    }

    /// From `wm density`: prefers the override over the physical value.
    public static func parse(_ output: String) -> Int? {
        var physical: Int?, override: Int?
        for line in output.split(separator: "\n") {
            let number = line.split(whereSeparator: { !$0.isNumber }).first.flatMap { Int($0) }
            if line.contains("Override") { override = number } else if line.contains("Physical") { physical = number }
        }
        return override ?? physical
    }
}
