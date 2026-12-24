import AppKit
import Combine
import SwiftUI

/// The menu bar icon and the panel that opens under it.
final class StatusPanel: NSObject, NSWindowDelegate {
    /// Clear space around the panel. The glass draws its shadow there, and the top separates
    /// the panel from the menu bar.
    private static let margin = NSEdgeInsets(top: 6, left: 24, bottom: 24, right: 24)
    private static let windowWidth = PanelView.width + margin.left + margin.right

    private let buds: BudsConnection
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let panel = KeyPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private var statusObserver: AnyCancellable?
    private var clickMonitor: Any?
    private var topLeft = NSPoint.zero
    private var contentHeight: CGFloat = 0
    private var closedAt = Date.distantPast

    init(buds: BudsConnection) {
        self.buds = buds
        super.init()

        let image = NSImage(systemSymbolName: "earbuds", accessibilityDescription: "Buds Bar")
        image?.isTemplate = true
        item.button?.image = image
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.sendAction(on: .leftMouseDown)
        statusObserver = buds.$status.sink { [weak self] in self?.item.button?.appearsDisabled = $0 != .ready }

        let content = LivePanel(buds: buds)
            .fixedSize(horizontal: false, vertical: true)
            .padding(EdgeInsets(top: Self.margin.top, leading: Self.margin.left,
                                bottom: Self.margin.bottom, trailing: Self.margin.right))
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { [weak self] in self?.fit($0) }
            // The zero minimum keeps this frame at the window's size, so taller content stays at the top.
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
        let hostingView = NSHostingView(rootView: content)
        hostingView.sizingOptions = []
        panel.contentView = hostingView
        panel.setContentSize(NSSize(width: Self.windowWidth, height: 1))
        panel.delegate = self
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // The window's own shadow shows square corners behind the glass.
        if #available(macOS 26, *) { panel.hasShadow = false } else { panel.hasShadow = true }
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.margin = Self.margin
        panel.onCancel = { [weak self] in self?.close() }
    }

    @objc private func toggle() {
        // The click that closed the panel by taking focus away must not reopen it.
        if panel.isVisible { close() } else if Date().timeIntervalSince(closedAt) > 0.25 { open() }
    }

    private func open() {
        guard let button = item.button, let window = button.window else { return }
        buds.refresh()
        panel.layoutIfNeeded()
        let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = (window.screen ?? NSScreen.main)?.visibleFrame ?? anchor
        let width = PanelView.width
        let x = min(max(anchor.midX - width / 2, screen.minX + 8), screen.maxX - width - 8)
        topLeft = NSPoint(x: x - Self.margin.left, y: anchor.minY)
        panel.setFrameTopLeftPoint(topLeft)
        panel.makeKeyAndOrderFront(nil)
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.close()
        }
    }

    private func close() {
        guard panel.isVisible else { return }
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        closedAt = Date()
        panel.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        close()
    }

    /// Makes room before the content grows, and gives it up only after the content has shrunk,
    /// so the window never cuts off the animation.
    private func fit(_ height: CGFloat) {
        contentHeight = height
        if !panel.isVisible || height > panel.frame.height { resize() }
        DispatchQueue.main.asyncAfter(deadline: .now() + PanelView.animationDuration + 0.05) { [weak self] in
            guard let self, self.contentHeight == height else { return }
            self.resize()
            self.panel.invalidateShadow()
        }
    }

    /// Windows grow upwards by default; keep the panel hanging from the menu bar.
    private func resize() {
        guard panel.frame.height != contentHeight else { return }
        panel.setFrame(NSRect(x: topLeft.x, y: topLeft.y - contentHeight, width: Self.windowWidth, height: contentHeight),
                       display: true)
    }
}

private final class KeyPanel: NSPanel {
    var onCancel: (() -> Void)?
    var margin = NSEdgeInsets()

    override var canBecomeKey: Bool { true }

    /// The shadow belongs to the window, but a click on it is a click outside the panel.
    override func sendEvent(_ event: NSEvent) {
        let visible = NSRect(x: margin.left, y: margin.bottom, width: frame.width - margin.left - margin.right,
                             height: frame.height - margin.top - margin.bottom)
        if event.type == .leftMouseDown, !visible.contains(event.locationInWindow) {
            onCancel?()
        } else {
            super.sendEvent(event)
        }
    }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}
