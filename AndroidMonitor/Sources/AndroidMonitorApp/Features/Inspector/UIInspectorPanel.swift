import AppKit
import SwiftUI

@MainActor
final class UIInspectorModel: ObservableObject {
    @Published private(set) var roots: [UINode] = []
    @Published private(set) var status = "Press Capture to read the current screen."
    @Published private(set) var busy = false
    @Published var selection: Int?
    @Published var query = ""

    private let serial: String
    init(serial: String) { self.serial = serial }

    var visible: [UINode] {
        query.isEmpty ? roots : roots.compactMap { $0.filtered(query) }
    }

    var selected: UINode? {
        func find(_ nodes: [UINode]) -> UINode? {
            for node in nodes { if node.id == selection { return node }; if let hit = find(node.children) { return hit } }
            return nil
        }
        return find(roots)
    }

    func capture() {
        guard !busy else { return }
        busy = true
        status = "Reading the screen…"
        let service = UIInspectorService(adb: ADBClient(adbURL: AppADB.url), serial: serial)
        Task {
            do {
                roots = try await service.dump()
                selection = nil
                status = roots.isEmpty ? "Nothing readable (the screen may be secure or locked)." : "Captured."
            } catch { status = "Error: \(error.localizedDescription)" }
            busy = false
        }
    }

    func tap(_ node: UINode) {
        guard let b = node.bounds else { return }
        let adb = ADBClient(adbURL: AppADB.url), serial = serial
        Task { _ = try? await adb.run(serial: serial, arguments: ["shell", "input", "tap", String(b.centerX), String(b.centerY)], timeout: .seconds(10)) }
    }
}

/// View-hierarchy inspector: browse the on-screen element tree and copy ids for test code.
struct UIInspectorPanel: View {
    @StateObject private var model: UIInspectorModel
    @AppStorage("privacyMode") private var privacy = false

    init(serial: String) { _model = StateObject(wrappedValue: UIInspectorModel(serial: serial)) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button { model.capture() } label: { Label("Capture", systemImage: "viewfinder") }
                    .buttonStyle(.borderedProminent).tint(Theme.accent).disabled(model.busy)
                TextField("Filter by id, text or class", text: $model.query).textFieldStyle(.roundedBorder)
                if model.busy { ProgressView().controlSize(.small) }
            }
            .padding(8)
            Text(model.status).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10)
            List(model.visible, children: \.childrenOrNil, selection: $model.selection) { node in
                HStack(spacing: 6) {
                    Image(systemName: node.clickable ? "hand.tap.fill" : "square.dashed")
                        .foregroundStyle(node.clickable ? Theme.accent : .secondary).frame(width: 16)
                    Text(privacy ? node.shortClass : node.title).lineLimit(1)
                    if !node.shortId.isEmpty { Text(node.shortId).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
                .opacity(node.enabled ? 1 : 0.5)
                .tag(node.id)
            }
            if let node = model.selected { detail(node) }
        }
    }

    private func detail(_ node: UINode) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            row("class", node.className)
            row("resource-id", node.resourceId)
            if !privacy { row("text", node.text); row("content-desc", node.contentDescription) }
            if let b = node.bounds { row("bounds", "\(b.left),\(b.top) – \(b.right),\(b.bottom)  (\(b.width)×\(b.height))") }
            HStack {
                Button("Copy id") { copy(node.shortId.isEmpty ? node.resourceId : node.shortId) }.disabled(node.resourceId.isEmpty)
                Button("Copy full id") { copy(node.resourceId) }.disabled(node.resourceId.isEmpty)
                Button("Tap element") { model.tap(node) }.disabled(node.bounds == nil)
            }.controlSize(.small)
        }
        .padding(10)
        .background(.bar)
    }

    private func row(_ name: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(name).font(.caption).foregroundStyle(.secondary).frame(width: 84, alignment: .leading)
            Text(value.isEmpty ? "—" : value).font(.caption.monospaced()).textSelection(.enabled)
        }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
