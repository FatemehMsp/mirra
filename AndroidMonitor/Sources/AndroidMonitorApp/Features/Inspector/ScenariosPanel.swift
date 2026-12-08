import AppKit
import SwiftUI

@MainActor
final class ScenariosModel: ObservableObject {
    @Published var status = ""
    @Published var busy = false
    @Published private(set) var applied: String?
    @Published private(set) var progress: (Int, Int)?
    private var original: DeviceSettingsSnapshot?
    private var task: Task<Void, Never>?
    private let serial: String

    init(serial: String) { self.serial = serial }

    private var service: ScenarioService { ScenarioService(adb: ADBClient(adbURL: AppADB.url), serial: serial) }

    func apply(_ scenario: DeviceScenario) {
        guard !busy else { return }
        busy = true
        let service = service
        Task {
            // Keep the very first snapshot so applying several scenarios in a row still reverts to the real original.
            if original == nil { original = await service.snapshot() }
            do { try await service.apply(scenario); applied = scenario.name; status = "Applied “\(scenario.name)”" }
            catch { status = "Error: \(error.localizedDescription)" }
            busy = false
        }
    }

    func revert() {
        guard let original, !busy else { return }
        busy = true
        let service = service
        Task {
            await service.restore(original)
            self.original = nil; applied = nil; status = "Reverted to the settings from before"
            busy = false
        }
    }

    func captureMatrix() {
        guard !busy else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.canCreateDirectories = true
        panel.directoryURL = AppPreferences.saveFolder
        panel.message = "Choose a folder for the screenshots"; panel.prompt = "Capture here"
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        busy = true
        status = "Capturing — don't touch the phone…"
        let matrix = ScreenshotMatrixService(adb: ADBClient(adbURL: AppADB.url), serial: serial)
        let serial = serial
        task = Task {
            do {
                let shots = try await matrix.run(ScreenshotMatrix.cells(), progress: { [weak self] i, n in Task { @MainActor in self?.progress = (i, n) } })
                let stamp = CaptureName.file(prefix: "matrix-\(serial)", fileExtension: "png", date: .now)
                let sheet = folder.appendingPathComponent(stamp)
                for (cell, png) in shots { try png.write(to: folder.appendingPathComponent("\((stamp as NSString).deletingPathExtension)-\(cell.fileSuffix).png")) }
                if let data = Self.contactSheet(shots.map { ($0.cell.label, $0.png) }) { try data.write(to: sheet) }
                status = "Saved \(shots.count) shots and a contact sheet to \(folder.lastPathComponent)"
                NSWorkspace.shared.activateFileViewerSelecting([sheet])
            } catch is CancellationError { status = "Cancelled — settings restored" }
            catch { status = "Error: \(error.localizedDescription) — settings restored" }
            progress = nil; busy = false
        }
    }

    func cancelMatrix() { task?.cancel() }

    /// Lays the shots out in a grid with a caption under each.
    static func contactSheet(_ shots: [(String, Data)], columns: Int = 3) -> Data? {
        let images = shots.compactMap { label, data in NSImage(data: data).map { (label, $0) } }
        guard let first = images.first else { return nil }
        let cellW: CGFloat = 360, caption: CGFloat = 30, pad: CGFloat = 16
        let aspect = first.1.size.height / max(first.1.size.width, 1)
        let cellH = cellW * aspect
        let rows = (images.count + columns - 1) / columns
        let size = NSSize(width: CGFloat(columns) * (cellW + pad) + pad, height: CGFloat(rows) * (cellH + caption + pad) + pad)
        let sheet = NSImage(size: size)
        sheet.lockFocus()
        NSColor(white: 0.12, alpha: 1).setFill(); NSRect(origin: .zero, size: size).fill()
        for (i, item) in images.enumerated() {
            let col = i % columns, row = i / columns
            let x = pad + CGFloat(col) * (cellW + pad)
            let y = size.height - pad - CGFloat(row + 1) * (cellH + caption + pad) + pad
            item.1.draw(in: NSRect(x: x, y: y + caption, width: cellW, height: cellH))
            (item.0 as NSString).draw(at: NSPoint(x: x, y: y + 6), withAttributes: [.foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: 14, weight: .medium)])
        }
        sheet.unlockFocus()
        guard let tiff = sheet.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }
}

/// One-click device conditions and a light/dark × font-size screenshot grid.
struct ScenariosPanel: View {
    @StateObject private var model: ScenariosModel

    init(serial: String) { _model = StateObject(wrappedValue: ScenariosModel(serial: serial)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                GroupBox("Scenarios") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(DeviceScenario.presets) { scenario in
                            HStack {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(scenario.name)
                                    Text(summary(scenario)).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if model.applied == scenario.name { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                                Button("Apply") { model.apply(scenario) }.disabled(model.busy)
                            }
                        }
                        Button("Revert to before") { model.revert() }.disabled(model.applied == nil || model.busy)
                    }.controlSize(.small)
                }
                GroupBox("Screenshot matrix") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Captures the screen that is open now under light and dark × three font sizes (6 shots) and builds one contact sheet, then restores your settings. Open the screen to review first.")
                            .font(.caption).foregroundStyle(.secondary)
                        HStack {
                            Button("Capture matrix") { model.captureMatrix() }.disabled(model.busy).buttonStyle(.borderedProminent).tint(Theme.accent)
                            if model.progress != nil { Button("Cancel") { model.cancelMatrix() } }
                            if let p = model.progress { ProgressView(value: Double(p.0), total: Double(max(p.1, 1))).frame(width: 90) }
                        }
                    }
                }
                if !model.status.isEmpty { Text(model.status).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
            }
            .padding(12)
        }
    }

    private func summary(_ s: DeviceScenario) -> String {
        var parts: [String] = []
        if let f = s.fontScale { parts.append("font \(String(format: "%.2g", f))×") }
        if let d = s.densityDPI { parts.append("\(d) dpi") }
        if let dark = s.darkMode { parts.append(dark ? "dark" : "light") }
        if let a = s.animationScale { parts.append(a == 0 ? "no animations" : "animations \(a)×") }
        if s.forceRTL == true { parts.append("RTL") }
        return parts.joined(separator: " · ")
    }
}
