import AppKit
import Darwin

struct AppInfo {
    let key: String
    let name: String
    let icon: NSImage?
}

/// Maps an audio-producing process to the user-facing app that owns it, so that
/// helper processes (browser GPU/renderer processes etc.) share one slider with their app.
@MainActor
final class AppResolver {
    private typealias ResponsibleFn = @convention(c) (pid_t) -> pid_t

    private let responsibleFn: ResponsibleFn? = {
        guard let symbol = dlsym(dlopen(nil, RTLD_LAZY), "responsibility_get_pid_responsible_for_pid") else { return nil }
        return unsafeBitCast(symbol, to: ResponsibleFn.self)
    }()

    private var cache: [pid_t: AppInfo] = [:]

    func resolve(pid: pid_t) -> AppInfo {
        if let cached = cache[pid] { return cached }
        let info = compute(pid)
        cache[pid] = info
        return info
    }

    func prune(keeping pids: Set<pid_t>) {
        cache = cache.filter { pids.contains($0.key) }
    }

    private func compute(_ pid: pid_t) -> AppInfo {
        var candidates: [pid_t] = []
        if let responsible = responsibleFn?(pid), responsible > 1 { candidates.append(responsible) }
        candidates.append(pid)
        var current = pid
        for _ in 0..<6 {
            current = parent(of: current)
            if current <= 1 { break }
            candidates.append(current)
        }

        for candidate in candidates {
            guard let app = NSRunningApplication(processIdentifier: candidate),
                  let bundleID = app.bundleIdentifier,
                  app.activationPolicy != .prohibited
            else { continue }
            return AppInfo(key: bundleID, name: app.localizedName ?? bundleID, icon: app.icon)
        }

        let name = processName(pid) ?? "pid \(pid)"
        return AppInfo(key: "proc:\(name)", name: name, icon: nil)
    }

    private func parent(of pid: pid_t) -> pid_t {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return 0 }
        return pid_t(info.pbi_ppid)
    }

    private func processName(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 256)
        guard proc_name(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(cString: buffer)
    }
}
