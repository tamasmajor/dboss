import AppKit
import CoreAudio
import ServiceManagement

@MainActor
final class MixerModel: ObservableObject {
    static let shared = MixerModel()

    struct Row: Identifiable, Equatable {
        let id: String
        let name: String
        let icon: NSImage?
        let isPlaying: Bool

        static func == (a: Row, b: Row) -> Bool {
            a.id == b.id && a.name == b.name && a.isPlaying == b.isPlaying
        }
    }

    private struct Group {
        var info: AppInfo
        var objectIDs: [AudioObjectID]
        var playing: Bool
    }

    @Published private(set) var rows: [Row] = []
    struct OutputState: Equatable {
        var name = ""
        var volume: Double?
        var muted: Bool?
    }

    @Published private(set) var output = OutputState()
    @Published private(set) var statusMessage: String?
    @Published private(set) var volumes: [String: Double]
    @Published private(set) var mutedKeys: Set<String>
    @Published private(set) var master: Double

    private let defaults = UserDefaults.standard
    private let resolver = AppResolver()
    private var groups: [String: Group] = [:]
    private var seen: [String] = []
    private var controllers: [String: AppTapController] = [:]
    private var lastFailure: [String: Date] = [:]
    private var timer: Timer?
    private var persistsChanges = true

    private init() {
        volumes = (defaults.dictionary(forKey: "volumes") as? [String: Double]) ?? [:]
        mutedKeys = Set(defaults.stringArray(forKey: "muted") ?? [])
        master = (defaults.object(forKey: "master") as? Double) ?? 1
    }

    // MARK: Lifecycle

    func start() {
        guard timer == nil else { return }

        var outputAddress = CA.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(CA.system, &outputAddress, .main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.stopAll()
                self?.refresh()
            }
        }

        // Fast polling keeps the gap short between an app starting to play and its tap being created.
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()

        if let index = CommandLine.arguments.firstIndex(of: "--test") {
            let args = CommandLine.arguments
            let volume = args.indices.contains(index + 1) ? Double(args[index + 1]) ?? 0.3 : 0.3
            let seconds = args.indices.contains(index + 2) ? Int(args[index + 2]) ?? 8 : 8
            if let m = args.firstIndex(of: "--master"), args.indices.contains(m + 1), let value = Double(args[m + 1]) {
                persistsChanges = false
                setMaster(value)
            }
            runSelfTest(volume: volume, seconds: seconds)
        }
    }

    func stopAll() {
        for controller in controllers.values { controller.stop() }
        controllers.removeAll()
    }

    // MARK: User actions

    func volume(for key: String) -> Double { volumes[key] ?? 1 }
    func isMuted(_ key: String) -> Bool { mutedKeys.contains(key) }

    func setVolume(_ value: Double, for key: String) {
        let clamped = min(max(value, 0), 1)
        if clamped >= 0.995 { volumes.removeValue(forKey: key) } else { volumes[key] = clamped }
        mutedKeys.remove(key)
        persist()
        reconcile()
    }

    func setMaster(_ value: Double) {
        let clamped = min(max(value, 0), 1)
        master = clamped >= 0.995 ? 1 : clamped
        persist()
        reconcile()
    }

    func toggleMute(_ key: String) {
        if mutedKeys.contains(key) { mutedKeys.remove(key) } else { mutedKeys.insert(key) }
        persist()
        reconcile()
    }

    func setOutputVolume(_ value: Double) {
        guard let device = CA.defaultOutputDevice() else { return }
        CA.setOutputVolume(device, value)
        if output.muted == true { CA.setOutputMuted(device, false) }
        refreshOutput(device)
    }

    func toggleOutputMute() {
        guard let device = CA.defaultOutputDevice(), let muted = output.muted else { return }
        CA.setOutputMuted(device, !muted)
        refreshOutput(device)
    }

    private func refreshOutput(_ device: AudioObjectID) {
        var state = output
        state.volume = CA.outputVolume(device)
        state.muted = CA.outputMuted(device)
        if state != output { output = state }
    }

    var launchAtLogin: Bool { SMAppService.mainApp.status == .enabled }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            statusMessage = nil
        } catch {
            statusMessage = "Launch at login: \(error.localizedDescription)"
        }
        objectWillChange.send()
    }

    // MARK: Polling and reconciliation

    private func refresh() {
        let me = getpid()
        let objects: [AudioObjectID] = CA.getArray(CA.system, kAudioHardwarePropertyProcessObjectList)
        var found: [String: Group] = [:]
        var pids = Set<pid_t>()

        for object in objects {
            guard let pid: pid_t = CA.get(object, kAudioProcessPropertyPID, initial: 0), pid != me else { continue }
            pids.insert(pid)
            let running: UInt32 = CA.get(object, kAudioProcessPropertyIsRunningOutput, initial: 0) ?? 0
            let info = resolver.resolve(pid: pid)
            guard info.key != Bundle.main.bundleIdentifier else { continue }
            var group = found[info.key] ?? Group(info: info, objectIDs: [], playing: false)
            group.objectIDs.append(object)
            if running != 0 { group.playing = true }
            found[info.key] = group
        }
        resolver.prune(keeping: pids)
        groups = found

        for (key, group) in found where group.playing && !seen.contains(key) { seen.append(key) }
        let newRows = seen.compactMap { key in
            found[key].map { Row(id: key, name: $0.info.name, icon: $0.info.icon, isPlaying: $0.playing) }
        }
        if newRows != rows { rows = newRows }

        let device = CA.defaultOutputDevice()
        let state = OutputState(
            name: device.flatMap(CA.deviceName) ?? "No output device",
            volume: device.flatMap(CA.outputVolume),
            muted: device.flatMap(CA.outputMuted)
        )
        if state != output { output = state }

        reconcile()
    }

    private func effectiveGain(_ key: String) -> Float {
        if mutedKeys.contains(key) { return 0 }
        let app = Float(volume(for: key))
        let all = Float(master)
        return app * app * all * all
    }

    private func hasCustomSetting(_ key: String) -> Bool {
        volumes[key] != nil || mutedKeys.contains(key)
    }

    /// Nothing is tapped while the effective gain is 100%. Below that, an app is tapped when it has its own
    /// setting, is playing, or already has a tap (so a paused app keeps its tap and does not flap).
    private func reconcile() {
        guard let device = CA.defaultOutputDevice(), let outputUID = CA.deviceUID(device) else {
            stopAll()
            return
        }

        for (key, group) in groups {
            let gain = effectiveGain(key)
            if gain >= 0.999 {
                controllers.removeValue(forKey: key)?.stop()
                continue
            }
            guard controllers[key] != nil || group.playing || hasCustomSetting(key) else { continue }

            let ids = group.objectIDs.sorted()
            if let controller = controllers[key], controller.processObjectIDs == ids, controller.outputUID == outputUID {
                controller.setGain(gain)
                continue
            }

            controllers.removeValue(forKey: key)?.stop()
            if let failed = lastFailure[key], Date().timeIntervalSince(failed) < 3 { continue }
            do {
                controllers[key] = try AppTapController(key: key, processObjectIDs: ids, outputUID: outputUID, gain: gain)
                lastFailure[key] = nil
                statusMessage = nil
            } catch {
                lastFailure[key] = Date()
                statusMessage = "\(group.info.name): \(error)"
            }
        }

        for key in Array(controllers.keys) where groups[key] == nil {
            controllers.removeValue(forKey: key)?.stop()
        }
    }

    private func persist() {
        guard persistsChanges else { return }
        defaults.set(volumes, forKey: "volumes")
        defaults.set(Array(mutedKeys), forKey: "muted")
        defaults.set(master, forKey: "master")
    }

    // MARK: Self test (`DBoss --test <volume> <seconds>`)

    private func runSelfTest(volume: Double, seconds: Int) {
        persistsChanges = false
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            let playing = rows.filter(\.isPlaying)
            print("playing: \(playing.map { "\($0.name) [\($0.id)]" })")
            print("all groups: \(groups.map { "\($0.key)=\($0.value.objectIDs.count) obj, playing=\($0.value.playing)" })")
            for row in playing { setVolume(volume, for: row.id) }
            print("applied volume \(volume) (gain \(volume * volume)); status: \(statusMessage ?? "ok")")
            fflush(stdout)
            for second in 1...seconds {
                try? await Task.sleep(for: .seconds(1))
                let peaks = controllers.map { "\($0.key)=\(String(format: "%.4f", $0.value.outputPeak))" }
                print("t+\(second)s peaks: \(peaks) status: \(statusMessage ?? "ok")")
                fflush(stdout)
            }
            stopAll()
            NSApplication.shared.terminate(nil)
        }
    }
}
