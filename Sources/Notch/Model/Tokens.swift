import Combine
import Foundation

// MARK: - Token history (read from Claude Code transcripts)

// Sums `message.usage` from ~/.claude/projects/**/*.jsonl per local day and project.
// Incremental: each file is read from where the last scan stopped, so only the first
// scan is slow (it skips files untouched for 31+ days).
final class Tokens: ObservableObject {
    struct Usage { var total = 0; var output = 0 }
    @Published private(set) var days: [String: [String: Usage]] = [:] // "yyyy-MM-dd" -> project -> usage
    @Published private(set) var hours: [String: [Int]] = [:] // "yyyy-MM-dd" -> 24 hourly totals
    @Published private(set) var scanning = false

    private var offsets: [String: UInt64] = [:]
    // Hashes of message.id + requestId, by day: streamed replies repeat their usage on every line, and
    // a resumed session copies earlier messages into its new file. 8 bytes each instead of a
    // ~100-byte string, and days outside the window are dropped with the totals (was ~90 MB).
    private var seen: [String: Set<Int>] = [:]
    private var acc: [String: [String: Usage]] = [:]
    private var oldest = "" // day key: lines before this are skipped
    private var hourAcc: [String: [Int]] = [:]
    private let queue = DispatchQueue(label: "notch.tokens", qos: .utility)

    static let dayKey: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX"); return f
    }()

    func refresh() {
        guard !scanning else { return }
        scanning = true
        queue.async {
            self.scan()
            let snapshot = self.acc, hourly = self.hourAcc
            DispatchQueue.main.async { self.days = snapshot; self.hours = hourly; self.scanning = false }
            // Forget days that fell out of the 30-day window.
            let oldest = Self.dayKey.string(from: Date().addingTimeInterval(-32 * 86400))
            self.acc = self.acc.filter { $0.key >= oldest }
            self.hourAcc = self.hourAcc.filter { $0.key >= oldest }
            self.seen = self.seen.filter { $0.key >= oldest }
        }
    }

    private func scan() {
        // NOTCH_PROJECTS (dev): read transcripts from another folder, e.g. fake ones for screenshots.
        let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["NOTCH_PROJECTS"] ?? NSHomeDirectory() + "/.claude/projects")
        let cutoff = Date().addingTimeInterval(-31 * 86400)
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let usageTag = Data("\"usage\"".utf8)
        oldest = Self.dayKey.string(from: Date().addingTimeInterval(-32 * 86400))
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey]
        guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys)) else { return }
        for case let url as URL in files where url.pathExtension == "jsonl" {
            // Regular files only: a symlink to /dev/zero or a FIFO named *.jsonl would never end or never return.
            guard let v = try? url.resourceValues(forKeys: keys), v.isRegularFile == true,
                  let mod = v.contentModificationDate, mod > cutoff, let h = try? FileHandle(forReadingFrom: url) else { continue }
            defer { try? h.close() }
            var offset = offsets[url.path] ?? 0
            try? h.seek(toOffset: offset)
            var carry = Data()
            // 4 MB at a time, so memory stays flat no matter how big a transcript is.
            // The read happens inside the pool too, or every chunk lives until the scan ends.
            while autoreleasepool(invoking: { () -> Bool in
                guard let chunk = try? h.read(upToCount: 4 << 20), !chunk.isEmpty else { return false }
                carry.append(chunk)
                guard let lastNL = carry.lastIndex(of: UInt8(ascii: "\n")) else {
                    // A line this long isn't a transcript entry: skip it rather than grow without bound.
                    if carry.count > 64 << 20 { offset += UInt64(carry.count); carry = Data() }
                    return true
                }
                let whole = carry[carry.startIndex...lastNL]
                offset += UInt64(whole.count) // only whole lines; a half-written one waits for next time
                for line in whole.split(separator: UInt8(ascii: "\n")) where line.range(of: usageTag) != nil {
                    add(line, iso)
                }
                carry = Data(carry[(lastNL + 1)...])
                return true
            }) {}
            offsets[url.path] = offset
        }
    }

    // Pulls the few fields we need straight out of the bytes. Full JSON parsing of these
    // lines (they carry whole messages) cost ~1 GB of memory on a big transcript folder.
    private func add(_ line: Data, _ iso: ISO8601DateFormatter) {
        func string(after key: String) -> String? {
            guard let r = line.range(of: Data(key.utf8)),
                  let end = line[r.upperBound...].firstIndex(of: UInt8(ascii: "\"")) else { return nil }
            return String(decoding: line[r.upperBound..<end], as: UTF8.self)
        }
        guard let u0 = line.range(of: Data("\"usage\":{".utf8)) else { return }
        var depth = 0, end = u0.upperBound - 1
        for i in (u0.upperBound - 1)..<line.endIndex {
            if line[i] == UInt8(ascii: "{") { depth += 1 } else if line[i] == UInt8(ascii: "}") { depth -= 1; if depth == 0 { end = i; break } }
        }
        guard let u = (try? JSONSerialization.jsonObject(with: line[(u0.upperBound - 1)...end])) as? [String: Any],
              u["input_tokens"] != nil,
              let ts = string(after: "\"timestamp\":\"").flatMap(iso.date(from:)) else { return }
        // Only Claude's own replies. Agent tool results (user lines) also carry a usage object,
        // but those tokens are already counted from the subagent's transcript.
        guard line.range(of: Data("\"type\":\"assistant\"".utf8)) != nil,
              let msg = string(after: "\"id\":\"msg_") else { return }
        let day = Self.dayKey.string(from: ts)
        guard day >= oldest else { return } // outside the window: it would be dropped anyway
        var key = Hasher()
        key.combine(msg); key.combine(string(after: "\"requestId\":\""))
        guard seen[day, default: []].insert(key.finalize()).inserted else { return }
        func n(_ k: String) -> Int { u[k] as? Int ?? 0 }
        let out = n("output_tokens")
        let total = n("input_tokens") + n("cache_creation_input_tokens") + n("cache_read_input_tokens") + out
        let project = Self.project(string(after: "\"cwd\":\""))
        acc[day, default: [:]][project, default: Usage()].total += total
        acc[day, default: [:]][project, default: Usage()].output += out
        hourAcc[day, default: Array(repeating: 0, count: 24)][Calendar.current.component(.hour, from: ts)] += total
    }

    // Agent worktrees live under <repo>/.claude/worktrees/<name>: count them toward the repo.
    static func project(_ cwd: String?) -> String {
        guard let cwd else { return "other" }
        if let r = cwd.range(of: "/.claude/worktrees/") { return (String(cwd[..<r.lowerBound]) as NSString).lastPathComponent }
        return (cwd as NSString).lastPathComponent
    }

    // Days in the window, oldest first, with per-project sums.
    func window(_ n: Int) -> (days: [(String, Int)], projects: [(String, Usage)]) {
        let cal = Calendar.current, now = Date() // one clock read, so midnight can't split the window
        var dayTotals: [(String, Int)] = [], projects: [String: Usage] = [:]
        for i in stride(from: n - 1, through: 0, by: -1) {
            let key = Self.dayKey.string(from: cal.date(byAdding: .day, value: -i, to: now)!)
            let d = days[key] ?? [:]
            dayTotals.append((key, d.values.reduce(0) { $0 + $1.total }))
            for (p, u) in d { projects[p, default: Usage()].total += u.total; projects[p, default: Usage()].output += u.output }
        }
        return (dayTotals, projects.sorted { $0.value.total > $1.value.total })
    }

    // Hourly totals for the last n days, oldest first, ending at the current hour.
    func hourly(_ n: Int) -> [Int] {
        let cal = Calendar.current, now = Date()
        var out: [Int] = []
        for i in stride(from: n - 1, through: 0, by: -1) {
            let key = Self.dayKey.string(from: cal.date(byAdding: .day, value: -i, to: now)!)
            out += hours[key] ?? Array(repeating: 0, count: 24)
        }
        return Array(out.prefix(out.count - (23 - cal.component(.hour, from: now))))
    }
}

func compact(_ n: Int) -> String {
    switch n {
    case 1_000_000_000...: return String(format: "%.1fB", Double(n) / 1e9)
    case 1_000_000...: return String(format: "%.1fM", Double(n) / 1e6)
    case 1_000...: return String(format: "%.0fK", Double(n) / 1e3)
    default: return "\(n)"
    }
}
