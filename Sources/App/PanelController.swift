import AppKit
import SwiftUI

/// Takes the keyboard without making the app active, so the app you were in keeps its place.
final class PromptPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class PanelController: NSObject, NSWindowDelegate {
    let panel: PromptPanel
    private let model: AppModel
    private let hosting: NSHostingView<AnyView>
    private var compactHeight: CGFloat = 150
    private var monitor: Any?

    init(model: AppModel) {
        self.model = model
        panel = PromptPanel(contentRect: NSRect(x: 0, y: 0, width: PanelView.barWidth, height: 150),
                            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: true)
        hosting = NSHostingView(rootView: AnyView(EmptyView()))
        super.init()
        hosting.rootView = AnyView(PanelRoot(model: model) { [weak self] height in self?.compactHeightChanged(height) })
        hosting.sizingOptions = []
        panel.contentView = hosting
        panel.title = Branding.name
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // The glass draws its own shadow, and SwiftUI animates its arrival.
        panel.hasShadow = false
        panel.animationBehavior = .none
        panel.delegate = self
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let handled = MainActor.assumeIsolated { self?.handle(event) ?? false }
            return handled ? nil : event
        }
        observeSize()
    }

    var isVisible: Bool { panel.isVisible }

    func toggle() {
        if panel.isVisible, panel.isKeyWindow { hide() } else { show() }
    }

    func show() {
        if !panel.isVisible { model.prepareToShow() }
        resize()
        panel.makeKeyAndOrderFront(nil)
        model.isPresented = true
    }

    func hide() {
        panel.orderOut(nil)
        model.isPresented = false
    }

    func windowDidResignKey(_ notification: Notification) {
        // Sheets and menus of the panel also take the keyboard for a moment.
        guard !model.isPinned, panel.attachedSheet == nil else { return }
        hide()
    }

    // MARK: Size

    private func observeSize() {
        withObservationTracking {
            _ = (model.isExpanded, model.threads.count, model.settings.cardWidth, model.screen)
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.resize()
                self?.observeSize()
            }
        }
    }

    private func compactHeightChanged(_ height: CGFloat) {
        guard abs(height - compactHeight) > 0.5 else { return }
        compactHeight = height
        if !model.isExpanded { resize() }
    }

    /// The top edge and the centre stay where they are, so the text box doesn't move when answers appear.
    /// The window is clear, so it can change size at once while the glass inside it animates.
    private func resize() {
        let mouse = NSEvent.mouseLocation
        let current = panel.isVisible ? panel.screen : nil
        guard let screen = current ?? NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        let frame = Self.frame(in: screen.visibleFrame, cards: model.screen == .history ? 0 : model.threads.count,
                               cardWidth: CGFloat(model.settings.cardWidth), isExpanded: model.isExpanded, compactHeight: compactHeight)
        guard frame != panel.frame else { return }
        panel.setFrame(frame, display: true)
    }

    static func frame(in area: NSRect, cards: Int, cardWidth: CGFloat, isExpanded: Bool, compactHeight: CGFloat) -> NSRect {
        let margin = PanelView.margin, gap = PanelView.traySpacing
        let top = min(area.maxY, area.maxY - area.height * 0.10 + margin)
        let row = CGFloat(cards) * cardWidth + CGFloat(cards + 1) * gap
        let width = min(area.width - 24, max(PanelView.barWidth, isExpanded ? row : 0) + margin * 2)
        let height = isExpanded ? min(860, top - area.minY) : compactHeight
        return NSRect(x: (area.midX - width / 2).rounded(), y: (top - height).rounded(), width: width.rounded(), height: height.rounded())
    }

    // MARK: Keys

    private func handle(_ event: NSEvent) -> Bool {
        guard event.window === panel, panel.attachedSheet == nil else { return false }
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if event.keyCode == 53, flags.isEmpty {
            // Esc first cancels an unfinished composition, for example in Japanese.
            if (panel.firstResponder as? NSTextView)?.hasMarkedText() == true { return false }
            if model.screen == .history { model.screen = .chat } else { hide() }
            return true
        }
        if flags == [.command, .shift], key == "c" { model.copyAll(); return true }
        guard flags == .command else { return false }
        // Key positions, so these also work while a non-Latin keyboard layout is active.
        switch event.keyCode {
        case 45: model.newChat()
        case 16: if model.screen == .history { model.screen = .chat } else { model.showHistory() }
        case 43: model.openSettings()
        case 47: model.stopAll()
        case 13: hide()
        case 29: model.prepareFocusMain()
        case 18, 19, 20, 21, 23, 22, 26, 28, 25:
            model.focus(card: [18: 0, 19: 1, 20: 2, 21: 3, 23: 4, 22: 5, 26: 6, 28: 7, 25: 8][event.keyCode]!)
        default: return false
        }
        return true
    }
}

/// Reports the height the panel needs while it shows only the text box.
private struct PanelRoot: View {
    var model: AppModel
    var onCompactHeight: (CGFloat) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        PanelView(model: model)
            .fixedSize(horizontal: false, vertical: !model.isExpanded)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if !model.isExpanded { onCompactHeight($0) } }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .scaleEffect(model.isPresented || reduceMotion ? 1 : 0.96, anchor: .top)
            .opacity(model.isPresented ? 1 : 0)
            .animation(model.isPresented ? .spring(duration: 0.28, bounce: 0.22) : nil, value: model.isPresented)
            .ignoresSafeArea()
    }
}
