// Earshot – menu bar app entry point.
// SPDX-License-Identifier: MIT
import AppKit
import Combine
import EarshotCore
import ServiceManagement
import SwiftUI

func L(_ key: String) -> String { NSLocalizedString(key, bundle: .main, comment: "") }
func L(_ key: String, _ args: CVarArg...) -> String { String(format: NSLocalizedString(key, bundle: .main, comment: ""), arguments: args) }

final class AppDelegate: NSObject, NSApplicationDelegate {
    let controller = HeadsetController()
    let hid = HIDMonitor()
    let insights = Insights()
    lazy var updater = Updater(controller: controller)
    private var muteHotkey: Hotkey?
    var statusItem: NSStatusItem!
    let popover = NSPopover()
    var settingsWindow: NSWindow?
    private var subs: Set<AnyCancellable> = []
    private var eventMonitor: Any?

    /// A new app version can carry a new driver: ask right away instead of hiding it in Settings.
    private func offerDriverUpdate() {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = L("driver.updatePrompt.title")
        a.informativeText = L("driver.updatePrompt.body")
        a.addButton(withTitle: L("driver.update"))
        a.addButton(withTitle: L("later"))
        guard a.runModal() == .alertFirstButtonReturn else { return }
        if let err = DriverInstaller.install(), err != "cancelled" {
            let e = NSAlert(); e.messageText = L("driver.update"); e.informativeText = err; e.runModal()
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.controller.restartBridges() }
        }
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        controller.start(headsetLink: !CommandLine.arguments.contains("--snapshot"))
        insights.start(controller)
        if !CommandLine.arguments.contains("--snapshot") { updater.start() }
        updateHotkey()
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.updateHotkey()
        }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePopover)
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        updateIcon()
        controller.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in
            DispatchQueue.main.async { self?.updateIcon() }
        }.store(in: &subs)

        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = NSHostingController(rootView: PopoverView(openSettings: { [weak self] tab in self?.openSettings(tab: tab) })
            .environmentObject(controller).environmentObject(hid).environmentObject(insights).environmentObject(controller.link))

        if !CommandLine.arguments.contains("--snapshot") && DriverInstaller.updateAvailable {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.offerDriverUpdate() }
        }

        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self?.controller.restartBridges() }
        }
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.snapshot(to: URL(fileURLWithPath: CommandLine.arguments[i + 1])) }
            return
        }
        if !controller.state.driverInstalled {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.togglePopover() }
        }
    }

    func applicationWillTerminate(_ note: Notification) { insights.stop(); controller.shutdown() }

    /// ⌥⌘M toggles the mic mute everywhere (can be switched off in Settings → General).
    private func updateHotkey() {
        let want = UserDefaults.standard.object(forKey: "muteHotkey") as? Bool ?? true
        if want, muteHotkey == nil {
            muteHotkey = Hotkey { [weak self] in
                guard let c = self?.controller else { return }
                c.setMicMuted(!c.micMuted)
                if UserDefaults.standard.object(forKey: "muteSound") as? Bool ?? true {
                    NSSound(named: c.micMuted ? "Pop" : "Tink")?.play()
                }
            }
        } else if !want { muteHotkey = nil }
    }

    private func updateIcon() {
        let s = controller.state
        let symbol: String
        if !s.driverInstalled { symbol = "exclamationmark.triangle" }
        else if !s.connected { symbol = "headphones" }
        else if controller.micMuted { symbol = "mic.slash" }
        else { symbol = "headphones" }
        let img = NSImage(systemSymbolName: symbol, accessibilityDescription: "Earshot")
        img?.isTemplate = true
        statusItem.button?.image = img
        statusItem.button?.contentTintColor = (s.connected && controller.micMuted) ? .systemRed : nil
        statusItem.button?.appearsDisabled = !s.connected
        statusItem.button?.toolTip = s.connected ? L("status.connected") : L("status.disconnected")
    }

    @objc func togglePopover() {
        guard let button = statusItem.button else { return }
        if let e = NSApp.currentEvent, e.type == .rightMouseUp || e.modifierFlags.contains(.control) {
            popover.performClose(nil)
            statusItem.menu = buildMenu()
            button.performClick(nil)      // shows the menu
            statusItem.menu = nil
            return
        }
        if popover.isShown { popover.performClose(nil); return }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        NSApp.activate(ignoringOtherApps: true)
    }

    func openSettings(tab: SettingsTab) {
        popover.performClose(nil)
        if settingsWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 600),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            w.title = "Earshot"
            w.isReleasedWhenClosed = false
            w.center()
            w.setFrameAutosaveName("EarshotSettings")
            settingsWindow = w
        }
        let nav = SettingsNavigation.shared
        nav.tab = tab
        settingsWindow?.contentViewController = NSHostingController(rootView: SettingsView()
            .environmentObject(controller).environmentObject(hid).environmentObject(nav).environmentObject(insights).environmentObject(controller.link).environmentObject(updater))
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

extension AppDelegate {
    /// Renders the popover and every settings tab to PNGs (for docs and UI checks), then quits.
    func snapshot(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        func render<V: View>(_ view: V, _ size: NSSize, _ name: String) {
            let host = NSHostingView(rootView: view.environmentObject(controller).environmentObject(hid).environmentObject(SettingsNavigation.shared).environmentObject(insights).environmentObject(controller.link).environmentObject(updater))
            var size = size
            let fit = host.fittingSize
            if fit.height > 10 && fit.height < size.height && size.width < 500 { size = NSSize(width: max(fit.width, 340), height: fit.height) }
            let w = NSWindow(contentRect: NSRect(origin: NSPoint(x: -20000, y: -20000), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
            w.contentView = host
            w.orderFrontRegardless()
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            let b = host.bounds, scale: CGFloat = 2
            if let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(b.width * scale), pixelsHigh: Int(b.height * scale),
                                          bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                          colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) {
                rep.size = b.size
                host.cacheDisplay(in: b, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent(name + ".png"))
            }
            w.orderOut(nil)
        }
        insights.stop()
        if CommandLine.arguments.contains("--light") { NSApp.appearance = NSAppearance(named: .aqua) }
        if CommandLine.arguments.contains("--dark") { NSApp.appearance = NSAppearance(named: .darkAqua) }
        controller.link.loadDemo()
        let saved = UserDefaults.standard.string(forKey: "popoverPage")
        render(PopoverView(openSettings: { _ in }).background(Color(nsColor: .windowBackgroundColor)), NSSize(width: 368, height: 330), "popover-setup")
        UserDefaults.standard.set("controls", forKey: "popoverPage")
        render(PopoverView(openSettings: { _ in }, preview: true).background(Color(nsColor: .windowBackgroundColor)), NSSize(width: 368, height: 560), "popover")
        insights.loadDemo()
        UserDefaults.standard.set("insights", forKey: "popoverPage")
        render(PopoverView(openSettings: { _ in }, preview: true).background(Color(nsColor: .windowBackgroundColor)), NSSize(width: 368, height: 560), "popover-insights")
        UserDefaults.standard.set(saved, forKey: "popoverPage")
        for tab in SettingsTab.allCases {
            SettingsNavigation.shared.tab = tab
            render(SettingsView().background(Color(nsColor: .windowBackgroundColor)), NSSize(width: 760, height: tab == .mic ? 1500 : 760), "settings-" + tab.rawValue)
        }
        NSApp.terminate(nil)
    }
}

// MARK: - Right-click menu

extension AppDelegate {
    func buildMenu() -> NSMenu {
        let c = controller
        let m = NSMenu()
        func item(_ title: String, _ on: Bool? = nil, key: String = "", _ act: @escaping () -> Void) -> NSMenuItem {
            let i = ClosureMenuItem(title: title, keyEquivalent: key, action: act)
            if let on { i.state = on ? .on : .off }
            return i
        }
        var headerTitle = c.state.connected ? L("status.connected") : L("status.disconnected")
        if let b = c.link.headset.battery { headerTitle = (c.link.headset.name ?? headerTitle) + " · " + L("headset.battery") + " \(b) %" }
        let header = NSMenuItem(title: headerTitle, action: nil, keyEquivalent: "")
        header.isEnabled = false
        m.addItem(header)
        m.addItem(.separator())
        if c.state.driverInstalled {
            let mute = item(L("menu.muteMic"), c.micMuted) { c.setMicMuted(!c.micMuted) }
            mute.keyEquivalentModifierMask = [.option, .command]; mute.keyEquivalent = "m"
            m.addItem(mute)
            m.addItem(item(L("menu.muteHeadphones"), c.headphoneMuted) { c.setHeadphoneMuted(!c.headphoneMuted) })
            m.addItem(item(L("mic.noiseSuppression"), c.mic.nsOn) { c.mic.nsOn.toggle() })
            m.addItem(item(L("sidetone.enable"), c.sidetone.enabled) { c.sidetone.enabled.toggle() })
            m.addItem(.separator())
            let micMenu = NSMenu()
            for p in MicPresets.all { micMenu.addItem(item(L(p.nameKey), MicPresets.id(for: c.mic) == p.id) { c.mic = p.settings }) }
            let micItem = NSMenuItem(title: L("menu.micPreset"), action: nil, keyEquivalent: ""); micItem.submenu = micMenu
            m.addItem(micItem)
            let eqMenu = NSMenu()
            eqMenu.addItem(item(L("eq.enable"), c.headphones.eqOn) { c.headphones.eqOn.toggle() })
            eqMenu.addItem(.separator())
            for p in EQPresets.all { eqMenu.addItem(item(L(p.nameKey), c.headphones.eqOn && EQPresets.id(for: c.headphones.eqGainsDB) == p.id) {
                c.headphones.eqGainsDB = p.gains; c.headphones.eqOn = true }) }
            let eqItem = NSMenuItem(title: L("menu.eqPreset"), action: nil, keyEquivalent: ""); eqItem.submenu = eqMenu
            m.addItem(eqItem)
            if c.link.phase == .ready {
                let hwMenu = NSMenu()
                for i in 0..<6 { hwMenu.addItem(item(HeadsetText.presetName(c.link, i), c.link.headset.eqPreset == i) { c.link.selectEQ(i) }) }
                let hwItem = NSMenuItem(title: L("headset.eq"), action: nil, keyEquivalent: ""); hwItem.submenu = hwMenu
                m.addItem(hwItem)
            }
            if c.state.connected && (!c.isDefaultOutput || !c.isDefaultInput) {
                m.addItem(item(L("useAsDefault")) { c.useVirtualAsDefault() })
            }
            m.addItem(.separator())
            m.addItem(item(L("menu.testRecording")) { [weak self] in self?.openSettings(tab: .mic) })
        } else {
            m.addItem(item(L("driver.install")) { [weak self] in self?.togglePopover() })
        }
        m.addItem(item(L("settings.title"), key: ",") { [weak self] in self?.openSettings(tab: .general) })
        m.addItem(item(L("update.checkNow") + "…") { [weak self] in self?.updater.check(userInitiated: true) })
        m.addItem(.separator())
        m.addItem(item(L("quit"), key: "q") { NSApp.terminate(nil) })
        return m
    }
}

final class ClosureMenuItem: NSMenuItem {
    private let closure: () -> Void
    init(title: String, keyEquivalent: String, action: @escaping () -> Void) {
        closure = action
        super.init(title: title, action: #selector(run), keyEquivalent: keyEquivalent)
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func run() { closure() }
}

enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }
    static func set(_ on: Bool) throws {
        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
