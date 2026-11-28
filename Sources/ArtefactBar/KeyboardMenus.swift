import AppKit
import ArtefactBarCore
import SwiftUI

/// A menu item that runs a closure when chosen.
final class ActionItem: NSMenuItem {
    private let handler: () -> Void

    init(
        _ title: String, checked: Bool = false, symbol: String? = nil,
        _ handler: @escaping () -> Void
    ) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
        state = checked ? .on : .off
        if let symbol { image = NSImage(systemSymbolName: symbol, accessibilityDescription: title) }
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func fire() { handler() }
}

/// The keyboard route to everything the pointer reaches through a menu or button. Two native
/// menus open from the search field, so arrows, type-ahead and Return work as in any Mac menu:
/// Cmd-K for the selected row (the right-click menu) and Cmd-J for the panel (folds, footer
/// actions, suggestions, category headings).
@MainActor
enum KeyboardMenus {
    /// True when the search field has text selected, so Cmd-C should copy that text.
    static var fieldHasSelection: Bool {
        guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView else { return false }
        return editor.selectedRange().length > 0
    }

    /// Shows the selected row's menu. False when no row is selected.
    static func showRowMenu(_ store: Store) -> Bool {
        guard let (section, a) = store.selectedRow else { return false }
        let id = store.rowID(section, a)
        let menu = NSMenu(title: a.title)
        menu.autoenablesItems = false
        menu.addItem(ActionItem("Open") { store.open(a) })
        menu.addItem(ActionItem("Copy link") { store.copy(a) })
        menu.addItem(.separator())
        menu.addItem(
            ActionItem(a.pinned ? "Unpin" : "Pin") { store.setPinned(a, !a.pinned) })
        menu.addItem(ActionItem("Rename…") { store.renaming = id })
        if a.originalTitle != nil {
            menu.addItem(ActionItem("Use the listed name") { store.rename(a, to: nil) })
        }
        menu.addItem(.separator())
        let move = NSMenu(title: "Move to category")
        let current = store.category(for: a)
        for name in store.categoriser.names {
            move.addItem(ActionItem(name, checked: name == current) { store.move(a, to: name) })
        }
        if !move.items.isEmpty { move.addItem(.separator()) }
        move.addItem(ActionItem("New category…") { store.creatingCategory = id })
        move.addItem(ActionItem("Back to the rules") { store.move(a, to: nil) })
        let moveItem = NSMenuItem(title: "Move to category", action: nil, keyEquivalent: "")
        moveItem.submenu = move
        menu.addItem(moveItem)
        let hidden = store.isHidden(a)
        menu.addItem(ActionItem(hidden ? "Unhide" : "Hide") { store.setHidden(a, !hidden) })
        show(menu)
        return true
    }

    /// Shows the panel menu: folds, the footer's actions, the suggestion card and the
    /// category headings' own actions.
    static func showPanelMenu(_ store: Store) {
        let menu = NSMenu(title: "Panel")
        menu.autoenablesItems = false
        let sections = store.sections
        if store.query.isEmpty {
            for s in sections where s.kind.folds {
                let open = store.isOpen(s)
                menu.addItem(
                    ActionItem("\(open ? "Fold" : "Open") \(s.title) (\(s.total))") {
                        withAnimation(T.ease) { store.toggle(s.title) }
                    })
                if open && !s.older.isEmpty {
                    let shown = store.showsOlder(s)
                    menu.addItem(
                        ActionItem(
                            "\(shown ? "Fold" : "Open") older in \(s.title) (\(s.older.count))"
                        ) {
                            withAnimation(T.ease) { store.toggleOlder(s.title) }
                        })
                }
            }
            menu.addItem(.separator())
        }
        if let offer = store.offered, store.query.isEmpty {
            let title = offer.mode == .new ? "Suggested categories" : "Place in your categories"
            let card = NSMenu(title: title)
            if offer.mode == .new && !store.editingSuggestions {
                card.addItem(ActionItem("Edit…") { store.editingSuggestions = true })
            }
            card.addItem(
                ActionItem("Keep the ticked categories") { store.keepSuggestions() }
                    .disabled(store.chosenSuggestions.isEmpty))
            card.addItem(ActionItem("Not now") { store.dismissSuggestions() })
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.submenu = card
            menu.addItem(item)
            menu.addItem(.separator())
        }
        let editable = sections.compactMap { store.editableName($0) }
        if !editable.isEmpty {
            let all = NSMenu(title: "Edit a category")
            for name in editable {
                let one = NSMenu(title: name)
                one.addItem(ActionItem("Rename…") { store.renamingCategory = name })
                let symbols = NSMenu(title: "Symbol")
                for symbol in Suggestions.symbols {
                    symbols.addItem(
                        ActionItem(symbol, symbol: symbol) { store.setSymbol(symbol, for: name) })
                }
                let symbolItem = NSMenuItem(title: "Symbol", action: nil, keyEquivalent: "")
                symbolItem.submenu = symbols
                one.addItem(symbolItem)
                one.addItem(.separator())
                one.addItem(ActionItem("Delete category…") { store.deleteCategory(name) })
                let item = NSMenuItem(title: name, action: nil, keyEquivalent: "")
                item.submenu = one
                all.addItem(item)
            }
            let item = NSMenuItem(title: "Edit a category", action: nil, keyEquivalent: "")
            item.submenu = all
            menu.addItem(item)
            menu.addItem(.separator())
        }
        if store.undoNote != nil {
            menu.addItem(ActionItem("Undo \(store.undoNote ?? "")") { store.undo() })
        }
        menu.addItem(
            ActionItem(store.syncing ? "Syncing…" : "Refresh") { store.refresh() }
                .disabled(store.syncing))
        if store.canSuggest {
            menu.addItem(
                ActionItem("Suggest categories (one Claude session)") { store.suggest(.new) }
                    .disabled(store.syncing))
        }
        if store.canSort {
            menu.addItem(
                ActionItem("Sort Uncategorised (one Claude session)") { store.suggest(.sort) }
                    .disabled(store.syncing))
        }
        show(menu)
    }

    /// Pops the menu up inside the panel's top-left corner, where the eye already is.
    private static func show(_ menu: NSMenu) {
        guard let window = NSApp.keyWindow else { return }
        let frame = window.frame
        let at = NSPoint(
            x: frame.minX + T.menuInset, y: frame.maxY - T.menuInset)
        menu.popUp(positioning: nil, at: at, in: nil)
    }
}

extension NSMenuItem {
    /// Greys the item out when `yes`, and returns it for chaining.
    fileprivate func disabled(_ yes: Bool) -> Self {
        isEnabled = !yes
        return self
    }
}
