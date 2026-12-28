import AppKit
import QuartzCore

@MainActor
final class LevelHUD {
    private let meter = LevelMeter(frame: NSRect(x: 0, y: 0, width: 26, height: 148))
    private let badge = LevelBadge(frame: NSRect(x: 0, y: 0, width: 39, height: 24))
    private let display = NSView(frame: NSRect(x: 0, y: 0, width: 88, height: 158))
    private let artwork = NSView(frame: NSRect(x: 6, y: 0, width: 76, height: 158))
    private lazy var meterGlass = glass(around: meter)
    private lazy var badgeGlass = glass(around: badge)
    private lazy var panel: NSPanel = {
        artwork.wantsLayer = true
        artwork.addSubview(meterGlass)
        artwork.addSubview(badgeGlass)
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
            displayedLevel = approach(current, to: goal, elapsed: elapsed, response: 0.032)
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
        meter.update(displayedLevel, control: control)

        badge.update(displayedLevel, control: control)
        let badgeX = edge == .left ? meterGlass.frame.maxX + 6 : meterGlass.frame.minX - 45
        let badgeY = meterGlass.frame.minY + meter.indicatorY - badge.bounds.height / 2
        badgeGlass.setFrameOrigin(NSPoint(x: badgeX, y: badgeY))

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

private class HUDSurface: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let contour = bounds.insetBy(dx: 0.75, dy: 0.75)
        let radius = min(contour.width, contour.height) / 2
        let surface = NSBezierPath(roundedRect: contour, xRadius: radius, yRadius: radius)
        let light = NSColor(srgbRed: 0.20, green: 0.23, blue: 0.27, alpha: 0.59)
        let dark = NSColor(srgbRed: 0.07, green: 0.09, blue: 0.12, alpha: 0.82)
        NSGradient(starting: light, ending: dark)?.draw(in: surface, angle: -90)
        NSColor.white.withAlphaComponent(0.30).setStroke()
        surface.lineWidth = 0.7
        surface.stroke()
    }
}

private final class LevelBadge: HUDSurface {
    private let label = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        label.frame = NSRect(x: 0, y: 4, width: bounds.width, height: bounds.height - 7)
        label.alignment = .center
        label.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        label.textColor = NSColor(white: 0.98, alpha: 1)
        addSubview(label)
    }

    required init?(coder: NSCoder) { nil }

    func update(_ level: CGFloat?, control: Control) {
        let title = level.map { "\(Int(($0 * 100).rounded()))%" } ?? "—"
        if label.stringValue != title {
            label.stringValue = title
            label.setAccessibilityLabel(control.title)
        }
    }
}

private final class LevelMeter: HUDSurface {
    private var level: CGFloat?
    private var control = Control.volume
    private var symbolName: String?
    private var symbol: NSImage?
    private let base: CGFloat = 32
    private let trackHeight: CGFloat = 96

    var indicatorY: CGFloat { base + trackHeight * (level ?? 0) }

    func update(_ level: CGFloat?, control: Control) {
        let name: String
        if level == nil {
            name = "exclamationmark"
        } else if control == .brightness {
            name = "sun.max.fill"
        } else {
            name = level == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill"
        }

        if symbolName != name {
            symbolName = name
            let configuration = NSImage.SymbolConfiguration(pointSize: 11, weight: .medium)
                .applying(.init(paletteColors: [.white]))
            symbol = NSImage(systemSymbolName: name, accessibilityDescription: control.title)?
                .withSymbolConfiguration(configuration)
        }
        if self.level != level || self.control != control {
            self.level = level
            self.control = control
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let center = bounds.midX
        let track = NSRect(x: center - 1.4, y: base, width: 2.8, height: trackHeight)
        NSColor.white.withAlphaComponent(0.18).setFill()
        NSBezierPath(roundedRect: track, xRadius: 1.4, yRadius: 1.4).fill()

        for step in 0...8 {
            let y = base + CGFloat(step) * trackHeight / 8
            let major = step.isMultiple(of: 4)
            let width: CGFloat = major ? 4 : 2.5
            NSColor.white.withAlphaComponent(major ? 0.48 : 0.25).setFill()
            NSBezierPath(rect: NSRect(x: center + 4, y: y - 0.35, width: width, height: 0.7)).fill()
            NSBezierPath(rect: NSRect(x: center - 4 - width, y: y - 0.35, width: width, height: 0.7)).fill()
        }

        if let level {
            let accent = control == .brightness
                ? NSColor(srgbRed: 1, green: 0.84, blue: 0.59, alpha: 1)
                : NSColor(srgbRed: 0.63, green: 0.90, blue: 0.98, alpha: 1)
            if level > 0 {
                let fill = NSBezierPath(roundedRect: NSRect(x: track.minX, y: base, width: track.width,
                                                            height: max(2.8, indicatorY - base)),
                                        xRadius: 1.4, yRadius: 1.4)
                NSGradient(starting: accent.withAlphaComponent(0.40), ending: accent)?.draw(in: fill, angle: 90)
            }
            let marker = NSBezierPath(roundedRect: NSRect(x: center - 4.5, y: indicatorY - 1.15,
                                                          width: 9, height: 2.3),
                                      xRadius: 1.15, yRadius: 1.15)
            NSGraphicsContext.saveGraphicsState()
            let glow = NSShadow()
            glow.shadowColor = accent.withAlphaComponent(0.50)
            glow.shadowBlurRadius = 4
            glow.set()
            accent.setFill()
            marker.fill()
            NSGraphicsContext.restoreGraphicsState()
        }

        if let symbol {
            symbol.draw(at: NSPoint(x: center - symbol.size.width / 2, y: 15 - symbol.size.height / 2),
                        from: .zero, operation: .sourceOver, fraction: 0.88)
        }
    }
}
