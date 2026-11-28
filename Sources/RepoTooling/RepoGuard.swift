import Foundation

/// Offline checks over the repo's own files, run by `make check`:
/// - relative Markdown links resolve to a file in the repo;
/// - nothing reaches outside the repo with `../` (the repo stays liftable);
/// - no absolute home-folder paths, and none of the terms in the untracked local deny-list
///   (keeps the repo ready to publish, §3.9).
/// The LICENSE file is exempt from the deny-list, since it names the copyright holder.
/// A line ending in the marker `repo-guard: allow` is skipped, with the reason on the same line.
public enum RepoGuard {
    public struct File: Sendable {
        public let path: String  // relative to the repo root, "/"-separated
        public let text: String
        public init(path: String, text: String) {
            self.path = path
            self.text = text
        }
    }

    static let allowMarker = "repo-guard: allow"
    // Built in two parts so this file does not trip its own rule.
    static let homePrefix = "/" + "Users/"
    static let denyExemptPaths: Set<String> = ["LICENSE"]
    static let escapeExtensions: Set<String> = ["", "sh", "yml", "yaml", "json", "plist", "md"]

    /// Every problem found, as "path:line: message". `existing` is the set of repo-relative paths.
    public static func problems(
        files: [File], existing: Set<String>, denyTerms: [String]
    ) -> [String] {
        var found: [String] = []
        for file in files {
            let ext = (file.path as NSString).pathExtension.lowercased()
            for (index, line) in file.text.split(separator: "\n", omittingEmptySubsequences: false)
                .enumerated()
            where !line.contains(allowMarker) {
                let at = "\(file.path):\(index + 1)"
                if line.contains(homePrefix) {
                    found.append("\(at): absolute home-folder path; use a relative or ~ path")
                }
                let lower = line.lowercased()
                for term in denyTerms
                where !denyExemptPaths.contains(file.path) && lower.contains(term.lowercased()) {
                    found.append("\(at): contains a deny-listed term (see local/denylist.txt)")
                }
                if ext == "md" {
                    for target in markdownLinks(in: String(line)) {
                        if let problem = checkLink(target, from: file.path, existing: existing) {
                            found.append("\(at): \(problem)")
                        }
                    }
                } else if escapeExtensions.contains(ext) && line.contains("../") {
                    found.append("\(at): '../' reaches outside the repo")
                }
            }
        }
        return found
    }

    /// Targets of inline Markdown links and images: `[text](target)`.
    static func markdownLinks(in line: String) -> [String] {
        let pattern = #"\]\(([^)\s]+)(?:\s+"[^"]*")?\)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(line.startIndex..., in: line)
        return regex.matches(in: line, range: range).compactMap { match in
            Range(match.range(at: 1), in: line).map { String(line[$0]) }
        }
    }

    static func checkLink(_ target: String, from source: String, existing: Set<String>) -> String? {
        if target.hasPrefix("#") || target.contains("://") || target.hasPrefix("mailto:") {
            return nil
        }
        let pathPart = String(target.split(separator: "#", maxSplits: 1).first ?? "")
        let decoded = pathPart.removingPercentEncoding ?? pathPart
        let base = (source as NSString).deletingLastPathComponent
        var parts: [String] = base.isEmpty ? [] : base.split(separator: "/").map(String.init)
        for component in decoded.split(separator: "/").map(String.init) {
            switch component {
            case ".", "": continue
            case "..":
                if parts.isEmpty { return "link leaves the repo: \(target)" }
                parts.removeLast()
            default: parts.append(component)
            }
        }
        let resolved = parts.joined(separator: "/")
        let isDirectory = existing.contains { $0.hasPrefix(resolved + "/") }
        return existing.contains(resolved) || isDirectory ? nil : "broken link: \(target)"
    }
}
