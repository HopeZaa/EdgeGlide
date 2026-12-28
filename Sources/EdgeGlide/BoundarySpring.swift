import Foundation

struct BoundarySpring {
    enum Boundary {
        case minimum, maximum
    }

    static let travelLimit: CGFloat = 26

    private(set) var boundary: Boundary = .maximum
    private(set) var displacement: CGFloat = 0
    private var input: CGFloat = 0
    private var velocity: CGFloat = 0

    var isAtRest: Bool { input == 0 && displacement == 0 && velocity == 0 }

    mutating func pull(by overflow: Float) {
        let nextBoundary: Boundary = overflow < 0 ? .minimum : .maximum
        if boundary != nextBoundary {
            self = BoundarySpring()
            boundary = nextBoundary
        }
        let wasReleased = input == 0
        input = min(1, input + CGFloat(abs(overflow)))
        if wasReleased {
            // A flick can produce its last contact frame before the next repaint.
            displacement = max(displacement, target * 0.32)
        }
    }

    mutating func release() {
        input = 0
    }

    mutating func advance(by elapsed: TimeInterval) {
        guard elapsed > 0, !isAtRest else { return }
        if input > 0 {
            let goal = target
            let next = goal + (displacement - goal) * CGFloat(exp(-elapsed / 0.028))
            if abs(next - goal) < 0.04 {
                displacement = goal
                velocity = 0
            } else {
                velocity = (next - displacement) / CGFloat(elapsed)
                displacement = next
            }
            return
        }

        // Damped spring with a little overshoot after the fingers let go.
        let damping: CGFloat = 10.5
        let frequency: CGFloat = 24
        let t = CGFloat(elapsed)
        let sine = sin(frequency * t)
        let cosine = cos(frequency * t)
        let decay = exp(-damping * t)
        let phase = (velocity + damping * displacement) / frequency
        let oscillation = displacement * cosine + phase * sine
        velocity = decay * (frequency * (phase * cosine - displacement * sine) - damping * oscillation)
        displacement = decay * oscillation
        if abs(displacement) < 0.13, abs(velocity) < 4 {
            displacement = 0
            velocity = 0
        }
    }

    private var target: CGFloat { Self.travelLimit * input / (input + 0.14) }
}
