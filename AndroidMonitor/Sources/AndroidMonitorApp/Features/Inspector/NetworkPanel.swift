import SwiftUI

@MainActor
final class NetworkConditionModel: ObservableObject {
    @Published var profile: NetworkProfile = .threeG
    @Published private(set) var active = false
    @Published private(set) var status = "Off — the phone uses its normal network."
    @Published private(set) var busy = false

    private let serial: String
    private var proxy: ThrottlingProxy?
    private var port: Int?

    init(serial: String) { self.serial = serial }

    private var service: NetworkConditionService { NetworkConditionService(adb: ADBClient(adbURL: AppADB.url), serial: serial) }

    func start() {
        guard !busy else { return }
        busy = true
        let profile = profile
        Task {
            do {
                let proxy = ThrottlingProxy(profile: profile)
                let port = try await proxy.start()
                try await service.route(throughPort: port)
                self.proxy = proxy
                self.port = port
                active = true
                status = "On — \(describe(profile)). Only apps that use the system proxy are affected."
            } catch {
                proxy?.stop(); proxy = nil
                await service.clear(port: port)
                status = "Could not start: \(error.localizedDescription)"
            }
            busy = false
        }
    }

    func stop() {
        guard !busy else { return }
        busy = true
        Task {
            proxy?.stop(); proxy = nil
            await service.clear(port: port)
            port = nil
            active = false
            status = "Off — the phone uses its normal network."
            busy = false
        }
    }

    /// Applies edits to a running simulation immediately.
    func profileChanged() {
        guard active else { return }
        proxy?.update(profile)
        status = "On — \(describe(profile)). Only apps that use the system proxy are affected."
    }

    private func describe(_ p: NetworkProfile) -> String {
        if p.offline { return "offline" }
        return "\(p.name): \(p.latencyMs) ms, ↓\(p.downKbps == 0 ? "∞" : "\(p.downKbps)") / ↑\(p.upKbps == 0 ? "∞" : "\(p.upKbps)") kbps\(p.failurePercent > 0 ? ", \(p.failurePercent)% failures" : "")"
    }
}

/// Slows down or cuts the phone's HTTP(S) traffic to reproduce bad-network bugs.
struct NetworkPanel: View {
    @StateObject private var model: NetworkConditionModel

    init(serial: String) { _model = StateObject(wrappedValue: NetworkConditionModel(serial: serial)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                GroupBox("Preset") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 6)], alignment: .leading, spacing: 6) {
                        ForEach(NetworkProfile.presets) { preset in
                            Button(preset.name) {
                                model.profile = preset
                                model.profileChanged()
                            }
                            .buttonStyle(.bordered)
                            .tint(model.profile.name == preset.name ? Theme.accent : nil)
                        }
                    }
                    .padding(.vertical, 4)
                }
                GroupBox("Custom") {
                    VStack(alignment: .leading, spacing: 8) {
                        slider("Latency", value: $model.profile.latencyMs, range: 0...3_000, step: 50, unit: "ms")
                        slider("Download", value: $model.profile.downKbps, range: 0...20_000, step: 50, unit: "kbps", zeroLabel: "unlimited")
                        slider("Upload", value: $model.profile.upKbps, range: 0...20_000, step: 50, unit: "kbps", zeroLabel: "unlimited")
                        slider("Failed connections", value: $model.profile.failurePercent, range: 0...100, step: 5, unit: "%")
                        Toggle("Offline (refuse everything)", isOn: $model.profile.offline)
                    }
                    .onChange(of: model.profile) { _, _ in model.profileChanged() }
                }
                HStack {
                    Button(model.active ? "Stop simulation" : "Start simulation") { model.active ? model.stop() : model.start() }
                        .buttonStyle(.borderedProminent)
                        .tint(model.active ? .red : Theme.accent)
                        .disabled(model.busy)
                    if model.busy { ProgressView().controlSize(.small) }
                }
                Text(model.status).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                Text("Works without root: the phone's proxy is pointed at a throttling proxy on this Mac through `adb reverse`. Raw sockets and QUIC/HTTP3 bypass the system proxy. Stopping removes the proxy; if Mirra quits unexpectedly, run Stop once more or `adb shell settings delete global http_proxy`.")
                    .font(.caption2).foregroundStyle(.tertiary)
            }
            .padding(12)
        }
    }

    private func slider(_ title: String, value: Binding<Int>, range: ClosedRange<Int>, step: Int, unit: String, zeroLabel: String? = nil) -> some View {
        HStack {
            Text(title).frame(width: 130, alignment: .leading)
            Slider(value: Binding(get: { Double(value.wrappedValue) }, set: { value.wrappedValue = Int($0) }),
                   in: Double(range.lowerBound)...Double(range.upperBound), step: Double(step))
            Text(value.wrappedValue == 0 && zeroLabel != nil ? zeroLabel! : "\(value.wrappedValue) \(unit)")
                .font(.caption.monospacedDigit()).frame(width: 90, alignment: .trailing)
        }
    }
}
