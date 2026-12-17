#if os(macOS)
    import AppKit
    import SwiftUI

    // The quick-ask panel ⌥⇧Space opens over any app: it floats on every Space,
    // stays out of screen captures, and follows the chat on screen.
    @MainActor
    enum AskPanel {
        private static var device: Device?
        private static var panel: NSPanel?
        private static var kept = false  // an answer stays until closed
        private static var top: CGFloat = 0  // the panel grows down from here
        static var openMain: () -> Void = {}

        // Called once at launch, with how to bring the main window forward.
        static func setUp(device: Device, openMain: @escaping () -> Void) {
            guard panel == nil else { return }
            self.device = device
            self.openMain = openMain
            panel = make(device)
            followTurns()
            let center = NotificationCenter.default
            center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { note in
                MainActor.assumeIsolated {
                    guard isMain(note.object as? NSWindow) else { return }
                    kept = false
                    hide()
                }
            }
            center.addObserver(forName: NSWindow.didMoveNotification, object: panel, queue: .main) { _ in
                MainActor.assumeIsolated { remember() }
            }
            center.addObserver(forName: NSWindow.didResizeNotification, object: panel, queue: .main) { _ in
                MainActor.assumeIsolated { holdTop() }
            }
        }

        static func show(typing: Bool = false, hint: String = "") {
            guard let panel else { return }
            AskPanelState.shared.typing = typing
            AskPanelState.shared.hint = hint
            if !panel.isVisible {
                place()
            }
            panel.orderFrontRegardless()
            if typing {
                panel.makeKey()
            }
        }

        // Clicking elsewhere hides the panel only when nothing runs, talks or stays.
        static func hide(always: Bool = false) {
            let busy = device?.chats.open.running == true || device?.voice.talking == true
            guard always || mainInFront || (!busy && !kept) else { return }
            AskPanelState.shared.hint = ""
            panel?.orderOut(nil)
        }

        // Closing ends talking too.
        static func close() {
            if device?.voice.talking == true {
                device?.voice.talk(false)
            }
            kept = false
            hide(always: true)
        }

        // Esc steps back one thing at a time: Not now to the card, stop the turn, then close.
        static func escape() {
            guard let device else { return }
            if device.gate.card != nil {
                device.answerNeed(false)
            } else if device.chats.open.running {
                Task { await device.chats.open.stop() }
            } else {
                close()
            }
        }

        static func openInChat() {
            openMain()
            close()
        }

        private static var mainInFront: Bool {
            NSApp.isActive && isMain(NSApp.keyWindow)
        }

        private static func isMain(_ window: NSWindow?) -> Bool {
            window?.identifier?.rawValue.hasPrefix("xenon") == true
        }

        // Shows itself while a turn runs or xenon talks with the main window
        // behind, and keeps the answer.
        private static func followTurns() {
            withObservationTracking {
                _ = device?.chats.open.running
                _ = device?.voice.talking
            } onChange: {
                Task { @MainActor in
                    turnChanged()
                    followTurns()
                }
            }
        }

        private static func turnChanged() {
            guard let panel, let device else { return }
            if device.chats.open.running || device.voice.talking {
                if !mainInFront {
                    show()
                }
            } else if panel.isVisible {
                kept = true
            }
        }

        // Centred on the screen under the pointer, unless the person moved it there before.
        private static func place() {
            guard let panel, let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main
            else { return }
            let area = screen.visibleFrame
            let saved = UserDefaults.standard.array(forKey: spot(screen)) as? [Double]
            let x = saved?.first ?? area.midX - panel.frame.width / 2
            top = saved?.last ?? area.maxY - Look.Space.panelFromTop
            panel.setFrameOrigin(CGPoint(x: x, y: top - panel.frame.height))
            keepOnScreen()
        }

        private static func remember() {
            guard let panel, panel.isVisible, let screen = panel.screen else { return }
            top = panel.frame.maxY
            UserDefaults.standard.set([Double(panel.frame.minX), Double(top)], forKey: spot(screen))
        }

        // Growing with its content moves only the bottom edge.
        private static func holdTop() {
            guard let panel else { return }
            panel.setFrameOrigin(CGPoint(x: panel.frame.minX, y: top - panel.frame.height))
            keepOnScreen()
        }

        private static func keepOnScreen() {
            guard let panel, let area = (panel.screen ?? NSScreen.main)?.visibleFrame else { return }
            let frame = panel.frame
            let x = min(max(frame.minX, area.minX), area.maxX - frame.width)
            let y = min(max(frame.minY, area.minY), area.maxY - frame.height)
            if x != frame.minX || y != frame.minY {
                panel.setFrameOrigin(CGPoint(x: x, y: y))
            }
        }

        // The place is remembered per screen.
        private static func spot(_ screen: NSScreen) -> String {
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            return "askPanel." + (number?.stringValue ?? screen.localizedName)
        }

        private static func make(_ device: Device) -> NSPanel {
            let panel = FloatingPanel(
                contentRect: NSRect(x: 0, y: 0, width: Look.Size.panelWidth, height: 64),
                styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            panel.isFloatingPanel = true
            panel.level = .floating
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.sharingType = .none  // xenon's own screen tools and sharing never see it
            panel.hidesOnDeactivate = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
            let content = NSHostingView(rootView: AskPanelView(device: device))
            content.sizingOptions = [.preferredContentSize]
            panel.contentView = content
            return panel
        }

        // A borderless panel can't take typing unless it says so.
        private final class FloatingPanel: NSPanel {
            override var canBecomeKey: Bool { true }

            override func resignKey() {
                super.resignKey()
                AskPanel.hide()
            }

            override func cancelOperation(_ sender: Any?) {
                AskPanel.escape()
            }
        }
    }

    // What the panel shows that isn't the chat's: whether the field is open, and a hint.
    @MainActor
    @Observable
    final class AskPanelState {
        static let shared = AskPanelState()
        var typing = false
        var hint = ""
    }
#endif
