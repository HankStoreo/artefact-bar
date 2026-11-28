import Foundation
import Testing

/// `scripts/launchd-plists.sh`, which `make install` uses to write the launchd plists into a
/// staging folder before touching the installed ones. Local only: plutil, temp folders.
@Suite struct InstallScriptTests {
    static let repo = URL(fileURLWithPath: #filePath)  // Tests/RepoToolingTests/this file
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    func temp() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("artefact-bar-install-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @discardableResult
    func run(_ tool: String, _ args: [String]) throws -> (status: Int32, output: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        try p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    func generate(_ out: URL, app: String, logs: String, days: String, hours: String) throws
        -> Int32
    {
        try run(
            Self.repo.appendingPathComponent("scripts/launchd-plists.sh").path,
            [out.path, app, logs, days, hours]
        ).status
    }

    func value(_ key: String, in plist: URL) throws -> String {
        try run("/usr/bin/plutil", ["-extract", key, "raw", "-o", "-", plist.path]).output
            .trimmingCharacters(in: .newlines)
    }

    /// Paths with spaces, &, <, > and quotes come out as the same strings, in valid plists.
    @Test func awkwardPathsSurviveIntact() throws {
        let dir = try temp()
        let app = dir.path + "/My Apps & <Tools> \"q\" 'x'/ArtefactBar.app"
        let logs = dir.path + "/Logs & more"
        let out = dir.appendingPathComponent("stage")
        #expect(try generate(out, app: app, logs: logs, days: "1 2 3", hours: "8 20") == 0)
        let sync = out.appendingPathComponent("local.artefact-bar.sync.plist")
        let appPlist = out.appendingPathComponent("local.artefact-bar.app.plist")
        #expect(try run("/usr/bin/plutil", ["-lint", sync.path, appPlist.path]).status == 0)
        #expect(
            try value("ProgramArguments.0", in: sync) == app + "/Contents/MacOS/artefact-bar-sync")
        #expect(
            try value("ProgramArguments.0", in: appPlist) == app + "/Contents/MacOS/ArtefactBar")
        #expect(try value("StandardOutPath", in: sync) == logs + "/artefact-bar-sync.log")
        #expect(try value("StartCalendarInterval.5.Hour", in: sync) == "20")
        #expect(try value("StartCalendarInterval.5.Weekday", in: sync) == "3")
        #expect(try value("Label", in: sync) == "local.artefact-bar.sync")
    }

    /// Bad input fails before anything is written, and never reaches beyond the staging folder:
    /// an existing installation next to it is untouched.
    @Test(arguments: [
        ("1 9", "8"), ("1", "25"), ("1", "x"), ("", "8"), ("1", ""),
    ])
    func badInputFailsAndTouchesNothing(days: String, hours: String) throws {
        let dir = try temp()
        let installed = dir.appendingPathComponent("LaunchAgents/local.artefact-bar.sync.plist")
        try FileManager.default.createDirectory(
            at: installed.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("existing".utf8).write(to: installed)
        let out = dir.appendingPathComponent("stage")
        #expect(
            try generate(out, app: "/Applications/X.app", logs: "/tmp", days: days, hours: hours)
                != 0)
        #expect(try Data(contentsOf: installed) == Data("existing".utf8))
        #expect(
            !FileManager.default.fileExists(
                atPath: out.appendingPathComponent("local.artefact-bar.sync.plist").path))
    }

    @Test func relativePathsAreRefused() throws {
        let out = try temp().appendingPathComponent("stage")
        #expect(
            try generate(out, app: "Applications/X.app", logs: "/tmp", days: "1", hours: "8") != 0)
        #expect(try generate(out, app: "/A/X.app", logs: "logs", days: "1", hours: "8") != 0)
    }

    /// install.sh prepares and checks everything before it stops or replaces anything.
    @Test func installPreparesBeforeItReplaces() throws {
        let text = try String(
            contentsOf: Self.repo.appendingPathComponent("scripts/install.sh"), encoding: .utf8)
        func at(_ s: String) -> String.Index? { text.range(of: s)?.lowerBound }
        let staged = try #require(at("scripts/launchd-plists.sh"))
        let built = try #require(at("scripts/build-app.sh"))
        let stop = try #require(at("launchctl bootout"))
        let replace = try #require(at("rm -rf \"$APP_DIR.old\""))
        #expect(built < stop && staged < stop && staged < replace)
        #expect(!text.contains("<<PLIST"))
    }
}
