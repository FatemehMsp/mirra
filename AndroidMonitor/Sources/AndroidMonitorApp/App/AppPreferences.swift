import AppKit
import SwiftUI

/// User preferences shared by the Settings window and the features that read them.
enum AppPreferences {
    static let saveFolderKey = "saveFolder"
    static let idleSecondsKey = "mirrorIdleSeconds"
    static let defaultIdleSeconds = 5

    /// Folder offered first in every save dialog; nil keeps the system default.
    static var saveFolder: URL? {
        guard let path = UserDefaults.standard.string(forKey: saveFolderKey), !path.isEmpty,
              FileManager.default.fileExists(atPath: path) else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    /// Seconds an inactive app waits before the mirror stream pauses.
    static var idleSeconds: Int {
        let value = UserDefaults.standard.object(forKey: idleSecondsKey) as? Int
        return min(max(value ?? defaultIdleSeconds, 1), 120)
    }

    /// A save panel that starts in the user's chosen capture folder.
    @MainActor static func savePanel() -> NSSavePanel {
        let panel = NSSavePanel()
        panel.directoryURL = saveFolder
        return panel
    }
}

struct SettingsView: View {
    @AppStorage("privacyMode") private var privacy = false
    @AppStorage(AppPreferences.saveFolderKey) private var saveFolder = ""
    @AppStorage(AppPreferences.idleSecondsKey) private var idleSeconds = AppPreferences.defaultIdleSeconds

    var body: some View {
        Form {
            Section("Privacy") {
                Toggle("Privacy mode", isOn: $privacy)
                Text("Hides file names, app names, packages and the device serial so windows are safe to screenshot or share.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Captures") {
                HStack {
                    Text(saveFolder.isEmpty ? "Ask every time (system default)" : saveFolder)
                        .lineLimit(1).truncationMode(.head).foregroundStyle(saveFolder.isEmpty ? .secondary : .primary)
                    Spacer()
                    Button("Choose…") { choose() }
                    Button("Reset") { saveFolder = "" }.disabled(saveFolder.isEmpty)
                }
                Text("Screenshots, recordings, bug reports and exports open their save dialog in this folder.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Mirror") {
                Stepper("Pause the mirror after \(idleSeconds) s in the background", value: $idleSeconds, in: 1...120)
                Text("Applies when you switch to another app. Quick ⌘Tab round trips stay connected.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .padding(.vertical, 8)
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url { saveFolder = url.path }
    }
}
