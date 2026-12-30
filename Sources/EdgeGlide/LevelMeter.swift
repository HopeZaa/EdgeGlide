import AppKit

class HUDSurface: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let contour = bounds.insetBy(dx: 0.65, dy: 0.65)
        let radius = min(contour.width, contour.height) / 2
        let surface = NSBezierPath(roundedRect: contour, xRadius: radius, yRadius: radius)
        let upperShade = NSColor(srgbRed: 0.19, green: 0.20, blue: 0.23, alpha: 0.48)
        let lowerShade = NSColor(srgbRed: 0.07, green: 0.085, blue: 0.10, alpha: 0.77)
        NSGradient(starting: upperShade, ending: lowerShade)?.draw(in: surface, angle: -72)
        NSColor.white.withAlphaComponent(0.23).setStroke()
        surface.lineWidth = 0.7
        surface.stroke()
    }
}

final class LevelBadge: HUDSurface {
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
        }
        if label.accessibilityLabel() != control.title {
            label.setAccessibilityLabel(control.title)
        }
    }
}

final class LevelGlow: NSView {
    private let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [
        NSColor(srgbRed: 1, green: 0.79, blue: 0.31, alpha: 1).cgColor,
        NSColor(srgbRed: 1, green: 0.42, blue: 0.06, alpha: 0.85).cgColor,
        NSColor(srgbRed: 1, green: 0.24, blue: 0.04, alpha: 0.38).cgColor,
        NSColor(srgbRed: 1, green: 0.17, blue: 0.03, alpha: 0.06).cgColor,
        NSColor(srgbRed: 1, green: 0.17, blue: 0.03, alpha: 0).cgColor
    ] as CFArray, locations: [0, 0.27, 0.55, 0.81, 1])
    private var intensity: CGFloat = 0
    private var center = NSPoint.zero

    func update(level: CGFloat?, at center: NSPoint) {
        let intensity = pow(level ?? 0, 0.68)
        guard self.intensity != intensity || self.center != center else { return }
        self.intensity = intensity
        self.center = center
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard intensity > 0.002, let gradient,
              let context = NSGraphicsContext.current?.cgContext else { return }

        let radius = 31 + intensity * 27
        let horizontal = min(radius * 0.82, min(center.x - bounds.minX, bounds.maxX - center.x) - 2)
        let vertical = min(radius, min(center.y - bounds.minY, bounds.maxY - center.y) - 2)
        guard horizontal > 0, vertical > 0 else { return }

        context.saveGState()
        context.setAlpha(intensity * 0.97)
        context.translateBy(x: center.x, y: center.y)
        context.scaleBy(x: horizontal / radius, y: vertical / radius)
        context.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0,
                                   endCenter: .zero, endRadius: radius, options: [])
        context.restoreGState()
    }
}

final class LevelMeter: HUDSurface {
    private let amber = NSColor(srgbRed: 1, green: 0.59, blue: 0.08, alpha: 1)
    private let ivory = NSColor(srgbRed: 1, green: 0.98, blue: 0.87, alpha: 1)
    private let silver = NSColor(srgbRed: 0.95, green: 0.92, blue: 0.87, alpha: 1)
    private let copper = NSColor(srgbRed: 1, green: 0.39, blue: 0.12, alpha: 1)
    private var level: CGFloat?
    private var control = Control.volume
    private var edge = Edge.right
    private var symbolName: String?
    private var symbol: NSImage?
    private let base: CGFloat = 32
    private var travel: CGFloat { bounds.height - 52 }

    var indicatorY: CGFloat { base + travel * (level ?? 0) }

    func update(_ level: CGFloat?, control: Control, edge: Edge) {
        guard self.level != level || self.control != control || self.edge != edge || symbolName == nil
        else { return }
        let controlChanged = self.control != control || symbolName == nil
        self.level = level
        self.control = control
        self.edge = edge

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
            let tint = control == .brightness ? ivory : silver
            let configuration = NSImage.SymbolConfiguration(pointSize: 9.5, weight: .semibold)
                .applying(.init(paletteColors: [tint]))
            symbol = NSImage(systemSymbolName: name, accessibilityDescription: control.title)?
                .withSymbolConfiguration(configuration)
        }
        if controlChanged {
            setAccessibilityElement(control == .brightness)
            setAccessibilityRole(.levelIndicator)
            setAccessibilityLabel(control.title)
        }
        if control == .brightness {
            setAccessibilityValue(level.map { NSNumber(value: Int(($0 * 100).rounded())) })
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        switch control {
        case .brightness: drawBrightness()
        case .volume: drawVolume()
        }
        drawIcon()
    }

    private func drawBrightness() {
        let intensity = level ?? 0
        let contour = bounds.insetBy(dx: 0.85, dy: 0.85)
        let rim = NSBezierPath(roundedRect: contour, xRadius: contour.width / 2, yRadius: contour.width / 2)
        ivory.withAlphaComponent(0.20 + 0.63 * intensity).setStroke()
        rim.lineWidth = 0.9
        rim.stroke()

        let steps = 12
        for index in 0..<steps {
            let position = CGFloat(index) / CGFloat(steps - 1)
            let y = base + position * travel
            let fill = min(1, max(0, intensity * CGFloat(steps) - CGFloat(index)))
            let mix = min(1, 0.10 + position * 0.28 + 0.63 * exp(-abs(position - intensity) * 6))
            let color = amber.blended(withFraction: mix, of: ivory) ?? amber

            let bar = NSRect(x: bounds.midX - 6.6, y: y - 2.3, width: 8.5, height: 4.6)
            let satellite = NSRect(x: bar.maxX + 1.5, y: bar.minY, width: 3.2, height: bar.height)
            let capsule = NSBezierPath(roundedRect: bar, xRadius: 1.35, yRadius: 1.35)
            capsule.append(NSBezierPath(roundedRect: satellite, xRadius: 1.1, yRadius: 1.1))

            ivory.withAlphaComponent(0.12).setFill()
            capsule.fill()
            if fill > 0 {
                let glow = NSShadow()
                glow.shadowColor = amber.withAlphaComponent(0.92 * fill)
                glow.shadowBlurRadius = 7
                NSGraphicsContext.saveGraphicsState()
                glow.set()
                color.withAlphaComponent(fill).setFill()
                capsule.fill()
                NSGraphicsContext.restoreGraphicsState()
            }
        }
    }

    private func drawVolume() {
        if level != nil {
            let band = NSRect(x: 2.3, y: indicatorY - 16, width: bounds.width - 4.6, height: 32)
                .intersection(bounds.insetBy(dx: 0, dy: 8))
            NSGradient(colors: [copper.withAlphaComponent(0), copper.withAlphaComponent(0.34),
                                copper.withAlphaComponent(0)])?.draw(in: band, angle: 90)
        }

        let bars = 32
        for index in 0...bars {
            let fraction = CGFloat(index) / CGFloat(bars)
            let markY = base + travel * fraction
            let distance = markY - indicatorY
            let wave = level == nil ? 0 : exp(-(distance * distance) / 165)
            let major = index.isMultiple(of: 4)
            let restingWidth: CGFloat = major ? 14 : (index.isMultiple(of: 2) ? 9.5 : 8)
            let width = restingWidth + (bounds.width - 4.8 - restingWidth) * wave
            let inset = (bounds.width - 14) / 2 * (1 - wave) + 2.4 * wave
            let x = edge == .left ? inset : bounds.maxX - inset - width
            let y = markY + sin(distance / 4.5) * 1.25 * wave
            let lit = level.map { min(1, max(0, ($0 - fraction) * CGFloat(bars) + 0.66)) } ?? 0
            let color = silver.blended(withFraction: wave * 0.94, of: copper) ?? silver
            color.withAlphaComponent(0.39 + 0.26 * lit + 0.33 * wave).setFill()
            let height: CGFloat = (major ? 1.18 : 0.91) + 0.24 * wave
            let tick = NSRect(x: x, y: y - height / 2, width: width, height: height)
            NSBezierPath(roundedRect: tick, xRadius: height / 2, yRadius: height / 2).fill()
        }
    }

    private func drawIcon() {
        let center = bounds.midX
        let footer = NSRect(x: center - 8, y: 6.4, width: 16, height: 16)
        let tint = control == .brightness ? ivory : silver
        tint.withAlphaComponent(0.09).setFill()
        NSBezierPath(ovalIn: footer).fill()
        if let symbol {
            symbol.draw(at: NSPoint(x: center - symbol.size.width / 2, y: footer.midY - symbol.size.height / 2),
                        from: .zero, operation: .sourceOver, fraction: 0.97)
        }
    }
}
