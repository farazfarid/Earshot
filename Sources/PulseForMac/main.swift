// Pulse for Mac – menu bar app entry point.
// SPDX-License-Identifier: MIT
import AppKit
import Combine
import PulseCore
import ServiceManagement
import SwiftUI

func L(_ key: String) -> String { NSLocalizedString(key, bundle: .main, comment: "") }
func L(_ key: String, _ args: CVarArg...) -> String { String(format: NSLocalizedString(key, bundle: .main, comment: ""), arguments: args) }

final class AppDelegate: NSObject, NSApplicationDelegate {
    let controller = HeadsetController()
    let hid = HIDMonitor()
    var statusItem: NSStatusItem!
    let popover = NSPopover()
    var settingsWindow: NSWindow?
    private var subs: Set<AnyCancellable> = []
    private var eventMonitor: Any?

    func applicationDidFinishLaunching(_ note: Notification) {
        controller.start()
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
            .environmentObject(controller).environmentObject(hid))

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

    func applicationWillTerminate(_ note: Notification) { controller.shutdown() }

    private func updateIcon() {
        let s = controller.state
        let symbol: String
        if !s.driverInstalled { symbol = "exclamationmark.triangle" }
        else if !s.connected { symbol = "headphones" }
        else if controller.micMuted { symbol = "mic.slash" }
        else { symbol = "headphones" }
        let img = NSImage(systemSymbolName: symbol, accessibilityDescription: "Pulse for Mac")
        img?.isTemplate = true
        statusItem.button?.image = img
        statusItem.button?.appearsDisabled = !s.connected
        statusItem.button?.toolTip = s.connected ? L("status.connected") : L("status.disconnected")
    }

    @objc func togglePopover() {
        guard let button = statusItem.button else { return }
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
            w.title = "Pulse for Mac"
            w.isReleasedWhenClosed = false
            w.center()
            w.setFrameAutosaveName("PulseSettings")
            settingsWindow = w
        }
        let nav = SettingsNavigation.shared
        nav.tab = tab
        settingsWindow?.contentViewController = NSHostingController(rootView: SettingsView()
            .environmentObject(controller).environmentObject(hid).environmentObject(nav))
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

extension AppDelegate {
    /// Renders the popover and every settings tab to PNGs (for docs and UI checks), then quits.
    func snapshot(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        func render<V: View>(_ view: V, _ size: NSSize, _ name: String) {
            let host = NSHostingView(rootView: view.environmentObject(controller).environmentObject(hid).environmentObject(SettingsNavigation.shared))
            let w = NSWindow(contentRect: NSRect(origin: NSPoint(x: -20000, y: -20000), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
            w.contentView = host
            w.orderFrontRegardless()
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent(name + ".png"))
            }
            w.orderOut(nil)
        }
        render(PopoverView(openSettings: { _ in }).background(Color(nsColor: .windowBackgroundColor)), NSSize(width: 340, height: 640), "popover")
        for tab in SettingsTab.allCases {
            SettingsNavigation.shared.tab = tab
            render(SettingsView().background(Color(nsColor: .windowBackgroundColor)), NSSize(width: 760, height: tab == .mic ? 1500 : 760), "settings-" + tab.rawValue)
        }
        NSApp.terminate(nil)
    }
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
