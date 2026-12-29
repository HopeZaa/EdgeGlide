import AppKit
import ApplicationServices
import OSLog
import ServiceManagement
import TrackpadBridge

@main
enum EdgeGlide {
    static func main() {
        let application = NSApplication.shared
        let delegate = MenuBarController()
        application.setActivationPolicy(.accessory)
        application.delegate = delegate
        withExtendedLifetime(delegate) {
            application.run()
        }
    }
}

@MainActor
private final class MenuBarController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let preferences = UserDefaults.standard
    private let logger = Logger(subsystem: "dev.edgeglide.mac", category: "EdgeGlide")
    private let brightness = ScreenBrightness()
    private let levelHUD = LevelHUD()
    private let cursor = CursorHold()
    private let scrollShield = ScrollShield()
    private let loginItem = SMAppService.mainApp
    private lazy var statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var listenerStart: TimeInterval?
    private var gesture = EdgeGesture()
    private var sleeping = false
    private var tracking = false
    private var menuOpen = false
    private var loginError: String?
    private var enabled: Bool { preferences.bool(forKey: "GesturesEnabled") }
    private var swapped: Bool { preferences.bool(forKey: "SwapEdges") }

    func applicationDidFinishLaunching(_ notification: Notification) {
        preferences.register(defaults: ["GesturesEnabled": true, "SwapEdges": false])
        if let button = statusItem.button {
            button.image = makeIcon()
            button.setAccessibilityLabel("EdgeGlide")
        }
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        statusItem.menu = menu

        let events = NSWorkspace.shared.notificationCenter
        events.addObserver(self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil)
        events.addObserver(self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)
        updateListening()
        if enabled && !scrollShield.isAvailable && !preferences.bool(forKey: "ScrollPermissionRequested") {
            preferences.set(true, forKey: "ScrollPermissionRequested")
            _ = requestAccessibility()
        }
        if !preferences.bool(forKey: "LoginItemConfigured") {
            preferences.set(true, forKey: "LoginItemConfigured")
            if loginItem.status == .notRegistered {
                toggleLogin()
            }
        }
        refresh(menu)
    }

    func applicationWillTerminate(_ notification: Notification) {
        cursor.release()
        scrollShield.stop()
        EGStopTrackpad()
    }

    func menuWillOpen(_ menu: NSMenu) {
        menuOpen = true
        resetGesture()
        if enabled, !tracking || !scrollShield.isAvailable {
            updateListening()
        }
        refresh(menu)
    }

    func menuDidClose(_ menu: NSMenu) {
        menuOpen = false
        resetGesture()
    }

    private func refresh(_ menu: NSMenu) {
        menu.removeAllItems()
        let header = NSMenuItem(title: "EdgeGlide", action: nil, keyEquivalent: "")
        header.attributedTitle = NSAttributedString(
            string: header.title, attributes: [.font: NSFont.menuFont(ofSize: 0).bold()]
        )
        menu.addItem(header)

        let status: String
        if enabled && !scrollShield.isAvailable {
            status = "Allow Accessibility to block scrolling during gestures"
        } else if enabled && !tracking {
            status = "Built-in trackpad not found"
        } else {
            status = "Swipe up or down with two fingers along a trackpad edge"
        }
        menu.addItem(NSMenuItem(title: status, action: nil, keyEquivalent: ""))
        for edge in [Edge.left, .right] {
            let side = edge == .left ? "Left Edge" : "Right Edge"
            let title = "\(side)   ·   \(control(for: edge).title)"
            menu.addItem(NSMenuItem(title: title, action: nil, keyEquivalent: ""))
        }

        menu.addItem(.separator())
        menu.addItem(item("Enable Gestures", action: #selector(toggleGestures), checked: enabled))
        if enabled && !scrollShield.isAvailable {
            menu.addItem(item("Open Accessibility Settings", action: #selector(openAccessibilitySettings)))
        } else if enabled && !tracking {
            menu.addItem(item("Reconnect Trackpad", action: #selector(retryTrackpad)))
        }
        menu.addItem(item("Swap Left and Right Edges", action: #selector(toggleEdges), checked: swapped))

        let loginStatus = loginItem.status
        menu.addItem(item("Open at Login", action: #selector(toggleLogin),
                          checked: loginStatus == .enabled))
        if loginStatus == .requiresApproval {
            menu.addItem(item("Allow in System Settings", action: #selector(openLoginSettings)))
        }
        if let loginError {
            menu.addItem(NSMenuItem(title: loginError, action: nil, keyEquivalent: ""))
        }

        menu.addItem(.separator())
        menu.addItem(item("Quit EdgeGlide", action: #selector(quit), key: "q"))
    }

    private func item(_ title: String, action: Selector, key: String = "", checked: Bool = false) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        item.state = checked ? .on : .off
        return item
    }

    @objc private func toggleGestures() {
        preferences.set(!enabled, forKey: "GesturesEnabled")
        updateListening()
    }

    @objc private func retryTrackpad() {
        updateListening()
    }

    private func requestAccessibility() -> Bool {
        let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        return AXIsProcessTrustedWithOptions(prompt as CFDictionary)
    }

    @objc private func openAccessibilitySettings() {
        if requestAccessibility() {
            updateListening()
            if scrollShield.isAvailable { return }
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func toggleEdges() {
        preferences.set(!swapped, forKey: "SwapEdges")
        resetGesture()
        levelHUD.hide()
    }

    @objc private func toggleLogin() {
        loginError = nil
        do {
            switch loginItem.status {
            case .enabled: try loginItem.unregister()
            case .requiresApproval: openLoginSettings()
            default: try loginItem.register()
            }
        } catch {
            loginError = "Could not change the Open at Login setting"
            logger.error("Login item configuration failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    @objc private func openLoginSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    @objc private func willSleep(_ notification: Notification) {
        sleeping = true
        updateListening()
    }

    @objc private func didWake(_ notification: Notification) {
        sleeping = false
        updateListening()
    }

    private func updateListening() {
        listenerStart = nil
        resetGesture()
        if enabled && !sleeping && scrollShield.start() {
            listenerStart = ProcessInfo.processInfo.systemUptime
            tracking = EGStartTrackpad { count, first, second in
                let frame = TouchFrame(
                    count: count,
                    first: TouchPoint(identifier: first.identifier, x: first.x, y: first.y),
                    second: TouchPoint(identifier: second.identifier, x: second.x, y: second.y),
                    time: ProcessInfo.processInfo.systemUptime
                )
                DispatchQueue.main.async {
                    (NSApp.delegate as? MenuBarController)?.receive(frame)
                }
            }
            if !tracking {
                listenerStart = nil
                logger.error("Could not start the built-in trackpad stream")
            }
        } else {
            EGStopTrackpad()
            scrollShield.stop()
            tracking = false
            levelHUD.hide()
        }
        statusItem.button?.toolTip = tracking ? "EdgeGlide" : "EdgeGlide · Gestures paused"
    }

    private func resetGesture() {
        gesture.reset()
        scrollShield.setCapturing(false)
        cursor.release()
        levelHUD.endGesture()
    }

    private func control(for edge: Edge) -> Control {
        (edge == .left) != swapped ? .brightness : .volume
    }

    private func receive(_ frame: TouchFrame) {
        guard let listenerStart, frame.time >= listenerStart, !menuOpen else { return }
        guard scrollShield.isAvailable, ProcessInfo.processInfo.systemUptime - frame.time < 0.18 else {
            resetGesture()
            return
        }

        let wasSliding = gesture.isSliding
        let change = gesture.receive(frame)
        scrollShield.setCapturing(gesture.isCapturing, frameTime: frame.time)
        cursor.update(active: gesture.isSliding, frameTime: frame.time)
        if wasSliding && !gesture.isSliding {
            levelHUD.endGesture()
        }
        guard let change else { return }

        let control = control(for: change.edge)
        let adjustment: LevelAdjustment?
        let screen: NSScreen?
        switch control {
        case .brightness:
            screen = NSScreen.builtInDisplay
            adjustment = screen?.displayID.flatMap { brightness?.adjust(display: $0, by: change.verticalTravel * 1.4) }
        case .volume:
            screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
            adjustment = OutputVolume.adjust(by: change.verticalTravel * 1.4)
        }
        levelHUD.show(adjustment?.level, overflow: adjustment?.overflow ?? 0,
                      for: control, at: change.edge, on: screen)
    }

    private func makeIcon() -> NSImage {
        let image = NSImage(size: NSSize(width: 19, height: 16), flipped: false) { _ in
            NSColor.black.setStroke()
            let outline = NSBezierPath(roundedRect: NSRect(x: 1, y: 1.75, width: 17, height: 12.5),
                                       xRadius: 3.2, yRadius: 3.2)
            outline.lineWidth = 1.35
            outline.stroke()
            let edges = NSBezierPath()
            for x in [CGFloat(5), CGFloat(14)] {
                edges.move(to: NSPoint(x: x, y: 5.35))
                edges.line(to: NSPoint(x: x, y: 10.65))
            }
            edges.lineWidth = 1.65
            edges.lineCapStyle = .round
            edges.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }
}

private extension NSFont {
    func bold() -> NSFont {
        NSFontManager.shared.convert(self, toHaveTrait: .boldFontMask)
    }
}
