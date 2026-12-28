import AppKit
import AudioToolbox
import CoreAudio
import CoreGraphics

enum Control {
    case brightness, volume

    var title: String {
        switch self {
        case .brightness: "ความสว่าง"
        case .volume: "ระดับเสียง"
        }
    }
}

struct LevelAdjustment {
    let level: Float
    let overflow: Float

    init(current: Float, delta: Float) {
        let requested = current + delta
        level = min(1, max(0, requested))
        overflow = requested - level
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    static var builtInDisplay: NSScreen? {
        screens.first { screen in
            guard let id = screen.displayID else { return false }
            return CGDisplayIsBuiltin(id) != 0
        }
    }
}

struct ScreenBrightness {
    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightness = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private let getBrightness: GetBrightness
    private let setBrightness: SetBrightness

    init?() {
        let path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
        guard let library = dlopen(path, RTLD_NOW | RTLD_LOCAL) else { return nil }
        guard let get = dlsym(library, "DisplayServicesGetBrightness"),
              let set = dlsym(library, "DisplayServicesSetBrightness") else {
            dlclose(library)
            return nil
        }
        // Keep the framework loaded for the lifetime of these function pointers.
        getBrightness = unsafeBitCast(get, to: GetBrightness.self)
        setBrightness = unsafeBitCast(set, to: SetBrightness.self)
    }

    func adjust(display: CGDirectDisplayID, by delta: Float) -> LevelAdjustment? {
        var current: Float = 0
        guard getBrightness(display, &current) == 0, current.isFinite else { return nil }
        let adjustment = LevelAdjustment(current: current, delta: delta)
        guard adjustment.level == current || setBrightness(display, adjustment.level) == 0 else { return nil }
        return adjustment
    }
}

enum OutputVolume {
    private static let system = AudioObjectID(kAudioObjectSystemObject)

    static func adjust(by delta: Float) -> LevelAdjustment? {
        let output = address(kAudioHardwarePropertyDefaultOutputDevice, scope: kAudioObjectPropertyScopeGlobal)
        guard let device = read(system, output, as: AudioDeviceID(0)),
              device != kAudioObjectUnknown else { return nil }

        let mute = address(kAudioDevicePropertyMute)
        let isMuted = read(device, mute, as: UInt32(0)) == 1
        let selectors = [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyVolumeScalar]
        for selector in selectors {
            var property = address(selector)
            var settable = DarwinBoolean(false)
            guard AudioObjectIsPropertySettable(device, &property, &settable) == noErr,
                  settable.boolValue,
                  let scalar = read(device, property, as: Float32(0)),
                  scalar.isFinite else { continue }

            let current = isMuted ? 0 : scalar
            let adjustment = LevelAdjustment(current: current, delta: delta)
            guard adjustment.level != current else { return adjustment }
            guard write(device, property, value: adjustment.level) else { continue }
            if isMuted, !write(device, mute, value: UInt32(0)) {
                _ = write(device, property, value: scalar)
                return nil
            }
            return adjustment
        }
        return nil
    }

    private static func address(
        _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    private static func read<T>(
        _ object: AudioObjectID, _ address: AudioObjectPropertyAddress, as initialValue: T
    ) -> T? {
        var property = address
        var value = initialValue
        var size = UInt32(MemoryLayout<T>.size)
        let result = withUnsafeMutableBytes(of: &value) { bytes in
            AudioObjectGetPropertyData(object, &property, 0, nil, &size, bytes.baseAddress!)
        }
        return result == noErr ? value : nil
    }

    private static func write<T>(
        _ object: AudioObjectID, _ address: AudioObjectPropertyAddress, value: T
    ) -> Bool {
        var property = address
        return withUnsafeBytes(of: value) { bytes in
            AudioObjectSetPropertyData(
                object, &property, 0, nil, UInt32(bytes.count), bytes.baseAddress!
            ) == noErr
        }
    }
}
