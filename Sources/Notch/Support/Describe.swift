import Foundation

// One short line for what a tool call is doing.
func describe(_ tool: String, _ i: [String: Any]) -> String {
    func str(_ k: String) -> String? { (i[k] as? String).map { String($0.prefix(60)) } }
    func file(_ k: String) -> String { ((i[k] as? String) as NSString?)?.lastPathComponent ?? "" }
    switch tool {
    case "Bash": return str("description") ?? ("Running " + (str("command") ?? "a command"))
    case "Edit", "MultiEdit", "Write", "NotebookEdit": return "Editing " + file(tool == "NotebookEdit" ? "notebook_path" : "file_path")
    case "Read": return "Reading " + file("file_path")
    case "Grep", "Glob": return "Searching " + (str("pattern") ?? "")
    case "WebFetch": return "Reading " + (URL(string: i["url"] as? String ?? "")?.host ?? "the web")
    case "WebSearch": return "Searching the web"
    case "Agent", "Task": return "Delegating: " + (str("description") ?? "subagent")
    case "TodoWrite": return "Updating the plan"
    default:
        if tool.hasPrefix("mcp__") { return "Using " + (tool.split(separator: "_").dropFirst(2).first.map(String.init) ?? tool) }
        return "Using " + tool
    }
}
