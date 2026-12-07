import AppKit

struct Shortcut: Codable, Equatable {
    var keyCode: UInt16?
    var modifiers: UInt64
    var keyLabel: String

    static let allowedFlags: NSEvent.ModifierFlags = [.control, .option, .shift, .command, .function]
    static let fn = Shortcut(keyCode: nil, modifiers: UInt64(NSEvent.ModifierFlags.function.rawValue), keyLabel: "")

    var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: UInt(modifiers)).intersection(Self.allowedFlags) }
    var isValid: Bool {
        (keyCode != nil || !flags.isEmpty) && (keyCode.map { $0 < 128 } ?? true) &&
        modifiers == UInt64(flags.rawValue) && !(keyCode.map { Self.modifierKeys.contains($0) } ?? false)
    }
    static let modifierKeys: Set<UInt16> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]
    var label: String {
        let parts: [(NSEvent.ModifierFlags, String)] = [(.function, "fn"), (.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        return (parts.filter { flags.contains($0.0) }.map { $0.1 } + (keyCode == nil ? [] : [keyLabel])).joined(separator: " ")
    }
    static func label(for event: NSEvent) -> String {
        let special: [UInt16: String] = [36: "Return", 48: "Tab", 49: "Space", 51: "Delete", 53: "Escape", 76: "Enter", 117: "⌦", 123: "←", 124: "→", 125: "↓", 126: "↑", 115: "Home", 119: "End", 116: "Page Up", 121: "Page Down"]
        let functions: [UInt16: String] = [122:"F1",120:"F2",99:"F3",118:"F4",96:"F5",97:"F6",98:"F7",100:"F8",101:"F9",109:"F10",103:"F11",111:"F12",105:"F13",107:"F14",113:"F15",106:"F16",64:"F17",79:"F18",80:"F19",90:"F20"]
        if let name = special[event.keyCode] ?? functions[event.keyCode] { return name }
        let text = event.charactersIgnoringModifiers ?? ""
        return text.isEmpty ? "Key \(event.keyCode)" : text.uppercased()
    }
}

struct KeyStroke: Equatable {
    enum Kind { case flags, down, up }
    var kind: Kind
    var code: UInt16
    var flags: UInt64
}

enum KeyPlan {
    static let modifiers: [(NSEvent.ModifierFlags, UInt16)] = [(.function,63), (.control,59), (.option,58), (.shift,56), (.command,55)]
    static func events(for shortcut: Shortcut) -> [KeyStroke] {
        guard shortcut.isValid else { return [] }
        var result: [KeyStroke] = []
        var held: NSEvent.ModifierFlags = []
        for (flag, code) in modifiers where shortcut.flags.contains(flag) {
            held.insert(flag)
            result.append(KeyStroke(kind: .flags, code: code, flags: UInt64(held.rawValue)))
        }
        if let code = shortcut.keyCode {
            result.append(KeyStroke(kind: .down, code: code, flags: UInt64(held.rawValue)))
            result.append(KeyStroke(kind: .up, code: code, flags: UInt64(held.rawValue)))
        }
        for (flag, code) in modifiers.reversed() where shortcut.flags.contains(flag) {
            held.remove(flag)
            result.append(KeyStroke(kind: .flags, code: code, flags: UInt64(held.rawValue)))
        }
        return result
    }
}

struct PressFilter {
    private(set) var decision = "unrelated"
    private var held: Set<UInt64> = []
    private var last: [UInt64: TimeInterval] = [:]
    mutating func remove(_ device: UInt64) { held.remove(device); last.removeValue(forKey: device) }
    mutating func consume(device: UInt64, report: UInt32, page: UInt32, usage: UInt32, value: Int, now: TimeInterval) -> Bool {
        decision = "unrelated"
        guard report == 6, page == 12, usage == 233 else { return false }
        if value == 0 { decision = "release"; held.remove(device); return false }
        decision = "nonbinary"
        guard value == 1 else { return false }
        decision = "already-held"
        guard held.insert(device).inserted else { return false }
        decision = "debounce"
        guard now - (last[device] ?? -.infinity) >= 0.15 else { return false }
        decision = "accepted"
        last[device] = now
        return true
    }
}
