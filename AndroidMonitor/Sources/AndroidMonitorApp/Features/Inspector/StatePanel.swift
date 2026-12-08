import SwiftUI

@MainActor
final class DeviceStateModel: ObservableObject {
    @Published var toggles: [DeviceStateService.Toggle: Bool] = [:]
    @Published var status = ""
    @Published var busy = false
    @Published var batteryLevel = 15.0
    @Published var charging = false
    @Published var package = ""
    @Published var timeZone = "Asia/Tehran"
    @Published var fillMB = 1_024

    static let timeZones = ["Asia/Tehran", "UTC", "Europe/London", "Europe/Berlin", "America/New_York", "America/Los_Angeles", "Asia/Tokyo", "Asia/Kolkata", "Pacific/Auckland"]

    private let serial: String
    init(serial: String) { self.serial = serial }

    private var service: DeviceStateService { DeviceStateService(adb: ADBClient(adbURL: AppADB.url), serial: serial) }

    func refresh() {
        let service = service
        Task {
            for toggle in DeviceStateService.Toggle.allCases { toggles[toggle] = await service.isOn(toggle) }
        }
    }

    func set(_ toggle: DeviceStateService.Toggle, _ enabled: Bool) {
        toggles[toggle] = enabled
        run("\(toggle.title) \(enabled ? "on" : "off")") { try await $0.set(toggle, enabled: enabled) }
    }

    func run(_ done: String, _ work: @escaping @Sendable (DeviceStateService) async throws -> Void) {
        guard !busy else { return }
        busy = true
        let service = service
        Task {
            do { try await work(service); status = done }
            catch { status = "Error: \(error.localizedDescription)" }
            busy = false
        }
    }

    func resetAll() {
        guard !busy else { return }
        busy = true
        let service = service
        Task {
            await service.resetAll()
            for toggle in DeviceStateService.Toggle.allCases { toggles[toggle] = false }
            status = "Everything reset"
            busy = false
        }
    }
}

/// Switches that provoke hard-to-reach bugs: process death, Doze, low battery, visual aids, RTL, time, full disk.
struct StatePanel: View {
    @StateObject private var model: DeviceStateModel

    init(serial: String) { _model = StateObject(wrappedValue: DeviceStateModel(serial: serial)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                GroupBox("Switches") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(DeviceStateService.Toggle.allCases) { toggle in
                            Toggle(isOn: Binding(get: { model.toggles[toggle] ?? false }, set: { model.set(toggle, $0) })) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(toggle.title)
                                    Text(toggle.detail).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                GroupBox("Battery and Doze") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Slider(value: $model.batteryLevel, in: 1...100, step: 1)
                            Text("\(Int(model.batteryLevel)) %").monospacedDigit().frame(width: 48, alignment: .trailing)
                        }
                        Toggle("Pretend it is charging", isOn: $model.charging)
                        HStack {
                            Button("Apply battery") { let l = Int(model.batteryLevel), c = model.charging; model.run("Battery \(l)%") { try await $0.setBattery(level: l, charging: c) } }
                            Button("Restore") { model.run("Battery restored") { await $0.resetBattery() } }
                        }
                        HStack {
                            Button("Enter Doze") { model.run("Deep Doze on — network and jobs paused") { try await $0.enterDoze() } }
                            Button("Exit Doze") { model.run("Doze off") { await $0.exitDoze() } }
                        }
                    }.controlSize(.small)
                }
                GroupBox("Process death") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Goes Home, then kills the app's process like the system would. Reopen it from recents and check it restores its state.")
                            .font(.caption).foregroundStyle(.secondary)
                        HStack {
                            TextField("com.example.app", text: $model.package).textFieldStyle(.roundedBorder)
                            Button("Kill") { let p = model.package; model.run("Killed \(p)") { try await $0.killInBackground(package: p) } }
                                .disabled(model.package.isEmpty)
                        }
                    }
                }
                GroupBox("Time") {
                    HStack {
                        Picker("Time zone", selection: $model.timeZone) { ForEach(DeviceStateModel.timeZones, id: \.self) { Text($0) } }
                        Button("Set") { let z = model.timeZone; model.run("Time zone \(z)") { try await $0.setTimeZone(z) } }
                        Button("24 h") { model.run("24-hour clock") { try await $0.set24Hour(true) } }
                    }.controlSize(.small)
                }
                GroupBox("Storage") {
                    HStack {
                        Stepper("Fill \(model.fillMB) MB", value: $model.fillMB, in: 256...100_000, step: 256)
                        Button("Fill") { let mb = model.fillMB; model.run("Filled \(mb) MB") { try await $0.fillStorage(megabytes: mb) } }
                        Button("Free") { model.run("Freed") { await $0.freeStorage() } }
                    }.controlSize(.small)
                }
                HStack {
                    Button("Reset everything") { model.resetAll() }.buttonStyle(.borderedProminent).tint(.red)
                    if model.busy { ProgressView().controlSize(.small) }
                }
                if !model.status.isEmpty { Text(model.status).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
            }
            .padding(12)
        }
        .onAppear { model.refresh() }
    }
}
