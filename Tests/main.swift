import AppKit

var checks = 0
func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    checks += 1
    if !condition() { fputs("FAIL: \(message)\n", stderr); exit(1) }
}

// Sanitized replay of the four captured USB press/release pairs. Times are relative.
let captured: [(Double, String)] = [(0,"060100"), (0.001,"060000"), (0.538,"060100"),
    (0.539,"060000"), (1.138,"060100"), (1.139,"060000"), (1.737,"060100"), (1.739,"060000")]
var replay = PressFilter()
var triggers = 0
for (time, hex) in captured {
    if replay.consume(device: 1, report: 6, page: 12, usage: 233, value: hex == "060100" ? 1 : 0, now: time) { triggers += 1 }
}
check(triggers == 4, "real USB trace produces exactly four triggers")
var filter = PressFilter()
func input(_ value: Int, _ time: Double, device: UInt64 = 1, usage: UInt32 = 233) -> Bool {
    filter.consume(device: device, report: 6, page: 12, usage: usage, value: value, now: time)
}
check(input(1, 0), "first press")
check(!input(1, 0.3), "repeated held report is ignored")
check(!input(0, 0.31), "release never triggers")
check(input(1, 0.5), "next deliberate press")
check(!input(0, 0.51), "second release")
check(!input(1, 0.52), "bounce is ignored")
check(!input(0, 0.53), "bounce release resets hold")
check(input(1, 0.8), "later press after bounce works")
check(!input(1, 2, usage: 234), "volume down is ignored")
check(input(1, 2, device: 2), "receivers have independent state")
filter.remove(1)
check(input(1, 2.1), "reconnected receiver has no stale held state")
check(!filter.consume(device: 3, report: 7, page: 12, usage: 233, value: 1, now: 3), "other reports are ignored")
check(!filter.consume(device: 3, report: 6, page: 11, usage: 233, value: 1, now: 3), "other usage pages are ignored")
check(!filter.consume(device: 3, report: 6, page: 12, usage: 233, value: 2, now: 3), "nonbinary values are ignored")

let fn = KeyPlan.events(for: .fn)
check(fn.count == 2 && fn[0].kind == .flags && fn[1].kind == .flags, "Fn is a modifier press/release")
check(fn[0].code == 63 && fn[0].flags == UInt64(NSEvent.ModifierFlags.function.rawValue) && fn[1].flags == 0, "Fn balances its state")
let combination = Shortcut(keyCode: 49, modifiers: UInt64(NSEvent.ModifierFlags([.control, .option]).rawValue), keyLabel: "Space")
let plan = KeyPlan.events(for: combination)
check(plan.count == 6, "two modifiers plus a key yield six events")
check(plan.map { $0.code } == [59, 58, 49, 49, 58, 59], "modifiers release in reverse order")
check(plan[2].kind == .down && plan[3].kind == .up && plan.last?.flags == 0, "key and modifiers all release")
let encoded = try JSONEncoder().encode(combination)
let decoded = try JSONDecoder().decode(Shortcut.self, from: encoded)
check(decoded == combination, "shortcut persists without losing keys")
check(!Shortcut(keyCode: nil, modifiers: 0, keyLabel: "").isValid, "empty shortcuts rejected")
check(!Shortcut(keyCode: 63, modifiers: 0, keyLabel: "fn").isValid, "Fn cannot be emitted as an ordinary key")
check(!Shortcut(keyCode: 0, modifiers: UInt64.max, keyLabel: "A").isValid, "unsupported saved modifier flags rejected")
check(!Shortcut(keyCode: 500, modifiers: 0, keyLabel: "Invalid").isValid, "invalid saved keycodes rejected")
print("Passed \(checks) checks: recorded USB trace, repeat/reconnect handling, shortcut persistence, and balanced keyboard events.")
