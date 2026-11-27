#if os(macOS)
import AppKit
import SwiftUI

// Cursor shows the person what xenon does on the screen. A dot of xenon's own
// glides to each place a tool acts on and shows the action there, while a
// glow frames the screen; both fade a second after the last action. It draws
// in a see-through panel above every window, which clicks pass through. The
// tools' pictures capture only the window in front
// (SCContentFilter(desktopIndependentWindow:)), so the panel never shows in them.
//
// Places are screen points counted down from the main screen's top left, as
// the tools and their events count them. Each call waits only for the glide;
// the action's effect plays while the tool acts.
@MainActor
enum Cursor {
    private static let scene = CursorScene()
    private static let panel = makePanel()
    // area is the screen the panel covers, counted as the tools count.
    private static var area: CGRect?
    // spot is where the dot is, or nil while it's hidden.
    private static var spot: CGPoint?
    private static var resting: Task<Void, Never>?

    // tap glides to a place and ripples there as the tap lands.
    static func tap(at point: CGPoint) async {
        await glide(to: point)
        show(.ripple, at: point, lasting: CursorLook.ripple)
    }

    // drag glides to the start, then moves to the end with the drag, leaving
    // a trail.
    static func drag(from start: CGPoint, to end: CGPoint, seconds: Double) async {
        await glide(to: start)
        show(.trail(to: local(end), seconds: seconds), at: start, lasting: seconds + CursorLook.trailFade)
        // One frame first, so a dot that has just appeared is drawn at the
        // start before it moves.
        try? await Task.sleep(for: .milliseconds(16))
        withAnimation(reduceMotion ? nil : Animation.linear(duration: seconds)) {
            scene.dot = local(end)
        }
        spot = end
    }

    // type glides to the field being typed in, when it's known, and shows a
    // blinking caret there. It never shows the text, which may be a password.
    static func type(at field: CGPoint?) async {
        if let field {
            await glide(to: field)
        }
        guard let place = field ?? spot ?? mainScreenCentre else { return }
        show(.caret, at: place, lasting: chipTime)
    }

    // key shows the key or shortcut being pressed beside the dot, or in the
    // middle of the screen while the dot is hidden.
    static func key(_ name: String) {
        guard let place = spot ?? mainScreenCentre else { return }
        show(.key(name), at: place, lasting: chipTime)
    }

    // scroll glides to a place and shows arrows the way it scrolls.
    static func scroll(at point: CGPoint, direction: String) async {
        await glide(to: point)
        show(.scroll(direction), at: point, lasting: CursorLook.scroll)
    }

    // pinch glides to a place and shows two fingertips moving apart, for out,
    // or together.
    static func pinch(at point: CGPoint, out: Bool, seconds: Double) async {
        await glide(to: point)
        show(.pinch(out: out, seconds: seconds), at: point, lasting: seconds + CursorLook.trailFade)
    }

    // glide moves the dot to point and returns once it's there. A hidden dot,
    // or any dot under Reduce Motion, fades in at point instead, at once.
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
        withAnimation(CursorLook.ease(seconds)) {
            scene.dot = local(point)
        }
        try? await Task.sleep(for: .seconds(seconds))
    }

    // glideTime grows with the distance, from 250 to 400 ms; a dot already
    // there doesn't move.
    private static func glideTime(from start: CGPoint, to end: CGPoint) -> Double {
        let distance = Double(hypot(end.x - start.x, end.y - start.y))
        if distance < 1 {
            return 0
        }
        return min(CursorLook.shortestGlide + distance * CursorLook.glidePerPoint, CursorLook.longestGlide)
    }

    // appear fades the dot in at point; a new id makes SwiftUI fade it in
    // afresh rather than move the old one.
    private static func appear(at point: CGPoint) {
        withAnimation(.linear(duration: CursorLook.appear)) {
            scene.dot = local(point)
            scene.dotID += 1
        }
    }

    // show plays an action's effect at point and keeps the cursor up until a
    // second after it ends.
    private static func show(_ kind: CursorEffect.Kind, at point: CGPoint, lasting seconds: Double) {
        guard let screen = screen(holding: point) else { return }
        bringUp(on: screen)
        scene.effect = CursorEffect(kind: kind, at: local(point))
        rest(after: seconds)
    }

    // bringUp shows the panel, framed, over screen, and says whether it had
    // to move there from another screen.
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

    // rest fades the dot and the frame out a second after the given seconds,
    // unless another action comes first, then takes the panel down.
    private static func rest(after seconds: Double) {
        resting?.cancel()
        resting = Task {
            try? await Task.sleep(for: .seconds(seconds + CursorLook.idle))
            guard !Task.isCancelled else { return }
            spot = nil
            withAnimation(.linear(duration: CursorLook.fade)) {
                scene.dot = nil
                scene.framed = false
            }
            try? await Task.sleep(for: .seconds(CursorLook.fade))
            guard !Task.isCancelled else { return }
            scene.effect = nil
            panel.orderOut(nil)
        }
    }

    // makePanel makes the see-through panel the cursor draws in: above every
    // window on every Space, never taking the keyboard, and letting the mouse
    // through.
    private static func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isExcludedFromWindowsMenu = true
        // A panel hides while its app is in the background, which is where
        // xenon usually is while it acts.
        panel.hidesOnDeactivate = false
        let view = NSHostingView(rootView: CursorView(scene: scene))
        // The panel sets the view's size, rather than the view the panel's.
        view.sizingOptions = []
        panel.contentView = view
        return panel
    }

    private static var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private static var chipTime: Double {
        CursorLook.chipFade + CursorLook.chipStay + CursorLook.chipFade
    }

    // local turns a place on the screen into the panel's own points.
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

    // quartzFrame is a screen's frame counted down from the main screen's top
    // left, as the tools count; AppKit counts up from its bottom left.
    private static func quartzFrame(of screen: NSScreen) -> CGRect {
        let mainHeight = NSScreen.screens.first?.frame.height ?? 0
        var frame = screen.frame
        frame.origin.y = mainHeight - screen.frame.maxY
        return frame
    }
}
#endif
