#if os(macOS)
import AppKit
import SwiftUI

// The Mac's watch view: a floating panel on every Space that opens in a
// corner at 30% of the screen's width, keeps the picture's shape, snaps to
// the nearest corner after a drag, and remembers that corner per device.
@MainActor
@Observable
final class WatchPanel {
    static let shared = WatchPanel()
    private(set) var isFull = false

    @ObservationIgnored private var device: Device?
    @ObservationIgnored private var panel: NSPanel?
    @ObservationIgnored private var shownFor = "" // the device whose corner the panel keeps
    @ObservationIgnored private var small: NSRect? // the panel's frame before full screen
    @ObservationIgnored private var snapping: Task<Void, Never>?
    @ObservationIgnored private var shaped = false // sized to the picture's own shape

    // Called once at launch; the panel then opens and closes with watching.
    func setUp(device: Device) {
        guard self.device == nil else { return }
        self.device = device
        follow()
    }

    func toggleFullScreen() {
        guard let panel, let screen = panel.screen ?? NSScreen.main else { return }
        if let small {
            panel.setFrame(small, display: true, animate: true)
            self.small = nil
            isFull = false
        } else {
            small = panel.frame
            panel.setFrame(screen.frame, display: true, animate: true)
            isFull = true
        }
    }

    // Esc leaves full screen first, then closes.
    func escape() {
        if isFull {
            toggleFullScreen()
        } else {
            device?.close()
        }
    }

    private func follow() {
        withObservationTracking {
            _ = device?.remote
            _ = device?.watchEnded
            _ = device?.picturing
        } onChange: {
            Task { @MainActor in
                WatchPanel.shared.update()
                WatchPanel.shared.follow()
            }
        }
    }

    private func update() {
        guard let device else { return }
        if let shown = device.remote {
            open(for: shown)
            // The first frame tells the picture's shape, which the panel then takes.
            if let panel, device.picturing, !shaped, !isFull {
                shaped = true
                place(panel)
            }
        } else if device.watchEnded == nil {
            panel?.orderOut(nil)
            panel = nil
            small = nil
            isFull = false
        }
    }

    private func open(for name: String) {
        guard panel == nil || shownFor != name, let device else { return }
        shownFor = name
        shaped = false
        let panel = self.panel ?? make(device)
        self.panel = panel
        place(panel)
        panel.makeKeyAndOrderFront(nil)
    }

    // 30% of the screen's width, no taller than 60% of it, in the device's corner.
    private func place(_ panel: NSPanel) {
        guard let area = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?.visibleFrame else { return }
        let shape = device?.player?.size ?? CGSize(width: 16, height: 9)
        var width = area.width * 0.3
        var height = width * shape.height / shape.width
        if height > area.height * 0.6 {
            height = area.height * 0.6
            width = height * shape.width / shape.height
        }
        panel.contentAspectRatio = shape
        let corner = Corner(rawValue: UserDefaults.standard.integer(forKey: cornerKey)) ?? .bottomRight
        panel.setFrame(corner.frame(size: CGSize(width: width, height: height), in: area), display: true)
    }

    // Snaps once the drag has stopped for a moment.
    private func moved() {
        guard !isFull else { return }
        snapping?.cancel()
        snapping = Task {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled, let panel, let area = panel.screen?.visibleFrame else { return }
            let corner = Corner.nearest(to: CGPoint(x: panel.frame.midX, y: panel.frame.midY), in: area)
            UserDefaults.standard.set(corner.rawValue, forKey: cornerKey)
            panel.setFrame(corner.frame(size: panel.frame.size, in: area), display: true, animate: true)
        }
    }

    private var cornerKey: String { "watchCorner." + shownFor }

    private func make(_ device: Device) -> NSPanel {
        let panel = Panel(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 270),
            styleMask: [.nonactivatingPanel, .borderless, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: WatchView(device: device))
        NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: panel, queue: .main) { _ in
            MainActor.assumeIsolated { WatchPanel.shared.moved() }
        }
        return panel
    }

    // A borderless panel takes keys only when it says so; Esc and ⌘W close it.
    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { true }

        override func cancelOperation(_ sender: Any?) {
            WatchPanel.shared.escape()
        }

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "w" {
                WatchPanel.shared.device?.close()
                return true
            }
            return super.performKeyEquivalent(with: event)
        }
    }
}

// A corner of the screen the panel sits in.
private enum Corner: Int {
    case bottomRight, bottomLeft, topRight, topLeft

    static func nearest(to point: CGPoint, in area: CGRect) -> Corner {
        let right = point.x > area.midX
        let top = point.y > area.midY
        switch (top, right) {
        case (false, true): return .bottomRight
        case (false, false): return .bottomLeft
        case (true, true): return .topRight
        case (true, false): return .topLeft
        }
    }

    func frame(size: CGSize, in area: CGRect) -> CGRect {
        let gap = Look.Space.l
        let x = self == .bottomLeft || self == .topLeft ? area.minX + gap : area.maxX - size.width - gap
        let y = self == .topRight || self == .topLeft ? area.maxY - size.height - gap : area.minY + gap
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }
}
#endif
