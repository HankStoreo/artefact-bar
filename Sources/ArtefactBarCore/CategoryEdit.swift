import Foundation

/// Changes to `categories.json` made from the panel, with the steps that can fail kept apart so
/// the panel can say which one did. Each edit reads the file fresh, keeps a backup for *Undo*,
/// and writes atomically; nothing is written when the backup can't be made.
public enum CategoryEdit {
    public enum Failure: Error, Equatable, CustomStringConvertible {
        case read(String)
        case backup(String)
        case write(String)

        public var description: String {
            switch self {
            case .read(let why): why
            case .backup(let why): "Couldn't keep a copy for Undo, so nothing changed: \(why)"
            case .write(let why): "Couldn't save categories: \(why)"
            }
        }
    }

    /// Applies `change` to the file at `url`. A change that leaves the file as it was writes
    /// nothing and keeps the earlier backup, so a retried edit can't spoil *Undo*.
    /// Returns whether the file changed.
    @discardableResult
    public static func apply(
        at url: URL, backup: URL, _ change: (inout CategoryConfig) -> Void
    ) -> Result<Bool, Failure> {
        let original: CategoryConfig
        switch CategoryConfig.read(from: url) {
        case .failure(let e): return .failure(.read(e.description))
        case .success(let c): original = c
        }
        var edited = original
        change(&edited)
        var normalised = original
        normalised.schema = edited.schema
        guard edited != normalised else { return .success(false) }
        let fm = FileManager.default
        do {
            if fm.fileExists(atPath: backup.path) { try fm.removeItem(at: backup) }
            if fm.fileExists(atPath: url.path) { try fm.copyItem(at: url, to: backup) }
        } catch {
            return .failure(.backup(error.localizedDescription))
        }
        do {
            try edited.write(to: url)
        } catch {
            return .failure(.write(error.localizedDescription))
        }
        return .success(true)
    }

    /// Why `name` can't be a new category name, or nil when it can: blank, or a section's name.
    /// Existing files that already use such a name still read; section identities keep them apart.
    public static func problem(withName name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "A category needs a name" }
        if CategoryConfig.reservedNames.contains(trimmed.lowercased()) {
            return "\(trimmed) is a section's name; choose another"
        }
        return nil
    }

    public enum KeepFailure: Error, Equatable, CustomStringConvertible {
        /// Nothing was kept: categories weren't saved.
        case categories(Failure)
        /// The categories were saved but the suggestion still shows as offered; keeping it
        /// again is safe, since the same rules aren't added twice.
        case status(String)

        public var description: String {
            switch self {
            case .categories(let f): f.description
            case .status(let why):
                "Categories saved, but the suggestion couldn't be marked kept: \(why). "
                    + "Keep again to finish."
            }
        }
    }

    /// *Keep*: writes the chosen suggestions into the categories, then marks the suggestion kept.
    /// The suggestion is marked kept only after the categories are saved.
    public static func keep(
        _ suggestion: Suggestions, only chosen: Set<String>?, artefacts: [Artefact],
        categories: URL, backup: URL, suggestions: URL
    ) -> Result<Void, KeepFailure> {
        if case .failure(let f) = apply(
            at: categories, backup: backup,
            {
                suggestion.apply(to: &$0, artefacts: artefacts, only: chosen)
            })
        {
            return .failure(.categories(f))
        }
        var kept = suggestion
        kept.status = .kept
        do {
            try kept.write(to: suggestions)
        } catch {
            return .failure(.status(error.localizedDescription))
        }
        return .success(())
    }
}
