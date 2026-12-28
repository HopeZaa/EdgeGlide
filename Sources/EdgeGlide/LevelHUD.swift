import AppKit
import QuartzCore

@MainActor
final class LevelHUD {
    private static let meterSize = NSSize(width: 26, height: 148)
    private static let verticalInset = BoundarySpring.travelLimit + 6
    private static let canvasHeight = meterSize.height + verticalInset * 2

    private let meter = LevelMeter(frame: .zero)
    private let rail = NSView(frame: .zero)
    private let railMask = CAShapeLayer()
    private let badge = LevelBadge(frame: NSRect(x: 0, y: 0, width: 39, height: 24))
    private let display = NSView(frame: NSRect(x: 0, y: 0, width: 96, height: LevelHUD.canvasHeight))
    private let artwork = NSView(frame: NSRect(x: 6, y: 0, width: 84, height: LevelHUD.canvasHeight))
    private let glow = LevelGlow(frame: NSRect(x: 0, y: 0, width: 84, height: LevelHUD.canvasHeight))
    private lazy var meterGlass = glass(around: meter)
    private lazy var badgeGlass = glass(around: badge)
    private lazy var panel: NSPanel = {
        artwork.wantsLayer = true
        rail.wantsLayer = true
        rail.layer?.mask = railMask
        rail.addSubview(meterGlass)
        artwork.addSubview(glow)
        artwork.addSubview(rail)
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
    private var spring = BoundarySpring()
    private var releaseAt: CFTimeInterval?
    private var maskedContour: RailContour?

    func show(_ level: Float?, overflow: Float = 0, for control: Control, at edge: Edge, on screen: NSScreen?) {
        guard let screen = screen ?? NSScreen.main else { return }
        let panel = self.panel
        refreshRate = max(60, min(120, screen.maximumFramesPerSecond))
        let isNew = !panel.isVisible || self.edge != edge || self.control != control
        self.edge = edge
        self.control = control
        targetLevel = level.map { CGFloat($0) }
        if isNew {
            spring = BoundarySpring()
            releaseAt = nil
        }
        if isNew || displayedLevel == nil || targetLevel == nil {
            displayedLevel = targetLevel
        }
        if level != nil, overflow != 0 {
            spring.pull(by: overflow)
            releaseAt = CACurrentMediaTime() + 0.085
        } else {
            releaseSpring()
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

    func endGesture() {
        guard releaseAt != nil else { return }
        releaseSpring()
        animate()
    }

    private func releaseSpring() {
        releaseAt = nil
        spring.release()
    }

    func hide() {
        dismissTimer?.invalidate()
        dismissTimer = nil
        isPresented = false
        opacity = 0
        releaseAt = nil
        spring = BoundarySpring()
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
            releaseAt = nil
            spring = BoundarySpring()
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
        if let releaseAt, now >= releaseAt {
            releaseSpring()
        }
        spring.advance(by: elapsed)

        let endOpacity: CGFloat = isPresented ? 1 : 0
        opacity = approach(opacity, to: endOpacity, elapsed: elapsed, response: isPresented ? 0.038 : 0.055)
        if let current = displayedLevel, let goal = targetLevel {
            let response = control == .brightness ? 0.042 : 0.032
            displayedLevel = approach(current, to: goal, elapsed: elapsed, response: response)
        }
        render()

        if opacity == endOpacity, displayedLevel == targetLevel, spring.isAtRest {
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
        let size = Self.meterSize
        let stretch = max(-11, min(BoundarySpring.travelLimit, spring.displacement))
        let width = size.width - stretch * 0.16
        let centerX = edge == .left ? size.width / 2 : artwork.bounds.width - size.width / 2
        let y = Self.verticalInset - (spring.boundary == .minimum ? stretch : 0)
        let railFrame = NSRect(x: centerX - width / 2, y: y, width: width, height: size.height + stretch)
        let paddedFrame = railFrame.insetBy(dx: -RailContour.clearance, dy: 0)
        if rail.frame != paddedFrame {
            rail.frame = paddedFrame
            meterGlass.frame = rail.bounds
            meter.frame = rail.bounds
            let radius = rail.bounds.width / 2
            if #available(macOS 26, *), let nativeGlass = meterGlass as? NSGlassEffectView {
                nativeGlass.cornerRadius = radius
            } else {
                meterGlass.layer?.cornerRadius = radius
            }
            meter.needsDisplay = true
        }
        meter.update(displayedLevel, control: control, edge: edge)
        let contour = meter.contour
        if maskedContour != contour {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            railMask.frame = rail.bounds
            railMask.path = contour.outline()
            CATransaction.commit()
            maskedContour = contour
        }
        let markerY = railFrame.minY + meter.indicatorY

        let isBrightness = control == .brightness
        glow.update(level: isBrightness ? displayedLevel : nil, at: NSPoint(
            x: railFrame.midX + (edge == .left ? 5 : -5), y: markerY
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
            let spacing = contour.inwardBulge + 5
            let badgeX = edge == .left ? railFrame.maxX + spacing : railFrame.minX - badge.bounds.width - spacing
            let badgeY = markerY - badge.bounds.height / 2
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
