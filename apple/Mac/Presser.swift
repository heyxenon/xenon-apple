import AppKit

// Presser presses a controller's input on this Mac, as its mouse and keyboard
// would, at 0..1 of the main display. Go calls it on its own thread, one input
// at a time.
final class Presser {
    private static let nearby = 4.0 // points between two clicks that still make a double click
    private static let unitsPerKeyEvent = 20 // the most a key event's unicode string carries
    private static let kinds: [(bit: UInt8, button: CGMouseButton, down: CGEventType, drag: CGEventType, up: CGEventType)] = [
        (1, .left, .leftMouseDown, .leftMouseDragged, .leftMouseUp),
        (2, .right, .rightMouseDown, .rightMouseDragged, .rightMouseUp),
        (4, .center, .otherMouseDown, .otherMouseDragged, .otherMouseUp),
    ]
    // codes is the Mac key code of each key name. home and back are left out:
    // a Mac has no home screen, and no one key goes back everywhere.
    static let codes: [String: CGKeyCode] = [
        "a": 0, "b": 11, "c": 8, "d": 2, "e": 14, "f": 3, "g": 5, "h": 4, "i": 34, "j": 38, "k": 40, "l": 37, "m": 46,
        "n": 45, "o": 31, "p": 35, "q": 12, "r": 15, "s": 1, "t": 17, "u": 32, "v": 9, "w": 13, "x": 7, "y": 16, "z": 6,
        "0": 29, "1": 18, "2": 19, "3": 20, "4": 21, "5": 23, "6": 22, "7": 26, "8": 28, "9": 25,
        "enter": 36, "escape": 53, "backspace": 51, "tab": 48, "space": 49,
        "up": 126, "down": 125, "left": 123, "right": 124,
        "shift": 56, "ctrl": 59, "alt": 58, "cmd": 55,
    ]
    private static let modifiers: [String: CGEventFlags] = ["shift": .maskShift, "ctrl": .maskControl, "alt": .maskAlternate, "cmd": .maskCommand]

    private struct Input: Decodable {
        let text: String?
        let key: Key?
        let mouse: Mouse?
        let touch: Touch?
        let release: Bool?
    }

    private struct Key: Decodable {
        let name: String
        let down: Bool
    }

    private struct Mouse: Decodable {
        let x, y: Double
        let buttons: UInt8
        let wheel: Int32
    }

    private struct Touch: Decodable {
        let finger: UInt8
        let x, y: Double
        let down: Bool
    }

    private let source = CGEventSource(stateID: .hidSystemState)
    private var flags: CGEventFlags = []
    private var buttons: UInt8 = 0
    private var pressedAt = CGPoint.zero
    private var pressedWhen = 0.0
    private var clicks: Int64 = 0

    // press presses input as Go's Host.Press gives it, e.g. {"text":"hi"} or
    // {"mouse":{"x":0.5,"y":0.25,"buttons":1,"wheel":0}}. A touch is the left
    // button, and only the first finger presses.
    func press(_ input: Data) throws {
        guard AXIsProcessTrusted() else {
            throw NSError(domain: "xenon", code: 1, userInfo: [NSLocalizedDescriptionKey: "Xenon can't press on this Mac: its Accessibility is off."])
        }
        let input = try JSONDecoder().decode(Input.self, from: input)
        if let text = input.text {
            type(text)
        } else if let key = input.key {
            self.key(key)
        } else if let mouse = input.mouse {
            point(mouse.x, mouse.y, mouse.buttons)
            if mouse.wheel != 0 {
                post(CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 1, wheel1: mouse.wheel, wheel2: 0, wheel3: 0))
            }
        } else if let touch = input.touch, touch.finger == 0 {
            point(touch.x, touch.y, touch.down ? 1 : 0)
        } else if input.release == true {
            letGo()
        }
    }

    // letGo lets go of every button and modifier still held, once control ends.
    private func letGo() {
        let at = CGEvent(source: nil)?.location ?? .zero
        for kind in Self.kinds where buttons & kind.bit != 0 {
            post(kind.up, kind.button, at)
        }
        buttons = 0
        for (name, flag) in Self.modifiers where flags.contains(flag) {
            key(Key(name: name, down: false))
        }
    }

    // point puts the mouse at x, y with the buttons in held down: it presses or
    // lets go of each button that changed, or else moves, dragging what is held.
    private func point(_ x: Double, _ y: Double, _ held: UInt8) {
        let screen = CGDisplayBounds(CGMainDisplayID())
        let at = CGPoint(x: screen.minX + max(0, min(1, x)) * screen.width, y: screen.minY + max(0, min(1, y)) * screen.height)
        let changed = buttons ^ held
        buttons = held
        if changed == 0 {
            let holding = Self.kinds.first { held & $0.bit != 0 }
            post(holding?.drag ?? .mouseMoved, holding?.button ?? .left, at)
        }
        if held & changed != 0 { count(at) }
        for kind in Self.kinds where changed & kind.bit != 0 {
            post(held & kind.bit != 0 ? kind.down : kind.up, kind.button, at)
        }
    }

    // count counts a press as the next click of a double or triple click when
    // it comes soon after the last press and close to it.
    private func count(_ at: CGPoint) {
        let now = ProcessInfo.processInfo.systemUptime
        let close = hypot(at.x - pressedAt.x, at.y - pressedAt.y) <= Self.nearby
        clicks = now - pressedWhen <= NSEvent.doubleClickInterval && close ? clicks + 1 : 1
        pressedWhen = now
        pressedAt = at
    }

    private func key(_ key: Key) {
        guard let code = Self.codes[key.name] else { return }
        if let flag = Self.modifiers[key.name] {
            if key.down { flags.insert(flag) } else { flags.remove(flag) }
        }
        post(CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: key.down))
    }

    private func post(_ type: CGEventType, _ button: CGMouseButton, _ at: CGPoint) {
        let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: at, mouseButton: button)
        if type != .mouseMoved { event?.setIntegerValueField(.mouseEventClickState, value: clicks) }
        post(event)
    }

    private func post(_ event: CGEvent?) {
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
    }

    // type types text as it is, whatever modifiers are held.
    private func type(_ text: String) {
        for var units in Self.chunks(text) {
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down)
                event?.flags = []
                event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: &units)
                event?.post(tap: .cghidEventTap)
            }
        }
    }

    // chunks cuts text into key events' worth of UTF-16, splitting a character
    // only when it alone is too long for one.
    private static func chunks(_ text: String) -> [[UniChar]] {
        let pieces = text.flatMap { character -> [[UniChar]] in
            let units = Array(String(character).utf16)
            return units.count <= unitsPerKeyEvent ? [units] : character.unicodeScalars.map { Array(String($0).utf16) }
        }
        return pieces.reduce(into: []) { chunks, units in
            if let last = chunks.last, last.count + units.count <= unitsPerKeyEvent {
                chunks[chunks.count - 1] += units
            } else {
                chunks.append(units)
            }
        }
    }
}
