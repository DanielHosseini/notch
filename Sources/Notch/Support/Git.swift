import Foundation

// Repo name, worktree name (only for linked worktrees) and branch, from one git call.
func gitInfo(_ cwd: String) -> (repo: String, worktree: String?, branch: String)? {
    let p = Process(), pipe = Pipe()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
    p.arguments = ["-C", cwd, "--no-optional-locks", "rev-parse", "--abbrev-ref", "HEAD", "--show-toplevel", "--git-common-dir"]
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    guard (try? p.run()) != nil else { return nil }
    let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    p.waitUntilExit()
    let l = out.split(separator: "\n").map(String.init)
    guard p.terminationStatus == 0, l.count == 3 else { return nil }
    let top = URL(fileURLWithPath: l[1]).standardizedFileURL
    let common = URL(fileURLWithPath: l[2], relativeTo: URL(fileURLWithPath: cwd, isDirectory: true)).standardizedFileURL
    // Submodules keep their git dir under the parent's .git/modules: not a worktree.
    if common.path.contains("/.git/modules/") { return (top.lastPathComponent, nil, l[0]) }
    let main = common.deletingLastPathComponent() // the main checkout owns the common .git dir
    let linked = main.path != top.path
    return (main.lastPathComponent, linked ? top.lastPathComponent : nil, l[0])
}
