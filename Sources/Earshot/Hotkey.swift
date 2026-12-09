// Global keyboard shortcut (⌥⌘M = mic mute) through Carbon's RegisterEventHotKey.
// Works without Accessibility or Input Monitoring permission.
// SPDX-License-Identifier: MIT
import Carbon.HIToolbox

final class Hotkey {
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void
    private static var instances: [UInt32: Hotkey] = [:]
    private static var nextID: UInt32 = 1
    private let id: UInt32

    static let micMuteDisplay = "⌥⌘M"
    static let micMuteKeys = ["⌥", "⌘", "M"]

    init(keyCode: UInt32 = UInt32(kVK_ANSI_M), modifiers: UInt32 = UInt32(optionKey | cmdKey), action: @escaping () -> Void) {
        self.action = action
        id = Hotkey.nextID; Hotkey.nextID += 1
        Hotkey.instances[id] = self
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &hk)
            if let h = Hotkey.instances[hk.id] { DispatchQueue.main.async { h.action() } }
            return noErr
        }, 1, &spec, nil, &handler)
        RegisterEventHotKey(keyCode, modifiers, EventHotKeyID(signature: OSType(0x4541_5253), id: id), GetApplicationEventTarget(), 0, &ref)
    }

    deinit {
        if let ref { UnregisterEventHotKey(ref) }
        if let handler { RemoveEventHandler(handler) }
        Hotkey.instances[id] = nil
    }
}
