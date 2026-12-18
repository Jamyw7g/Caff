import AppKit
import Combine
import SwiftUI

@main
struct CaffApp: App {
    @NSApplicationDelegateAdaptor(MenuBarController.self) private var menuBar

    var body: some Scene {
        Settings { EmptyView() }
    }
}

private final class MenuBarController: NSObject, NSApplicationDelegate {
    private let sessions = WakeSessions()
    private lazy var item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private lazy var panel = MenuPanel(item: item, sessions: sessions)
    private var statusObservation: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        item.button?.target = self
        item.button?.action = #selector(togglePanel)
        item.button?.sendAction(on: .leftMouseDown)
        // Keep the chevron until orderOut, even if a session ends during the animation.
        statusObservation = panel.publisher(for: \.isVisible, options: [.initial, .new])
            .removeDuplicates()
            .combineLatest(sessions.objectWillChange.receive(on: DispatchQueue.main).prepend(()))
            .sink { [weak self] visible, _ in self?.updateIcon(panelVisible: visible) }
    }

    private func updateIcon(panelVisible: Bool) {
        let status = sessions.status
        let label = String(localized: "Caff · \(status.title)")
        let symbol = panelVisible ? "chevron.up" : status.symbol
        item.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        item.button?.setAccessibilityLabel(label)
        item.button?.setAccessibilityExpanded(panelVisible)
    }

    @objc private func togglePanel() {
        if panel.isOpen {
            panel.dismiss()
        } else {
            panel.present()
        }
    }
}

@Observable final class PanelPresentation {
    var isExpanded = false
    var anchor = UnitPoint.top
}

private final class MenuPanel: NSPanel {
    private let item: NSStatusItem
    private let presentation = PanelPresentation()
    private var presentationID = 0
    private(set) var isOpen = false
    override var canBecomeKey: Bool { true }

    init(item: NSStatusItem, sessions: WakeSessions) {
        self.item = item
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        animationBehavior = .none
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .popUpMenu
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]

        let host = NSHostingView(rootView: ContentView(sessions: sessions, presentation: presentation)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { [weak self] size in
                // Resize after SwiftUI finishes laying out the new page.
                guard let self, isOpen else { return }
                DispatchQueue.main.async { [weak self, presentationID] in
                    guard let self, isOpen, self.presentationID == presentationID else { return }
                    position(size)
                }
            }
            // Keep the header anchored while the window adopts the new height on the next turn.
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .top))
        host.sizingOptions = [.intrinsicContentSize]
        contentView = host
    }

    private var iconFrame: NSRect? {
        guard let button = item.button, let window = button.window else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }

    private func position(_ size: CGSize) {
        guard let icon = iconFrame, let statusWindow = item.button?.window, let screen = statusWindow.screen,
              size.width > 0, size.height > 0 else { return }
        let bounds = screen.visibleFrame.insetBy(dx: 6, dy: 0)
        let x = min(max(icon.midX - size.width / 2, bounds.minX), bounds.maxX - size.width)
        // The button changes height when the cup becomes a chevron. Keep a 2 pt gap below the menu bar.
        let origin = NSPoint(x: x.rounded(), y: statusWindow.frame.minY - 2 - size.height)
        let target = NSRect(origin: origin, size: size).integral
        if frame != target {
            // AppKit moves the window's bottom edge before resizing its content view.
            // Match the host first so SwiftUI never lays out against the previous height.
            contentView?.setFrameSize(target.size)
            setFrame(target, display: false)
        }
        // At the edge of a display the icon can be off-center above the panel.
        let fraction = (icon.midX - frame.minX) / frame.width
        presentation.anchor = UnitPoint(x: min(max(fraction, 0), 1), y: 0)
    }

    func present() {
        guard !isOpen, let contentView else { return }
        isOpen = true
        presentationID += 1
        position(contentView.intrinsicContentSize)
        ignoresMouseEvents = false
        makeKeyAndOrderFront(nil)
        // Let AppKit finish the initial layout before animating the hosted view.
        DispatchQueue.main.async { [weak self, presentationID] in
            guard let self, isOpen, self.presentationID == presentationID else { return }
            withAnimation(.spring(duration: 0.34, bounce: 0.14)) {
                self.presentation.isExpanded = true
            }
        }
    }

    func dismiss() {
        guard isOpen else { return }
        isOpen = false
        ignoresMouseEvents = true
        withAnimation(.timingCurve(0.42, 0, 0.78, 0.34, duration: 0.21), completionCriteria: .removed) {
            presentation.isExpanded = false
        } completion: { [weak self, presentationID] in
            // An interrupted close must never hide a later presentation.
            guard let self, !isOpen, self.presentationID == presentationID else { return }
            orderOut(nil)
        }
    }

    override func resignKey() {
        super.resignKey()
        // A click on the status item can resign the panel before its button action fires.
        if NSEvent.pressedMouseButtons & 1 != 0, iconFrame?.contains(NSEvent.mouseLocation) == true {
            return
        }
        dismiss()
    }

    override func cancelOperation(_ sender: Any?) { dismiss() }
}
