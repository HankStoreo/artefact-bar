import AppKit
import ArtefactBarCore
import SwiftUI

/// A borderless panel under the menu bar icon. It closes when it loses focus or on Esc.
final class Panel: NSPanel {
    private var top: CGFloat?
    var onHide: () -> Void = {}

    init<V: View>(root: V) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: T.panelWidth, height: T.listMaxHeight),
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView], backing: .buffered,
            defer: false)
        isFloatingPanel = true
        level = .popUpMenu
        hidesOnDeactivate = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false  // SwiftUI draws the shadow in the edge's colour
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        let host = NSHostingController(rootView: root.raised(edge: T.edge).padding(T.panelMargin))
        host.sizingOptions = .preferredContentSize
        contentViewController = host
    }

    override var canBecomeKey: Bool { true }

    func show(below icon: NSRect) {
        let size = contentViewController?.view.fittingSize ?? frame.size
        let screen = NSScreen.screens.first { $0.frame.contains(icon.origin) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? .zero
        let pinnedTop = icon.minY - T.tight + T.panelMargin
        top = pinnedTop
        let x = min(
            max(icon.midX - size.width / 2, visible.minX + T.gap), visible.maxX - size.width - T.gap
        )
        setFrame(
            NSRect(x: x, y: pinnedTop - size.height, width: size.width, height: size.height),
            display: true)
        NSApp.activate()
        makeKeyAndOrderFront(nil)
    }

    override func resignKey() {
        super.resignKey()
        orderOut(nil)
    }

    override func cancelOperation(_ sender: Any?) { orderOut(nil) }

    override func orderOut(_ sender: Any?) {
        super.orderOut(sender)
        onHide()
    }

    // Folding changes the height; keep the top edge pinned under the menu bar.
    override func setFrame(_ r: NSRect, display: Bool) {
        var r = r
        if let top { r.origin.y = top - r.height }
        super.setFrame(r, display: display)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let store = Store()
    var panel: Panel?
    var timer: Timer?
    /// When the open shuffle and the current sync started; the icon animates while either runs.
    var shuffleStart: Date?
    var syncStart: Date?
    var ticking = false
    /// How far the cards have turned from the menu bar's ink to the open colour (0 to 1), and the
    /// fade under way: where it started from and when.
    var tint: CGFloat = 0
    var tintOpen = false
    var tintFrom: CGFloat = 0
    var tintStart: Date?

    func applicationDidFinishLaunching(_ n: Notification) {
        item.button?.target = self
        item.button?.action = #selector(toggle)
        panel = Panel(root: PanelView(store: store))
        panel?.onHide = { [weak self] in
            self?.item.button?.highlight(false)
            self?.updateIcon()
        }
        store.onClose = { [weak self] in self?.panel?.orderOut(nil) }
        store.onChange = { [weak self] in self?.updateIcon() }
        store.reload()
        timer = Timer.scheduledTimer(withTimeInterval: T.iconRefresh, repeats: true) { _ in
            MainActor.assumeIsolated { self.store.reload() }
        }
    }

    var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// A warning icon when the manifest is missing, unreadable or stale (state is visible).
    /// Otherwise the mark: a dot when something is new since the panel last opened, the fan
    /// breathing while a sync runs, and a shuffle when the panel opens.
    func updateIcon() {
        if store.syncing { syncStart = syncStart ?? Date() } else { syncStart = nil }
        item.button?.toolTip = store.footer.text
        guard !store.freshness.needsAttention || store.syncing else {
            item.button?.image = NSImage(
                systemSymbolName: "exclamationmark.triangle",
                accessibilityDescription: "Artefacts need a sync")
            return
        }
        let now = Date()
        var fan = T.markFan
        var moving = false
        if let start = shuffleStart, now.timeIntervalSince(start) < T.markShuffle {
            fan = Mark.shuffleFan(at: now.timeIntervalSince(start) / T.markShuffle)
            moving = true
        } else if let start = syncStart {
            shuffleStart = nil
            fan = reduceMotion ? T.markSyncFan : Mark.syncFan(after: now.timeIntervalSince(start))
            moving = !reduceMotion
        } else {
            shuffleStart = nil
        }
        let open = panel?.isVisible == true
        if open != tintOpen {
            tintOpen = open
            tintFrom = tint
            tintStart = now
        }
        if let start = tintStart {
            let p = min(now.timeIntervalSince(start) / T.markTint, 1)
            let eased = CGFloat(p * p * (3 - 2 * p))
            tint = tintFrom + ((open ? 1 : 0) - tintFrom) * eased
            if p < 1 { moving = true } else { tintStart = nil }
        }
        item.button?.image = Mark.image(fan: fan, dot: store.hasNew, colour: colour())
        if moving && !ticking {
            ticking = true
            DispatchQueue.main.asyncAfter(deadline: .now() + T.markFrame) { [weak self] in
                MainActor.assumeIsolated {
                    self?.ticking = false
                    self?.updateIcon()
                }
            }
        }
    }

    /// The cards' colour at the current `tint`; nil at rest, so the mark stays a template image.
    /// Mid-fade it blends from the menu bar's ink (as macOS draws a template) to the open colour.
    func colour() -> NSColor? {
        guard tint > 0, let button = item.button else { return nil }
        let appearance = button.effectiveAppearance
        let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        var target = T.markColour(store.config)
        appearance.performAsCurrentDrawingAppearance {
            target = target.usingColorSpace(.sRGB) ?? target
        }
        let ink = dark ? T.markInkDark : T.markInkLight
        return ink.blended(withFraction: tint, of: target) ?? target
    }

    @objc func toggle() {
        guard let panel else { return }
        if panel.isVisible {
            panel.orderOut(nil)
            return
        }
        store.opened()
        guard let b = item.button, let w = b.window else { return }
        panel.show(below: w.convertToScreen(b.convert(b.bounds, to: nil)))
        // Show the click: the button stays highlighted while the panel is open, and the cards shuffle.
        DispatchQueue.main.async { b.highlight(panel.isVisible) }
        if !reduceMotion && !store.syncing { shuffleStart = Date() }
        updateIcon()
        DispatchQueue.main.async { self.store.entered = true }  // after the hidden frame is drawn
    }
}
