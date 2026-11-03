import AppKit
import ApplicationServices

final class KeyboardEmitter {
    private var generation = 0
    private var heldFlags: UInt64 = 0
    private var heldKey: UInt16?
    private(set) var busy = false

    func send(_ shortcut: Shortcut, completion: @escaping (String) -> Void) {
        guard AXIsProcessTrusted() else { completion("Allow Accessibility to send shortcuts."); return }
        guard !busy else { return }
        let physical = CGEventSource.flagsState(.hidSystemState).rawValue & UInt64(Shortcut.allowedFlags.rawValue)
        guard physical == 0 else { completion("Release held keyboard modifiers, then click again."); return }
        let plan = KeyPlan.events(for: shortcut)
        guard !plan.isEmpty, let source = CGEventSource(stateID: .privateState) else {
            completion("Choose a valid shortcut first."); return
        }
        let events = plan.compactMap { stroke -> CGEvent? in
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: stroke.code, keyDown: stroke.kind != .up) else { return nil }
            if stroke.kind == .flags { event.type = .flagsChanged }
            event.flags = CGEventFlags(rawValue: stroke.flags)
            event.setIntegerValueField(.keyboardEventAutorepeat, value: 0)
            event.setIntegerValueField(.eventSourceUserData, value: 0x4D494342)
            return event
        }
        guard events.count == plan.count else { completion("Could not create keyboard events."); return }
        busy = true
        generation += 1
        let token = generation
        for index in plan.indices {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(index * 25)) { [weak self] in
                guard let self = self, self.generation == token else { return }
                let stroke = plan[index]
                self.heldFlags = stroke.flags
                if stroke.kind == .down { self.heldKey = stroke.code }
                if stroke.kind == .up { self.heldKey = nil }
                events[index].post(tap: .cghidEventTap)
                if index == plan.count - 1 {
                    self.busy = false
                    completion("Sent \(shortcut.label) · \(DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium))")
                }
            }
        }
    }

    func cancel() {
        generation += 1
        if let key = heldKey, let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: false) {
            event.flags = CGEventFlags(rawValue: heldFlags)
            event.post(tap: .cghidEventTap)
        }
        for (flag, code) in KeyPlan.modifiers.reversed() where heldFlags & UInt64(flag.rawValue) != 0 {
            heldFlags &= ~UInt64(flag.rawValue)
            if let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false) {
                event.type = .flagsChanged
                event.flags = CGEventFlags(rawValue: heldFlags)
                event.post(tap: .cghidEventTap)
            }
        }
        heldKey = nil
        heldFlags = 0
        busy = false
    }
}
