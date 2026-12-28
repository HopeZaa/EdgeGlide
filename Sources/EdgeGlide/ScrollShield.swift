import CoreGraphics
import Foundation

struct ScrollGestureFilter {
    private var lastEdgeFrame: TimeInterval?
    private var blockedScroll = false
    private var drainUntil: TimeInterval?

    mutating func update(capturing: Bool, time: TimeInterval) {
        if capturing {
            lastEdgeFrame = time
            drainUntil = nil
        } else if lastEdgeFrame != nil {
            lastEdgeFrame = nil
            drainUntil = blockedScroll ? time + EdgeGesture.frameTimeout : nil
            blockedScroll = false
        }
    }

    mutating func blocks(continuous: Bool, phase: Int64, momentum: Int64, time: TimeInterval) -> Bool {
        if let lastEdgeFrame, time - lastEdgeFrame > EdgeGesture.frameTimeout {
            update(capturing: false, time: lastEdgeFrame + EdgeGesture.frameTimeout)
        }
        guard continuous else { return false }

        if lastEdgeFrame != nil {
            blockedScroll = true
            return true
        }

        guard let drainUntil, time <= drainUntil else { return false }
        let isNewScroll = (phase & Int64(CGScrollPhase.began.rawValue | CGScrollPhase.mayBegin.rawValue)) != 0
        if isNewScroll || momentum == Int64(CGMomentumScrollPhase.end.rawValue) {
            self.drainUntil = nil
            return !isNewScroll
        }
        guard phase != 0 || momentum != 0 else { return false }

        self.drainUntil = time + EdgeGesture.frameTimeout
        return true
    }
}

@MainActor
final class ScrollShield {
    private var eventTap: CFMachPort?
    private var source: CFRunLoopSource?
    private var filter = ScrollGestureFilter()

    var isAvailable: Bool {
        eventTap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false
    }

    func start() -> Bool {
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: true)
            if isAvailable { return true }
            stop()
        }

        let owner = Unmanaged.passUnretained(self).toOpaque()
        let scrollMask = CGEventMask(1) << CGEventType.scrollWheel.rawValue
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: scrollMask,
            callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                let shield = Unmanaged<ScrollShield>.fromOpaque(context).takeUnretainedValue()
                return MainActor.assumeIsolated { shield.receive(type, event: event) }
            },
            userInfo: owner
        ) else { return false }

        guard let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else {
            CFMachPortInvalidate(tap)
            return false
        }
        self.eventTap = tap
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return isAvailable
    }

    func stop() {
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        if let eventTap {
            CFMachPortInvalidate(eventTap)
        }
        source = nil
        eventTap = nil
        filter = ScrollGestureFilter()
    }

    func setCapturing(_ capturing: Bool, frameTime: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        filter.update(capturing: capturing, time: frameTime)
    }

    private func receive(_ type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let eventTap { CGEvent.tapEnable(tap: eventTap, enable: true) }
            return Unmanaged.passUnretained(event)
        }

        let suppress = filter.blocks(
            continuous: event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0,
            phase: event.getIntegerValueField(.scrollWheelEventScrollPhase),
            momentum: event.getIntegerValueField(.scrollWheelEventMomentumPhase),
            time: ProcessInfo.processInfo.systemUptime
        )
        return suppress ? nil : Unmanaged.passUnretained(event)
    }
}
