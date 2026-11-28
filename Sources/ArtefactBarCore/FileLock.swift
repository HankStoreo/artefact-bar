import Foundation

/// An exclusive lock on a file. The operating system releases it if the process dies.
/// A sync job takes the job lock without waiting, so the schedule, the Refresh button and the
/// suggestion jobs never overlap; the app and the sync both take the pin-queue lock, waiting,
/// around each edit of `pins.json`.
public final class FileLock {
    /// Why a lock wasn't taken: someone else holds it, or the lock file couldn't be used.
    public enum Failure: Error, Equatable, CustomStringConvertible {
        case busy
        case unavailable(path: String, reason: String)

        public var description: String {
            switch self {
            case .busy: "another job holds the lock"
            case .unavailable(let path, let reason): "can't use the lock file \(path): \(reason)"
            }
        }
    }

    let fd: Int32
    private var released = false

    private init(fd: Int32) { self.fd = fd }

    /// Takes the lock at `url`. With `wait` false a held lock is `.busy` at once; with `wait`
    /// true it blocks until the holder lets go. Any other problem is `.unavailable`.
    public static func acquire(_ url: URL, wait: Bool = false) -> Result<FileLock, Failure> {
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let fd = open(url.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o644)
        guard fd >= 0 else {
            return .failure(.unavailable(path: url.path, reason: String(cString: strerror(errno))))
        }
        while flock(fd, wait ? LOCK_EX : LOCK_EX | LOCK_NB) != 0 {
            let code = errno
            if code == EINTR { continue }
            close(fd)
            if code == EWOULDBLOCK { return .failure(.busy) }
            return .failure(.unavailable(path: url.path, reason: String(cString: strerror(code))))
        }
        return .success(FileLock(fd: fd))
    }

    public func release() {
        guard !released else { return }
        released = true
        flock(fd, LOCK_UN)
        close(fd)
    }

    deinit { release() }
}
