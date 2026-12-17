#if os(macOS)
    import AppKit
    import SwiftUI

    // The Mac's watch view: a floating panel on every Space at 30% of the
    // screen's width that keeps the picture's shape, stays where the person drags
    // it, and opens there again for that device.
    @MainActor
    @Observable
    final class WatchPanel {
        static let shared = WatchPanel()
        private(set) var isFull = false

        @ObservationIgnored private var device: Device?
        @ObservationIgnored private var panel: NSPanel?
        @ObservationIgnored private var shownFor = ""  // the device whose place the panel keeps
        @ObservationIgnored private var small: NSRect?  // the panel's frame before full screen
        @ObservationIgnored private var shapedTo: CGSize?  // the picture size the panel has the shape of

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
                _ = device?.pictureSize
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
                // The panel takes the picture's shape from its first frame, and
                // again when it turns.
                if let panel, let size = device.pictureSize, size != shapedTo, !isFull {
                    shapedTo = size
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
            shapedTo = nil
            let panel = self.panel ?? make(device)
            self.panel = panel
            place(panel)
            panel.makeKeyAndOrderFront(nil)
        }

        // 30% of the screen's width, no taller than 60% of it, where the person
        // last left it, else in the bottom-right corner.
        private func place(_ panel: NSPanel) {
            guard let area = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?.visibleFrame else {
                return
            }
            let shape = device?.player?.size ?? CGSize(width: 16, height: 9)
            var width = area.width * 0.3
            var height = width * shape.height / shape.width
            if height > area.height * 0.6 {
                height = area.height * 0.6
                width = height * shape.width / shape.height
            }
            panel.contentAspectRatio = shape
            let gap = Look.Space.l
            var origin = CGPoint(x: area.maxX - width - gap, y: area.minY + gap)
            if let left = UserDefaults.standard.string(forKey: placeKey) {
                origin = NSPointFromString(left)
            }
            // Kept on screen, as the screen may have changed since.
            origin.x = min(max(origin.x, area.minX), area.maxX - width)
            origin.y = min(max(origin.y, area.minY), area.maxY - height)
            panel.setFrame(CGRect(origin: origin, size: CGSize(width: width, height: height)), display: true)
        }

        // Remembers where the person left it, for this device's next watch.
        private func moved() {
            guard !isFull, let panel else { return }
            UserDefaults.standard.set(NSStringFromPoint(panel.frame.origin), forKey: placeKey)
        }

        private var placeKey: String { "watchPlace." + shownFor }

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

#endif
