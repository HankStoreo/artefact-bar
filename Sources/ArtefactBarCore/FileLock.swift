import Foundation

/// An exclusive lock on a file. The operating system releases it if the process dies.
/// The sync takes one without waiting, so the schedule and the Refresh button can't overlap;
/// the app and the sync both take one, waiting, around each edit of the pin queue.
public final class FileLock {
    let fd: Int32

    /// Nil when the file can't be opened, or, with `wait` false, when someone else holds the lock.
    public init?(_ url: URL, wait: Bool = false) {
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        fd = open(url.path, O_CREAT | O_RDWR, 0o644)
        guard fd >= 0 else { return nil }
        guard flock(fd, wait ? LOCK_EX : LOCK_EX | LOCK_NB) == 0 else {
            close(fd)
            return nil
        }
    }

    public func release() {
        flock(fd, LOCK_UN)
        close(fd)
    }
}
