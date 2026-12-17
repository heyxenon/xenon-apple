#if os(macOS)
    import AppKit
    import SwiftUI

    // Cursor draws xenon's pointer where the screen tools act, in a click-through
    // panel that their one-window pictures never capture.
    @MainActor
    enum Cursor {
        private static let scene = CursorScene()
        private static let panel = makePanel()
        // area is the screen the panel covers, in the tools' top-left points.
        private static var area: CGRect?
        // spot outlives the dot's fade, so the next action glides on from there.
        private static var spot: CGPoint?
        private static var resting: Task<Void, Never>?

        // tap keeps the cursor up while the button is held.
        static func tap(at point: CGPoint, holding seconds: Double = 0) async {
            await glide(to: point)
            show(.ripple, at: point, lasting: max(CursorLook.ripple, seconds))
        }

        // drag moves the dot along with the drag, leaving a trail.
        static func drag(from start: CGPoint, to end: CGPoint, seconds: Double) async {
            await glide(to: start)
            show(.trail(to: local(end), seconds: seconds), at: start, lasting: seconds + CursorLook.trailFade)
            // One frame first, so a dot that just appeared is drawn at the start.
            try? await Task.sleep(for: .milliseconds(16))
            withAnimation(reduceMotion ? nil : Animation.linear(duration: seconds)) {
                scene.dot = local(end)
            }
            spot = end
        }

        // type shows a caret, never the text, which may be a password.
        static func type(at field: CGPoint?) async {
            if let field {
                await glide(to: field)
            }
            guard let place = field ?? shownSpot ?? mainScreenCentre else { return }
            show(.caret, at: place, lasting: chipTime)
        }

        // key shows the key beside the dot, or mid-screen while the dot is hidden.
        static func key(_ name: String) {
            guard let place = shownSpot ?? mainScreenCentre else { return }
            show(.key(name), at: place, lasting: chipTime)
        }

        static func scroll(at point: CGPoint, direction: String) async {
            await glide(to: point)
            show(.scroll(direction), at: point, lasting: CursorLook.scroll)
        }

        // pinch shows two fingertips moving apart for out, or together.
        static func pinch(at point: CGPoint, out: Bool, seconds: Double) async {
            await glide(to: point)
            show(.pinch(out: out, seconds: seconds), at: point, lasting: seconds + CursorLook.trailFade)
        }

        // glide returns once the dot is at point, which it reaches at once on the
        // first action, on another screen, or under Reduce Motion.
        private static func glide(to point: CGPoint) async {
            guard let screen = screen(holding: point) else { return }
            let changedScreen = bringUp(on: screen)
            let from = spot
            spot = point
            guard let from, !changedScreen, !reduceMotion else {
                appear(at: point)
                rest(after: 0)
                return
            }
            let seconds = glideTime(from: from, to: point)
            // The fade is set now, so a dot whose effect never plays still goes.
            rest(after: seconds)
            withAnimation(.linear(duration: CursorLook.appear)) {
                scene.dotShown = true
            }
            withAnimation(CursorLook.ease(seconds)) {
                scene.dot = local(point)
            }
            try? await Task.sleep(for: .seconds(seconds))
        }

        private static func glideTime(from start: CGPoint, to end: CGPoint) -> Double {
            let distance = Double(hypot(end.x - start.x, end.y - start.y))
            if distance < 1 {
                return 0
            }
            return min(CursorLook.shortestGlide + distance * CursorLook.glidePerPoint, CursorLook.longestGlide)
        }

        // A new id makes SwiftUI fade in a fresh dot rather than move the old one.
        private static func appear(at point: CGPoint) {
            withAnimation(.linear(duration: CursorLook.appear)) {
                scene.dot = local(point)
                scene.dotShown = true
                scene.dotID += 1
            }
        }

        // show keeps the cursor up until a second after the effect ends.
        private static func show(_ kind: CursorEffect.Kind, at point: CGPoint, lasting seconds: Double) {
            guard let screen = screen(holding: point) else { return }
            bringUp(on: screen)
            scene.effect = CursorEffect(kind: kind, at: local(point))
            rest(after: seconds)
        }

        // bringUp says whether the panel had to move to another screen.
        @discardableResult
        private static func bringUp(on screen: NSScreen) -> Bool {
            let frame = quartzFrame(of: screen)
            let changedScreen = frame != area
            if changedScreen {
                area = frame
                panel.setFrame(screen.frame, display: false)
                scene.size = screen.frame.size
            }
            panel.orderFrontRegardless()
            withAnimation(.linear(duration: CursorLook.appear)) {
                scene.framed = true
            }
            return changedScreen
        }

        // rest fades the cursor a second after the given seconds, unless another
        // action comes first.
        private static func rest(after seconds: Double) {
            resting?.cancel()
            resting = Task {
                try? await Task.sleep(for: .seconds(seconds + CursorLook.idle))
                guard !Task.isCancelled else { return }
                withAnimation(.linear(duration: CursorLook.fade)) {
                    scene.dotShown = false
                    scene.framed = false
                }
                try? await Task.sleep(for: .seconds(CursorLook.fade))
                guard !Task.isCancelled else { return }
                scene.effect = nil
                panel.orderOut(nil)
            }
        }

        private static func makePanel() -> NSPanel {
            let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.ignoresMouseEvents = true
            panel.level = .screenSaver
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            panel.isExcludedFromWindowsMenu = true
            // Panels hide while their app is in the background, as xenon usually is.
            panel.hidesOnDeactivate = false
            let view = NSHostingView(rootView: CursorView(scene: scene))
            // The panel sizes the view, not the other way round.
            view.sizingOptions = []
            panel.contentView = view
            return panel
        }

        private static var shownSpot: CGPoint? {
            scene.dotShown ? spot : nil
        }

        private static var reduceMotion: Bool {
            NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        }

        private static var chipTime: Double {
            CursorLook.chipFade + CursorLook.chipStay + CursorLook.chipFade
        }

        private static func local(_ point: CGPoint) -> CGPoint {
            CGPoint(x: point.x - (area?.minX ?? 0), y: point.y - (area?.minY ?? 0))
        }

        private static func screen(holding point: CGPoint) -> NSScreen? {
            NSScreen.screens.first { quartzFrame(of: $0).contains(point) } ?? NSScreen.screens.first
        }

        private static var mainScreenCentre: CGPoint? {
            guard let main = NSScreen.screens.first else { return nil }
            let frame = quartzFrame(of: main)
            return CGPoint(x: frame.midX, y: frame.midY)
        }

        // AppKit counts up from the main screen's bottom left, the tools down from
        // its top left.
        private static func quartzFrame(of screen: NSScreen) -> CGRect {
            let mainHeight = NSScreen.screens.first?.frame.height ?? 0
            var frame = screen.frame
            frame.origin.y = mainHeight - screen.frame.maxY
            return frame
        }
    }
#endif
