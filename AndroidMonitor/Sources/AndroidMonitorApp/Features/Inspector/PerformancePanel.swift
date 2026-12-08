import SwiftUI
import Charts

@MainActor
final class PerformanceModel: ObservableObject {
    @Published var package = ""
    @Published private(set) var samples: [PerformanceSample] = []
    @Published private(set) var running = false
    @Published private(set) var launch: LaunchResult?
    @Published private(set) var status = ""
    private var task: Task<Void, Never>?
    private var counter = 0
    private let serial: String

    init(serial: String) { self.serial = serial }
    private var service: PerformanceService { PerformanceService(adb: ADBClient(adbURL: AppADB.url), serial: serial) }

    func start() {
        guard !running else { return }
        let package = package.trimmingCharacters(in: .whitespaces)
        do { try DeviceStateService.validatePackage(package) } catch { status = "Enter a package name like com.example.app"; return }
        running = true; samples = []; status = "Sampling every 2 s…"
        let service = service
        task = Task {
            await service.resetFrames(package: package)
            while !Task.isCancelled {
                counter += 1
                if let sample = try? await service.sample(package: package, id: counter) {
                    samples.append(sample)
                    if samples.count > 120 { samples.removeFirst() }
                    if sample.pssMB == nil && sample.cpuPercent == nil { status = "No data — is the app running?" } else { status = "Sampling every 2 s…" }
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    func stop() { task?.cancel(); task = nil; running = false; status = "Stopped" }

    func measureLaunch() {
        let package = package.trimmingCharacters(in: .whitespaces)
        status = "Cold-starting \(package)…"
        let service = service
        Task {
            do { launch = try await service.coldStart(package: package); status = "Done" }
            catch { status = "Error: \(error.localizedDescription)" }
        }
    }
}

/// Live memory, CPU, jank and temperature for one app, plus a cold-start timer.
struct PerformancePanel: View {
    @StateObject private var model: PerformanceModel
    @AppStorage("privacyMode") private var privacy = false

    init(serial: String) { _model = StateObject(wrappedValue: PerformanceModel(serial: serial)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    if privacy { Text("Package hidden in privacy mode").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading) }
                    else { TextField("com.example.app", text: $model.package).textFieldStyle(.roundedBorder) }
                    Button(model.running ? "Stop" : "Start") { model.running ? model.stop() : model.start() }
                        .buttonStyle(.borderedProminent).tint(model.running ? .red : Theme.accent)
                }
                if let last = model.samples.last {
                    HStack(spacing: 10) {
                        stat("Memory", last.pssMB.map { String(format: "%.0f MB", $0) })
                        stat("CPU", last.cpuPercent.map { String(format: "%.0f %%", $0) })
                        stat("Janky", last.jankPercent.map { String(format: "%.0f %%", $0) })
                        stat("p90 frame", last.p90Ms.map { String(format: "%.0f ms", $0) })
                        stat("Battery", last.batteryTempC.map { String(format: "%.1f °C", $0) })
                    }
                }
                chart("Memory (MB)", \.pssMB, .blue)
                chart("CPU (%)", \.cpuPercent, .orange)
                chart("Janky frames (%)", \.jankPercent, .red)
                GroupBox("Startup time") {
                    HStack {
                        Button("Measure cold start") { model.measureLaunch() }.disabled(model.package.isEmpty)
                        if let l = model.launch { Text("\(l.totalMs) ms (\(l.kind.rawValue.lowercased()))").font(.headline.monospacedDigit()) }
                    }
                }
                if !model.status.isEmpty { Text(model.status).font(.caption).foregroundStyle(.secondary) }
            }
            .padding(12)
        }
    }

    private func stat(_ title: String, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value ?? "—").font(.callout.monospacedDigit().weight(.semibold))
        }
    }

    @ViewBuilder private func chart(_ title: String, _ value: KeyPath<PerformanceSample, Double?>, _ color: Color) -> some View {
        if model.samples.contains(where: { $0[keyPath: value] != nil }) {
            GroupBox(title) {
                Chart(model.samples) { s in
                    if let v = s[keyPath: value] { LineMark(x: .value("t", s.time), y: .value(title, v)).foregroundStyle(color) }
                }
                .frame(height: 70)
            }
        }
    }
}
