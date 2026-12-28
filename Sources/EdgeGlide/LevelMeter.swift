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
        NSColor(srgbRed: 1, green: 0.69, blue: 0.29, alpha: 0.92).cgColor,
        NSColor(srgbRed: 1, green: 0.45, blue: 0.13, alpha: 0.43).cgColor,
        NSColor(srgbRed: 1, green: 0.36, blue: 0.09, alpha: 0).cgColor
    ] as CFArray, locations: [0, 0.38, 1])
    private var intensity: CGFloat = 0
    private var center = NSPoint.zero

    func update(level: CGFloat?, at center: NSPoint) {
        let intensity = (level ?? 0) * (level ?? 0)
        guard self.intensity != intensity || self.center != center else { return }
        self.intensity = intensity
        self.center = center
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard intensity > 0.002, let gradient,
              let context = NSGraphicsContext.current?.cgContext else { return }

        context.saveGState()
        context.setAlpha(intensity * 0.69)
        context.drawRadialGradient(gradient, startCenter: center, startRadius: 0,
                                   endCenter: center, endRadius: 15 + intensity * 15, options: [])
        context.restoreGState()
    }
}

final class LevelMeter: NSView {
    private let amber = NSColor(srgbRed: 1, green: 0.62, blue: 0.21, alpha: 1)
    private let ivory = NSColor(srgbRed: 1, green: 0.91, blue: 0.72, alpha: 1)
    private let silver = NSColor(srgbRed: 0.84, green: 0.91, blue: 0.94, alpha: 1)
    private var level: CGFloat?
    private var control = Control.volume
    private var edge = Edge.right
    private var symbolName: String?
    private var symbol: NSImage?
    private let base: CGFloat = 32
    private var travel: CGFloat { bounds.height - 52 }

    var indicatorY: CGFloat { base + travel * (level ?? 0) }

    var contour: RailContour {
        RailContour(body: bounds.insetBy(dx: RailContour.clearance, dy: 0),
                    markerY: level == nil ? nil : indicatorY, edge: edge)
    }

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
        drawGlassSurface()
        switch control {
        case .brightness: drawBrightness()
        case .volume: drawVolume()
        }
        drawIcon()
    }

    private func drawGlassSurface() {
        guard let context = NSGraphicsContext.current?.cgContext,
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return }
        let contour = self.contour
        let profile = contour.outline(inset: 0.65)
        let body = contour.body
        let upper = NSColor(srgbRed: 0.19, green: 0.20, blue: 0.23, alpha: 0.48)
        let lower = NSColor(srgbRed: 0.07, green: 0.085, blue: 0.10, alpha: 0.77)
        let glass = CGGradient(colorsSpace: colorSpace, colors: [lower.cgColor, upper.cgColor] as CFArray,
                               locations: nil)

        context.saveGState()
        context.addPath(profile)
        context.clip()
        if let glass {
            context.drawLinearGradient(glass, start: CGPoint(x: body.minX, y: body.minY),
                                       end: CGPoint(x: body.maxX, y: body.maxY), options: [])
        }
        context.restoreGState()

        let rimTop = control == .brightness
            ? ivory.withAlphaComponent(0.30 + 0.55 * (level ?? 0))
            : silver.withAlphaComponent(0.30)
        let rimBottom = silver.withAlphaComponent(0.23)
        let rim = CGGradient(colorsSpace: colorSpace, colors: [rimBottom.cgColor, rimTop.cgColor] as CFArray,
                             locations: nil)

        context.saveGState()
        context.setLineWidth(0.95)
        context.addPath(profile)
        context.replacePathWithStrokedPath()
        context.clip()
        if let rim {
            context.drawLinearGradient(rim, start: CGPoint(x: body.midX, y: body.minY),
                                       end: CGPoint(x: body.midX, y: body.maxY), options: [])
        }
        if let markerY = contour.markerY {
            let color = control == .brightness ? ivory : silver
            let gleam = CGGradient(colorsSpace: colorSpace, colors: [
                color.withAlphaComponent(0.83).cgColor, color.withAlphaComponent(0).cgColor
            ] as CFArray, locations: nil)
            if let gleam {
                let x = edge == .left ? body.maxX + contour.inwardBulge : body.minX - contour.inwardBulge
                let center = CGPoint(x: x, y: markerY + 2)
                context.drawRadialGradient(gleam, startCenter: center, startRadius: 0,
                                           endCenter: center, endRadius: 15, options: [])
            }
        }
        context.restoreGState()
    }

    private func drawBrightness() {
        let intensity = level ?? 0
        let steps = 12
        for index in 0..<steps {
            let position = CGFloat(index) / CGFloat(steps - 1)
            let y = base + position * travel
            let fill = min(1, max(0, intensity * CGFloat(steps) - CGFloat(index)))
            let mix = position * 0.57 + 0.38 * (1 - abs(position - intensity))
            let color = amber.blended(withFraction: mix, of: ivory) ?? amber

            let bar = NSRect(x: bounds.midX - 6.6, y: y - 2.3, width: 8.5, height: 4.6)
            let satellite = NSRect(x: bar.maxX + 1.5, y: bar.minY, width: 3.2, height: bar.height)
            let capsule = NSBezierPath(roundedRect: bar, xRadius: 1.35, yRadius: 1.35)
            capsule.append(NSBezierPath(roundedRect: satellite, xRadius: 1.1, yRadius: 1.1))

            ivory.withAlphaComponent(0.12).setFill()
            capsule.fill()
            if fill > 0 {
                let glow = NSShadow()
                glow.shadowColor = amber.withAlphaComponent(0.29 * fill)
                glow.shadowBlurRadius = 3.5
                NSGraphicsContext.saveGraphicsState()
                glow.set()
                color.withAlphaComponent(fill).setFill()
                capsule.fill()
                NSGraphicsContext.restoreGraphicsState()
            }
        }
    }

    private func drawVolume() {
        let bars = 32
        let center = bounds.midX
        for index in 0...bars {
            let fraction = CGFloat(index) / CGFloat(bars)
            let y = base + travel * fraction
            let isMajor = index.isMultiple(of: 8)
            let width: CGFloat = isMajor ? 14 : (index.isMultiple(of: 2) ? 10 : 7)
            let lit = level.map { min(1, max(0, ($0 - fraction) * CGFloat(bars) + 0.66)) } ?? 0
            let x = edge == .left ? center - 7 : center + 7 - width
            silver.withAlphaComponent(0.20 + 0.49 * lit).setFill()
            NSBezierPath(roundedRect: NSRect(x: x, y: y - 0.5, width: width, height: isMajor ? 1.15 : 0.95),
                         xRadius: 0.45, yRadius: 0.45).fill()
        }

        if level != nil {
            let body = contour.body
            let markWidth: CGFloat = 13
            let x = edge == .left ? body.maxX + 2.5 - markWidth : body.minX - 2.5
            let mark = NSRect(x: x, y: indicatorY - 1.15, width: markWidth, height: 2.3)
            NSColor(srgbRed: 0.84, green: 0.96, blue: 1, alpha: 1).setFill()
            NSBezierPath(roundedRect: mark, xRadius: 1.15, yRadius: 1.15).fill()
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
