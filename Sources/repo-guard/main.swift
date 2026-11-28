import Foundation
import RepoTooling

// Usage: repo-guard   (run from the repo root; `make check` does this)
// Checks every file git would track: committed, staged, or untracked but not ignored.
func run(_ arguments: [String]) -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = arguments
    let pipe = Pipe()
    process.standardOutput = pipe
    do { try process.run() } catch { return "" }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return String(decoding: data, as: UTF8.self)
}

let root = FileManager.default.currentDirectoryPath
let paths = run(["git", "ls-files", "--cached", "--others", "--exclude-standard"])
    .split(separator: "\n").map(String.init)
    .filter { FileManager.default.fileExists(atPath: root + "/" + $0) }
let files = paths.compactMap { path -> RepoGuard.File? in
    guard let text = try? String(contentsOfFile: root + "/" + path, encoding: .utf8) else {
        return nil  // binary files (PNG snapshots) carry no links or paths to check
    }
    return RepoGuard.File(path: path, text: text)
}

// The deny-list is personal (names, employers, folder names) so it lives in local/, which git ignores.
let denyTerms = ((try? String(contentsOfFile: root + "/local/denylist.txt", encoding: .utf8)) ?? "")
    .split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
    .filter { !$0.isEmpty && !$0.hasPrefix("#") }

let problems = RepoGuard.problems(files: files, existing: Set(paths), denyTerms: denyTerms)
for problem in problems { print("repo-guard: \(problem)") }
print(
    "repo-guard: \(files.count) files, \(denyTerms.count) deny-list terms, \(problems.count) problems"
)
exit(problems.isEmpty ? 0 : 1)
