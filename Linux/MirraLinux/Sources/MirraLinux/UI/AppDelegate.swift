import Foundation
import AndroidMonitorCore
import CGtkBridge

/// GTK4 + libadwaita UI for Mirra on Linux. The window mirrors the macOS layout: a device
/// sidebar on the left, the live mirror in the centre, and a tabbed inspector on the right
/// (Logcat, Apps, Files, Actions, Info). All device work goes through the shared Core.
final class AppDelegate {
    private let adb = ADBClient(adbURL: LinuxTools.adbURL)
    private var devices: [AndroidDevice] = []
    private var selectedSerial: String?
    private var mirror: MirrorEngine?
    private var deviceList: UnsafeMutableRawPointer?
    private var mirrorArea: UnsafeMutableRawPointer?
    private var statusLabel: UnsafeMutableRawPointer?
    private var logcatView: UnsafeMutableRawPointer?
    private var logcatTask: Task<Void, Never>?
    private var latestFrame: MirrorEngine.Frame?
    private let frameLock = NSLock()

    func activate() {
        let window = mb_window_new("Mirra", 1280, 800)
        let root = mb_box_new(1, 0) // vertical

        // Header: title + status
        let header = mb_box_new(0, 8)
        mb_box_append(header, mb_label_new("Mirra"))
        statusLabel = mb_label_new("No device connected")
        mb_box_append(header, statusLabel)
        mb_box_append(root, header)

        // Main split: sidebar | mirror | inspector
        let outer = mb_paned_new(0)

        deviceList = mb_listbox_new({ userData in
            guard let userData else { return }
            Unmanaged<AppDelegate>.fromOpaque(userData).takeUnretainedValue().selectDevice()
        }, Unmanaged.passUnretained(self).toOpaque())
        let sidebar = mb_scrolled_new(deviceList)
        mb_widget_set_size(sidebar, 240, -1)
        mb_paned_set_start(outer, sidebar)

        let centre = mb_paned_new(0)
        mirrorArea = mb_drawingarea_new(360, 720)
        let mirrorFrame = mb_frame_new("Screen", mirrorArea)
        mb_widget_set_expand(mirrorFrame, 1, 1)
        mb_paned_set_start(centre, mirrorFrame)

        let inspector = mb_notebook_new()
        logcatView = mb_textview_new()
        mb_notebook_add(inspector, "Logcat", mb_scrolled_new(logcatView))
        mb_notebook_add(inspector, "Apps", mb_label_new("Use the shell to manage apps (see README)"))
        mb_notebook_add(inspector, "Files", mb_label_new("File browser"))
        mb_notebook_add(inspector, "Actions", makeActionsPanel())
        mb_notebook_add(inspector, "Info", mb_label_new("Device information"))
        mb_widget_set_size(inspector, 360, -1)
        mb_paned_set_end(centre, inspector)
        mb_paned_set_position(centre, 500)

        mb_paned_set_end(outer, centre)
        mb_paned_set_position(outer, 240)
        mb_widget_set_expand(outer, 1, 1)
        mb_box_append(root, outer)

        mb_window_set_child(window, root)
        mb_window_present(window)

        startDeviceTracking()
    }

    // MARK: - Devices

    private func startDeviceTracking() {
        Task { [weak self] in
            guard let self else { return }
            do {
                for try await list in self.adb.trackDevices() {
                    await MainActor.run { self.devicesChanged(list) }
                }
            } catch {
                await MainActor.run {
                    if let label = self.statusLabel {
                        mb_label_set_text(label, "adb error: \(error.localizedDescription)")
                    }
                }
            }
        }
    }

    private func devicesChanged(_ list: [AndroidDevice]) {
        devices = list.filter { $0.state == .device }
        guard let deviceList else { return }
        mb_listbox_clear(deviceList)
        for device in devices {
            _ = mb_listbox_add_row(deviceList, device.model ?? device.serial, device.serial, device.serial)
        }
        if let label = statusLabel {
            mb_label_set_text(label, devices.isEmpty ? "No device connected" : "\(devices.count) device(s)")
        }
        if selectedSerial == nil, let first = devices.first {
            selectedSerial = first.serial
            startMirror(serial: first.serial)
        }
    }

    private func selectDevice() {
        guard let deviceList, let key = mb_listbox_selected_key(deviceList) else { return }
        let serial = String(cString: key)
        guard serial != selectedSerial else { return }
        selectedSerial = serial
        startMirror(serial: serial)
    }

    // MARK: - Mirror

    private func startMirror(serial: String) {
        mirror?.stop()
        let engine = MirrorEngine()
        engine.onFrame = { [weak self] frame in
            guard let self else { return }
            self.frameLock.lock()
            self.latestFrame = frame
            self.frameLock.unlock()
            mb_main_context_invoke({ userData in
                guard let userData else { return }
                Unmanaged<AppDelegate>.fromOpaque(userData).takeUnretainedValue().renderLatestFrame()
            }, Unmanaged.passUnretained(self).toOpaque())
        }
        engine.start(adb: adb, serial: serial)
        mirror = engine
        startLogcat(serial: serial)
    }

    private func renderLatestFrame() {
        frameLock.lock()
        let frame = latestFrame
        latestFrame = nil
        frameLock.unlock()
        guard let frame, let mirrorArea else { return }
        frame.rgba.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            mb_drawingarea_set_frame(mirrorArea, base.assumingMemoryBound(to: UInt8.self), Int32(frame.width), Int32(frame.height))
        }
    }

    // MARK: - Logcat

    private func startLogcat(serial: String) {
        logcatTask?.cancel()
        guard let logcatView else { return }
        mb_textview_clear(logcatView)
        logcatTask = Task { [weak self] in
            guard let self else { return }
            let service = LogcatService(adb: self.adb, serial: serial)
            do {
                var pending = Data()
                for try await chunk in service.stream(recentLines: 300) {
                    if Task.isCancelled { break }
                    pending.append(chunk)
                    var text = String(decoding: pending, as: UTF8.self)
                    // Keep whole lines only; the tail may be a partial line.
                    if let lastNewline = text.lastIndex(of: "\n") {
                        let complete = String(text[..<lastNewline])
                        pending = Data(text[text.index(after: lastNewline)...].utf8)
                        let view = logcatView
                        let copy = complete + "\n"
                        copy.withCString { cstr in
                            mb_main_context_invoke({ userData in
                                guard let pair = userData?.assumingMemoryBound(to: TextAppendPair.self) else { return }
                                mb_textview_append(pair.pointee.view, pair.pointee.text)
                                pair.pointee.text.deallocate()
                                pair.deallocate()
                            }, TextAppendPair.allocate(view: view, text: strdup(cstr)))
                        }
                    }
                    text = ""
                    _ = text
                }
            } catch {}
        }
    }

    // MARK: - Actions panel

    private func makeActionsPanel() -> UnsafeMutableRawPointer? {
        let box = mb_box_new(1, 8)
        let buttons: [(String, String)] = [
            ("Back", "keyevent 4"),
            ("Home", "keyevent 3"),
            ("Recents", "keyevent 187"),
            ("Power", "keyevent 26"),
        ]
        for (title, shell) in buttons {
            let button = mb_button_new(title, { userData in
                guard let pair = userData?.assumingMemoryBound(to: ActionPair.self) else { return }
                let action = pair.pointee
                action.run()
            }, ActionPair.allocate(app: self, shell: shell))
            mb_box_append(box, button)
        }
        return box
    }

    func runShell(_ shell: String) {
        guard let serial = selectedSerial else { return }
        let parts = shell.split(separator: " ").map(String.init)
        Task {
            _ = try? await adb.run(serial: serial, arguments: ["shell", "input"] + parts, timeout: .seconds(10))
        }
    }
}

// Small heap boxes to pass (view, text) and (app, shell) through C callbacks.
private struct TextAppendPair {
    let view: UnsafeMutableRawPointer
    let text: UnsafeMutablePointer<CChar>
    static func allocate(view: UnsafeMutableRawPointer, text: UnsafeMutablePointer<CChar>?) -> UnsafeMutableRawPointer {
        let pointer = UnsafeMutablePointer<TextAppendPair>.allocate(capacity: 1)
        pointer.initialize(to: TextAppendPair(view: view, text: text ?? strdup("")))
        return UnsafeMutableRawPointer(pointer)
    }
}

private struct ActionPair {
    let app: AppDelegate
    let shell: String
    func run() { app.runShell(shell) }
    static func allocate(app: AppDelegate, shell: String) -> UnsafeMutableRawPointer {
        let pointer = UnsafeMutablePointer<ActionPair>.allocate(capacity: 1)
        pointer.initialize(to: ActionPair(app: app, shell: shell))
        return UnsafeMutableRawPointer(pointer)
    }
}
