import Foundation

// Facts about a session that hooks don't carry, read from what Claude Code leaves on disk:
// ~/.claude/sessions/<pid>.json maps each running session to its process, and that process's
// environment says which herdr terminal it runs in. Lets rows the notch only discovered from a
// statusline (or restored after a restart) still focus the right pane, and drop when they exit.

// Running sessions: session id → pid. nil when the registry can't be read (older Claude Code),
// so callers can tell "nothing running" from "don't know".
func runningClaudeSessions() -> [String: pid_t]? {
    let dir = (NSHomeDirectory() as NSString).appendingPathComponent(".claude/sessions")
    guard let files = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return nil }
    var out: [String: pid_t] = [:]
    for f in files where f.hasSuffix(".json") {
        guard let d = FileManager.default.contents(atPath: dir + "/" + f),
              let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
              let sid = j["sessionId"] as? String, let pid = (j["pid"] as? NSNumber)?.int32Value,
              kill(pid, 0) == 0 || errno == EPERM else { continue } // a stale file from a crash
        out[sid] = pid
    }
    return out
}

// Environment of one of our own processes (KERN_PROCARGS2: argc, exec path, argv, then env).
func environment(of pid: pid_t) -> [String: String] {
    var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
    var size = 0
    guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return [:] }
    var buf = [UInt8](repeating: 0, count: size)
    guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0 else { return [:] }
    let argc = Int(buf.withUnsafeBytes { $0.load(as: Int32.self) })
    let strings = buf[4..<size].split(separator: 0).map { String(decoding: $0, as: UTF8.self) }
    var env: [String: String] = [:]
    for s in strings.dropFirst(1 + argc) { // skip exec path and argv
        guard let eq = s.firstIndex(of: "=") else { continue }
        env[String(s[..<eq])] = String(s[s.index(after: eq)...])
    }
    return env
}

// Claude Code's own title for a session ("Admin editing of member profiles"): the last
// ai-title record, looked for in the transcript's final 512 KB.
func aiTitle(transcript path: String) -> String? {
    guard let h = FileHandle(forReadingAtPath: path) else { return nil }
    defer { try? h.close() }
    let end = (try? h.seekToEnd()) ?? 0
    try? h.seek(toOffset: end > 512 << 10 ? end - (512 << 10) : 0)
    guard let data = try? h.readToEnd() else { return nil }
    for line in data.split(separator: UInt8(ascii: "\n")).reversed()
    where line.count < 4096 && line.starts(with: Data("{\"type\":\"ai-title\"".utf8)) {
        if let j = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any], let t = j["aiTitle"] as? String { return t }
    }
    return nil
}
