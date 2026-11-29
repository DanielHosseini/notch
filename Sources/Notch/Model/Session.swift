import Foundation

// MARK: - Model

enum Phase: String, Codable { case working, waiting, done }

// How things are overall, shown by Nib and the menu bar icon: someone waits, else someone
// works, else a finished turn you haven't opened, else nothing.
enum Mood { case idle, busy, alert, happy }

struct Session: Identifiable, Codable {
    let id: String
    var cwd = ""
    var repo: String?
    var worktree: String?    // set when cwd is a linked git worktree
    var branch: String?
    var task: String?
    var phase = Phase.working
    var waitingText: String?
    var activity: String?    // what it's doing right now: "Editing main.swift", "Thinking…"
    var ctx: Double?
    var subagents = 0
    var terminal: String?    // herdr-core terminal id (HC_TERMINAL_ID)
    var termProgram: String? // TERM_PROGRAM
    var transcript: String?  // transcript_path, for Claude's own title when there's no prompt yet
    var created = Date()     // stable sort key: rows don't jump around while you aim
    var updated = Date()
    var turnStart: Date?     // when the current prompt was sent: the row counts up from here
    var finishedAt: Date?    // when the last turn ended: the row shows this time, not a counter
    var unseen = false
    var project: String { repo ?? (cwd as NSString).lastPathComponent }
}

struct Approval: Identifiable {
    enum Kind { case permission, plan, question }
    let id = UUID()
    let session: String
    let kind: Kind
    let tool: String
    let summary: String
    let input: [String: Any]
    let reply: (String) -> Void // writes the HTTP response the hook is waiting on
    // Worked out once here, not in the card's body: the panel redraws on every hook event and
    // statusline tick, and a big Write's diff or JSON took real time on the main thread each time.
    let tooBig: Bool
    let diff: (file: String, note: String?, lines: [DiffLine])?
    let detail: (text: AttributedString, rows: Int)? // a permission that isn't a file edit

    init(session: String, kind: Kind, tool: String, summary: String, input: [String: Any], reply: @escaping (String) -> Void) {
        self.session = session; self.kind = kind; self.tool = tool; self.summary = summary; self.input = input; self.reply = reply
        tooBig = ((try? JSONSerialization.data(withJSONObject: input))?.count ?? 0) > Self.maxReview
        diff = kind == .permission && !tooBig ? toolDiff(tool, input) : nil
        detail = kind == .permission && !tooBig && diff == nil ? Self.detail(tool, summary, input) : nil
    }

    // Bash: the command. Tools whose one field says it all: that field. Anything else (MCP tools...):
    // the whole input, because a single `command` or `url` key can hide what the other fields do.
    private static func detail(_ tool: String, _ summary: String, _ input: [String: Any]) -> (AttributedString, Int) {
        let text: String
        switch tool {
        case "Bash": text = revealed(input["command"] as? String ?? "", lines: true)
        case "Read", "WebFetch", "Glob", "Grep": text = revealed(summary, lines: true)
        default:
            let d = try? JSONSerialization.data(withJSONObject: input, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            text = revealed(d.map { String(decoding: $0, as: UTF8.self) } ?? summary, lines: true)
        }
        // Rough wrapped height at ~56 monospaced characters a row.
        let rows = text.split(separator: "\n", omittingEmptySubsequences: false).reduce(0) { $0 + max(1, ($1.count + 55) / 56) }
        return (tool == "Bash" ? highlightCommand(text) : AttributedString(text), rows)
    }

    // Bigger than this can't be reviewed on a card (and would stall layout): only Deny / In terminal.
    static let maxReview = 200_000

    var waitingText: String { kind == .question ? summary : kind == .plan ? "Plan ready for review" : "Wants to run \(tool)" }
}

struct Limit: Equatable { var pct: Double; var resets: Date? }
