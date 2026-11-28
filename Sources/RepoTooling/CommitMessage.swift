import Foundation

/// Commit-message rules: Conventional Commits with a closed type list, and no AI attribution.
/// The commit-msg hook and any CI check call the same `problems(in:)`, so they cannot drift apart.
public enum CommitMessage {
    public static let types = [
        "build", "chore", "ci", "docs", "feat", "fix", "perf", "refactor", "revert", "style",
        "test",
    ]

    static let aiNames =
        #"claude|anthropic|openai|chatgpt|gpt-?\d|copilot|gemini|codex|devin|aider|cursor agent"#

    /// Lines that attribute a commit to an AI tool. Each is matched case-insensitively against every line.
    static let attributionPatterns = [
        #"^\s*co-authored-by:.*(?:"# + aiNames + ")",
        #"^\s*claude-session:"#,
        #"claude\.ai/code/session_"#,
        #"generated with \W*(?:\[)?\s*claude"#,
    ]

    static let subjectPattern =
        "^(?:" + types.joined(separator: "|") + #")(\([A-Za-z0-9][A-Za-z0-9 ._/-]*\))?!?: \S.*$"#

    /// Every problem with a commit message; empty means it passes.
    public static func problems(in message: String) -> [String] {
        // Git strips comment lines before committing, so the rules ignore them too.
        let lines = message.split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
            .filter { !$0.hasPrefix("#") }
        var found: [String] = []

        let subject = lines.first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
        if subject.range(of: subjectPattern, options: .regularExpression) == nil {
            found.append(
                "subject must be '<type>(<scope>)?: <summary>' with type one of: "
                    + types.joined(separator: ", ") + " (got: \(subject))")
        }

        for line in lines {
            for pattern in attributionPatterns
            where line.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil {
                found.append("AI attribution is not allowed in commit messages: \(line)")
                break
            }
        }
        return found
    }
}
