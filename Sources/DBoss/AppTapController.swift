import AudioToolbox
import CoreAudio
import Foundation

/// Taps one app's audio, silences the app's direct output while the tap is read, and plays the
/// tapped audio on the default output device scaled by a gain. Destroying it (or exiting the
/// process) returns the app's audio to the hardware untouched.
final class AppTapController {
    let key: String
    let processObjectIDs: [AudioObjectID]
    let outputUID: String

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let targetGain = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    private let currentGain = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    private let peak = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    private let queue = DispatchQueue(label: "dboss.tap.io", qos: .userInteractive)

    var outputPeak: Float { peak.pointee }

    init(key: String, processObjectIDs: [AudioObjectID], outputUID: String, gain: Float) throws {
        self.key = key
        self.processObjectIDs = processObjectIDs
        self.outputUID = outputUID
        targetGain.initialize(to: gain)
        currentGain.initialize(to: gain)
        peak.initialize(to: 0)
        do {
            try start()
        } catch {
            stop()
            throw error
        }
    }

    deinit {
        stop()
        targetGain.deallocate()
        currentGain.deallocate()
        peak.deallocate()
    }

    func setGain(_ gain: Float) {
        targetGain.pointee = gain
    }

    func stop() {
        if let procID, aggregateID != kAudioObjectUnknown {
            AudioDeviceStop(aggregateID, procID)
            AudioDeviceDestroyIOProcID(aggregateID, procID)
        }
        procID = nil
        if aggregateID != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(aggregateID)
            aggregateID = AudioObjectID(kAudioObjectUnknown)
        }
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = AudioObjectID(kAudioObjectUnknown)
        }
    }

    private func start() throws {
        let description = CATapDescription(stereoMixdownOfProcesses: processObjectIDs)
        description.name = "DBoss \(key)"
        description.isPrivate = true
        // CATapMutedWhenTapped (2): audio is only silenced while this process reads the tap.
        description.muteBehavior = CATapMuteBehavior(rawValue: 2) ?? .unmuted

        var status = AudioHardwareCreateProcessTap(description, &tapID)
        guard status == noErr else { throw CAError(step: "create tap", status: status) }

        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "DBoss \(key)",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapDriftCompensationKey: true,
                kAudioSubTapUIDKey: description.uuid.uuidString,
            ]],
        ]
        status = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &aggregateID)
        guard status == noErr else { throw CAError(step: "create aggregate device", status: status) }

        guard let format: AudioStreamBasicDescription = CA.get(
            tapID, kAudioTapPropertyFormat, initial: AudioStreamBasicDescription()
        ) else { throw CAError(step: "read tap format", status: -1) }

        let channels = Int(format.mChannelsPerFrame)
        let interleaved = (format.mFormatFlags & kAudioFormatFlagIsNonInterleaved) == 0
        let target = targetGain, current = currentGain, peak = peak
        let block: AudioDeviceIOBlock = { _, input, _, output, _ in
            AppTapController.render(
                input: input, output: output, channels: channels, interleaved: interleaved,
                target: target, current: current, peak: peak
            )
        }
        status = AudioDeviceCreateIOProcIDWithBlock(&procID, aggregateID, queue, block)
        guard status == noErr else { throw CAError(step: "create IO proc", status: status) }

        status = AudioDeviceStart(aggregateID, procID)
        guard status == noErr else { throw CAError(step: "start device", status: status) }
    }

    /// The tap's streams come after any input streams of the output device, so they are read from the end.
    private static func render(
        input: UnsafePointer<AudioBufferList>,
        output: UnsafeMutablePointer<AudioBufferList>,
        channels: Int,
        interleaved: Bool,
        target: UnsafeMutablePointer<Float>,
        current: UnsafeMutablePointer<Float>,
        peak: UnsafeMutablePointer<Float>
    ) {
        let outs = UnsafeMutableAudioBufferListPointer(output)
        for buffer in outs {
            if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
        }

        let ins = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        let first = ins.count - (interleaved ? 1 : channels)
        guard channels > 0, first >= 0 else { return }

        let frames = Int(ins[first].mDataByteSize) / (interleaved ? channels * 4 : 4)
        guard frames > 0 else { return }

        let startGain = current.pointee
        let endGain = target.pointee
        let step = (endGain - startGain) / Float(frames)
        var maxOut: Float = 0

        var outChannel = 0
        for buffer in outs {
            let n = Int(buffer.mNumberChannels)
            defer { outChannel += n }
            guard n > 0, let out = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            let count = min(frames, Int(buffer.mDataByteSize) / (4 * n))

            for c in 0..<n {
                let sourceChannel = outChannel + c
                guard sourceChannel < channels else { continue }
                let source: UnsafeMutablePointer<Float>
                let stride: Int
                if interleaved {
                    guard let data = ins[first].mData else { continue }
                    source = data.assumingMemoryBound(to: Float.self) + sourceChannel
                    stride = channels
                } else {
                    guard let data = ins[first + sourceChannel].mData else { continue }
                    source = data.assumingMemoryBound(to: Float.self)
                    stride = 1
                }
                var gain = startGain
                for f in 0..<count {
                    gain += step
                    let sample = source[f * stride] * gain
                    out[f * n + c] = sample
                    maxOut = max(maxOut, abs(sample))
                }
            }
        }
        current.pointee = endGain
        peak.pointee = maxOut
    }
}
