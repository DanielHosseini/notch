import Foundation
import IOKit.pwr_mgt

// Who, if anyone, is keeping the Mac awake on purpose: Amphetamine and friends, or a
// `caffeinate` you started. Claude Code runs its own `caffeinate -i` while it works, so a
// caffeinate whose parent is `claude` doesn't count.
func keepAwakeApp() -> String? {
    var raw: Unmanaged<CFDictionary>?
    guard IOPMCopyAssertionsByProcess(&raw) == kIOReturnSuccess,
          let byPid = raw?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return nil }
    let keepers = ["Amphetamine", "KeepingYouAwake", "Caffeine", "Theine", "Lungo", "Owly", "Jolt of Caffeine"]
    for (pid, assertions) in byPid {
        let preventsSleep = assertions.contains {
            let t = $0["AssertType"] as? String ?? ""
            return t.hasPrefix("PreventUserIdle") || t == "PreventSystemSleep" || t == "NoIdleSleepAssertion"
        }
        guard preventsSleep else { continue }
        let name = assertions.first?["Process Name"] as? String ?? processName(pid.int32Value) ?? ""
        if let k = keepers.first(where: { name.localizedCaseInsensitiveContains($0) }) { return k }
        if name == "caffeinate", !isClaude(parentPID(pid.int32Value)) { return "caffeinate" }
    }
    return nil
}

private func kinfo(_ pid: pid_t) -> kinfo_proc? {
    var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride
    var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
    guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
    return info
}

// Claude Code's process is named after its version ("2.1.332"), so match on the executable path
// (~/.local/share/claude/versions/…, or a `claude` binary anywhere).
private func isClaude(_ pid: pid_t) -> Bool {
    guard pid > 0 else { return false }
    var buf = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
    guard proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 else { return false }
    let path = String(cString: buf).lowercased()
    return path.contains("/claude/") || path.hasSuffix("/claude")
}

private func parentPID(_ pid: pid_t) -> pid_t { kinfo(pid)?.kp_eproc.e_ppid ?? 0 }

private func processName(_ pid: pid_t) -> String? {
    guard pid > 0, var info = kinfo(pid) else { return nil }
    return withUnsafePointer(to: &info.kp_proc.p_comm) {
        $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXCOMLEN) + 1) { String(cString: $0) }
    }
}

// Calls `onChange` (on the main thread) with the keep-awake app. Polls every 5 s: macOS doesn't post
// com.apple.system.powermanagement.assertions(.anychange) for every new assertion (Amphetamine
// starting while powerd already holds one posts nothing). The check is a call into powerd plus a
// sysctl per process, so it runs off the main thread.
final class KeepAwakeWatcher {
    private let timer: DispatchSourceTimer
    init(onChange: @escaping (String?) -> Void) {
        timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        timer.schedule(deadline: .now(), repeating: 5, leeway: .seconds(2))
        timer.setEventHandler { let app = keepAwakeApp(); DispatchQueue.main.async { onChange(app) } }
        timer.resume()
    }
    deinit { timer.cancel() }
}
