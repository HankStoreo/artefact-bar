import Testing

@testable import RepoTooling

@Suite struct CommitMessageTests {
    @Test func acceptsConventionalSubjects() {
        #expect(CommitMessage.problems(in: "feat: list pinned artefacts").isEmpty)
        #expect(
            CommitMessage.problems(in: "fix(sync): keep the old manifest on failure\n\nBody.")
                .isEmpty)
        #expect(CommitMessage.problems(in: "refactor!: rename the manifest field").isEmpty)
    }

    @Test func rejectsUnknownTypeOrMissingSummary() {
        #expect(!CommitMessage.problems(in: "update stuff").isEmpty)
        #expect(!CommitMessage.problems(in: "feature: add search").isEmpty)
        #expect(!CommitMessage.problems(in: "feat:").isEmpty)
    }

    @Test(arguments: [
        "Co-Authored-By: Claude Example <noreply@example.com>",
        "co-authored-by: GitHub Copilot <copilot@example.com>",
        "Claude-Session: https://example.com/x",
        "See https://claude.ai/code/session_ABC123",
        "🤖 Generated with [Claude Code](https://example.com)",
    ])
    func rejectsAIAttribution(line: String) {
        let problems = CommitMessage.problems(in: "feat: add search\n\n\(line)")
        #expect(problems.contains { $0.contains("AI attribution") })
    }

    @Test func allowsHumanCoAuthorsAndIgnoresGitComments() {
        let message = """
            feat: add search

            Co-Authored-By: A Person <person@example.com>
            # Please enter the commit message. Generated with claude would be a comment here.
            """
        #expect(CommitMessage.problems(in: message).isEmpty)
    }
}
