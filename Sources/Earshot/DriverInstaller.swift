// Installs / removes the HAL driver from inside the app. macOS shows its own admin password dialog;
// the app never sees the password.
// SPDX-License-Identifier: MIT
import AppKit

enum DriverInstaller {
    static let bundleName = "Earshot.driver"
    static let halPath = "/Library/Audio/Plug-Ins/HAL/" + bundleName

    static var bundled: URL? { Bundle.main.resourceURL?.appendingPathComponent(bundleName) }

    static func version(at url: URL) -> String? {
        (NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist"))?["CFBundleVersion"] as? String)
    }
    static var installedVersion: String? { version(at: URL(fileURLWithPath: halPath)) }
    static var bundledVersion: String? { bundled.flatMap(version(at:)) }
    static var updateAvailable: Bool {
        guard let i = installedVersion, let b = bundledVersion else { return false }
        return i != b
    }

    private static func q(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// Runs `script` as root through the standard macOS authorization dialog. Returns an error text or nil.
    private static func runAsAdmin(_ script: String, prompt: String) -> String? {
        let escaped = script.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let source = "do shell script \"\(escaped)\" with prompt \"\(prompt)\" with administrator privileges"
        var err: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&err)
        if let err, (err[NSAppleScript.errorNumber] as? Int) != -128 { return err[NSAppleScript.errorMessage] as? String ?? "\(err)" }
        return err == nil ? nil : "cancelled"
    }

    /// Copies the bundled driver into the HAL folder and restarts coreaudiod (sound stops ~2 s).
    static func install() -> String? {
        guard let src = bundled, FileManager.default.fileExists(atPath: src.path) else { return "driver missing from the app bundle" }
        let cmd = [
            "mkdir -p /Library/Audio/Plug-Ins/HAL",
            "rm -rf \(q(halPath))",
            "cp -R \(q(src.path)) \(q(halPath))",
            "chown -R root:wheel \(q(halPath))",
            "killall coreaudiod || launchctl kickstart -k system/com.apple.audio.coreaudiod",
        ].joined(separator: " && ")
        return runAsAdmin(cmd, prompt: L("driver.install.prompt"))
    }

    static func uninstall() -> String? {
        runAsAdmin("rm -rf \(q(halPath)) && (killall coreaudiod || launchctl kickstart -k system/com.apple.audio.coreaudiod)",
                   prompt: L("driver.uninstall.prompt"))
    }
}
