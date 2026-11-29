import SwiftUI

// One card per open request. Permission: Deny / Approve. Plan: the plan text, Keep planning / Approve.
// Question: the options as buttons; a single single-choice question sends on click.
// Everything shown comes from `a.input`, the exact input an Approve sends back, passed through `revealed`.
struct RequestCard: View {
    let a: Approval
    @ObservedObject var store: Store
    let project: String
    @State private var picked: [String: [String]] = [:]
    // When the card appeared, moved, or the panel opened. Clicks in the next moment are ignored, so a card
    // that slides up when the one above it goes (or appears under the pointer) can't take a click aimed elsewhere.
    @State private var shownAt = Date()
    var slot: Int? { store.approvals.firstIndex { $0.id == a.id } }
    var settled: Bool { Date().timeIntervalSince(shownAt) > 0.6 }

    var questions: [[String: Any]] { a.input["questions"] as? [[String: Any]] ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                PulseDot()
                Text(revealed(project)).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                Text(revealed(a.tool)).font(.system(size: 11)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
            }
            if a.tooBig {
                Text("Too large to review here. Use In terminal.")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
                HStack(spacing: 6) {
                    inTerminal
                    Spacer()
                    if a.kind != .question { Button(a.kind == .plan ? "Keep planning" : "Deny") { store.decide(a, allow: false) }.buttonStyle(Pill()) }
                }
            } else {
            switch a.kind {
            case .permission:
                if let d = a.diff {
                    DiffView(file: d.file, note: d.note, lines: d.lines)
                } else if let (text, rows) = a.detail {
                    VStack(alignment: .leading, spacing: 4) {
                        // Scrolls instead of truncating: a cut-off command could hide its dangerous half.
                        ScrollView {
                            Text(text)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.9))
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                        }
                        .frame(height: min(150, CGFloat(rows) * 15 + 2))
                        if rows > 10 { Text("Scroll to read all of it").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(amber) }
                        if a.input["dangerouslyDisableSandbox"] as? Bool == true {
                            Text("Runs outside the sandbox").font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(amber)
                        }
                        if let d = a.input["description"] as? String {
                            Text(revealed(d)).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.45)).lineLimit(2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))
                }
                buttons(deny: "Deny")
            case .plan:
                let lines = a.summary.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                // Rough height: wrapped lines at ~70 chars each, capped; longer plans scroll.
                let est = lines.reduce(0) { $0 + max(1, ($1.count + 69) / 70) }
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(lines.indices, id: \.self) { i in planLine(lines[i]) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                }
                .frame(height: min(200, CGFloat(est) * 18 + 6))
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))
                buttons(deny: "Keep planning")
            case .question:
                ForEach(questions.indices, id: \.self) { i in question(questions[i]) }
                HStack(spacing: 6) {
                    inTerminal
                    Spacer()
                    if !sendsOnClick {
                        Button("Send") { if settled { send() } }.buttonStyle(Pill(primary: true)).disabled(!complete).opacity(complete ? 1 : 0.4)
                    }
                }
            }
            }
        }
        .onAppear { shownAt = Date() }
        .onChange(of: slot) { shownAt = Date() }
        .onChange(of: store.expanded) { shownAt = Date() }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.07)))
    }

    // Markdown per line: headings bold, the rest inline (bold, code, links). Only http(s) links stay
    // clickable: a file:// or app-scheme link in a plan would launch whatever it points at.
    func planLine(_ l: String) -> some View {
        let heading = l.hasPrefix("#")
        let text = revealed(heading ? String(l.drop { $0 == "#" }).trimmingCharacters(in: .whitespaces) : l)
        var md = try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
        if let runs = md?.runs {
            for r in runs where !["http", "https"].contains(r.link?.scheme?.lowercased() ?? "http") { md?[r.range].link = nil }
        }
        return Text(md ?? AttributedString(text))
            .font(.system(size: heading ? 12 : 11, weight: heading ? .semibold : .regular))
            .foregroundStyle(.white.opacity(heading ? 1 : 0.8))
            .padding(.top, heading ? 4 : 0)
            .fixedSize(horizontal: false, vertical: true)
    }

    var inTerminal: some View {
        Button("In terminal") {
            store.pass(a)
            if let s = store.sessions[a.session] { store.open(s) }
        }.buttonStyle(Pill())
    }

    func buttons(deny: String) -> some View {
        HStack(spacing: 6) {
            inTerminal
            Spacer()
            Button(deny) { store.decide(a, allow: false) }.buttonStyle(Pill())
            Button("Approve") { if settled { store.decide(a, allow: true) } }.buttonStyle(Pill(primary: true))
        }
    }

    var sendsOnClick: Bool { questions.count == 1 && !(questions[0]["multiSelect"] as? Bool ?? false) }
    var complete: Bool { questions.allSatisfy { !(picked[$0["question"] as? String ?? ""] ?? []).isEmpty } }

    func send() {
        var answers: [String: String] = [:]
        for (q, labels) in picked { answers[q] = labels.joined(separator: ", ") }
        store.answer(a, answers)
    }

    func question(_ q: [String: Any]) -> some View {
        let text = q["question"] as? String ?? ""
        let multi = q["multiSelect"] as? Bool ?? false
        let options = q["options"] as? [[String: Any]] ?? []
        return VStack(alignment: .leading, spacing: 4) {
            Text(revealed(text)).font(.system(size: 12, weight: .medium)).fixedSize(horizontal: false, vertical: true)
            ForEach(options.indices, id: \.self) { i in
                let label = options[i]["label"] as? String ?? ""
                let on = picked[text, default: []].contains(label)
                Button {
                    guard settled else { return }
                    if multi {
                        if on { picked[text]?.removeAll { $0 == label } } else { picked[text, default: []].append(label) }
                    } else {
                        picked[text] = [label]
                        if sendsOnClick { send() }
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(revealed(label)).font(.system(size: 11, weight: .semibold))
                        if let d = options[i]["description"] as? String {
                            Text(revealed(d)).font(.system(size: 10)).foregroundStyle(.white.opacity(0.5)).lineLimit(2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(on ? 0.2 : 0.06)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}
