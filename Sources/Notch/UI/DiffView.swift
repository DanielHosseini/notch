import SwiftUI

// Red/green preview of what an Edit, MultiEdit, Write or NotebookEdit will change,
// and a lightly colored shell command for Bash.

struct DiffLine: Identifiable {
    enum Kind { case add, del, same, gap }
    let id: Int
    let kind: Kind
    let text: String
}

// Line diff via the standard library's CollectionDifference, trimmed to 2 lines of context.
func diffLines(_ old: String, _ new: String) -> [DiffLine] {
    let a = old.components(separatedBy: "\n"), b = new.components(separatedBy: "\n")
    var removed = Set<Int>(), inserted = Set<Int>()
    // Myers is O(n·d): past a few thousand lines it would stall the main thread, so show old as removed, new as added.
    if a.count + b.count > 3000 { removed = Set(a.indices); inserted = Set(b.indices) }
    else { for change in b.difference(from: a) {
        switch change {
        case .remove(let o, _, _): removed.insert(o)
        case .insert(let o, _, _): inserted.insert(o)
        }
    } }
    var all: [(DiffLine.Kind, String)] = []
    var i = 0, j = 0
    while i < a.count || j < b.count {
        if i < a.count, removed.contains(i) { all.append((.del, a[i])); i += 1 }
        else if j < b.count, inserted.contains(j) { all.append((.add, b[j])); j += 1 }
        else { if i < a.count { all.append((.same, a[i])) }; i += 1; j += 1 }
    }
    // Keep context near changes only.
    let changed = all.indices.filter { all[$0].0 != .same }
    let keep = Set(changed.flatMap { max(0, $0 - 2)...min(all.count - 1, $0 + 2) })
    var out: [DiffLine] = [], skipped = false
    for (k, l) in all.enumerated() {
        if keep.contains(k) || changed.isEmpty {
            out.append(DiffLine(id: out.count, kind: l.0, text: l.1)); skipped = false
        } else if !skipped {
            out.append(DiffLine(id: out.count, kind: .gap, text: "")); skipped = true
        }
    }
    return out
}

// Builds the diff for a tool call, or nil if the tool doesn't edit files.
// `file` is the whole path (`..` resolved, ~ for home): a bare file name hides which settings.json or .zshrc it is.
func toolDiff(_ tool: String, _ input: [String: Any]) -> (file: String, note: String?, lines: [DiffLine])? {
    func s(_ k: String, _ d: [String: Any] = input) -> String { d[k] as? String ?? "" }
    func added(_ t: String) -> [DiffLine] { t.components(separatedBy: "\n").enumerated().map { DiffLine(id: $0, kind: .add, text: $1) } }
    let path = (input["file_path"] ?? input["notebook_path"]) as? String ?? ""
    let file = revealed(((path as NSString).standardizingPath as NSString).abbreviatingWithTildeInPath)
    switch tool {
    case "Edit": return (file, input["replace_all"] as? Bool == true ? "every occurrence" : nil, diffLines(s("old_string"), s("new_string")))
    case "MultiEdit":
        let edits = input["edits"] as? [[String: Any]] ?? []
        var lines: [DiffLine] = []
        for (n, e) in edits.enumerated() {
            if n > 0 { lines.append(DiffLine(id: lines.count, kind: .gap, text: "")) }
            for l in diffLines(s("old_string", e), s("new_string", e)) {
                lines.append(DiffLine(id: lines.count, kind: l.kind, text: l.text))
            }
        }
        return (file, nil, lines)
    case "Write": return (file, nil, added(s("content")))
    case "NotebookEdit":
        let mode = s("edit_mode")
        return (file, mode.isEmpty || mode == "replace" ? nil : revealed(mode) + " cell", added(s("new_source")))
    default: return nil
    }
}

struct DiffView: View {
    let file: String
    var note: String?
    let lines: [DiffLine]

    static let add = Color(red: 0.35, green: 0.85, blue: 0.5)
    static let del = Color(red: 1.0, green: 0.42, blue: 0.42)

    var body: some View {
        let adds = lines.filter { $0.kind == .add }.count, dels = lines.filter { $0.kind == .del }.count
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "doc.text").foregroundStyle(.white.opacity(0.5))
                Text(file).font(.system(size: 11, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                if let note { Text(note).foregroundStyle(amber) }
                Spacer()
                if adds > 0 { Text("+\(adds)").foregroundStyle(Self.add) }
                if dels > 0 { Text("−\(dels)").foregroundStyle(Self.del) }
            }
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .monospacedDigit()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(lines) { l in line(l) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
            }
            // Lines wrap (a long line could hide code past the edge); rough height at ~60 chars a row.
            .frame(height: min(210, CGFloat(lines.reduce(0) { $0 + max(1, ($1.text.count + 59) / 60) }) * 15 + 4))
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.04)))
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    @ViewBuilder func line(_ l: DiffLine) -> some View {
        switch l.kind {
        case .gap:
            Text("⋯").foregroundStyle(.white.opacity(0.3)).frame(maxWidth: .infinity).frame(height: 15)
        default:
            let (mark, color, bg): (String, Color, Color) = switch l.kind {
            case .add: ("+", Self.add, Self.add.opacity(0.13))
            case .del: ("−", Self.del, Self.del.opacity(0.13))
            default: (" ", .white.opacity(0.45), .clear)
            }
            HStack(spacing: 6) {
                Text(mark).foregroundStyle(color).frame(width: 8)
                Text(l.text.isEmpty ? " " : revealed(l.text)).foregroundStyle(l.kind == .same ? .white.opacity(0.45) : .white.opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.system(size: 10.5, design: .monospaced))
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 15, alignment: .leading)
            .background(bg)
        }
    }
}

// Shell command with light coloring: command names bright, flags dim, strings green,
// operators (&& | ; >) amber.
func highlightCommand(_ cmd: String) -> AttributedString {
    var out = AttributedString()
    var expectCommand = true
    var i = cmd.startIndex
    func emit(_ s: Substring, _ color: Color, bold: Bool = false) {
        var a = AttributedString(s)
        a.foregroundColor = color
        if bold { a.font = .system(size: 11, weight: .semibold, design: .monospaced) }
        out += a
    }
    while i < cmd.endIndex {
        let ch = cmd[i]
        if ch == "\"" || ch == "'" {
            var j = cmd.index(after: i)
            while j < cmd.endIndex, cmd[j] != ch { j = cmd.index(after: j) }
            if j < cmd.endIndex { j = cmd.index(after: j) }
            emit(cmd[i..<j], DiffView.add.opacity(0.9)); i = j; expectCommand = false
        } else if "&|;><".contains(ch) {
            var j = cmd.index(after: i)
            while j < cmd.endIndex, "&|;><".contains(cmd[j]) { j = cmd.index(after: j) }
            emit(cmd[i..<j], amber); i = j; expectCommand = !cmd[i...].hasPrefix(">") // after a pipe/&&, a new command
        } else if ch.isWhitespace {
            let j = cmd[i...].firstIndex { !$0.isWhitespace } ?? cmd.endIndex
            emit(cmd[i..<j], .white); i = j
        } else {
            let j = cmd[i...].firstIndex { $0.isWhitespace || "&|;><\"'".contains($0) } ?? cmd.endIndex
            let word = cmd[i..<j]
            if expectCommand, !word.contains("=") { emit(word, .white, bold: true); expectCommand = false }
            else if word.hasPrefix("-") { emit(word, .white.opacity(0.55)) }
            else { emit(word, .white.opacity(0.88)) }
            i = j
        }
    }
    return out
}

// Makes text that could disguise a request visible before it lands on a card: bidi overrides,
// zero-width and other invisible or control characters become ⟨U+XXXX⟩ (as do non-ASCII spaces),
// and runs of over 32 spaces become ⟨N spaces⟩ so nothing hides past the edge of the box.
// `lines`: also collapse runs of over 3 blank lines, which could push the rest out of view.
func revealed(_ s: String, lines: Bool = false) -> String {
    var out = "", spaces = 0
    func flush() { out += spaces > 32 ? " ⟨\(spaces) spaces⟩ " : String(repeating: " ", count: spaces); spaces = 0 }
    for u in s.unicodeScalars {
        if u == " " { spaces += 1; continue }
        flush()
        switch u.properties.generalCategory {
        case _ where u == "\n" || u == "\t": out.unicodeScalars.append(u)
        case .control, .format, .lineSeparator, .paragraphSeparator, .spaceSeparator, .privateUse, .unassigned, .surrogate:
            out += String(format: "⟨U+%04X⟩", u.value)
        default:
            // Hangul fillers render as blank glyphs, and variation selectors are invisible.
            if [0x115F, 0x1160, 0x3164, 0xFFA0].contains(u.value) || u.properties.isVariationSelector {
                out += String(format: "⟨U+%04X⟩", u.value)
            } else { out.unicodeScalars.append(u) }
        }
    }
    flush()
    guard lines else { return out }
    var kept: [Substring] = [], blank = 0
    for l in out.split(separator: "\n", omittingEmptySubsequences: false) {
        if l.allSatisfy(\.isWhitespace) { blank += 1; continue }
        if blank > 3 { kept.append("⟨\(blank) blank lines⟩") } else { kept += Array(repeating: "", count: blank) }
        blank = 0; kept.append(l)
    }
    if blank > 3 { kept.append("⟨\(blank) blank lines⟩") } else { kept += Array(repeating: "", count: blank) }
    return kept.joined(separator: "\n")
}
