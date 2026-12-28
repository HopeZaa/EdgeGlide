import CoreGraphics

struct RailContour: Equatable {
    static let clearance: CGFloat = 7

    let body: CGRect
    let markerY: CGFloat?
    let edge: Edge

    var inwardBulge: CGFloat { markerY == nil ? 0 : 5.4 }

    func outline(inset: CGFloat = 0) -> CGPath {
        let body = self.body.insetBy(dx: inset, dy: inset)
        let radius = body.width / 2
        guard let markerY else {
            return CGPath(roundedRect: body, cornerWidth: radius, cornerHeight: radius, transform: nil)
        }

        let bottom = body.minY + radius
        let top = body.maxY - radius
        let path = CGMutablePath()
        path.move(to: CGPoint(x: body.midX, y: body.minY))
        path.addArc(center: CGPoint(x: body.midX, y: bottom), radius: radius,
                    startAngle: -.pi / 2, endAngle: 0, clockwise: false)
        appendSide(to: path, x: body.maxX, from: bottom, to: top, markerY: markerY,
                   bulge: edge == .left ? inwardBulge : 1.3)
        path.addArc(center: CGPoint(x: body.midX, y: top), radius: radius,
                    startAngle: 0, endAngle: .pi, clockwise: false)
        appendSide(to: path, x: body.minX, from: top, to: bottom, markerY: markerY,
                   bulge: edge == .right ? -inwardBulge : -1.3)
        path.addArc(center: CGPoint(x: body.midX, y: bottom), radius: radius,
                    startAngle: .pi, endAngle: 3 * .pi / 2, clockwise: false)
        path.closeSubpath()
        return path
    }

    private func appendSide(
        to path: CGMutablePath, x: CGFloat, from start: CGFloat, to end: CGFloat,
        markerY: CGFloat, bulge: CGFloat
    ) {
        let direction: CGFloat = end > start ? 1 : -1
        let before = markerY - direction * min(17, abs(markerY - start))
        let after = markerY + direction * min(17, abs(end - markerY))

        path.addLine(to: CGPoint(x: x, y: before))
        path.addCurve(to: CGPoint(x: x + bulge, y: markerY),
                      control1: CGPoint(x: x, y: before + 0.47 * (markerY - before)),
                      control2: CGPoint(x: x + bulge, y: markerY - 0.47 * (markerY - before)))
        path.addCurve(to: CGPoint(x: x, y: after),
                      control1: CGPoint(x: x + bulge, y: markerY + 0.47 * (after - markerY)),
                      control2: CGPoint(x: x, y: after - 0.47 * (after - markerY)))
        path.addLine(to: CGPoint(x: x, y: end))
    }
}
