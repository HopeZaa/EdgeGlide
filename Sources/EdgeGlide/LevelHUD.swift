import AppKit
import QuartzCore

@MainActor
final class LevelHUD {
    private let meter = LevelMeter(frame: NSRect(x: 0, y: 0, width: 26, height: 148))
    private let badge = LevelBadge(frame: NSRect(x: 0, y: 0, width: 39, height: 24))
    private let display = NSView(frame: NSRect(x: 0, y: 0, width: 88, height: 158))
    private let artwork = NSView(frame: NSRect(x: 6, y: 0, width: 76, height: 158))
    private let glow = LevelGlow(frame: NSRect(x: 0, y: 0, width: 76, height: 158))
    private lazy var meterGlass = glass(around: meter)
    private lazy var badgeGlass = glass(around: badge)
    private lazy var panel: NSPanel = {
        artwork.wantsLayer = true
        artwork.addSubview(glow)
        artwork.addSubview(meterGlass)
        display.addSubview(artwork)
        let panel = NSPanel(
            contentRect: display.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isExcludedFromWindowsMenu = true
        panel.contentView = display
        return panel
    }()
    private var dismissTimer: Timer?
    private var animationTimer: DispatchSourceTimer?
    private var previousTick: CFTimeInterval = 0
    private var restingOrigin = NSPoint.zero
    private var refreshRate = 60
    private var edge = Edge.right
    private var control = Control.volume
    private var targetLevel: CGFloat?
    private var displayedLevel: CGFloat?
    private var opacity: CGFloat = 0
    private var isPresented = false

    func show(_ level: Float?, for control: Control, at edge: Edge, on screen: NSScreen?) {
        guard let screen = screen ?? NSScreen.main else { return }
        let panel = self.panel
        refreshRate = max(60, min(120, screen.maximumFramesPerSecond))
        let isNew = !panel.isVisible || self.edge != edge || self.control != control
        self.edge = edge
        self.control = control
        targetLevel = level.map { CGFloat($0) }
        if isNew || displayedLevel == nil || targetLevel == nil {
            displayedLevel = targetLevel
        }

        let visible = screen.visibleFrame
        let size = display.frame.size
        let x = edge == .left ? visible.minX + 7 : visible.maxX - size.width - 7
        restingOrigin = NSPoint(x: x, y: visible.midY - size.height / 2)
        isPresented = true
        if panel.frame.origin != restingOrigin {
            panel.setFrameOrigin(restingOrigin)
        }
        if !panel.isVisible {
            opacity = 0.32
            render()
            panel.orderFrontRegardless()
        }
        animate()

        dismissTimer?.invalidate()
        let timer = Timer(timeInterval: 0.78, target: self, selector: #selector(dismiss(_:)),
                          userInfo: nil, repeats: false)
        dismissTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func hide() {
        dismissTimer?.invalidate()
        dismissTimer = nil
        isPresented = false
        opacity = 0
        endAnimation()
        artwork.alphaValue = 0
        display.window?.orderOut(nil)
    }

    @objc private func dismiss(_ timer: Timer) {
        dismissTimer = nil
        isPresented = false
        animate()
    }

    private func animate() {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            endAnimation()
            opacity = isPresented ? 1 : 0
            displayedLevel = targetLevel
            render()
            if !isPresented { panel.orderOut(nil) }
            return
        }
        guard animationTimer == nil else { return }

        previousTick = CACurrentMediaTime()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now(), repeating: .nanoseconds(1_000_000_000 / refreshRate),
                       leeway: .milliseconds(1))
        timer.setEventHandler { [weak self] in self?.animationTick() }
        animationTimer = timer
        timer.resume()
    }

    private func animationTick() {
        let now = CACurrentMediaTime()
        let elapsed = max(0, now - previousTick)
        previousTick = now

        let endOpacity: CGFloat = isPresented ? 1 : 0
        opacity = approach(opacity, to: endOpacity, elapsed: elapsed, response: isPresented ? 0.038 : 0.055)
        if let current = displayedLevel, let goal = targetLevel {
            let response = control == .brightness ? 0.042 : 0.032
            displayedLevel = approach(current, to: goal, elapsed: elapsed, response: response)
        }
        render()

        if opacity == endOpacity, displayedLevel == targetLevel {
            endAnimation()
            if !isPresented { panel.orderOut(nil) }
        }
    }

    private func approach(_ current: CGFloat, to target: CGFloat, elapsed: CFTimeInterval,
                          response: CFTimeInterval) -> CGFloat {
        let next = target + (current - target) * CGFloat(exp(-elapsed / response))
        return abs(next - target) < 0.002 ? target : next
    }

    private func endAnimation() {
        animationTimer?.cancel()
        animationTimer = nil
    }

    private func render() {
        let side: CGFloat = edge == .left ? 0 : artwork.bounds.width - meter.bounds.width
        meterGlass.setFrameOrigin(NSPoint(x: side, y: 5))
        meter.update(displayedLevel, control: control, edge: edge)

        let isBrightness = control == .brightness
        glow.update(level: isBrightness ? displayedLevel : nil, at: NSPoint(
            x: meterGlass.frame.midX + (edge == .left ? 5 : -5),
            y: meterGlass.frame.minY + meter.indicatorY
        ))

        if isBrightness, displayedLevel != nil {
            if badgeGlass.superview != nil {
                badgeGlass.removeFromSuperview()
            }
        } else {
            if badgeGlass.superview == nil {
                artwork.addSubview(badgeGlass)
            }
            badge.update(displayedLevel, control: control)
            let badgeX = edge == .left ? meterGlass.frame.maxX + 6 : meterGlass.frame.minX - 45
            let badgeY = meterGlass.frame.minY + meter.indicatorY - badge.bounds.height / 2
            badgeGlass.setFrameOrigin(NSPoint(x: badgeX, y: badgeY))
        }

        let direction: CGFloat = edge == .left ? -1 : 1
        artwork.setFrameOrigin(NSPoint(x: 6 + direction * 6 * (1 - opacity), y: 0))
        artwork.alphaValue = opacity
    }

    private func glass(around content: NSView) -> NSView {
        let frame = NSRect(origin: .zero, size: content.frame.size)
        let radius = frame.width < frame.height ? frame.width / 2 : frame.height / 2
        if #available(macOS 26, *) {
            let glass = NSGlassEffectView(frame: frame)
            glass.appearance = NSAppearance(named: .darkAqua)
            glass.style = .regular
            glass.cornerRadius = radius
            glass.contentView = content
            return glass
        }

        let glass = NSVisualEffectView(frame: frame)
        glass.appearance = NSAppearance(named: .darkAqua)
        glass.material = .hudWindow
        glass.blendingMode = .behindWindow
        glass.state = .active
        glass.wantsLayer = true
        glass.layer?.cornerRadius = radius
        glass.layer?.masksToBounds = true
        glass.addSubview(content)
        return glass
    }
}
