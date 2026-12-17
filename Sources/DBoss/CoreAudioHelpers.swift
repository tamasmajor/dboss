import CoreAudio
import Foundation

enum CA {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    static func address(
        _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func get<T>(
        _ object: AudioObjectID,
        _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
        initial: T
    ) -> T? {
        var addr = address(selector, scope: scope)
        var size = UInt32(MemoryLayout<T>.size)
        var value = initial
        let status = AudioObjectGetPropertyData(object, &addr, 0, nil, &size, &value)
        return status == noErr ? value : nil
    }

    static func getArray<T>(
        _ object: AudioObjectID,
        _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> [T] {
        var addr = address(selector, scope: scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
        let capacity = Int(size) / MemoryLayout<T>.stride
        return [T](unsafeUninitializedCapacity: capacity) { buffer, count in
            var actual = size
            let status = AudioObjectGetPropertyData(object, &addr, 0, nil, &actual, buffer.baseAddress!)
            count = status == noErr ? Int(actual) / MemoryLayout<T>.stride : 0
        }
    }

    static func string(
        _ object: AudioObjectID,
        _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> String? {
        var addr = address(selector, scope: scope)
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var value: Unmanaged<CFString>?
        let status = AudioObjectGetPropertyData(object, &addr, 0, nil, &size, &value)
        guard status == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }

    static func defaultOutputDevice() -> AudioObjectID? {
        let id: AudioObjectID? = get(system, kAudioHardwarePropertyDefaultOutputDevice, initial: AudioObjectID(kAudioObjectUnknown))
        guard let id, id != kAudioObjectUnknown else { return nil }
        return id
    }

    /// 'vmvc': the device's overall volume, the same value the system volume keys change.
    static let virtualMainVolume: AudioObjectPropertySelector = 0x766D_7663

    static func outputVolume(_ device: AudioObjectID) -> Double? {
        let value: Float32? = get(device, virtualMainVolume, scope: kAudioObjectPropertyScopeOutput, initial: 0)
        return value.map(Double.init)
    }

    static func setOutputVolume(_ device: AudioObjectID, _ volume: Double) {
        var addr = address(virtualMainVolume, scope: kAudioObjectPropertyScopeOutput)
        var value = Float32(min(max(volume, 0), 1))
        AudioObjectSetPropertyData(device, &addr, 0, nil, UInt32(MemoryLayout<Float32>.size), &value)
    }

    static func outputMuted(_ device: AudioObjectID) -> Bool? {
        let value: UInt32? = get(device, kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeOutput, initial: 0)
        return value.map { $0 != 0 }
    }

    static func setOutputMuted(_ device: AudioObjectID, _ muted: Bool) {
        var addr = address(kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeOutput)
        var value: UInt32 = muted ? 1 : 0
        AudioObjectSetPropertyData(device, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
    }

    static func deviceUID(_ device: AudioObjectID) -> String? {
        string(device, kAudioDevicePropertyDeviceUID)
    }

    static func deviceName(_ device: AudioObjectID) -> String? {
        string(device, kAudioObjectPropertyName)
    }
}

struct CAError: Error, CustomStringConvertible {
    let step: String
    let status: OSStatus

    var description: String {
        let code = UInt32(bitPattern: status)
        let bytes = [24, 16, 8, 0].map { UInt8((code >> $0) & 0xFF) }
        let fourCC = bytes.allSatisfy { $0 >= 0x20 && $0 < 0x7F } ? " '\(String(decoding: bytes, as: UTF8.self))'" : ""
        return "\(step) failed (OSStatus \(status)\(fourCC))"
    }
}
