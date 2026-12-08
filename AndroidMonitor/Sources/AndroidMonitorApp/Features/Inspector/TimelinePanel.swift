import AppKit
import SwiftUI

/// Receives events from other parts of the app so a running session can include them.
@MainActor
final class TimelineHub {
    static let shared = TimelineHub()
    private var sessions: [String: TimelineModel] = [:]
    func register(_ model: TimelineModel, serial: String) { sessions[serial] = model }
    func network(_ event: NetworkEvent, serial: String) { sessions[serial]?.addNetwork(event) }
    func crash(_ event: CrashEvent, serial: String) { sessions[serial]?.addCrash(event) }
}

@MainActor
final class TimelineModel: ObservableObject {
    @Published private(set) var running = false
    @Published private(set) var entries: [TimelineEntry] = []
    @Published private(set) var status = "Start a session, reproduce the problem, then export a report."
    @Published var markText = ""
    private var timeline = SessionTimeline()
    private var task: Task<Void, Never>?
    private let serial: String

    init(serial: String) { self.serial = serial; TimelineHub.shared.register(self, serial: serial) }

    func start() {
        guard !running else { return }
        timeline = SessionTimeline(); entries = []; running = true
        status = "Recording warnings, errors, crashes, network requests and your marks…"
        let service = LogcatService(adb: ADBClient(adbURL: AppADB.url), serial: serial)
        task = Task { [weak self] in
            var buffer = ""
            do {
                for try await chunk in service.stream(recentLines: 1) {
                    guard !Task.isCancelled, let self else { return }
                    buffer += String(decoding: chunk, as: UTF8.self)
                    let lines = buffer.components(separatedBy: .newlines)
                    buffer = lines.last ?? ""
                    for line in lines.dropLast() {
                        if let entry = LogcatParser.entry(line.trimmingCharacters(in: .whitespacesAndNewlines)), self.timeline.log(entry) { self.refresh() }
                    }
                }
            } catch { }
        }
    }

    func stop() { task?.cancel(); task = nil; running = false; status = "Stopped — \(entries.count) events" }

    func mark() {
        guard running else { return }
        timeline.mark(markText); markText = ""; refresh()
    }

    func addNetwork(_ event: NetworkEvent) { guard running else { return }; timeline.network(event); refresh() }
    func addCrash(_ event: CrashEvent) { guard running else { return }; timeline.crash("Crash / ANR", detail: String(event.summary.prefix(400))); refresh() }

    private func refresh() { entries = timeline.sorted }

    func export(withVideo: Bool, privacy: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.canCreateDirectories = true
        panel.directoryURL = AppPreferences.saveFolder; panel.prompt = "Export here"
        panel.message = "Choose a folder for the report"
        guard panel.runModal() == .OK, let parent = panel.url else { return }
        var videoName: String?
        var videoSource: URL?
        if withVideo {
            let open = NSOpenPanel(); open.allowedContentTypes = [.movie, .mpeg4Movie]; open.message = "Pick the recording made during this session (start it together with the session)"
            if open.runModal() == .OK, let url = open.url { videoSource = url; videoName = url.lastPathComponent }
        }
        let folder = parent.appendingPathComponent(CaptureName.file(prefix: "session-\(serial)", fileExtension: "", date: .now).replacingOccurrences(of: ".", with: ""), isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if let videoSource, let videoName { try FileManager.default.copyItem(at: videoSource, to: folder.appendingPathComponent(videoName)) }
            let html = TimelineReport.html(timeline, title: "Test session", videoFile: videoName, privacy: privacy)
            let file = folder.appendingPathComponent("report.html")
            try html.write(to: file, atomically: true, encoding: .utf8)
            status = "Report saved to \(folder.lastPathComponent)"
            NSWorkspace.shared.activateFileViewerSelecting([file])
        } catch { status = "Error: \(error.localizedDescription)" }
    }
}

/// A running log of what happened during a test, exportable as one shareable HTML page.
struct TimelinePanel: View {
    @StateObject private var model: TimelineModel
    @AppStorage("privacyMode") private var privacy = false

    init(serial: String) { _model = StateObject(wrappedValue: TimelineModel(serial: serial)) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button(model.running ? "Stop" : "Start session") { model.running ? model.stop() : model.start() }
                    .buttonStyle(.borderedProminent).tint(model.running ? .red : Theme.accent)
                TextField("Add a mark (e.g. “tapped Pay”)", text: $model.markText).textFieldStyle(.roundedBorder).onSubmit { model.mark() }
                Button("Mark") { model.mark() }.disabled(!model.running)
            }.padding(8)
            Text(model.status).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10)
            List(model.entries) { entry in
                HStack(alignment: .top, spacing: 8) {
                    Text(SessionTimeline.clock(entry.offset)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    Image(systemName: icon(entry.kind)).foregroundStyle(color(entry.kind)).frame(width: 14)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(privacy && entry.kind != .mark ? PrivacyText.redactHosts(entry.title) : entry.title).font(.caption).lineLimit(2)
                        if !entry.detail.isEmpty { Text(entry.detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                    }
                }
            }
            HStack {
                Button("Export report") { model.export(withVideo: false, privacy: privacy) }.disabled(model.entries.isEmpty)
                Button("Export with video…") { model.export(withVideo: true, privacy: privacy) }.disabled(model.entries.isEmpty)
                Spacer()
                if privacy { Label("hosts hidden", systemImage: "eye.slash").font(.caption).foregroundStyle(.secondary) }
            }.padding(8).controlSize(.small)
        }
    }

    private func icon(_ k: TimelineEntry.Kind) -> String {
        switch k { case .mark: return "flag.fill"; case .logWarning: return "exclamationmark.triangle.fill"; case .logError: return "xmark.octagon.fill"
        case .crash: return "bolt.trianglebadge.exclamationmark.fill"; case .network: return "arrow.up.arrow.down"; case .networkFault: return "nosign" }
    }
    private func color(_ k: TimelineEntry.Kind) -> Color {
        switch k { case .mark: return .cyan; case .logWarning: return .yellow; case .logError, .crash: return .red; case .network: return .secondary; case .networkFault: return .orange }
    }
}
