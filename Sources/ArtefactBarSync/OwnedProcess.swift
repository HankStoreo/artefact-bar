import Darwin
import Foundation

/// A process this job started, and every process it starts in turn: the job owns all of them and
/// stops all of them, and nothing else.
///
/// Ownership: the child is spawned as the leader of a new process group. A process is owned when
/// it descends from the child, or belongs to a process group led by an owned process, and started
/// no earlier than the child (so a recycled process ID is never mistaken for ours). Owned
/// processes are remembered, so one whose parent has died, and which has been handed to launchd,
/// stays owned. `script(1)` puts Claude Code in a session and process group of its own; walking
/// descendants covers that.
///
/// Stopping: freeze the tree (SIGSTOP) until no new process appears, ask everything to stop
/// (SIGTERM, then SIGCONT so it can act on it), wait a bounded grace period, force-stop
/// (SIGKILL) whatever is left, and reap the child, before saying cleanup is complete.
public final class OwnedProcess: @unchecked Sendable {
    /// A process as the kernel lists it.
    struct Info: Hashable {
        let pid: pid_t
        let ppid: pid_t
        let pgid: pid_t
        /// Start time in microseconds since 1970: with the pid, a process's identity.
        let start: Int64
        let zombie: Bool

        var identity: Identity { Identity(pid: pid, start: start) }
    }

    struct Identity: Hashable {
        let pid: pid_t
        let start: Int64
    }

    /// What `stop` did, for diagnosis and tests.
    public struct Cleanup: Equatable, Sendable {
        /// Every process the job owned while stopping, by pid.
        public var owned: [pid_t]
        /// Processes that needed SIGKILL.
        public var forced: [pid_t]
        /// Processes still alive when cleanup gave up (should be empty).
        public var leftover: [pid_t]
        public var seconds: Double

        public var complete: Bool { leftover.isEmpty }
    }

    /// Why a process couldn't be started.
    public struct SpawnError: Error, Equatable, Sendable, CustomStringConvertible {
        public let description: String
        init(_ description: String) { self.description = description }
    }

    public let pid: pid_t
    let start: Int64
    private(set) public var exitStatus: Int32?
    private var known: [Identity: Info] = [:]
    /// Every process ever found owned, for the cleanup report.
    private var everOwned: Set<pid_t> = []
    private var groups: Set<pid_t> = []

    private init(pid: pid_t, start: Int64) {
        self.pid = pid
        self.start = start
        groups.insert(pid)
    }

    // MARK: Starting

    /// Starts `executable` with `arguments` in `directory`, in a new process group, with standard
    /// input, output and error taken from the given files (`/dev/null` when nil). Only those three
    /// descriptors are passed on.
    public static func spawn(
        executable: String, arguments: [String], environment: [String: String],
        directory: URL, stdin: URL? = nil, stdout: URL? = nil, stderr: URL? = nil
    ) -> Result<OwnedProcess, SpawnError> {
        var actions: posix_spawn_file_actions_t?
        var attributes: posix_spawnattr_t?
        posix_spawn_file_actions_init(&actions)
        posix_spawnattr_init(&attributes)
        defer {
            posix_spawn_file_actions_destroy(&actions)
            posix_spawnattr_destroy(&attributes)
        }
        let null = "/dev/null"
        posix_spawn_file_actions_addopen(&actions, 0, stdin?.path ?? null, O_RDONLY, 0)
        posix_spawn_file_actions_addopen(
            &actions, 1, stdout?.path ?? null, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        posix_spawn_file_actions_addopen(
            &actions, 2, stderr?.path ?? null, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        posix_spawn_file_actions_addchdir_np(&actions, directory.path)
        posix_spawnattr_setflags(
            &attributes, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT))
        posix_spawnattr_setpgroup(&attributes, 0)

        let argv = ([executable] + arguments).map { strdup($0) } + [nil]
        let envp = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer {
            argv.forEach { free($0) }
            envp.forEach { free($0) }
        }
        var pid: pid_t = 0
        let code = posix_spawn(&pid, executable, &actions, &attributes, argv, envp)
        guard code == 0 else { return .failure(SpawnError(String(cString: strerror(code)))) }
        let start = snapshot().first { $0.pid == pid }?.start ?? 0
        return .success(OwnedProcess(pid: pid, start: start))
    }

    // MARK: Waiting

    /// True until the child has exited and been reaped.
    public var isRunning: Bool {
        reap()
        return exitStatus == nil
    }

    private func reap() {
        guard exitStatus == nil else { return }
        var status: Int32 = 0
        let r = waitpid(pid, &status, WNOHANG)
        if r == pid {
            let code = status & 0x7f
            exitStatus = code == 0 ? (status >> 8) & 0xff : 128 + code
        } else if r < 0 && errno == ECHILD {
            exitStatus = exitStatus ?? -1
        }
    }

    public enum Wait: Equatable, Sendable {
        case exited(Int32)
        case condition
        case timedOut
    }

    /// Waits until the child exits, `condition` turns true, or `timeout` seconds pass, noting
    /// the processes it starts as it goes. It doesn't stop anything: call `stop` after.
    public func wait(timeout: Double, poll: Double = 0.2, until condition: () -> Bool = { false })
        -> Wait
    {
        let deadline = Date().addingTimeInterval(timeout)
        while true {
            learn()
            if condition() { return .condition }
            if !isRunning, let status = exitStatus { return .exited(status) }
            if Date() >= deadline { return .timedOut }
            Thread.sleep(forTimeInterval: poll)
        }
    }

    // MARK: Stopping

    /// Stops every owned process and reaps the child. Bounded: at most `grace` seconds for a
    /// polite stop, then a little longer for SIGKILL to land. The child goes last, so a parent
    /// such as script(1) sees its own children end and can write out its log before it stops.
    @discardableResult
    public func stop(grace: Double = 3) -> Cleanup {
        let began = Date()
        // Freeze the tree so nothing new starts while the list is drawn up.
        var frozen = Set<Identity>()
        for _ in 0..<8 {
            let alive = learn().filter { !$0.zombie && !frozen.contains($0.identity) }
            if alive.isEmpty { break }
            for p in alive {
                kill(p.pid, SIGSTOP)
                frozen.insert(p.identity)
            }
        }
        let isRoot = { (p: Info) in p.pid == self.pid && p.start == self.start }
        var forced: [pid_t] = []
        // 1. Ask everything below the child to stop; then insist.
        for p in learn() where !p.zombie {
            if !isRoot(p) { kill(p.pid, SIGTERM) }
            kill(p.pid, SIGCONT)
        }
        var below = waitForExit(until: Date().addingTimeInterval(grace)) { !isRoot($0) }
        for p in below {
            kill(p.pid, SIGKILL)
            forced.append(p.pid)
        }
        below = waitForExit(until: Date().addingTimeInterval(2)) { !isRoot($0) }
        // 2. The child: it may already have ended once its children did.
        var remaining = waitForExit(until: Date().addingTimeInterval(0.5))
        if !remaining.isEmpty {
            for p in remaining { kill(p.pid, SIGTERM) }
            remaining = waitForExit(until: Date().addingTimeInterval(1))
        }
        if !remaining.isEmpty {
            for p in remaining {
                kill(p.pid, SIGKILL)
                forced.append(p.pid)
            }
            remaining = waitForExit(until: Date().addingTimeInterval(2))
        }
        reap()
        return Cleanup(
            owned: everOwned.sorted(), forced: forced.sorted(),
            leftover: Set((remaining + below).map(\.pid)).sorted(),
            seconds: Date().timeIntervalSince(began))
    }

    /// Polls until no owned process (of those `which` picks) is alive or `deadline` passes;
    /// returns those still alive.
    private func waitForExit(until deadline: Date, which: (Info) -> Bool = { _ in true }) -> [Info]
    {
        while true {
            reap()
            let alive = learn().filter { !$0.zombie && which($0) }
            if alive.isEmpty || Date() >= deadline { return alive }
            Thread.sleep(forTimeInterval: 0.05)
        }
    }

    // MARK: Ownership

    /// Updates the owned set from the kernel's process list and returns the owned processes
    /// that still exist (zombies included, flagged).
    @discardableResult
    func learn() -> [Info] {
        let table = Self.snapshot()
        var byParent: [pid_t: [Info]] = [:]
        for p in table { byParent[p.ppid, default: []].append(p) }
        let existing = Set(table.map(\.identity))
        known = known.filter { existing.contains($0.key) }

        var queue = table.filter { $0.pid == pid && $0.start == start }
        queue += known.values.compactMap { k in table.first { $0.identity == k.identity } }
        queue += table.filter { groups.contains($0.pgid) && $0.start >= start }
        var owned: [Identity: Info] = [:]
        while let p = queue.popLast() {
            guard p.start >= start, owned[p.identity] == nil else { continue }
            owned[p.identity] = p
            groups.insert(p.pid)
            queue += byParent[p.pid] ?? []
            queue += table.filter { $0.pgid == p.pid && $0.pid != p.pid }
        }
        known = owned
        everOwned.formUnion(owned.values.map(\.pid))
        return Array(owned.values)
    }

    /// Every process on the machine, from `sysctl(KERN_PROC_ALL)`.
    static func snapshot() -> [Info] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        var size = 0
        for _ in 0..<4 {
            guard sysctl(&mib, 4, nil, &size, nil, 0) == 0 else { return [] }
            size += size / 8
            var table = [kinfo_proc](
                repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride)
            var used = size
            let r = table.withUnsafeMutableBytes { sysctl(&mib, 4, $0.baseAddress, &used, nil, 0) }
            if r != 0 && errno == ENOMEM { continue }
            guard r == 0 else { return [] }
            return table.prefix(used / MemoryLayout<kinfo_proc>.stride).map { k in
                let t = k.kp_proc.p_un.__p_starttime
                return Info(
                    pid: k.kp_proc.p_pid, ppid: k.kp_eproc.e_ppid, pgid: k.kp_eproc.e_pgid,
                    start: Int64(t.tv_sec) * 1_000_000 + Int64(t.tv_usec),
                    zombie: k.kp_proc.p_stat == SZOMB)
            }
        }
        return []
    }

    // MARK: Convenience

    /// Runs to completion with a timeout, cleaning up whatever is left either way. For short
    /// commands such as `claude --version`.
    public static func run(
        executable: String, arguments: [String], environment: [String: String],
        directory: URL, stdout: URL?, stderr: URL? = nil, timeout: Double
    ) -> (wait: Wait, cleanup: Cleanup)? {
        guard
            case .success(let p) = spawn(
                executable: executable, arguments: arguments, environment: environment,
                directory: directory, stdout: stdout, stderr: stderr)
        else { return nil }
        let w = p.wait(timeout: timeout, poll: 0.05)
        return (w, p.stop(grace: 1))
    }
}
