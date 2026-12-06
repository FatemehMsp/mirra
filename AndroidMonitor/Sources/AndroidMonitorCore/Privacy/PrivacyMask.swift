import Foundation

/// Hides personal and company identifiers (file names, app names and packages, device
/// serials) so a window can be screenshotted, recorded or shared on a call. Masking is
/// deterministic: the same input always gives the same token, so lists stay consistent
/// and distinguishable without revealing anything.
public enum PrivacyMask {
    /// Vendor and platform namespaces that identify nobody; shown as they are.
    public static let publicPackagePrefixes = ["android", "com.android.", "com.google.", "com.samsung.android.", "com.sec.android.", "com.qualcomm.", "com.sec."]
    public static let publicFolders: Set<String> = [
        "Alarms", "Android", "Audiobooks", "DCIM", "Documents", "Download", "Movies", "Music",
        "Notifications", "sdcard", "storage", "emulated", "0", "Pictures", "Podcasts", "Recordings", "Ringtones", "Screenshots", "data", "obb",
    ]

    /// `report.pdf` → `file-3f9a.pdf`. Standard folders keep their names.
    public static func file(_ name: String, isDirectory: Bool = false) -> String {
        if isDirectory && publicFolders.contains(name) { return name }
        let ext = (name as NSString).pathExtension
        let stem = isDirectory ? "folder" : "file"
        let token = "\(stem)-\(hash(name))"
        return ext.isEmpty || isDirectory ? token : "\(token).\(ext)"
    }

    /// Keeps system packages readable; others become `app.xxxx`.
    public static func package(_ id: String) -> String {
        if isPublic(id) { return id }
        return "com.example.app\(hash(id))"
    }

    public static func appLabel(_ label: String, package id: String) -> String {
        isPublic(id) ? label : "App \(hash(id).uppercased())"
    }

    public static func serial(_ serial: String) -> String {
        guard serial.count > 4 else { return "••••" }
        return String(repeating: "•", count: serial.count - 2) + serial.suffix(2)
    }

    public static func isPublic(_ package: String) -> Bool {
        publicPackagePrefixes.contains { package == $0 || package.hasPrefix($0) }
    }

    /// FNV-1a, 4 hex digits — stable across launches (unlike `String.hashValue`).
    static func hash(_ text: String) -> String {
        var h: UInt32 = 2_166_136_261
        for byte in text.utf8 { h = (h ^ UInt32(byte)) &* 16_777_619 }
        return String(format: "%04x", h & 0xffff)
    }
}
