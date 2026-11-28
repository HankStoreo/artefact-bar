import ArtefactBarCore
import SwiftUI

/// The panel: search first, then Pinned, Recent and the categories (folded), then the sync line.
struct PanelView: View {
    @ObservedObject var store: Store
    /// False for `--snapshot`, which renders the whole list without a scroll view.
    var scrolls = true
    @FocusState private var searchFocused: Bool
    @State private var listHeight: CGFloat = 0
    /// How far the list is scrolled, for the edge fades.
    @State private var scrolled: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            search
                .padding(T.padBox)
            Rectangle().fill(T.hair).frame(height: T.hairline)
            if store.artefacts.isEmpty {
                empty
            } else if scrolls {
                ScrollViewReader { proxy in
                    ScrollView { list.background(measure) }
                        .coordinateSpace(name: Self.scrollSpace)
                        .scrollIndicators(.never)
                        .frame(height: min(listHeight, T.listMaxHeight))
                        .overlay { edgeFades }
                        .onChange(of: store.selection) { _, s in
                            if let s, s < store.rows.count {
                                proxy.scrollTo(rowID(store.rows[s].section, store.rows[s].artefact))
                            }
                        }
                }
            } else {
                list
            }
            Rectangle().fill(T.hair).frame(height: T.hairline)
            footer
                .padding(.horizontal, T.padBox)
                .padding(.vertical, T.gap)
        }
        .frame(width: T.panelWidth)
        .onAppear { searchFocused = true }
        .onChange(of: store.renaming) { _, r in if r == nil { searchFocused = true } }
        .onChange(of: store.creatingCategory) { _, r in if r == nil { searchFocused = true } }
        .onChange(of: store.renamingCategory) { _, r in if r == nil { searchFocused = true } }
    }

    // MARK: Search

    var search: some View {
        HStack(spacing: T.gap) {
            Image(systemName: "magnifyingglass").font(T.icon).foregroundStyle(T.iconInk)
            TextField("Search artefacts", text: $store.query)
                .textFieldStyle(.plain)
                .font(T.body)
                .foregroundStyle(T.ink)
                .focused($searchFocused)
                .onKeyPress(.downArrow) {
                    store.move(1)
                    return .handled
                }
                .onKeyPress(.upArrow) {
                    store.move(-1)
                    return .handled
                }
                .onKeyPress(.return) {
                    store.openSelected()
                    return .handled
                }
                .onKeyPress(characters: ["c"]) { press in
                    guard press.modifiers.contains(.command) else { return .ignored }
                    // Copy whatever is selected in the field first; otherwise the row's link;
                    // with neither, leave the key alone.
                    if KeyboardMenus.fieldHasSelection { return .ignored }
                    return store.copySelected() ? .handled : .ignored
                }
                .onKeyPress(characters: ["k"]) { press in
                    guard press.modifiers.contains(.command) else { return .ignored }
                    return KeyboardMenus.showRowMenu(store) ? .handled : .ignored
                }
                .onKeyPress(characters: ["j"]) { press in
                    guard press.modifiers.contains(.command) else { return .ignored }
                    KeyboardMenus.showPanelMenu(store)
                    return .handled
                }
        }
        .padding(.vertical, T.padFieldV)
        .padding(.horizontal, T.gap)
        .background(RoundedRectangle(cornerRadius: T.radiusControl).fill(T.field))
        .overlay(
            RoundedRectangle(cornerRadius: T.radiusControl).strokeBorder(
                T.hair, lineWidth: T.hairline))
    }

    // MARK: List

    var list: some View {
        let sections = store.sections
        let rows = store.rows
        return VStack(alignment: .leading, spacing: T.gap) {
            if let offer = store.offered, store.query.isEmpty {
                SuggestionCard(store: store, suggestions: offer)
            }
            if sections.isEmpty {
                Text("Nothing matches \u{201C}\(store.query)\u{201D}")
                    .font(T.small).foregroundStyle(T.inkFaint)
                    .padding(.vertical, T.gap)
                    .padding(.horizontal, T.padRowH)
            }
            ForEach(Array(sections.enumerated()), id: \.element.id) { t, section in
                VStack(alignment: .leading, spacing: T.tight) {
                    heading(section)
                    if store.isOpen(section) {
                        ForEach(Array(section.artefacts.enumerated()), id: \.element.url) { i, a in
                            row(section, a, rows).transition(settle(i))
                        }
                        if !section.older.isEmpty {
                            olderToggle(section)
                            if store.showsOlder(section) {
                                ForEach(Array(section.older.enumerated()), id: \.element.url) {
                                    i, a in
                                    row(section, a, rows).transition(settle(i))
                                }
                            }
                        }
                    }
                }
                .padding(T.tight)
                .tile()
                .opacity(store.entered ? 1 : 0)
                .animation(entrance(t), value: store.entered)
            }
        }
        .padding(T.padBox)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(T.ground)
    }

    func rowID(_ section: String, _ a: Artefact) -> String { store.rowID(section, a) }

    /// A row's way in when its fold opens: a fade, a step later than the row above (capped).
    /// Leaving, and with Reduce Motion on, rows just fade with the fold.
    func settle(_ index: Int) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        let delay = Double(min(index, T.settleSteps)) * T.settleStep
        return .asymmetric(
            insertion: .opacity.animation(T.settle.delay(delay)), removal: .opacity)
    }

    /// A tile's way in when the panel opens: the same settle, a step later than the tile above.
    /// Hiding is instant (the panel is already closed), and Reduce Motion skips the fade.
    func entrance(_ index: Int) -> Animation? {
        guard store.entered, !reduceMotion else { return nil }
        return T.settle.delay(Double(min(index, T.settleSteps)) * T.settleStep)
    }

    /// A fold's caret: one chevron that turns a quarter when open, with the fold's own animation.
    func caret(_ open: Bool) -> some View {
        Image(systemName: "chevron.right").rotationEffect(open ? T.foldTurn : .zero)
    }

    func row(
        _ section: ArtefactBarCore.Section, _ a: Artefact,
        _ rows: [(section: String, artefact: Artefact)]
    ) -> some View {
        let index = rows.firstIndex { $0.section == section.title && $0.artefact.url == a.url }
        let id = rowID(section.title, a)
        return Row(
            artefact: a, symbol: store.symbol(for: a),
            when: store.when(a),
            isNew: Labels.isNew(a.updatedOn, today: store.today),
            selected: index != nil && index == store.selection,
            categories: store.categoriser.names, category: store.category(for: a),
            hidden: store.isHidden(a), renaming: store.renaming == id,
            creating: store.creatingCategory == id,
            open: { store.open(a) }, copy: { store.copy(a) },
            moveTo: { store.move(a, to: $0) }, setHidden: { store.setHidden(a, $0) },
            setPinned: { store.setPinned(a, $0) }, startRename: { store.renaming = id },
            rename: { store.rename(a, to: $0) },
            cancelRename: {
                store.renaming = nil
                store.creatingCategory = nil
            },
            startCreate: { store.creatingCategory = id },
            create: { store.newCategory(a, named: $0) }
        )
        .id(id)
    }

    /// The fold for a category's older artefacts, inside its tile.
    func olderToggle(_ s: ArtefactBarCore.Section) -> some View {
        let open = store.showsOlder(s)
        return Button {
            withAnimation(T.ease) { store.toggleOlder(s.title) }
        } label: {
            HStack(spacing: T.tight) {
                caret(open)
                    .font(T.iconSmall).foregroundStyle(T.iconInk)
                    .frame(width: T.iconColumn)
                Text("Older").font(T.small).foregroundStyle(T.inkFaint)
                Text("\(s.older.count)").font(T.mono).foregroundStyle(T.inkFaint)
                Spacer()
            }
            .padding(.horizontal, T.padRowH)
            .padding(.vertical, T.padRowV)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Older, \(s.older.count), \(open ? "open" : "folded")")
    }

    /// A real category (not Uncategorised or All yours) can be renamed, given a symbol or deleted
    /// from its heading's right-click menu.
    func editable(_ s: ArtefactBarCore.Section) -> String? {
        store.editableName(s)
    }

    @ViewBuilder
    func heading(_ s: ArtefactBarCore.Section) -> some View {
        if let name = editable(s) {
            if store.renamingCategory == name {
                InlineField(
                    symbol: s.symbol ?? "folder", initial: name, placeholder: "Category name",
                    submit: { store.renameCategory(name, to: $0) },
                    cancel: { store.renamingCategory = nil })
            } else {
                plainHeading(s).contextMenu {
                    Button("Rename…") { store.renamingCategory = name }
                    Menu("Symbol") {
                        ForEach(Suggestions.symbols, id: \.self) { symbol in
                            Button {
                                store.setSymbol(symbol, for: name)
                            } label: {
                                Label(symbol, systemImage: symbol)
                            }
                            .accessibilityLabel(symbol)
                        }
                    }
                    Divider()
                    Button("Delete category") { store.deleteCategory(name) }
                }
            }
        } else {
            plainHeading(s)
        }
    }

    @ViewBuilder
    func plainHeading(_ s: ArtefactBarCore.Section) -> some View {
        let foldable = s.kind.folds && store.query.isEmpty
        let open = store.isOpen(s)
        let label = HStack(spacing: T.tight) {
            Group {
                if foldable { caret(open) } else { Image(systemName: s.symbol ?? "folder") }
            }
            .font(T.iconSmall)
            .foregroundStyle(T.iconInk)
            .frame(width: T.iconColumn)
            Text(s.title).font(T.smallStrong).foregroundStyle(T.inkDim)
            Text("\(s.total)").font(T.mono).foregroundStyle(T.inkFaint)
            Spacer()
        }
        .padding(.horizontal, T.padRowH)
        .padding(.vertical, T.padRowV)
        .contentShape(Rectangle())
        if foldable {
            Button {
                withAnimation(T.ease) { store.toggle(s.title) }
            } label: {
                label
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(s.title), \(s.total), \(open ? "open" : "folded")")
        } else {
            label.accessibilityAddTraits(.isHeader)
        }
    }

    var measure: some View {
        GeometryReader { g in
            Color.clear.onAppear { listHeight = g.size.height }
                .onChange(of: g.size.height) { _, h in listHeight = h }
                .onChange(of: g.frame(in: .named(Self.scrollSpace)).minY) { _, y in
                    scrolled = -y
                }
        }
    }

    static let scrollSpace = "list"

    /// No scroll bar (it would take the tiles' width when scroll bars always show); instead the
    /// list fades into the ground at an edge that has more beyond it.
    var edgeFades: some View {
        let viewport = min(listHeight, T.listMaxHeight)
        let more = (
            above: scrolled > T.hairline, below: scrolled + viewport < listHeight - T.hairline
        )
        return VStack(spacing: 0) {
            LinearGradient(
                colors: [T.ground, T.ground.opacity(0)], startPoint: .top, endPoint: .bottom
            )
            .frame(height: T.scrollFade).opacity(more.above ? 1 : 0)
            Spacer()
            LinearGradient(
                colors: [T.ground.opacity(0), T.ground], startPoint: .top, endPoint: .bottom
            )
            .frame(height: T.scrollFade).opacity(more.below ? 1 : 0)
        }
        .animation(reduceMotion ? nil : T.settle, value: more.above)
        .animation(reduceMotion ? nil : T.settle, value: more.below)
        .allowsHitTesting(false)
    }

    // MARK: Empty and footer

    var empty: some View {
        VStack(alignment: .leading, spacing: T.tight) {
            Text("No artefacts to show").font(T.bodyStrong).foregroundStyle(T.ink)
        }
        .padding(T.padBox)
    }

    var footer: some View {
        let f = store.footer
        return HStack(spacing: T.gap) {
            if f.tone != .quiet {
                Image(systemName: "exclamationmark.triangle.fill").font(T.icon)
                    .foregroundStyle(f.tone == .alert ? T.alert : T.warn)
            }
            Text(f.text)
                .font(T.small)
                .foregroundStyle(
                    f.tone == .quiet ? T.inkFaint : (f.tone == .alert ? T.alert : T.warn)
                )
                .lineLimit(2)
            Spacer(minLength: T.gap)
            if store.undoNote != nil {
                Button("Undo") { store.undo() }
                    .buttonStyle(ToolButton())
                    .accessibilityLabel("Undo \(store.undoNote ?? "")")
            }
            Button(store.syncing ? "Syncing…" : "Refresh") { store.refresh() }
                .buttonStyle(ToolButton())
                .disabled(store.syncing)
            if store.canSuggest || store.canSort {
                Menu {
                    if store.canSuggest {
                        Button("Suggest categories (one Claude session)") { store.suggest(.new) }
                    }
                    if store.canSort {
                        Button("Sort Uncategorised (one Claude session)") { store.suggest(.sort) }
                    }
                } label: {
                    Image(systemName: "ellipsis").font(T.icon).foregroundStyle(T.iconInk)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .disabled(store.syncing)
                .accessibilityLabel("More")
            }
        }
    }
}

/// One artefact: category symbol, title (yours, if you renamed it), kind when not a web page, and
/// when it was updated ("shared" for someone else's, "pinning…" while a pin waits for the sync).
/// The right-click menu pins it, renames it in place, moves it between categories or hides it.
struct Row: View {
    let artefact: Artefact
    let symbol: String
    let when: String
    let isNew: Bool
    let selected: Bool
    let categories: [String]
    let category: String
    let hidden: Bool
    let renaming: Bool
    let creating: Bool
    let open: () -> Void
    let copy: () -> Void
    let moveTo: (String?) -> Void
    let setHidden: (Bool) -> Void
    let setPinned: (Bool) -> Void
    let startRename: () -> Void
    let rename: (String?) -> Void
    let cancelRename: () -> Void
    let startCreate: () -> Void
    let create: (String) -> Void
    @State private var hovering = false

    var body: some View {
        if renaming {
            InlineField(
                symbol: symbol, initial: artefact.title, placeholder: "Name",
                submit: { rename($0) }, cancel: cancelRename)
        } else if creating {
            InlineField(
                symbol: "folder", initial: "", placeholder: "New category for \(artefact.title)",
                submit: create, cancel: cancelRename)
        } else {
            button
        }
    }

    var button: some View {
        Button(action: open) {
            HStack(spacing: T.gap) {
                Image(systemName: symbol).font(T.icon).foregroundStyle(T.iconInk)
                    .frame(width: T.iconColumn)
                Text(artefact.title).font(T.body).foregroundStyle(T.inkBody)
                    .lineLimit(1).truncationMode(.middle)
                if artefact.kind != "web page" {
                    Text(artefact.kind).font(T.small).foregroundStyle(T.inkFaint)
                }
                Spacer(minLength: T.gap)
                if isNew {
                    Circle().fill(T.fresh).frame(width: T.newDot, height: T.newDot)
                        .accessibilityLabel("updated today")
                }
                Text(when).font(T.small).foregroundStyle(T.inkFaint)
                    .frame(width: T.timeColumn, alignment: .trailing)
            }
            .padding(.vertical, T.padRowV)
            .padding(.horizontal, T.padRowH)
            .background(
                RoundedRectangle(cornerRadius: T.radiusControl)
                    .fill(selected ? T.selected : (hovering ? T.hover : Color.clear))
            )
            .overlay(alignment: .leading) {
                if selected {
                    Capsule().fill(T.selectedBar).frame(width: T.selectedBarWidth)
                        .padding(.vertical, T.tight)
                }
            }
            .accessibilityAddTraits(selected ? .isSelected : [])
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(artefact.originalTitle.map { "Listed as \($0)\n\(artefact.url)" } ?? artefact.url)
        .accessibilityLabel("\(artefact.title), \(when)")
        .contextMenu {
            Button("Open", action: open)
            Button("Copy link", action: copy)
            Divider()
            Button(artefact.pinned ? "Unpin" : "Pin") { setPinned(!artefact.pinned) }
                .accessibilityLabel(artefact.pinned ? "Unpin" : "Pin")
            Button("Rename…", action: startRename)
            if artefact.originalTitle != nil {
                Button("Use the listed name") { rename(nil) }
            }
            Divider()
            Menu("Move to category") {
                ForEach(categories, id: \.self) { name in
                    Button {
                        moveTo(name)
                    } label: {
                        if name == category {
                            Label(name, systemImage: "checkmark")
                        } else {
                            Text(name)
                        }
                    }
                    .accessibilityLabel(name)
                }
                Divider()
                Button("New category…", action: startCreate)
                Button("Back to the rules") { moveTo(nil) }
            }
            Button(hidden ? "Unhide" : "Hide") { setHidden(!hidden) }
                .accessibilityLabel(hidden ? "Unhide" : "Hide")
        }
    }
}

/// A field in place of a row or heading: Return saves, Escape leaves things as they were. Used to
/// rename an artefact, name a new category and rename a category.
struct InlineField: View {
    let symbol: String
    let initial: String
    let placeholder: String
    let submit: (String) -> Void
    let cancel: () -> Void
    @State private var draft = ""
    @FocusState private var editing: Bool

    var body: some View {
        HStack(spacing: T.gap) {
            Image(systemName: symbol).font(T.icon).foregroundStyle(T.iconInk)
                .frame(width: T.iconColumn)
            TextField(placeholder, text: $draft)
                .textFieldStyle(.plain)
                .font(T.body)
                .foregroundStyle(T.ink)
                .focused($editing)
                .onSubmit { submit(draft) }
                .onKeyPress(.escape) {
                    cancel()
                    return .handled
                }
        }
        .padding(.vertical, T.padRowV)
        .padding(.horizontal, T.padRowH)
        .background(RoundedRectangle(cornerRadius: T.radiusControl).fill(T.field))
        .overlay(
            RoundedRectangle(cornerRadius: T.radiusControl).strokeBorder(
                T.hair, lineWidth: T.hairline)
        )
        .onAppear {
            draft = initial
            editing = true
        }
        .accessibilityLabel(placeholder)
    }
}

/// Claude's suggested categories, waiting for an answer: a line per category with
/// how many it places, then *Not now*, *Edit…* and *Keep*. *Edit…* turns the lines into ticks, so
/// only the wanted categories are kept; names and symbols can be changed afterwards from the
/// headings' menus. Nothing is written to the categories until *Keep*.
struct SuggestionCard: View {
    @ObservedObject var store: Store
    let suggestions: Suggestions

    var title: String {
        suggestions.mode == .new ? "Suggested categories" : "Place in your categories"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: T.tight) {
            HStack(spacing: T.tight) {
                Image(systemName: "sparkles").font(T.iconSmall).foregroundStyle(T.iconInk)
                    .frame(width: T.iconColumn)
                Text(title).font(T.smallStrong).foregroundStyle(T.inkDim)
                Spacer()
            }
            .padding(.horizontal, T.padRowH)
            .padding(.vertical, T.padRowV)
            ForEach(suggestions.categories, id: \.name) { c in
                line(c)
            }
            Text(summary).font(T.small).foregroundStyle(T.inkFaint)
                .padding(.horizontal, T.padRowH)
                .padding(.vertical, T.padRowV)
            HStack(spacing: T.gap) {
                Spacer()
                Button("Not now") { store.dismissSuggestions() }.buttonStyle(ToolButton())
                if suggestions.mode == .new && !store.editingSuggestions {
                    Button("Edit…") { store.editingSuggestions = true }.buttonStyle(ToolButton())
                }
                Button("Keep") { store.keepSuggestions() }.buttonStyle(ToolButton())
                    .disabled(store.chosenSuggestions.isEmpty)
                    .accessibilityLabel("Keep the ticked categories")
            }
            .padding(.horizontal, T.padRowH)
            .padding(.vertical, T.padRowV)
        }
        .padding(T.tight)
        .tile()
    }

    var summary: String {
        let library = store.listed.count
        let placed = suggestions.categories.filter { store.chosenSuggestions.contains($0.name) }
            .flatMap(\.urls)
        let count = Set(placed).count
        return suggestions.mode == .new
            ? "Places \(count) of \(library). From one short Claude session; nothing changes until Keep."
            : "Places \(count) that were in no category."
    }

    @ViewBuilder
    func line(_ c: Suggestions.Category) -> some View {
        let chosen = store.chosenSuggestions.contains(c.name)
        let label = HStack(spacing: T.gap) {
            Image(
                systemName: store.editingSuggestions
                    ? (chosen ? "checkmark.square" : "square") : c.symbol
            )
            .font(T.icon).foregroundStyle(T.iconInk)
            .frame(width: T.iconColumn)
            Text(c.name).font(T.body).foregroundStyle(chosen ? T.inkBody : T.inkFaint)
            if suggestions.mode == .new && !c.keywords.isEmpty {
                Text(c.keywords.joined(separator: ", ")).font(T.small).foregroundStyle(T.inkFaint)
                    .lineLimit(1).truncationMode(.tail)
            }
            Spacer(minLength: T.gap)
            Text("\(c.urls.count)").font(T.mono).foregroundStyle(T.inkFaint)
        }
        .padding(.horizontal, T.padRowH)
        .padding(.vertical, T.padRowV)
        .contentShape(Rectangle())
        if store.editingSuggestions {
            Button {
                if chosen {
                    store.chosenSuggestions.remove(c.name)
                } else {
                    store.chosenSuggestions.insert(c.name)
                }
            } label: {
                label
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(c.name), \(chosen ? "kept" : "left out")")
        } else {
            label
        }
    }
}
