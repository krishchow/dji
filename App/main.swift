import AppKit
import ApplicationServices
import ServiceManagement
import os

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let log = Logger(subsystem: "com.absurdism.micbutton", category: "mapping")
    private let receiver = Receiver()
    private let emitter = KeyboardEmitter()
    private let defaults = UserDefaults.standard
    private var statusItem: NSStatusItem!
    private var window: NSWindow!
    private var timer: Timer?
    private var monitor: Any?
    private var recording = false
    private var capturedModifiers: NSEvent.ModifierFlags = []
    private var permissionState = ""
    private var receiverStatus = "Connect your USB receiver"
    private var connected = false
    private var shortcut = Shortcut.fn
    private var enabled = true
    private var suppressVolume = true
    private var pressCount = 0
    private let titleLabel = NSTextField(labelWithString: "MicButton")
    private let statusLabel = NSTextField(wrappingLabelWithString: "")
    private let shortcutLabel = NSTextField(labelWithString: "fn")
    private let activityLabel = NSTextField(wrappingLabelWithString: "Last click: none received yet")
    private let reportLabel = NSTextField(wrappingLabelWithString: "Waiting for receiver button events.")
    private let accessLabel = NSTextField(wrappingLabelWithString: "")
    private let recordButton = NSButton(title: "Record shortcut…", target: nil, action: nil)
    private let enableButton = NSButton(checkboxWithTitle: "Enable mapping", target: nil, action: nil)
    private let suppressButton = NSButton(checkboxWithTitle: "Prevent the receiver’s volume-key action", target: nil, action: nil)
    private let loginButton = NSButton(checkboxWithTitle: "Launch at login", target: nil, action: nil)
    private let menuStatus = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let menuShortcut = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let menuActivity = NSMenuItem(title: "Last click: none received yet", action: nil, keyEquivalent: "")
    private let pauseItem = NSMenuItem(title: "Pause mapping", action: nil, keyEquivalent: "")
    private var restarting = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        startMapping()
    }

    private func startMapping(retries: Int = 50) {
        if let bundleID = Bundle.main.bundleIdentifier,
           let other = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
            // Let the previous instance finish launching us and release the USB receiver.
            if retries > 0, CommandLine.arguments.dropFirst().elementsEqual(["--restart-from", String(other.processIdentifier)]) {
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(100)) {
                    self.startMapping(retries: retries - 1)
                }
                return
            }
            other.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
            NSApp.terminate(nil)
            return
        }
        log.notice("Diagnostic build started path=\(Bundle.main.bundlePath, privacy: .public)")
        defaults.register(defaults: ["enabled": true, "suppressVolume": true])
        enabled = defaults.bool(forKey: "enabled")
        suppressVolume = defaults.bool(forKey: "suppressVolume")
        if let data = defaults.data(forKey: "shortcut"),
           let saved = try? JSONDecoder().decode(Shortcut.self, from: data), saved.isValid { shortcut = saved }
        buildMenu()
        buildWindow()
        receiver.onStatus = { [weak self] text, connected in
            self?.receiverStatus = text
            self?.connected = connected
            self?.refreshUI()
        }
        receiver.onPress = { [weak self] in
            guard let self = self else { return }
            self.log.notice("Accepted press enabled=\(self.enabled, privacy: .public) recording=\(self.recording, privacy: .public)")
            guard self.enabled, !self.recording else { return }
            self.pressCount += 1
            self.setActivity("Click \(self.pressCount) detected")
            self.emitter.send(self.shortcut) { [weak self] text in self?.setActivity(text) }
        }
        receiver.onReport = { [weak self] _, _ in
            self?.reportLabel.stringValue = "Receiver input received · \(DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium))"
        }
        refreshPermissions(force: true)
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.refreshPermissions() }
        let firstLaunch = !defaults.bool(forKey: "hasLaunched")
        defaults.set(true, forKey: "hasLaunched")
        let needsPermissions = !AXIsProcessTrusted() || IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) != kIOHIDAccessTypeGranted
        if firstLaunch || needsPermissions { showSettings() }
        if needsPermissions {
            // Ask once on launch after the settings window is visible. Explicit
            // request APIs trigger TCC; merely checking status never prompts.
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(500)) {
                if IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) != kIOHIDAccessTypeGranted {
                    _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
                }
                if !AXIsProcessTrusted() {
                    let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
                    _ = AXIsProcessTrustedWithOptions(options)
                }
                self.refreshPermissions(force: true)
            }
        }
    }

    private func buildMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "mic.badge.plus", accessibilityDescription: "MicButton") ?? NSImage(systemSymbolName: "mic", accessibilityDescription: "MicButton")
        statusItem.button?.image?.isTemplate = true
        let menu = NSMenu()
        menu.addItem(menuStatus)
        menu.addItem(menuShortcut)
        menu.addItem(menuActivity)
        menu.addItem(.separator())
        let settings = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        pauseItem.target = self
        pauseItem.action = #selector(toggleEnabled)
        menu.addItem(pauseItem)
        let retry = NSMenuItem(title: "Reconnect receiver", action: #selector(reconnect), keyEquivalent: "")
        retry.target = self
        menu.addItem(retry)
        menu.addItem(.separator())
        let restart = NSMenuItem(title: "Restart MicButton", action: #selector(restart), keyEquivalent: "")
        restart.target = self
        menu.addItem(restart)
        let quit = NSMenuItem(title: "Quit MicButton", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        statusItem.menu = menu
    }

    private func text(_ value: String, size: CGFloat = 12, secondary: Bool = true) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: value)
        label.font = .systemFont(ofSize: size)
        label.textColor = secondary ? .secondaryLabelColor : .labelColor
        return label
    }
    private func row(_ views: [NSView]) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.spacing = 10
        return stack
    }
    private func buildWindow() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 570), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "MicButton"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        titleLabel.font = .systemFont(ofSize: 28, weight: .bold)
        statusLabel.font = .systemFont(ofSize: 13, weight: .medium)
        shortcutLabel.font = .monospacedSystemFont(ofSize: 30, weight: .medium)
        shortcutLabel.alignment = .center
        shortcutLabel.setAccessibilityLabel("Configured shortcut")
        shortcutLabel.heightAnchor.constraint(equalToConstant: 62).isActive = true
        recordButton.target = self
        recordButton.action = #selector(toggleRecording)
        recordButton.bezelStyle = .rounded
        let fnButton = NSButton(title: "Use Fn", target: self, action: #selector(useFn))
        fnButton.bezelStyle = .rounded
        enableButton.target = self; enableButton.action = #selector(toggleEnabled)
        suppressButton.target = self; suppressButton.action = #selector(toggleSuppression)
        loginButton.target = self; loginButton.action = #selector(toggleLogin)
        let inputButton = NSButton(title: "Allow Input Monitoring…", target: self, action: #selector(requestInput))
        let accessibilityButton = NSButton(title: "Allow Accessibility…", target: self, action: #selector(requestAccessibility))
        inputButton.bezelStyle = .rounded; accessibilityButton.bezelStyle = .rounded
        accessLabel.font = .systemFont(ofSize: 12)
        activityLabel.font = .systemFont(ofSize: 12)
        activityLabel.textColor = .secondaryLabelColor
        reportLabel.font = .systemFont(ofSize: 11)
        reportLabel.textColor = .tertiaryLabelColor
        let stack = NSStackView(views: [titleLabel, text("Turn your mic’s link button into a keyboard shortcut.", size: 13), statusLabel,
            text("The transmitter must be linked to the receiver: look for a solid green connection light."), activityLabel, reportLabel,
            text("LINK BUTTON SENDS", size: 11), shortcutLabel, row([recordButton, fnButton]),
            text("Record a key or combination. For modifier-only shortcuts, press and release the modifiers. Escape cancels."),
            enableButton, suppressButton, text("Prevents each click from also raising the system volume."), loginButton,
            text("PERMISSIONS", size: 11), accessLabel, row([inputButton, accessibilityButton])])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        window.contentView?.addSubview(stack)
        if let content = window.contentView {
            NSLayoutConstraint.activate([
                stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
                stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
                stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 22),
                stack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -22),
                shortcutLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
                statusLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
                activityLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
                reportLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
                accessLabel.widthAnchor.constraint(equalTo: stack.widthAnchor)
            ])
        }
        // Use the stack's natural height so longer labels remain visible.
        window.contentView?.layoutSubtreeIfNeeded()
        window.setContentSize(NSSize(width: 480, height: max(570, stack.fittingSize.height + 44)))
    }

    private func setActivity(_ text: String) {
        log.notice("Activity \(text, privacy: .public)")
        activityLabel.stringValue = text
        menuActivity.title = text
    }

    private func refreshUI() {
        guard statusItem != nil else { return }
        let message = !enabled ? "Mapping paused" : receiverStatus
        statusLabel.stringValue = message
        statusLabel.textColor = connected && enabled ? .systemGreen : .secondaryLabelColor
        menuStatus.title = message
        menuShortcut.title = "Link → \(shortcut.label)"
        menuShortcut.isEnabled = false
        statusItem.button?.toolTip = "MicButton · \(message) · \(shortcut.label)"
        pauseItem.title = enabled ? "Pause mapping" : "Resume mapping"
        enableButton.state = enabled ? .on : .off
        suppressButton.state = suppressVolume ? .on : .off
        loginButton.state = SMAppService.mainApp.status == .enabled ? .on : .off
        if !recording { shortcutLabel.stringValue = shortcut.label }
    }
    private func refreshPermissions(force: Bool = false) {
        let input = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
        let output = AXIsProcessTrusted()
        accessLabel.stringValue = "Input Monitoring: \(input ? "Allowed" : "Needed")   ·   Accessibility: \(output ? "Allowed" : "Needed")"
        let state = "\(input)-\(output)-\(enabled)-\(suppressVolume)"
        if force || state != permissionState {
            permissionState = state
            emitter.cancel()
            receiver.stop()
            connected = false
            if enabled && input && output { receiver.start(exclusive: suppressVolume) }
            else { receiverStatus = enabled ? "Allow permissions to start mapping" : "Mapping paused" }
        }
        refreshUI()
    }

    @objc private func showSettings() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    @objc private func reconnect() { refreshPermissions(force: true) }
    @objc private func restart() {
        guard !restarting else { return }
        restarting = true
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        config.activates = false
        config.arguments = ["--restart-from", String(ProcessInfo.processInfo.processIdentifier)]
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { app, error in
            DispatchQueue.main.async {
                guard let app, app.processIdentifier != ProcessInfo.processInfo.processIdentifier, !app.isTerminated else {
                    self.restarting = false
                    let alert = NSAlert()
                    alert.messageText = "Couldn’t restart MicButton"
                    alert.informativeText = error?.localizedDescription ?? "Check that MicButton.app is still installed and try again."
                    alert.runModal()
                    return
                }
                NSApp.terminate(nil)
            }
        }
    }
    @objc private func toggleEnabled() {
        enabled.toggle(); defaults.set(enabled, forKey: "enabled"); refreshPermissions(force: true)
    }
    @objc private func toggleSuppression() {
        suppressVolume = suppressButton.state == .on
        defaults.set(suppressVolume, forKey: "suppressVolume")
        refreshPermissions(force: true)
    }
    @objc private func toggleLogin() {
        do {
            if loginButton.state == .on { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            activityLabel.stringValue = SMAppService.mainApp.status == .requiresApproval ? "Approve MicButton in System Settings → General → Login Items." : "Login preference updated."
        } catch { activityLabel.stringValue = "Couldn’t change login setting: \(error.localizedDescription)" }
        refreshUI()
    }
    @objc private func requestInput() {
        _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") { NSWorkspace.shared.open(url) }
    }
    @objc private func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(url) }
    }
    @objc private func useFn() { finishRecording(.fn) }
    @objc private func toggleRecording() {
        if recording { finishRecording(nil); return }
        emitter.cancel()
        recording = true
        capturedModifiers = []
        recordButton.title = "Cancel recording"
        shortcutLabel.stringValue = "Press keys…"
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] event in
            guard let self = self else { return event }
            let flags = event.modifierFlags.intersection(Shortcut.allowedFlags)
            if event.type == .keyDown {
                if event.keyCode == 53 { self.finishRecording(nil); return nil }
                if !event.isARepeat && !Shortcut.modifierKeys.contains(event.keyCode) {
                    self.finishRecording(Shortcut(keyCode: event.keyCode, modifiers: UInt64(flags.rawValue), keyLabel: Shortcut.label(for: event)))
                }
            } else if event.type == .flagsChanged {
                self.capturedModifiers.formUnion(flags)
                if flags.isEmpty && !self.capturedModifiers.isEmpty {
                    self.finishRecording(Shortcut(keyCode: nil, modifiers: UInt64(self.capturedModifiers.rawValue), keyLabel: ""))
                }
            }
            return nil
        }
    }
    private func finishRecording(_ value: Shortcut?) {
        if let monitor = monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil; recording = false
        recordButton.title = "Record shortcut…"
        if let value = value, value.isValid {
            shortcut = value
            defaults.set(try? JSONEncoder().encode(value), forKey: "shortcut")
            activityLabel.stringValue = "Saved \(value.label). Each link-button click sends one tap."
        }
        refreshUI()
    }
    func windowDidResignKey(_ notification: Notification) { if recording { finishRecording(nil) } }
    func windowWillClose(_ notification: Notification) { if recording { finishRecording(nil) } }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { showSettings(); return true }
    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate(); finishRecording(nil); receiver.stop(); emitter.cancel()
    }
    @objc private func quit() { NSApp.terminate(nil) }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
