// Keeps Earshot current from GitHub releases.
// Check: once a day (and on demand). Install: download the DMG, check that the app inside is signed by
// Earshot's Developer ID team and notarized by Apple, swap the bundle in place and relaunch.
// Never installs while the microphone is in use; never installs over an app outside /Applications.
// SPDX-License-Identifier: MIT
import AppKit
import EarshotCore

final class Updater: ObservableObject {
    enum Status: Equatable {
        case idle, checking, upToDate
        case available(String)
        case downloading, installing
        case failed(String)
    }

    @Published private(set) var status: Status = .idle
    @Published private(set) var release: ReleaseInfo?

    private let controller: HeadsetController
    private let defaults = UserDefaults.standard
    private var timer: Timer?
    private var busy = false

    static var currentVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }
    var checkAutomatically: Bool { defaults.object(forKey: "updateCheck") as? Bool ?? true }
    var installAutomatically: Bool { defaults.object(forKey: "updateAutoInstall") as? Bool ?? true }

    init(controller: HeadsetController) { self.controller = controller }

    func start() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in self?.checkIfDue() }
        timer = Timer.scheduledTimer(withTimeInterval: 30 * 60, repeats: true) { [weak self] _ in self?.tick() }
    }

    private func tick() {
        // A found update waits until the mic is free, then installs.
        if case .available = status, installAutomatically, canInstallInPlace, let r = release, !micInUse { install(r) }
        checkIfDue()
    }

    private func checkIfDue() {
        guard checkAutomatically else { return }
        let last = defaults.object(forKey: "lastUpdateCheck") as? Date ?? .distantPast
        if Date().timeIntervalSince(last) > 23 * 3600 { check(userInitiated: false) }
    }

    // MARK: check

    func check(userInitiated: Bool) {
        guard !busy else { return }
        status = .checking
        UpdateCheck.fetchLatest(currentVersion: Self.currentVersion) { [weak self] result in
            guard let self else { return }
            self.defaults.set(Date(), forKey: "lastUpdateCheck")
            switch result {
            case .failure(let e):
                Log.info("update check failed: \(e.localizedDescription)")
                self.status = userInitiated ? .failed(L("update.error.network")) : .idle
            case .success(nil):
                self.release = nil
                self.status = .upToDate
                if userInitiated { self.alert(L("update.none.title"), L("update.none.body", Self.currentVersion)) }
            case .success(let r?):
                Log.info("update available: \(r.version)")
                self.release = r
                self.status = .available(r.version)
                if userInitiated { self.offer(r) }
                else if self.installAutomatically && self.canInstallInPlace {
                    if !self.micInUse { self.install(r) }   // otherwise tick() retries every 30 minutes
                } else if self.defaults.string(forKey: "skippedVersion") != r.version {
                    self.offer(r)
                }
            }
        }
    }

    private var micInUse: Bool {
        guard let m = controller.state.virtualMic else { return false }
        return AudioHW.isRunningSomewhere(m) || controller.recording != nil
    }

    /// In-place updates only for a normal install in /Applications or ~/Applications (not a dev build or a
    /// translocated app run from the DMG).
    var canInstallInPlace: Bool {
        let path = Bundle.main.bundleURL.resolvingSymlinksInPath().path
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        guard path.hasPrefix("/Applications/") || path.hasPrefix(home + "/Applications/"), !path.contains("AppTranslocation") else { return false }
        return FileManager.default.isWritableFile(atPath: (path as NSString).deletingLastPathComponent)
    }

    private func offer(_ r: ReleaseInfo) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = L("update.available.title", r.version)
        var body = L("update.available.body", Self.currentVersion)
        let notes = r.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !notes.isEmpty { body += "\n\n" + String(notes.prefix(600)) }
        a.informativeText = body
        a.addButton(withTitle: canInstallInPlace ? L("update.install") : L("update.download"))
        a.addButton(withTitle: L("later"))
        a.addButton(withTitle: L("update.skip"))
        switch a.runModal() {
        case .alertFirstButtonReturn:
            if canInstallInPlace { install(r) } else { NSWorkspace.shared.open(r.pageURL ?? r.dmgURL) }
        case .alertThirdButtonReturn:
            defaults.set(r.version, forKey: "skippedVersion")
        default: break
        }
    }

    // MARK: install

    func install(_ r: ReleaseInfo) {
        guard !busy else { return }
        busy = true
        status = .downloading
        Log.info("update: downloading \(r.version)")
        URLSession.shared.downloadTask(with: r.dmgURL) { [weak self] tmp, _, err in
            guard let self else { return }
            guard let tmp, err == nil else { return self.fail(L("update.error.network"), err?.localizedDescription ?? "download") }
            let work = FileManager.default.temporaryDirectory.appendingPathComponent("earshot-update-\(UUID().uuidString)")
            do {
                try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
                let dmg = work.appendingPathComponent("Earshot.dmg")
                try FileManager.default.moveItem(at: tmp, to: dmg)
                DispatchQueue.main.async { self.status = .installing }
                try self.installFrom(dmg: dmg, work: work, version: r.version)
                try? FileManager.default.removeItem(at: work)
                DispatchQueue.main.async { self.relaunch() }
            } catch {
                try? FileManager.default.removeItem(at: work)
                self.fail(L("update.error.install"), "\(error)")
            }
        }.resume()
    }

    private struct UpdateError: Error, CustomStringConvertible { let description: String }

    /// Runs on a background queue.
    private func installFrom(dmg: URL, work: URL, version: String) throws {
        let mount = work.appendingPathComponent("mnt")
        try run("/usr/bin/hdiutil", ["attach", dmg.path, "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path])
        defer { _ = try? run("/usr/bin/hdiutil", ["detach", mount.path, "-force"]) }
        let newApp = mount.appendingPathComponent("Earshot.app")
        guard FileManager.default.fileExists(atPath: newApp.path) else { throw UpdateError(description: "no Earshot.app in the DMG") }

        // 1. Same app, the version the release promised.
        let info = NSDictionary(contentsOf: newApp.appendingPathComponent("Contents/Info.plist"))
        guard info?["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier else { throw UpdateError(description: "bundle id mismatch") }
        guard info?["CFBundleShortVersionString"] as? String == version else { throw UpdateError(description: "version mismatch") }
        // 2. Intact signature from Earshot's team.
        try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", newApp.path])
        let details = try run("/usr/bin/codesign", ["-dv", "--verbose=2", newApp.path])
        guard details.contains("TeamIdentifier=\(UpdateCheck.teamID)") else { throw UpdateError(description: "wrong signing team") }
        // 3. Notarized: Gatekeeper accepts it.
        let gk = try run("/usr/sbin/spctl", ["--assess", "--type", "execute", "-vv", newApp.path])
        guard gk.contains("Notarized Developer ID") else { throw UpdateError(description: "not notarized") }

        // Stage next to the current app (same volume), then swap atomically.
        let current = Bundle.main.bundleURL.resolvingSymlinksInPath()
        let stageDir = current.deletingLastPathComponent().appendingPathComponent(".Earshot-update-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: stageDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: stageDir) }
        let staged = stageDir.appendingPathComponent("Earshot.app")
        try run("/usr/bin/ditto", [newApp.path, staged.path])
        _ = try FileManager.default.replaceItemAt(current, withItemAt: staged)
        Log.info("update: installed \(version)")
    }

    @discardableResult
    private func run(_ tool: String, _ args: [String]) throws -> String {
        let p = Process(); p.executableURL = URL(fileURLWithPath: tool); p.arguments = args
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = pipe
        try p.run(); p.waitUntilExit()
        let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        guard p.terminationStatus == 0 else { throw UpdateError(description: "\((tool as NSString).lastPathComponent) failed: \(out.prefix(300))") }
        return out
    }

    private func fail(_ message: String, _ detail: String) {
        Log.info("update failed: \(detail)")
        DispatchQueue.main.async {
            self.busy = false
            self.status = .failed(message)
        }
    }

    private func relaunch() {
        let path = Bundle.main.bundleURL.path
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1.5; /usr/bin/open \"$0\"", path]
        try? p.run()
        NSApp.terminate(nil)
    }

    private func alert(_ title: String, _ body: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert(); a.messageText = title; a.informativeText = body; a.runModal()
    }

    var statusText: String {
        switch status {
        case .idle: return L("update.status.idle", Self.currentVersion)
        case .checking: return L("update.status.checking")
        case .upToDate: return L("update.status.upToDate", Self.currentVersion)
        case .available(let v): return L("update.status.available", v)
        case .downloading: return L("update.status.downloading")
        case .installing: return L("update.status.installing")
        case .failed(let m): return m
        }
    }
}
