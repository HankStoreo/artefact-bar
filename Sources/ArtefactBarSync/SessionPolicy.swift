import ArtefactBarCore
import Foundation

/// What one sync session may do, enforced by Claude Code's PreToolUse hook rather than by the
/// prompt: the hook runs `artefact-bar-sync --hook <policy.json>` before every tool call, and this
/// type decides. Allowed, and nothing else:
///
/// - `ToolSearch` (it loads the Artifact tool);
/// - the Artifact tool's `list`, in the configured scope, with only `scope`, `limit` and
///   `page_token`;
/// - the Artifact tool's `pin` or `unpin`, for exactly the requests the job claimed;
/// - the Write tool, to exactly the listing file and the done file of this pass.
///
/// The session's command line also denies the other Artifact actions, Bash, Edit, web and MCP
/// tools outright, so a hook that fails to run still can't publish, delete or read.
public struct SessionPolicy: Equatable, Sendable, Codable {
    public struct PinAction: Equatable, Sendable, Codable, Hashable {
        public var action: String
        public var url: String

        public init(action: String, url: String) {
            self.action = action
            self.url = url
        }
    }

    public var scope: String
    public var pins: [PinAction]
    /// Absolute paths the Write tool may create.
    public var writes: [String]
    /// Where each decision is appended, for diagnosis; nil to keep none.
    public var log: String?

    public init(scope: String, pins: [PinAction], writes: [String], log: String? = nil) {
        self.scope = scope
        self.pins = pins
        self.writes = writes
        self.log = log
    }

    public init(scope: String, requests: [PinQueue.Request], writes: [URL], log: URL?) {
        self.init(
            scope: scope,
            pins: requests.filter(\.isSafe).map {
                PinAction(action: $0.pin ? "pin" : "unpin", url: $0.url)
            },
            writes: writes.map { $0.standardizedFileURL.path }, log: log?.path)
    }

    public struct Decision: Equatable, Sendable {
        public var allow: Bool
        public var reason: String
    }

    /// The hook's input, as far as the policy needs it.
    public struct ToolCall: Equatable, Sendable, Decodable {
        public var toolName: String
        public var toolInput: [String: JSONValue]

        enum CodingKeys: String, CodingKey {
            case toolName = "tool_name"
            case toolInput = "tool_input"
        }

        public init(toolName: String, toolInput: [String: JSONValue]) {
            self.toolName = toolName
            self.toolInput = toolInput
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            toolName = try c.decode(String.self, forKey: .toolName)
            toolInput = try c.decodeIfPresent([String: JSONValue].self, forKey: .toolInput) ?? [:]
        }
    }

    public func decide(_ call: ToolCall) -> Decision {
        func deny(_ why: String) -> Decision { Decision(allow: false, reason: why) }
        let input = call.toolInput
        switch call.toolName {
        case "ToolSearch":
            return Decision(allow: true, reason: "loads the Artifact tool")
        case "Artifact":
            guard case .string(let action) = input["action"] else {
                return deny("an Artifact call needs an action")
            }
            switch action {
            case "list":
                guard Set(input.keys).isSubset(of: ["action", "scope", "limit", "page_token"])
                else { return deny("list may only pass scope, limit and page_token") }
                guard input["scope"] == .string(scope) else {
                    return deny("list must use scope \(scope)")
                }
                return Decision(allow: true, reason: "list in scope \(scope)")
            case "pin", "unpin":
                guard Set(input.keys) == ["action", "url"], case .string(let url) = input["url"],
                    pins.contains(PinAction(action: action, url: url))
                else { return deny("\(action) was not asked for from the panel") }
                return Decision(allow: true, reason: "\(action) asked for from the panel")
            default:
                return deny("the sync never uses the Artifact action \(action)")
            }
        case "Write":
            guard case .string(let path) = input["file_path"] else {
                return deny("a write needs a file path")
            }
            let target = URL(fileURLWithPath: path).standardizedFileURL.path
            guard writes.contains(target), target == path else {
                return deny("the sync only writes its own listing files")
            }
            return Decision(
                allow: true, reason: "writes \(URL(fileURLWithPath: path).lastPathComponent)")
        default:
            return deny("the sync never uses \(call.toolName)")
        }
    }

    /// The hook's whole job: read the call from `input`, decide, and give Claude Code its answer.
    /// Anything unreadable is denied. Returns the text for stdout and the exit code.
    public static func hook(policyFile: URL, input: Data) -> (output: String, exitCode: Int32) {
        guard let data = FileManager.default.contents(atPath: policyFile.path),
            let policy = try? JSONDecoder().decode(SessionPolicy.self, from: data)
        else { return ("artefact-bar: the sync policy can't be read", 2) }
        guard let call = try? JSONDecoder().decode(ToolCall.self, from: input) else {
            policy.note("unreadable call", allow: false)
            return ("artefact-bar: the tool call can't be read", 2)
        }
        let d = policy.decide(call)
        policy.note("\(call.toolName) \(call.toolInput["action"]?.text ?? "")", allow: d.allow)
        let answer: [String: Any] = [
            "hookSpecificOutput": [
                "hookEventName": "PreToolUse",
                "permissionDecision": d.allow ? "allow" : "deny",
                "permissionDecisionReason": "artefact-bar sync: \(d.reason)",
            ]
        ]
        let out = (try? JSONSerialization.data(withJSONObject: answer)).map {
            String(decoding: $0, as: UTF8.self)
        }
        guard let out else { return ("artefact-bar: no answer", 2) }
        return (out, 0)
    }

    /// Appends one line to the decision log, if there is one.
    func note(_ what: String, allow: Bool) {
        guard let log, let handle = FileHandle(forWritingAtPath: log) ?? create(log) else {
            return
        }
        handle.seekToEndOfFile()
        handle.write(Data("\(allow ? "allow" : "deny") \(what)\n".utf8))
        try? handle.close()
    }

    private func create(_ path: String) -> FileHandle? {
        FileManager.default.createFile(atPath: path, contents: nil)
        return FileHandle(forWritingAtPath: path)
    }

    /// The Claude Code settings for the session: this hook on every tool call, and claude.ai
    /// connectors off. `command` is the shell command that runs the hook.
    public static func settings(hookCommand command: String) -> Data {
        let settings: [String: Any] = [
            "hooks": [
                "PreToolUse": [
                    [
                        "matcher": "*",
                        "hooks": [["type": "command", "command": command, "timeout": 30]],
                    ]
                ]
            ],
            "disableClaudeAiConnectors": true,
        ]
        return (try? JSONSerialization.data(withJSONObject: settings, options: [.sortedKeys]))
            ?? Data()
    }

    /// `'…'` for the shell, with any single quote closed, escaped and reopened.
    public static func shellQuoted(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
    }
}

/// Just enough JSON to read a tool call's input.
public enum JSONValue: Equatable, Sendable, Decodable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case null
    case other

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self = .null
        } else if let s = try? c.decode(String.self) {
            self = .string(s)
        } else if let b = try? c.decode(Bool.self) {
            self = .bool(b)
        } else if let n = try? c.decode(Double.self) {
            self = .number(n)
        } else {
            self = .other
        }
    }

    var text: String? {
        if case .string(let s) = self { return s }
        return nil
    }
}
