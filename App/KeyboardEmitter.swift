import AppKit
import ApplicationServices
import os

final class KeyboardEmitter {
    private let log = Logger(subsystem: "com.absurdism.micbutton", category: "output")
    private var attempt = 0
    private var generation = 0
    private var heldFlags: UInt64 = 0
    private var heldKey: UInt16?
    private(set) var busy = false

    func send(_ shortcut: Shortcut, completion: @escaping (String) -> Void) {
        attempt += 1
        let attemptID = attempt
        let log = self.log
        let finish: (String) -> Void = { text in
            log.notice("Output attempt=\(attemptID, privacy: .public) result=\(text, privacy: .public)")
            completion(text)
        }
        log.notice("Output attempt=\(attemptID, privacy: .public) requested key=\(shortcut.keyCode.map { String($0) } ?? "modifier", privacy: .public) flags=\(shortcut.modifiers, privacy: .public)")
        guard AXIsProcessTrusted() else { finish("Allow Accessibility to send shortcuts."); return }
        guard !busy else { finish("Skipped: previous shortcut is still sending."); return }
        let physical = CGEventSource.flagsState(.hidSystemState).rawValue & UInt64(Shortcut.allowedFlags.rawValue)
        log.notice("Output attempt=\(attemptID, privacy: .public) physicalModifiers=\(physical, privacy: .public)")
        guard physical == 0 else { finish("Release held keyboard modifiers, then click again."); return }
        let plan = KeyPlan.events(for: shortcut)
        guard !plan.isEmpty, let source = CGEventSource(stateID: .privateState) else {
            finish("Choose a valid shortcut first."); return
        }
        let events = plan.compactMap { stroke -> CGEvent? in
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: stroke.code, keyDown: stroke.kind != .up) else { return nil }
            if stroke.kind == .flags { event.type = .flagsChanged }
            event.flags = CGEventFlags(rawValue: stroke.flags)
            event.setIntegerValueField(.keyboardEventAutorepeat, value: 0)
            event.setIntegerValueField(.eventSourceUserData, value: 0x4D494342)
            return event
        }
        guard events.count == plan.count else { finish("Could not create keyboard events."); return }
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
                log.notice("Output attempt=\(attemptID, privacy: .public) posted index=\(index, privacy: .public) kind=\(String(describing: stroke.kind), privacy: .public) code=\(stroke.code, privacy: .public) flags=\(stroke.flags, privacy: .public)")
                if index == plan.count - 1 {
                    self.busy = false
                    finish("Sent \(shortcut.label) · \(DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium))")
                }
            }
        }
    }

    func cancel() {
        log.notice("Output cancel busy=\(self.busy, privacy: .public) generation=\(self.generation, privacy: .public)")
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
