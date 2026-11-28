import Foundation
import RepoTooling

// Usage: commit-msg <message-file>   (lefthook passes git's COMMIT_EDITMSG path)
let args = CommandLine.arguments.dropFirst()
guard let path = args.first else {
    FileHandle.standardError.write(Data("usage: commit-msg <message-file>\n".utf8))
    exit(2)
}
guard let message = try? String(contentsOfFile: path, encoding: .utf8) else {
    FileHandle.standardError.write(Data("commit-msg: cannot read \(path)\n".utf8))
    exit(2)
}
let problems = CommitMessage.problems(in: message)
for problem in problems {
    FileHandle.standardError.write(Data("commit-msg: \(problem)\n".utf8))
}
exit(problems.isEmpty ? 0 : 1)
