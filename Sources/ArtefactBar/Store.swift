import AppKit
import ArtefactBarCore
import Foundation

/// The panel's state. Reads the config, manifest, categories and last sync status from disk;
/// runs the bundled sync command for Refresh. Holds no credential and makes no network call.
@MainActor
final class Store: ObservableObject {
    @Published var query = "" {
        didSet { selection = rows.isEmpty ? nil : 0 }
    }
    @Published var selection: Int?
    /// Folds that are open, by section title. *Shared with me* starts open.
    @Published var expanded: Set<String> = [Sections.sharedTitle]
    /// The row being renamed in place (section + url, as `PanelView.rowID`), if any.
    @Published var renaming: String?
    /// Categories whose "Older" fold is open, by section title.
    @Published var expandedOlder: Set<String> = []
    @Published var syncing = false {
        didSet { if syncing != oldValue { onChange() } }
    }
    @Published var copied = false
    /// False while the panel is being shown, so its tiles can fade in; see `PanelView.entrance`.
    @Published var entered = true
    @Published private(set) var manifest: Result<Manifest, Manifest.ReadError> = .failure(.missing)
    @Published private(set) var categoriser = Categoriser.none
    @Published private(set) var problem: String?
    @Published private(set) var lastSync: SyncStatus?
    @Published private(set) var history = OpenHistory()
    @Published private(set) var pins = PinQueue()
    /// The library as it was when the panel last opened (the mark's dot).
    private(set) var seen: Seen?
    /// Categories Claude suggested, if any; the card shows while they are offered.
    @Published private(set) var suggestions: Suggestions?
    /// The card's *Edit…* view, and the suggested categories still ticked in it.
    @Published var editingSuggestions = false
    @Published var chosenSuggestions: Set<String> = []
    /// The row offering *New category…* in place, as a row id.
    @Published var creatingCategory: String?
    /// The category heading being renamed in place.
    @Published var renamingCategory: String?
    /// What *Undo* in the footer puts back, e.g. "Delete Strategy"; nil when there is nothing.
    @Published private(set) var undoNote: String?
    @Published var now = Date()

    var config = AppConfig()
    let paths: Paths
    var onClose: () -> Void = {}
    var onChange: () -> Void = {}
    /// When the running sync started, so pins asked for during it get a sync of their own.
    private var syncStarted: Date?

    init(paths: Paths = .user) {
        self.paths = paths
    }

    var calendar: Calendar { .current }
    var today: Day { Day(now, calendar: calendar) }
    /// The manifest's artefacts, with waiting pin changes shown as done.
    var artefacts: [Artefact] { pins.applied(to: listed) }
    var listed: [Artefact] { (try? manifest.get())?.artefacts ?? [] }
    var freshness: Freshness {
        Freshness.of(manifest, now: now, staleAfterHours: config.staleAfterHours)
    }

    var profile: Profile {
        Profile.resolve(config.profile, history: history, artefacts: listed)
    }

    var sections: [ArtefactBarCore.Section] {
        let m = try? manifest.get()
        return Sections.build(
            artefacts, categoriser: categoriser, query: query, recentCount: config.recentCount,
            orderedByOpening: m?.orderedByOpening ?? false, today: today,
            olderAfterDays: config.olderAfterDays, opened: history.last,
            syncedAt: m?.syncedAt ?? .distantPast, calendar: calendar, profile: profile,
            includeShared: config.rulesIncludeShared)
    }

    /// The suggestion card shows while a suggestion waits for an answer.
    var offered: Suggestions? { suggestions?.status == .offered ? suggestions : nil }

    /// What the footer menu can ask Claude for: a first set when there are no categories,
    /// otherwise to sort the leftovers.
    var canSuggest: Bool {
        categoriser.names.isEmpty && listed.count >= Suggestions.threshold
    }
    var canSort: Bool { !categoriser.names.isEmpty && !listed.isEmpty }

    /// Titles that more than one artefact shows; their rows give the date instead of "3d ago".
    var repeatedTitles: Set<String> {
        Sections.repeatedTitles(artefacts.map(categoriser.displayed))
    }

    /// The right-hand label: a waiting pin change, or when it was updated.
    func when(_ a: Artefact) -> String {
        if let r = pins.waiting(a.url) { return r.pin ? "pinning…" : "unpinning…" }
        return Labels.updated(
            a.updatedOn, today: today, exact: repeatedTitles.contains(a.title.lowercased()))
    }

    /// A section's rows show when it is Pinned or Recent, when it is unfolded, or while searching.
    func isOpen(_ s: ArtefactBarCore.Section) -> Bool {
        !s.kind.folds || !query.isEmpty || expanded.contains(s.title)
    }

    func showsOlder(_ s: ArtefactBarCore.Section) -> Bool { expandedOlder.contains(s.title) }

    /// The rows a section shows now: its artefacts, then its older ones when that fold is open.
    func visibleRows(_ s: ArtefactBarCore.Section) -> [Artefact] {
        s.artefacts + (showsOlder(s) ? s.older : [])
    }

    /// Every visible row, in order, for keyboard selection. A row's id is section + url.
    var rows: [(section: String, artefact: Artefact)] {
        sections.filter(isOpen).flatMap { s in visibleRows(s).map { (s.title, $0) } }
    }

    /// Shared artefacts you haven't placed get the shared symbol, so yours and theirs read apart.
    func symbol(for a: Artefact) -> String {
        if a.shared { return "person.2" }
        return categoriser.symbol(for: categoriser.category(for: a)) ?? "doc"
    }

    func category(for a: Artefact) -> String { categoriser.category(for: a) }
    func isHidden(_ a: Artefact) -> Bool { categoriser.isHidden(a) }

    // MARK: Loading

    func reload() {
        now = Date()
        switch AppConfig.read(from: paths.config) {
        case .success(let c):
            config = c
            problem = nil
        case .failure(let e):
            config = AppConfig()
            problem = e.description
        }
        manifest = Manifest.read(from: paths.manifest(config))
        switch CategoryConfig.read(from: paths.categories(config)).flatMap(Categoriser.make) {
        case .success(let c): categoriser = c
        case .failure(let e):
            categoriser = .none
            problem = e.description
        }
        lastSync = SyncStatus.read(from: paths.syncStatus)
        history = OpenHistory.read(from: paths.opens)
        pins = PinQueue.read(from: paths.pins)
        seen = Seen.read(from: paths.seen)
        let fresh = Suggestions.read(from: paths.suggestions)
        if fresh != suggestions { chosenSuggestions = Set(fresh?.categories.map(\.name) ?? []) }
        suggestions = fresh
        if let s = selection, s >= rows.count { selection = rows.isEmpty ? nil : rows.count - 1 }
        onChange()
    }

    /// Fresh state each time the panel opens: empty search, first row selected.
    func opened() {
        query = ""
        renaming = nil
        creatingCategory = nil
        renamingCategory = nil
        entered = false
        reload()
        selection = rows.isEmpty ? nil : 0
        if !listed.isEmpty {
            seen = Seen(listed)
            try? seen?.write(to: paths.seen)
            onChange()
        }
    }

    /// Something new or updated since the panel last opened: the mark shows a dot.
    var hasNew: Bool { Seen.anyNew(in: listed, since: seen) }

    // MARK: Actions

    func toggle(_ title: String) {
        if expanded.contains(title) { expanded.remove(title) } else { expanded.insert(title) }
    }

    func toggleOlder(_ title: String) {
        if expandedOlder.contains(title) {
            expandedOlder.remove(title)
        } else {
            expandedOlder.insert(title)
        }
    }

    /// Moves an artefact to a category by override; nil hands it back to the rules.
    func move(_ a: Artefact, to category: String?) {
        editCategories(undo: "Move \(displayedTitle(a))") { $0.move(a.url, to: category) }
    }

    func setHidden(_ a: Artefact, _ hide: Bool) {
        editCategories(undo: "\(hide ? "Hide" : "Unhide") \(displayedTitle(a))") {
            $0.setHidden(a.url, hide)
        }
    }

    private func displayedTitle(_ a: Artefact) -> String { categoriser.displayed(a).title }

    /// Your own name for an artefact; nil or blank goes back to the listing's title.
    func rename(_ a: Artefact, to name: String?) {
        renaming = nil
        editCategories(undo: "Rename \(displayedTitle(a))") { $0.rename(a.url, to: name) }
    }

    /// Queues a pin or unpin for the sync, which carries it out in claude.ai, and
    /// starts a sync now unless one is running; that one's end starts another.
    func setPinned(_ a: Artefact, _ pin: Bool) {
        guard let original = listed.first(where: { $0.url == a.url }) else { return }
        do {
            try PinQueue.update(at: paths.pins) { $0.request(original, pin: pin, at: Date()) }
        } catch {
            problem = "Couldn't save the pin: \(error.localizedDescription)"
            return
        }
        reload()
        if !pins.requests.isEmpty { refresh() }
    }

    /// *New category…*: puts the artefact in a category of that name, which makes it exist.
    func newCategory(_ a: Artefact, named name: String) {
        creatingCategory = nil
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        editCategories(undo: "New category \(trimmed)") { $0.move(a.url, to: trimmed) }
    }

    /// Renames a category. A name that already exists merges the two, after one confirmation.
    func renameCategory(_ old: String, to new: String) {
        renamingCategory = nil
        let name = new.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != old else { return }
        let merging = categoriser.names.contains(name)
        if merging, !confirm("Merge \(old) into \(name)?", button: "Merge") { return }
        editCategories(undo: merging ? "Merge \(old)" : "Rename \(old)") {
            $0.renameCategory(old, to: name)
        }
    }

    /// Deleting a category sends its artefacts back to the rules, so it asks first, as a merge does.
    func deleteCategory(_ name: String) {
        guard confirm("Delete the category \(name)?", button: "Delete") else { return }
        editCategories(undo: "Delete \(name)") { $0.deleteCategory(name) }
    }

    func setSymbol(_ symbol: String, for category: String) {
        editCategories(undo: "Symbol for \(category)") { $0.setSymbol(symbol, for: category) }
    }

    /// *Keep*: the ticked suggestions become rules and overrides.
    func keepSuggestions() {
        guard var s = suggestions else { return }
        let chosen = chosenSuggestions
        editCategories(undo: "Keep suggestions") {
            s.apply(to: &$0, artefacts: listed, only: chosen)
        }
        s.status = .kept
        saveSuggestions(s)
    }

    /// *Not now*: the card goes and stays gone; the footer menu can ask again.
    func dismissSuggestions() {
        guard var s = suggestions else { return }
        s.status = .dismissed
        saveSuggestions(s)
    }

    private func saveSuggestions(_ s: Suggestions) {
        editingSuggestions = false
        do {
            try s.write(to: paths.suggestions)
        } catch {
            problem = "Couldn't save the suggestion: \(error.localizedDescription)"
        }
        reload()
    }

    /// Puts `categories.json` back as it was before the last change made from the panel.
    func undo() {
        let url = paths.categories(config)
        let fm = FileManager.default
        do {
            if fm.fileExists(atPath: backup.path) {
                _ = try fm.replaceItemAt(url, withItemAt: backup)
            } else {
                try? fm.removeItem(at: url)
            }
        } catch {
            problem = "Couldn't undo: \(error.localizedDescription)"
            return
        }
        undoNote = nil
        reload()
    }

    private var backup: URL {
        let url = paths.categories(config)
        return url.deletingLastPathComponent().appendingPathComponent(
            url.lastPathComponent + ".bak")
    }

    /// Asks before a change that can't be told apart afterwards. Always yes in a snapshot.
    private func confirm(_ question: String, button: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = question
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// Reads `categories.json` fresh, keeps a copy for *Undo*, changes it, writes it back
    /// atomically, then reloads.
    private func editCategories(undo note: String? = nil, _ change: (inout CategoryConfig) -> Void)
    {
        let url = paths.categories(config)
        switch CategoryConfig.read(from: url) {
        case .failure(let e):
            problem = e.description
        case .success(var c):
            change(&c)
            do {
                let fm = FileManager.default
                try? fm.removeItem(at: backup)
                if fm.fileExists(atPath: url.path) { try fm.copyItem(at: url, to: backup) }
                try c.write(to: url)
                undoNote = note
                reload()
            } catch {
                problem = "Couldn't save categories: \(error.localizedDescription)"
            }
        }
    }

    func move(_ step: Int) {
        guard !rows.isEmpty else { return }
        selection = min(max((selection ?? -1) + step, 0), rows.count - 1)
    }

    /// Opens in the browser, and notes the open for Recent, the Older fold and the profile.
    func open(_ a: Artefact) {
        guard let url = URL(string: a.url) else { return }
        var h = OpenHistory.read(from: paths.opens)
        h.record(a, at: Date())
        try? h.write(to: paths.opens)
        history = h
        NSWorkspace.shared.open(url)
        onClose()
    }

    func openSelected() {
        if let s = selection, s < rows.count { open(rows[s].artefact) }
    }

    func copy(_ a: Artefact) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(a.url, forType: .string)
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + T.copiedHold) { [weak self] in
            self?.copied = false
        }
    }

    /// Copies the selected row's link. False when no row is selected, so the key can pass through.
    @discardableResult
    func copySelected() -> Bool {
        guard let s = selection, s < rows.count else { return false }
        copy(rows[s].artefact)
        return true
    }

    /// The selected row's section and artefact, if any.
    var selectedRow: (section: String, artefact: Artefact)? {
        guard let s = selection, s < rows.count else { return nil }
        return rows[s]
    }

    /// A row's id: its section's title and its URL.
    func rowID(_ section: String, _ a: Artefact) -> String { section + "|" + a.url }

    /// The name of a section the user can rename, give a symbol or delete: a real category.
    func editableName(_ s: ArtefactBarCore.Section) -> String? {
        guard case .category(let name) = s.kind, name != Categoriser.uncategorised else {
            return nil
        }
        return name
    }

    /// Asks Claude, through the sync, for categories (`--suggest`) or to sort the leftovers
    /// (`--sort`). One short Claude session each.
    func suggest(_ mode: Suggestions.Mode) {
        refresh(arguments: [mode == .new ? "--suggest" : "--sort"])
    }

    /// Runs `artefact-bar-sync`, which sits next to this executable in the app bundle.
    func refresh(arguments: [String] = []) {
        guard !syncing else { return }
        let sync = Bundle.main.executableURL?.deletingLastPathComponent()
            .appendingPathComponent("artefact-bar-sync")
        guard let sync, FileManager.default.isExecutableFile(atPath: sync.path) else {
            problem = "artefact-bar-sync is missing from the app bundle"
            return
        }
        let process = Process()
        process.executableURL = sync
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.syncing = false
                self.reload()
                // Pins asked for while it ran weren't in its prompt. A failed sync doesn't retry.
                let started = self.syncStarted ?? .distantFuture
                if self.lastSync?.ok == true,
                    self.pins.requests.contains(where: { $0.requestedAt > started })
                {
                    self.refresh()
                }
            }
        }
        do {
            syncStarted = Date()
            try process.run()
            syncing = true
        } catch {
            problem = "Couldn't start the sync: \(error.localizedDescription)"
        }
    }

    // MARK: Footer

    /// The footer's one line, and whether it is a warning (yellow) or a problem (red).
    var footer: (text: String, tone: Tone) {
        if syncing { return ("Syncing…", .quiet) }
        if let undoNote { return ("\(undoNote): done", .quiet) }
        if copied { return ("Link copied", .quiet) }
        if let problem { return (problem, .alert) }
        let failed = lastSync.flatMap { s -> SyncStatus? in
            guard !s.ok else { return nil }
            if let m = try? manifest.get(), m.syncedAt > s.attemptedAt { return nil }
            return s
        }
        switch freshness {
        case .missing:
            return (failed?.message ?? "No artefacts yet. Refresh to sync from Claude Code.", .warn)
        case .unreadable(let why):
            return (why, .alert)
        case .stale(let age):
            return ("Last synced \(age). \(failed?.message ?? "Refresh to sync.")", .warn)
        case .fresh:
            let m = try? manifest.get()
            let age = m.map { Labels.age(since: $0.syncedAt, now: now) } ?? ""
            if let failed { return ("Synced \(age); last try failed: \(failed.message)", .warn) }
            let all = m?.artefacts ?? []
            let shared = all.filter(\.shared).count
            let count =
                shared == 0
                ? "\(all.count) artefacts" : "\(all.count - shared) yours, \(shared) shared"
            let waiting = pins.requests.count
            let pinNote =
                waiting == 0
                ? "" : " · \(waiting) pin\(waiting == 1 ? "" : "s") waiting"
            return ("Synced \(age) · \(count)\(pinNote)", .quiet)
        }
    }

    enum Tone { case quiet, warn, alert }
}
