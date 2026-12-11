import AppKit
import Combine

final class Store: ObservableObject {
    @Published var sessions: [String: Session] = [:] { didSet { scheduleSave() } }
    @Published var approvals: [Approval] = []
    @Published var fiveHour: Limit?
    @Published var weekly: Limit?
    // Opening the panel sweeps out sessions whose process is gone, so a pane you just closed
    // isn't listed (the 60 s timer alone left them up to a minute).
    @Published var hovering = false { didSet { if hovering, !oldValue { prune() } } }
    @Published var keepAwake: String?  // "Amphetamine", "caffeinate", … while something keeps the Mac awake on purpose
    @Published var showTokens = false
    @Published var visible = UserDefaults.standard.object(forKey: "visible") as? Bool ?? true
    var sounds: Bool { UserDefaults.standard.object(forKey: "sounds") as? Bool ?? true }

    func play(_ name: String) { if sounds { NSSound(named: name)?.play() } }

    // Requests don't force the panel open: the closed notch names who's waiting, you hover to answer.
    var expanded: Bool { hovering }
    var working: Int { sessions.values.filter { $0.phase == .working }.count }
    var waiting: Int { sessions.values.filter { $0.phase == .waiting }.count }
    // A finished turn waits for your reply, like herdr's "Finished": it stays flagged until you
    // open the session, prompt it again, or clear it. Glancing at the panel doesn't count.
    var unseen: Bool { sessions.values.contains { $0.unseen } }
    var unseenCount: Int { sessions.values.filter(\.unseen).count }
    var mood: Mood { waiting > 0 ? .alert : working > 0 ? .busy : unseen ? .happy : .idle }
    // Who to name in the closed notch when nothing waits: the most recently finished.
    var doneName: String? {
        sessions.values.filter(\.unseen).max { ($0.finishedAt ?? $0.updated) < ($1.finishedAt ?? $1.updated) }?.project
    }
    // Who to name in the closed notch: the oldest open request, else any waiting session.
    var waitingName: String? {
        (approvals.first.flatMap { sessions[$0.session] } ?? sorted.first { $0.phase == .waiting })?.project
    }
    // Waiting, then working, then finished and not yet opened, then the rest; newest first within each. Not by last activity:
    // that would reshuffle rows under the pointer on every tool call.
    var sorted: [Session] {
        func rank(_ s: Session) -> Int { s.phase == .waiting ? 0 : s.phase == .working ? 1 : s.unseen ? 2 : 3 }
        return sessions.values.sorted { (rank($0), $1.created, $0.id) < (rank($1), $0.created, $1.id) }
    }

    // Cleared from the list by hand. Their statusline doesn't bring them back; a hook event
    // (you prompt them again) does.
    private var cleared = Set<String>()
    var finished: Int { sessions.values.filter { $0.phase == .done && $0.subagents == 0 }.count }
    func clearFinished() {
        for s in sessions.values where s.phase == .done && s.subagents == 0 { remove(s.id) }
    }
    // One row, by hand (its ✕). Any open card for it goes back to the terminal.
    func remove(_ id: String) {
        approvals.filter { $0.session == id }.forEach(pass)
        cleared.insert(id)
        sessions[id] = nil
    }

    // `hold`: the request came from a hook entry with a long timeout (`/event?hold=1`), so it may
    // be kept open until the user answers. Everything else is answered immediately.
    func event(_ j: [String: Any], term: String?, prog: String?, hold: Bool, reply: @escaping (String) -> Void) {
        guard let sid = j["session_id"] as? String, let name = j["hook_event_name"] as? String else { return reply("") }
        let isNew = sessions[sid] == nil
        // A row cleared by hand comes back only when you prompt it or it needs you, not on the
        // background events an idle session still sends (away summaries, subagents).
        if cleared.contains(sid) {
            guard name == "UserPromptSubmit" || name == "PermissionRequest" else { return reply("") }
            cleared.remove(sid)
        }
        var s = sessions[sid] ?? Session(id: sid)
        // Subagents share the session id: while a card is open their tool events must not
        // flip the row back to "working".
        // Answered in the terminal: Claude Code may keep the hook open until its timeout, so a card
        // whose tool then ran, or a turn that moved on, is stale. Drop it.
        if name == "PostToolUse" || name == "PostToolUseFailure", let input = j["tool_input"] as? NSDictionary,
           let a = approvals.first(where: { $0.session == sid && $0.tool == j["tool_name"] as? String && input.isEqual(to: $0.input) }) {
            a.reply(""); drop(a.id, answered: true)
        } else if name == "UserPromptSubmit" || name == "Stop" {
            approvals.filter { $0.session == sid }.forEach(pass)
        }
        let held = approvals.contains { $0.session == sid }
        if let c = j["cwd"] as? String, c != s.cwd {
            s.cwd = c
            lookupGit(sid, c)
        }
        if let term { s.terminal = term }
        if let prog { s.termProgram = prog }
        if let t = j["transcript_path"] as? String { s.transcript = t }
        s.updated = Date()
        var answerNow = true
        // A session first heard of mid-flight starts idle; prompt and tool events below mark it
        // working. Otherwise a stray event (subagent, background summary) leaves a row spinning.
        if isNew { s.phase = .done }

        switch name {
        case "SessionStart": break
        case "SessionEnd":
            approvals.filter { $0.session == sid }.forEach(pass)
            sessions[sid] = nil
            return reply("")
        case "UserPromptSubmit":
            s.task = (j["prompt"] as? String).map { String($0.prefix(120)) }
            s.phase = .working; s.waitingText = nil; s.unseen = false; s.activity = "Thinking…"
            s.turnStart = Date(); s.finishedAt = nil
        case "PreToolUse":
            // AskUserQuestion: notify only. The question stays in the terminal (answered right away, so
            // Claude Code shows it at once); its PostToolUse marks the row working again.
            if j["tool_name"] as? String == "AskUserQuestion" {
                guard !hold else { return reply("") } // the held copy from an install older than this
                let qs = (j["tool_input"] as? [String: Any])?["questions"] as? [[String: Any]]
                s.phase = .waiting
                s.waitingText = String(((qs?.first?["question"] as? String) ?? "Has a question").prefix(200))
                play("Ping")
            } else {
                if !held { s.phase = .working; s.waitingText = nil }
                s.activity = describe(j["tool_name"] as? String ?? "", j["tool_input"] as? [String: Any] ?? [:])
            }
        case "PostToolUse", "PostToolUseFailure":
            if s.activity == "Thinking…", held || (s.phase == .working && s.waitingText == nil) { return reply("") } // hot path
            if !held { s.phase = .working; s.waitingText = nil }
            s.activity = "Thinking…"
        case "SubagentStart": s.subagents += 1
        case "SubagentStop": s.subagents = max(0, s.subagents - 1)
        case "Stop":
            // Background subagents keep running after the turn ends; their SubagentStop still comes.
            s.phase = .done; s.waitingText = nil; s.unseen = true; s.activity = nil; s.finishedAt = Date()
            play("Glass")
        case "PermissionRequest":
            let tool = j["tool_name"] as? String ?? "?"
            let input = j["tool_input"] as? [String: Any] ?? [:]
            // A question stays in the terminal (its PreToolUse already flagged the row): no card.
            if tool == "AskUserQuestion" { return reply("") }
            let isPlan = tool == "ExitPlanMode"
            let summary = isPlan ? (input["plan"] as? String ?? "Plan ready")
                : (input["command"] ?? input["file_path"] ?? input["url"] ?? input["pattern"]).map { "\($0)" }
                    ?? String(describing: input).prefix(200).description
            let a = Approval(session: sid, kind: isPlan ? .plan : .permission, tool: isPlan ? "Plan" : tool,
                             summary: summary, input: input, reply: reply)
            s.phase = .waiting; s.waitingText = a.waitingText
            play("Ping")
            // Hidden notch: nobody can click Approve, so let the terminal ask as usual.
            // PermissionRequest has a single hook entry, so it's held with or without `hold`.
            if visible {
                answerNow = false
                approvals.append(a)
            }
        default: break
        }
        sessions[sid] = s
        if answerNow { reply("") }
    }

    // Statusline payload: per-session context and account-wide rate limits.
    func status(_ j: [String: Any], term: String? = nil, prog: String? = nil) {
        // A session the notch never heard start (it was running before the app launched):
        // its statusline still refreshes, so pick it up here, as idle.
        // Only if it did something in the last 10 minutes: after the app restarts (which forgets
        // what was cleared) every idle session in every pane refreshes its statusline too.
        if let sid = j["session_id"] as? String, sessions[sid] == nil, !cleared.contains(sid),
           let cwd = (j["workspace"] as? [String: Any])?["current_dir"] as? String ?? j["cwd"] as? String,
           let t = j["transcript_path"] as? String,
           let mod = (try? FileManager.default.attributesOfItem(atPath: t))?[.modificationDate] as? Date,
           mod > Date().addingTimeInterval(-600) {
            var s = Session(id: sid)
            s.cwd = cwd
            s.phase = .done
            s.transcript = j["transcript_path"] as? String
            sessions[sid] = s
            lookupGit(sid, cwd)
            enrich(sid, transcript: j["transcript_path"] as? String)
        }
        if let sid = j["session_id"] as? String, sessions[sid] != nil {
            // Sessions found here never sent a hook, so this is how click-to-focus learns their terminal.
            if let term, sessions[sid]?.terminal != term { sessions[sid]?.terminal = term }
            if let prog, sessions[sid]?.termProgram != prog { sessions[sid]?.termProgram = prog }
            let c = (j["context_window"] as? [String: Any])?["used_percentage"] as? Double
            if sessions[sid]?.ctx != c { sessions[sid]?.ctx = c }
        }
        let rl = j["rate_limits"] as? [String: Any]
        func limit(_ k: String) -> Limit? {
            guard let d = rl?[k] as? [String: Any], let p = d["used_percentage"] as? Double else { return nil }
            return Limit(pct: p, resets: (d["resets_at"] as? Double).map { Date(timeIntervalSince1970: $0) })
        }
        if let l = limit("five_hour"), l != fiveHour { fiveHour = l }
        if let l = limit("seven_day"), l != weekly { weekly = l }
    }

    func decide(_ a: Approval, allow: Bool) {
        let denyMessage = a.kind == .plan
            ? "The user wants to keep planning. Ask what they want changed before continuing."
            : "Denied from the notch"
        let decision: [String: Any] = allow
            ? ["behavior": "allow", "updatedInput": a.input] // ExitPlanMode ignores an allow without it
            : ["behavior": "deny", "message": denyMessage]
        respond(a, ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]])
    }

    private func respond(_ a: Approval, _ out: [String: Any]) {
        haptic()
        a.reply(String(data: try! JSONSerialization.data(withJSONObject: out), encoding: .utf8)!)
        drop(a.id, answered: true)
    }

    // Hand the prompt back to the terminal's own dialog. The session still waits on you there.
    func pass(_ a: Approval) {
        a.reply("")
        drop(a.id)
    }

    // Removes a card. Only an answer from the notch means the agent is working again; when the
    // card is handed back or the hook gave up, the terminal is now the one asking.
    func drop(_ id: UUID, answered: Bool = false) {
        guard let a = approvals.first(where: { $0.id == id }) else { return }
        approvals.removeAll { $0.id == id }
        if let next = approvals.first(where: { $0.session == a.session }) {
            sessions[a.session]?.waitingText = next.waitingText // still waiting, on the next card
        } else if answered {
            sessions[a.session]?.phase = .working
            sessions[a.session]?.waitingText = nil
            sessions[a.session]?.activity = "Thinking…"
        }
    }

    func open(_ s: Session) {
        sessions[s.id]?.unseen = false
        guard !Self.isTest else { return focus(s) }
        // A pane closed since the last sweep: there's nothing to focus, so drop the row instead.
        // The registry is read off the main thread (one file per running session).
        DispatchQueue.global(qos: .userInitiated).async {
            let gone = runningClaudeSessions().map { $0[s.id] == nil } ?? false
            DispatchQueue.main.async { if gone { self.sessions[s.id] = nil } else { self.focus(s) } }
        }
    }

    private func focus(_ s: Session) {
        if let t = s.terminal {
            run(NSHomeDirectory() + "/.local/bin/herdr-app", ["do", "agent.focus", "--terminal", t])
            run("/usr/bin/open", ["-b", "dev.herdr.app"])
        } else {
            let app = ["ghostty": "Ghostty", "iTerm.app": "iTerm", "vscode": "Visual Studio Code",
                       "Apple_Terminal": "Terminal", "WarpTerminal": "Warp"][s.termProgram ?? ""] ?? "Terminal"
            run("/usr/bin/open", ["-a", app])
        }
    }

    // Drops sessions whose Claude process is gone (a closed pane sends no SessionEnd), and
    // anything silent for 12 h. Every minute and whenever the panel opens, on a background queue.
    // A session heard from in the last 10 s is kept: its registry file may not be written yet.
    func prune() {
        DispatchQueue.global(qos: .utility).async {
            let running = Self.isTest ? nil : runningClaudeSessions()
            DispatchQueue.main.async {
                let cutoff = Date().addingTimeInterval(-12 * 3600), recent = Date().addingTimeInterval(-10)
                let kept = self.sessions.filter { id, s in
                    s.updated > cutoff && (running == nil || running![id] != nil || s.updated > recent)
                }
                if kept.count != self.sessions.count { self.sessions = kept }
            }
        }
    }

    // For sessions known without a hook (found via the statusline, or restored): which herdr pane
    // they run in, from their process's environment, and Claude's title for them as the task.
    func enrich(_ sid: String, transcript: String?) {
        // Claude names the folder after the cwd with every non-alphanumeric character as "-".
        let cwd = sessions[sid]?.cwd ?? ""
        let transcript = transcript ?? (cwd.isEmpty ? nil : NSHomeDirectory() + "/.claude/projects/"
            + String(cwd.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" }) + "/\(sid).jsonl")
        DispatchQueue.global(qos: .utility).async {
            let env = runningClaudeSessions()?[sid].map(environment(of:)) ?? [:]
            let term = env["HC_TERMINAL_ID"].flatMap(Server.terminalID), prog = env["TERM_PROGRAM"]
            let title = transcript.flatMap(aiTitle(transcript:))
            DispatchQueue.main.async {
                guard var s = self.sessions[sid] else { return }
                if s.terminal == nil { s.terminal = term }
                if s.termProgram == nil { s.termProgram = prog }
                if s.task == nil, let title { s.task = String(title.prefix(120)) }
                self.sessions[sid] = s
            }
        }
    }

    func lookupGit(_ sid: String, _ cwd: String) {
        DispatchQueue.global().async {
            let g = gitInfo(cwd)
            DispatchQueue.main.async {
                self.sessions[sid]?.repo = g?.repo
                self.sessions[sid]?.worktree = g?.worktree
                self.sessions[sid]?.branch = g?.branch
            }
        }
    }

    // MARK: Persistence
    // Sessions survive an app restart, so a long-running session still shows after an update
    // or a crash. Written at most every 2 s, private to the user (prompts are in there).

    // Test copies (NOTCH_PORT set) send fake sessions with no process behind them: never sweep those.
    static let isTest = ProcessInfo.processInfo.environment["NOTCH_PORT"] != nil

    // Test copies (NOTCH_PORT set) don't touch the real file unless given their own via NOTCH_STATE.
    static let saveURL: URL? = {
        let env = ProcessInfo.processInfo.environment
        if let p = env["NOTCH_STATE"] { return URL(fileURLWithPath: p) }
        if env["NOTCH_PORT"] != nil { return nil }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Notch/sessions.json")
    }()
    private var saveQueued = false

    private func scheduleSave() {
        guard !saveQueued, let url = Self.saveURL else { return }
        saveQueued = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            self.saveQueued = false
            guard let data = try? JSONEncoder().encode(Array(self.sessions.values)) else { return }
            DispatchQueue.global(qos: .utility).async {
                try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                         attributes: [.posixPermissions: 0o700])
                try? data.write(to: url, options: .atomic)
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            }
        }
    }

    // Restored sessions come back idle: whatever they were doing while the app was down is
    // unknown, and their next hook event sets the real state. Anything older than 12 h is dropped.
    func restore() {
        guard let url = Self.saveURL, let data = try? Data(contentsOf: url),
              let saved = try? JSONDecoder().decode([Session].self, from: data) else { return }
        let cutoff = Date().addingTimeInterval(-12 * 3600)
        for var s in saved where s.updated > cutoff && sessions[s.id] == nil {
            if s.phase != .done { s.phase = .done; s.finishedAt = s.finishedAt ?? s.updated }
            s.waitingText = nil; s.activity = nil; s.subagents = 0
            sessions[s.id] = s
            if s.terminal == nil || s.task == nil { enrich(s.id, transcript: s.transcript) }
        }
        prune()
    }
}
