import Foundation

enum Edge {
    case left, right

    func contains(x: Float, width: Float) -> Bool {
        switch self {
        case .left: x <= width
        case .right: x >= 1 - width
        }
    }
}

struct TouchPoint {
    let identifier: Int32
    let x: Float
    let y: Float

    var isValid: Bool {
        (-0.05...1.05).contains(x) && (-0.05...1.05).contains(y)
    }

    func isNear(_ start: TouchPoint, within distance: Float) -> Bool {
        identifier == start.identifier && abs(x - start.x) <= distance && abs(y - start.y) <= distance
    }
}

struct TouchFrame {
    let count: Int32
    let first: TouchPoint
    let second: TouchPoint
    let time: TimeInterval
}

struct EdgeGesture {
    struct Change {
        let edge: Edge
        let verticalTravel: Float
    }

    private struct Pair {
        let first: TouchPoint
        let second: TouchPoint

        init?(_ frame: TouchFrame) {
            guard frame.first.isValid, frame.second.isValid,
                  frame.first.identifier != frame.second.identifier else { return nil }
            let isOrdered = frame.first.identifier < frame.second.identifier
            first = isOrdered ? frame.first : frame.second
            second = isOrdered ? frame.second : frame.first
        }

        var y: Float { (first.y + second.y) / 2 }

        func isOn(_ edge: Edge, within width: Float) -> Bool {
            edge.contains(x: first.x, width: width) && edge.contains(x: second.x, width: width)
        }

        func matches(_ start: Pair) -> Bool {
            first.identifier == start.first.identifier && second.identifier == start.second.identifier
        }
    }

    private enum State {
        case idle
        case awaitingSecond(edge: Edge, contact: TouchPoint, time: TimeInterval)
        case candidate(edge: Edge, start: Pair)
        case sliding(edge: Edge, start: Pair, lastY: Float)
        case ignored
    }

    static let frameTimeout: TimeInterval = 0.25

    private let edgeWidth: Float = 0.20
    private let outerWidth: Float = 0.12
    private let trackingWidth: Float = 0.26
    private let activationTravel: Float = 0.040
    private let minimumTravel: Float = 0.006
    private var state = State.idle
    private var lastFrameTime: TimeInterval?

    var isCapturing: Bool {
        switch state {
        case .candidate, .sliding: true
        default: false
        }
    }

    var isSliding: Bool {
        if case .sliding = state { return true }
        return false
    }

    mutating func reset() {
        state = .idle
        lastFrameTime = nil
    }

    mutating func receive(_ frame: TouchFrame) -> Change? {
        if let lastFrameTime, frame.time - lastFrameTime > Self.frameTimeout {
            reset()
        }
        lastFrameTime = frame.time

        switch frame.count {
        case 0:
            reset()
            return nil
        case 1:
            receiveSingleContact(frame)
            return nil
        case 2:
            guard let pair = Pair(frame) else { return ignore() }
            return receivePair(pair, at: frame.time)
        default:
            return ignore()
        }
    }

    private mutating func receiveSingleContact(_ frame: TouchFrame) {
        let contact = frame.first
        switch state {
        case .idle:
            let edge = Edge.left.contains(x: contact.x, width: edgeWidth) ? Edge.left : .right
            if contact.isValid && edge.contains(x: contact.x, width: edgeWidth) {
                state = .awaitingSecond(edge: edge, contact: contact, time: frame.time)
            } else {
                state = .ignored
            }
        case let .awaitingSecond(_, start, time):
            if frame.time - time > Self.frameTimeout || !contact.isNear(start, within: 0.035) {
                state = .ignored
            }
        default:
            state = .ignored
        }
    }

    private mutating func receivePair(_ pair: Pair, at time: TimeInterval) -> Change? {
        switch state {
        case .idle:
            let edge = Edge.left.contains(x: pair.first.x, width: edgeWidth) ? Edge.left : .right
            return startCandidate(pair, at: edge)

        case let .awaitingSecond(edge, contact, startTime):
            guard time - startTime <= Self.frameTimeout,
                  pair.first.isNear(contact, within: 0.035) || pair.second.isNear(contact, within: 0.035)
            else { return ignore() }
            return startCandidate(pair, at: edge)

        case let .candidate(edge, start):
            let horizontal = max(abs(pair.first.x - start.first.x), abs(pair.second.x - start.second.x))
            guard pair.matches(start), pair.isOn(edge, within: trackingWidth), horizontal < 0.065
            else { return ignore() }

            let vertical = pair.y - start.y
            if horizontal > 0.032, horizontal > abs(vertical) * 1.3 {
                return ignore()
            }
            let firstTravel = pair.first.y - start.first.y
            let secondTravel = pair.second.y - start.second.y
            guard abs(vertical) >= activationTravel, abs(vertical) >= horizontal * 1.5,
                  abs(firstTravel - secondTravel) <= abs(vertical) else { return nil }

            state = .sliding(edge: edge, start: start, lastY: pair.y)
            let travel = abs(vertical) - activationTravel * 0.65
            return Change(edge: edge, verticalTravel: vertical > 0 ? travel : -travel)

        case let .sliding(edge, start, lastY):
            let relativeTravel = (pair.first.y - start.first.y) - (pair.second.y - start.second.y)
            guard pair.matches(start), pair.isOn(edge, within: trackingWidth), abs(relativeTravel) < 0.10
            else { return ignore() }

            let travel = pair.y - lastY
            guard abs(travel) >= minimumTravel else { return nil }
            state = .sliding(edge: edge, start: start, lastY: pair.y)
            return Change(edge: edge, verticalTravel: travel)

        case .ignored:
            return nil
        }
    }

    private mutating func startCandidate(_ pair: Pair, at edge: Edge) -> Change? {
        guard pair.isOn(edge, within: edgeWidth),
              edge.contains(x: pair.first.x, width: outerWidth) ||
                edge.contains(x: pair.second.x, width: outerWidth)
        else { return ignore() }
        state = .candidate(edge: edge, start: pair)
        return nil
    }

    private mutating func ignore() -> Change? {
        state = .ignored
        return nil
    }
}
