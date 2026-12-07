import Foundation
import IOKit.hid
import os

final class Receiver {
    private var manager: IOHIDManager?
    private var filter = PressFilter()
    private var devices: Set<UInt64> = []
    var onPress: (() -> Void)?
    var onStatus: ((String, Bool) -> Void)?
    var onReport: ((UInt32, Int) -> Void)?
    private let log = Logger(subsystem: "com.absurdism.micbutton", category: "receiver")

    private func id(_ device: IOHIDDevice) -> UInt64 {
        UInt64(UInt(bitPattern: Unmanaged.passUnretained(device).toOpaque()))
    }
    func start(exclusive: Bool) {
        stop()
        let options = IOOptionBits(exclusive ? kIOHIDOptionsTypeSeizeDevice : kIOHIDOptionsTypeNone)
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        self.manager = manager
        let match: [String: Any] = [kIOHIDVendorIDKey: 0x2ca3, kIOHIDProductIDKey: 0x4011, kIOHIDTransportKey: "USB"]
        IOHIDManagerSetDeviceMatching(manager, match as CFDictionary)
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, result, _, device in
            guard let context = context else { return }
            let owner = Unmanaged<Receiver>.fromOpaque(context).takeUnretainedValue()
            guard result == kIOReturnSuccess else {
                owner.onStatus?(String(format: "Receiver unavailable (0x%08x)", result), false); return
            }
            owner.devices.insert(owner.id(device))
            owner.log.notice("USB receiver matched")
            owner.onStatus?("USB receiver connected", true)
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, device in
            guard let context = context else { return }
            let owner = Unmanaged<Receiver>.fromOpaque(context).takeUnretainedValue()
            let id = owner.id(device)
            owner.devices.remove(id)
            owner.filter.remove(id)
            owner.onStatus?(owner.devices.isEmpty ? "Connect your USB receiver" : "USB receiver connected", !owner.devices.isEmpty)
        }, context)
        IOHIDManagerRegisterInputReportCallback(manager, { context, result, _, _, reportID, _, length in
            guard let context = context, result == kIOReturnSuccess else { return }
            let owner = Unmanaged<Receiver>.fromOpaque(context).takeUnretainedValue()
            owner.onReport?(reportID, length)
            owner.log.notice("HID report id=\(reportID, privacy: .public) length=\(length, privacy: .public)")
        }, context)
        IOHIDManagerRegisterInputValueCallback(manager, { context, result, _, value in
            guard let context = context, result == kIOReturnSuccess, IOHIDValueGetLength(value) <= MemoryLayout<Int>.size else { return }
            let owner = Unmanaged<Receiver>.fromOpaque(context).takeUnretainedValue()
            let element = IOHIDValueGetElement(value)
            let device = IOHIDElementGetDevice(element)
            owner.log.notice("HID value report=\(IOHIDElementGetReportID(element), privacy: .public) page=\(IOHIDElementGetUsagePage(element), privacy: .public) usage=\(IOHIDElementGetUsage(element), privacy: .public) value=\(IOHIDValueGetIntegerValue(value), privacy: .public)")
            let accepted = owner.filter.consume(device: owner.id(device), report: IOHIDElementGetReportID(element),
                page: IOHIDElementGetUsagePage(element), usage: IOHIDElementGetUsage(element),
                value: IOHIDValueGetIntegerValue(value), now: ProcessInfo.processInfo.systemUptime)
            owner.log.notice("Filter device=\(owner.id(device), privacy: .public) decision=\(owner.filter.decision, privacy: .public)")
            if accepted {
                owner.onPress?()
            }
        }, context)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        let result = IOHIDManagerOpen(manager, options)
        if result != kIOReturnSuccess {
            stop()
            onStatus?(String(format: "Cannot open receiver (0x%08x). Check permissions or try without volume suppression.", result), false)
        } else if devices.isEmpty {
            onStatus?("Connect your USB receiver", false)
        }
    }
    func stop() {
        if let manager = manager {
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        manager = nil
        devices.removeAll()
        filter = PressFilter()
    }
}
