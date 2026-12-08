import Foundation

public struct TimelineEntry: Sendable, Equatable, Identifiable {
    public enum Kind: String, Sendable, Equatable { case mark = "Mark", logWarning = "Warning", logError = "Error", crash = "Crash", network = "Network", networkFault = "Network fault" }
    public let id: Int
    /// Seconds since the session started (also the offset into a recording started with it).
    public let offset: TimeInterval
    public let kind: Kind
    public let title: String
    public let detail: String
}

/// Collects what happened during a test session on one clock: user marks, warnings and errors
/// from logcat, crashes, and the phone's network requests.
public struct SessionTimeline: Sendable {
    public private(set) var entries: [TimelineEntry] = []
    public let startedAt: Date
    private var nextID = 0
    public static let maxEntries = 2_000
    public static let noisyTags: Set<String> = ["chatty", "Choreographer", "OpenGLRenderer", "SurfaceFlinger"]

    public init(startedAt: Date = Date()) { self.startedAt = startedAt }

    public mutating func mark(_ title: String, at date: Date = Date()) {
        add(.mark, date, title.isEmpty ? "Mark" : title, "")
    }

    public mutating func crash(_ title: String, detail: String, at date: Date = Date()) {
        add(.crash, date, title, detail)
    }

    /// Logcat lines at warning level or above; chatty tags are ignored. Returns whether it was kept.
    @discardableResult
    public mutating func log(_ entry: LogcatEntry, packageName: String? = nil) -> Bool {
        guard entry.priority == .warning || entry.priority == .error || entry.priority == .fatal else { return false }
        guard !Self.noisyTags.contains(entry.tag) else { return false }
        let date = Date(timeIntervalSince1970: entry.timestamp)
        guard date >= startedAt.addingTimeInterval(-0.5) else { return false } // ignore the logcat backlog
        add(entry.priority == .warning ? .logWarning : .logError, date, "\(entry.tag): \(entry.message.prefix(160))",
            packageName.map { "from \($0)" } ?? "pid \(entry.pid)")
        return true
    }

    public mutating func network(_ event: NetworkEvent) {
        let failed: Bool
        switch event.outcome { case .ok: failed = false; case .blocked, .failed, .injected: failed = true }
        let what = event.isTunnel ? "\(event.host):\(event.port)" : "\(event.host)\(event.path)"
        let size = ByteCountFormatter.string(fromByteCount: Int64(event.bytesDown), countStyle: .file)
        let time = event.duration.map { String(format: "%.1fs", $0) } ?? "…"
        add(failed ? .networkFault : .network, event.startedAt, "\(event.method) \(what)", "\(Self.outcome(event.outcome)) · \(size) · \(time)")
    }

    private static func outcome(_ o: NetworkEvent.Outcome) -> String {
        switch o { case .ok: return "ok"; case .blocked: return "refused"; case .failed: return "failed"; case .injected(let c): return "injected \(c)" }
    }

    private mutating func add(_ kind: TimelineEntry.Kind, _ date: Date, _ title: String, _ detail: String) {
        guard entries.count < Self.maxEntries else { return }
        nextID += 1
        entries.append(TimelineEntry(id: nextID, offset: max(0, date.timeIntervalSince(startedAt)), kind: kind, title: title, detail: detail))
    }

    public var sorted: [TimelineEntry] { entries.sorted { $0.offset < $1.offset } }

    public static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.down))
        return String(format: "%02d:%02d.%d", total / 60, total % 60, Int((seconds - Double(total)) * 10))
    }
}

public enum TimelineReport {
    /// A single self-contained HTML page. With `videoFile` it embeds the recording and every row seeks it on click.
    public static func html(_ timeline: SessionTimeline, title: String, videoFile: String? = nil, privacy: Bool = false) -> String {
        let rows = timeline.sorted.map { entry -> String in
            let titleText = privacy && entry.kind != .mark ? PrivacyText.redactHosts(entry.title) : entry.title
            return """
            <tr class="\(cssClass(entry.kind))" data-t="\(String(format: "%.2f", entry.offset))">\
            <td class="t">\(SessionTimeline.clock(entry.offset))</td><td class="k">\(escape(entry.kind.rawValue))</td>\
            <td>\(escape(titleText))<div class="d">\(escape(entry.detail))</div></td></tr>
            """
        }.joined(separator: "\n")
        let counts = Dictionary(grouping: timeline.entries, by: \.kind).mapValues(\.count)
        let summary = [("Crash", TimelineEntry.Kind.crash), ("Error", .logError), ("Warning", .logWarning), ("Network fault", .networkFault), ("Mark", .mark)]
            .compactMap { name, kind in counts[kind].map { "\($0) \(name.lowercased())\($0 == 1 ? "" : "s")" } }.joined(separator: " · ")
        let video = videoFile.map { "<video id=\"v\" src=\"\(escape($0))\" controls></video>" } ?? ""
        return """
        <!doctype html><html><head><meta charset="utf-8"><title>\(escape(title))</title><style>
        body{font:14px -apple-system,Segoe UI,sans-serif;margin:24px;background:#16181c;color:#e6e6e6}
        h1{font-size:18px}.s{color:#9aa}video{max-width:320px;float:right;margin:0 0 12px 16px;border-radius:12px}
        table{border-collapse:collapse;width:100%}td{padding:5px 8px;border-bottom:1px solid #2a2d33;vertical-align:top}
        .t{font-family:ui-monospace,monospace;color:#9aa;white-space:nowrap}.k{white-space:nowrap;font-size:12px}.d{color:#8a9;font-size:12px}
        tr{cursor:\(videoFile == nil ? "default" : "pointer")}tr:hover{background:#20242a}
        .crash{background:#3a1a1a}.error .k{color:#ff6b6b}.warning .k{color:#f0b429}.fault .k{color:#ff9f43}.mark{background:#17303a}.mark .k{color:#4dd0e1}
        </style></head><body><h1>\(escape(title))</h1><p class="s">\(timeline.entries.count) events\(summary.isEmpty ? "" : " — " + escape(summary)). Started \(ISO8601DateFormatter().string(from: timeline.startedAt)).</p>
        \(video)<table>\(rows)</table>
        <script>var v=document.getElementById('v');document.querySelectorAll('tr').forEach(function(r){r.onclick=function(){if(v){v.currentTime=parseFloat(r.dataset.t);v.play()}}})</script>
        </body></html>
        """
    }

    private static func cssClass(_ kind: TimelineEntry.Kind) -> String {
        switch kind { case .crash: return "crash"; case .logError: return "error"; case .logWarning: return "warning"; case .networkFault: return "fault"; case .mark: return "mark"; case .network: return "net" }
    }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
}

public enum PrivacyText {
    /// Replaces domain names in a free-text line with a stable token (used for shareable reports).
    public static func redactHosts(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"[A-Za-z0-9\-]+(\.[A-Za-z0-9\-]+)+"#) else { return text }
        var result = text
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let range = Range(match.range, in: result) else { continue }
            let host = String(result[range])
            result.replaceSubrange(range, with: "host-" + PrivacyMask.file(host).dropFirst(5).prefix(4))
        }
        return result
    }
}
