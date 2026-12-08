import SwiftUI

@MainActor
final class NetworkConditionModel: ObservableObject {
    @Published var profile: NetworkProfile = .threeG
    @Published private(set) var active = false
    @Published private(set) var status = "Off — the phone uses its normal network."
    @Published private(set) var busy = false
    @Published private(set) var events: [NetworkEvent] = []
    @Published var rules: [FaultRule] = [] { didSet { proxy?.setRules(rules); saveRules() } }
    @Published private(set) var scenarioName: String?
    @Published private(set) var scenarioStatus = ""
    private var scenarioTask: Task<Void, Never>?
    private static let rulesKey = "networkFaultRules"

    private let serial: String
    private var proxy: ThrottlingProxy?
    private var port: Int?

    init(serial: String) {
        self.serial = serial
        if let data = UserDefaults.standard.data(forKey: Self.rulesKey), let saved = try? JSONDecoder().decode([FaultRule].self, from: data) { rules = saved }
    }

    private func saveRules() {
        if let data = try? JSONEncoder().encode(rules) { UserDefaults.standard.set(data, forKey: Self.rulesKey) }
    }

    func clearEvents() { events = [] }

    private func record(_ event: NetworkEvent) {
        TimelineHub.shared.network(event, serial: serial)
        events.append(event)
        if events.count > 300 { events.removeFirst(events.count - 300) }
    }

    /// Plays a timed scenario, starting the simulation first when it is off.
    func play(_ scenario: NetworkScenario) {
        scenarioTask?.cancel()
        scenarioName = scenario.name
        scenarioTask = Task { [weak self] in
            guard let self else { return }
            if !active { start(); while busy { try? await Task.sleep(for: .milliseconds(100)) } }
            guard active else { scenarioName = nil; return }
            let began = Date()
            var last = -1
            while !Task.isCancelled {
                let elapsed = Date().timeIntervalSince(began)
                guard let (index, step) = scenario.step(at: elapsed) else { break }
                if index != last {
                    last = index
                    profile = step.profile
                    profileChanged()
                }
                let left = Int(max(0, Double(scenario.totalSeconds) - elapsed))
                scenarioStatus = "Step \(index + 1)/\(scenario.steps.count): \(step.profile.name)" + (scenario.loops ? " (loops)" : " — \(left) s left")
                try? await Task.sleep(for: .milliseconds(300))
            }
            if !Task.isCancelled {
                profile = NetworkProfile(name: "Normal"); profileChanged()
                scenarioStatus = "Scenario finished — back to normal speed"
            }
            scenarioName = nil
        }
    }

    func stopScenario() { scenarioTask?.cancel(); scenarioTask = nil; scenarioName = nil; scenarioStatus = "" }

    private var service: NetworkConditionService { NetworkConditionService(adb: ADBClient(adbURL: AppADB.url), serial: serial) }

    func start() {
        guard !busy else { return }
        busy = true
        let profile = profile
        Task {
            do {
                let proxy = ThrottlingProxy(profile: profile)
                proxy.setRules(rules)
                proxy.onEvent = { [weak self] event in Task { @MainActor in self?.record(event) } }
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
        stopScenario()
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
                GroupBox("Scenarios") {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(NetworkScenario.presets) { scenario in
                            HStack {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(scenario.name)
                                    Text(scenario.steps.map { "\($0.profile.name) \($0.seconds)s" }.joined(separator: " → ") + (scenario.loops ? " ↻" : ""))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if model.scenarioName == scenario.name { Button("Stop") { model.stopScenario() }.tint(.red) }
                                else { Button("Play") { model.play(scenario) }.disabled(model.scenarioName != nil || model.busy) }
                            }
                        }
                        if !model.scenarioStatus.isEmpty { Text(model.scenarioStatus).font(.caption).foregroundStyle(Theme.accent) }
                    }.controlSize(.small)
                }
                FaultRulesBox(model: model)
                HStack {
                    Button(model.active ? "Stop simulation" : "Start simulation") { model.active ? model.stop() : model.start() }
                        .buttonStyle(.borderedProminent)
                        .tint(model.active ? .red : Theme.accent)
                        .disabled(model.busy)
                    if model.busy { ProgressView().controlSize(.small) }
                }
                Text(model.status).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                RequestListBox(model: model)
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

private struct FaultRulesBox: View {
    @ObservedObject var model: NetworkConditionModel
    @State private var pattern = ""
    @State private var action = 0 // 0 block, 1 500, 2 503

    var body: some View {
        GroupBox("Host faults") {
            VStack(alignment: .leading, spacing: 6) {
                Text("Make one host misbehave while everything else works. HTTPS can only be refused (the content is encrypted); plain HTTP can also get a fixed error status.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    TextField("api.example.com or *.example.com", text: $pattern).textFieldStyle(.roundedBorder)
                    Picker("", selection: $action) { Text("Refuse").tag(0); Text("HTTP 500").tag(1); Text("HTTP 503").tag(2) }
                        .labelsHidden().frame(width: 100)
                    Button("Add") {
                        let p = pattern.trimmingCharacters(in: .whitespaces)
                        guard !p.isEmpty else { return }
                        model.rules.removeAll { $0.pattern == p }
                        model.rules.append(FaultRule(pattern: p, action: action == 0 ? .block : .status(action == 1 ? 500 : 503)))
                        pattern = ""
                    }
                }.controlSize(.small)
                ForEach(model.rules) { rule in
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Text(rule.pattern).font(.caption.monospaced())
                        Text(label(rule.action)).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button { model.rules.removeAll { $0.id == rule.id } } label: { Image(systemName: "trash") }.buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func label(_ action: FaultRule.Action) -> String {
        if case .status(let code) = action { return "HTTP \(code)" }
        return "refuse"
    }
}

private struct RequestListBox: View {
    @ObservedObject var model: NetworkConditionModel
    @AppStorage("privacyMode") private var privacy = false

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Requests").font(.headline)
                    Text("\(model.events.count)").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear") { model.clearEvents() }.controlSize(.small).disabled(model.events.isEmpty)
                }
                if model.events.isEmpty {
                    Text(model.active ? "Waiting for traffic…" : "Start the simulation to see the phone's HTTP(S) requests here.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(model.events.suffix(40).reversed()) { event in
                    HStack(spacing: 6) {
                        Image(systemName: icon(event.outcome)).foregroundStyle(color(event.outcome)).frame(width: 14)
                        Text(event.method).font(.caption2.monospaced()).foregroundStyle(.secondary).frame(width: 52, alignment: .leading)
                        Text(privacy ? "host-\(PrivacyMask.file(event.host).dropFirst(5).prefix(4))" : event.host + event.path)
                            .font(.caption).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 4)
                        Text(size(event.bytesDown)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                        Text(event.duration.map { String(format: "%.1fs", $0) } ?? "…").font(.caption2.monospacedDigit()).foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
                    }
                }
            }
        }
    }

    private func icon(_ o: NetworkEvent.Outcome) -> String {
        switch o { case .ok: return "checkmark.circle.fill"; case .blocked: return "nosign"; case .failed: return "xmark.circle.fill"; case .injected: return "exclamationmark.triangle.fill" }
    }
    private func color(_ o: NetworkEvent.Outcome) -> Color {
        switch o { case .ok: return .green; case .blocked, .failed: return .red; case .injected: return .orange }
    }
    private func size(_ bytes: Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) }
}
