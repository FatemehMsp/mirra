import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

public struct UIBounds: Sendable, Equatable {
    public let left: Int, top: Int, right: Int, bottom: Int
    public var width: Int { right - left }
    public var height: Int { bottom - top }
    public var centerX: Int { (left + right) / 2 }
    public var centerY: Int { (top + bottom) / 2 }

    /// Parses `[0,63][1080,210]`.
    public static func parse(_ text: String) -> UIBounds? {
        let numbers = text.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard numbers.count == 4 else { return nil }
        return UIBounds(left: numbers[0], top: numbers[1], right: numbers[2], bottom: numbers[3])
    }
}

public struct UINode: Sendable, Identifiable, Equatable {
    public let id: Int
    public let className: String
    public let resourceId: String
    public let text: String
    public let contentDescription: String
    public let package: String
    public let bounds: UIBounds?
    public let clickable: Bool
    public let enabled: Bool
    public var children: [UINode]

    /// `Button` from `android.widget.Button`.
    public var shortClass: String { className.split(separator: ".").last.map(String.init) ?? className }
    /// `login_button` from `com.app:id/login_button`.
    public var shortId: String { resourceId.split(separator: "/").last.map(String.init) ?? resourceId }
    public var title: String {
        let label = !text.isEmpty ? text : contentDescription
        return label.isEmpty ? shortClass : "\(shortClass) “\(label)”"
    }
    public var childrenOrNil: [UINode]? { children.isEmpty ? nil : children }

    /// Nodes whose class, id, text or description contain `query`, plus their ancestors.
    public func filtered(_ query: String) -> UINode? {
        let q = query.lowercased()
        let kept = children.compactMap { $0.filtered(query) }
        let selfMatch = [className, resourceId, text, contentDescription].contains { $0.lowercased().contains(q) }
        guard selfMatch || !kept.isEmpty else { return nil }
        var copy = self
        copy.children = selfMatch && kept.isEmpty ? children : kept
        return copy
    }
}

public enum UIHierarchyParser {
    /// Parses `uiautomator dump` output. Text after the closing `</hierarchy>` (the tool's
    /// "dumped to" line) is ignored.
    public static func parse(_ output: String) -> [UINode] {
        guard let start = output.range(of: "<?xml") ?? output.range(of: "<hierarchy") else { return [] }
        var xml = String(output[start.lowerBound...])
        if let end = xml.range(of: "</hierarchy>") { xml = String(xml[..<end.upperBound]) }
        let delegate = Delegate()
        let parser = XMLParser(data: Data(xml.utf8))
        parser.delegate = delegate
        parser.parse()
        return delegate.roots
    }

    private final class Delegate: NSObject, XMLParserDelegate {
        var roots: [UINode] = []
        private var stack: [UINode] = []
        private var counter = 0

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
            guard name == "node" else { return }
            counter += 1
            stack.append(UINode(
                id: counter, className: a["class"] ?? "", resourceId: a["resource-id"] ?? "", text: a["text"] ?? "",
                contentDescription: a["content-desc"] ?? "", package: a["package"] ?? "",
                bounds: UIBounds.parse(a["bounds"] ?? ""), clickable: a["clickable"] == "true", enabled: a["enabled"] != "false", children: []))
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            guard name == "node", let node = stack.popLast() else { return }
            if stack.isEmpty { roots.append(node) } else { stack[stack.count - 1].children.append(node) }
        }
    }
}

public struct UIInspectorService: Sendable {
    private let adb: any ADBServing
    private let serial: String
    public init(adb: any ADBServing, serial: String) { self.adb = adb; self.serial = serial }

    /// Screen density in dpi (override first), or 420 when it cannot be read.
    public func density() async -> Int {
        guard let result = try? await adb.run(serial: serial, arguments: ["shell", "wm", "density"], timeout: .seconds(10)) else { return 420 }
        return DensityParser.parse(String(decoding: result.stdout, as: UTF8.self)) ?? 420
    }

    public func dump() async throws -> [UINode] {
        let result = try await adb.run(serial: serial, arguments: ["exec-out", "uiautomator", "dump", "/dev/tty"], timeout: .seconds(20))
        return UIHierarchyParser.parse(String(decoding: result.stdout, as: UTF8.self))
    }
}
