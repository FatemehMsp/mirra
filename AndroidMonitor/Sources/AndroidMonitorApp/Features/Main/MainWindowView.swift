import SwiftUI

struct MainWindowView: View {
    @State private var devices: [AndroidDevice] = []
    @State private var iosDevices: [IOSDevice] = []
    @State private var selection: String?
    @AppStorage("privacyMode") private var privacyMode = false
    @EnvironmentObject private var updates: UpdateModel

    var body: some View {
        NavigationSplitView {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "iphone.and.arrow.forward").font(.title3).foregroundStyle(Theme.gradient)
                        Text(AppIdentity.name).font(.headline)
                    }
                    .padding(.bottom, 4)
                    Text("DEVICES · \(devices.count + iosDevices.count)").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(devices) { device in
                        DeviceRow(device: device, selected: selection == device.serial)
                            .onTapGesture { if device.state == .device { selection = device.serial } }
                    }
                    ForEach(iosDevices) { device in
                        IOSDeviceRow(device: device, selected: selection == device.id)
                            .onTapGesture { selection = device.id }
                    }
                }
                .padding(12)
            }
            .background(Theme.backdrop.opacity(0.55))
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    UpdateStatusBar(updates: updates)
                    Button { privacyMode.toggle() } label: {
                        Label(privacyMode ? "Privacy mode on" : "Privacy mode", systemImage: privacyMode ? "eye.slash.fill" : "eye")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).tint(privacyMode ? Theme.accent : Color.gray.opacity(0.45))
                    .controlSize(.large)
                    .help("Hides file names, app names, packages and the device serial — for screenshots and screen sharing")
                    Button { PairingWindowController.shared.show() } label: {
                        Label("Pair over Wi-Fi", systemImage: "wifi").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).tint(Theme.accent2)
                    .controlSize(.large)
                }
                .padding(10)
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 300)
            .overlay {
                if devices.isEmpty && iosDevices.isEmpty {
                    ContentUnavailableView("No devices", systemImage: "iphone.slash", description: Text("Plug in a phone and enable USB debugging."))
                }
            }
        } detail: {
            if let device = devices.first(where: { $0.serial == selection }), device.state == .device {
                DeviceWorkspaceView(device: device).id(device.serial)
            } else if let ios = iosDevices.first(where: { $0.id == selection }) {
                IOSWorkspaceView(device: ios).id(ios.id)
            } else {
                ContentUnavailableView(
                    "Select a device",
                    systemImage: "iphone.gen3.radiowaves.left.and.right",
                    description: Text("USB and Wireless Debugging are supported.")
                )
            }
        }
        .frame(minWidth: 1040, minHeight: 680)
        .tint(Theme.accent)
        .preferredColorScheme(.dark)
        .task {
            while !Task.isCancelled {
                let latest = await Task.detached { DeviceSnapshot.load() }.value
                if latest != devices { devices = latest }
                if selection == nil || (!latest.contains(where: { $0.serial == selection }) && !iosDevices.contains(where: { $0.id == selection })) {
                    selection = latest.first(where: { $0.state == .device })?.serial
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
        .task {
            // Update check on launch, then every 7 days while the app runs.
            updates.checkForUpdates()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(UpdateModel.checkInterval))
                updates.checkForUpdates()
            }
        }
        .task {
            guard IOSDeviceService.isAvailable else { return }
            while !Task.isCancelled {
                let latest = (try? await IOSDeviceService().devices()) ?? []
                if latest != iosDevices { iosDevices = latest }
                try? await Task.sleep(for: .seconds(6))
            }
        }
    }
}

/// Sidebar footer row for the self-update flow: available update, download progress, or transient status.
private struct UpdateStatusBar: View {
    @ObservedObject var updates: UpdateModel

    var body: some View {
        switch updates.state {
        case .idle:
            EmptyView()
        case .checking:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Checking for updates…").font(.caption).foregroundStyle(.secondary)
            }
        case .upToDate:
            Label("You're on the latest version", systemImage: "checkmark.circle")
                .font(.caption).foregroundStyle(.secondary)
        case .available(let version):
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Update available").font(.caption.weight(.semibold))
                    Text("Version \(version)").font(.caption2).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Button("Update") { updates.downloadAndInstall() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.accent.opacity(0.14)))
        case .downloading(let fraction):
            VStack(alignment: .leading, spacing: 4) {
                ProgressView(value: fraction)
                Text("Downloading update… \(Int(fraction * 100))%").font(.caption2).foregroundStyle(.secondary)
            }
        case .installing:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Installing… the app will restart.").font(.caption).foregroundStyle(.secondary)
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: 4) {
                Text(message).font(.caption).foregroundStyle(.orange).lineLimit(2)
                Button("Retry") { updates.checkForUpdates() }.controlSize(.small)
            }
        }
    }
}

private struct DeviceRow: View {
    let device: AndroidDevice
    let selected: Bool
    @AppStorage("privacyMode") private var privacy = false
    private var shownSerial: String { privacy ? PrivacyMask.serial(device.serial) : device.serial }
    private var isWireless: Bool { device.serial.contains(":") || device.serial.contains("_adb-tls") }
    private var ready: Bool { device.state == .device }

    var body: some View {
        Card(selected: selected) {
            HStack(spacing: 10) {
                ZStack(alignment: .bottomTrailing) {
                    Image(systemName: isWireless ? "iphone.gen3.radiowaves.left.and.right" : "iphone.gen3")
                        .font(.title2).foregroundStyle(ready ? Theme.accent : Color.orange).frame(width: 28)
                    Circle().fill(ready ? Color.green : Color.orange).frame(width: 8, height: 8).offset(x: 3, y: 2)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(device.model ?? shownSerial).font(.body.weight(.semibold)).lineLimit(1)
                    Text(ready ? (isWireless ? "Wi-Fi · \(shownSerial)" : "USB · \(shownSerial)") : device.state.rawValue.capitalized)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
        .opacity(ready ? 1 : 0.6)
        .contentShape(Rectangle())
    }
}

private struct IOSDeviceRow: View {
    let device: IOSDevice
    let selected: Bool
    var body: some View {
        Card(selected: selected) {
            HStack(spacing: 10) {
                ZStack(alignment: .bottomTrailing) {
                    Image(systemName: "iphone.gen3").font(.title2).foregroundStyle(Theme.accent2).frame(width: 28)
                    Circle().fill(device.isConnected ? Color.green : Color.orange).frame(width: 8, height: 8).offset(x: 3, y: 2)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(device.name).font(.body.weight(.semibold)).lineLimit(1)
                    Text("iOS \(device.osVersion) · \(device.transport == .usb ? "USB" : "Wi‑Fi")").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
        .contentShape(Rectangle())
    }
}

enum DeviceSnapshot {
    static func load() -> [AndroidDevice] {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = AppADB.url
        process.arguments = ["devices", "-l"]
        process.standardOutput = pipe
        guard (try? process.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (try? ADBOutputParser.devices(String(decoding: data, as: UTF8.self))) ?? []
    }
}
