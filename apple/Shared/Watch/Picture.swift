import AVFoundation
import AVKit
import SwiftUI

// Player shows a watched screen's frames on layer as they come: H.264 in
// Annex B as Go gives them, each unit after a 4-byte start code. It starts at
// a key frame, whose SPS and PPS make the format, and after the layer fails it
// waits for the next one; a sharer sends one at least every 2 s.
final class Player {
    let layer: AVSampleBufferDisplayLayer
    var startCorner: (() -> Void)?  // the iPhone's picture in a small window over other apps
    private var format: CMVideoFormatDescription?
    private var waiting = true

    init(_ layer: AVSampleBufferDisplayLayer) {
        self.layer = layer
    }

    // play shows frame at once, or drops it while waiting for a key frame.
    func play(_ frame: Data) {
        let units = frame.split(separator: [0, 0, 0, 1]).filter { !$0.isEmpty }
        format = Self.format(units) ?? format
        let pictures = units.filter { ![7, 8].contains($0.first! & 0x1F) }
        let key = pictures.contains { $0.first! & 0x1F == 5 }
        let renderer = layer.sampleBufferRenderer
        if renderer.status == .failed || !key && !renderer.isReadyForMoreMediaData {
            renderer.flush()
            waiting = true
        }
        guard let format, !pictures.isEmpty, key || !waiting else { return }
        guard let sample = Self.sample(pictures, format: format, key: key) else { return }
        waiting = false
        renderer.enqueue(sample)
    }

    // size is the picture's size in pixels, once a key frame has come.
    var size: CGSize? {
        format.map { CMVideoFormatDescriptionGetPresentationDimensions($0, usePixelAspectRatio: false, useCleanAperture: true) }
    }

    // spot is where point is on the picture the layer shows in bounds, 0..1
    // across and down, clamped, since a buddy doesn't clamp and a drag can
    // leave the picture. Without a picture, bounds stands for the whole screen.
    func spot(_ point: CGPoint, in bounds: CGRect) -> (x: CGFloat, y: CGFloat) {
        let shown = size.map { AVMakeRect(aspectRatio: $0, insideRect: bounds) } ?? bounds
        return (min(max((point.x - shown.minX) / shown.width, 0), 1), min(max((point.y - shown.minY) / shown.height, 0), 1))
    }

    private static func format(_ units: [Data]) -> CMVideoFormatDescription? {
        guard let sps = units.first(where: { $0.first! & 0x1F == 7 }).map(Array.init),
            let pps = units.first(where: { $0.first! & 0x1F == 8 }).map(Array.init)
        else { return nil }
        var made: CMVideoFormatDescription?
        sps.withUnsafeBufferPointer { s in
            pps.withUnsafeBufferPointer { p in
                _ = CMVideoFormatDescriptionCreateFromH264ParameterSets(
                    allocator: nil, parameterSetCount: 2, parameterSetPointers: [s.baseAddress!, p.baseAddress!],
                    parameterSetSizes: [s.count, p.count], nalUnitHeaderLength: 4, formatDescriptionOut: &made)
            }
        }
        return made
    }

    // sample is pictures as one sample of format in AVCC, each unit after its
    // length, to show as soon as it is enqueued; nil when it can't be made.
    private static func sample(_ pictures: [Data], format: CMVideoFormatDescription, key: Bool) -> CMSampleBuffer? {
        var avcc = Data()
        for unit in pictures {
            avcc += withUnsafeBytes(of: UInt32(unit.count).bigEndian) { Data($0) } + unit
        }
        guard let block = try? CMBlockBuffer(length: avcc.count, flags: .assureMemoryNow),
            (try? avcc.withUnsafeBytes { try block.replaceDataBytes(with: $0) }) != nil,
            let sample = try? CMSampleBuffer(
                dataBuffer: block, formatDescription: format, numSamples: 1, sampleTimings: [], sampleSizes: [avcc.count])
        else { return nil }
        sample.sampleAttachments[0][.displayImmediately] = true
        if !key { sample.sampleAttachments[0][.notSync] = true }
        return sample
    }
}

// Moves go at most 10 a second: a buddy takes 80 ms to move an iPhone's
// pointer, and Go ends control once 64 inputs wait.
private let moveEvery = 0.1

#if os(macOS)
    // Picture is the watched screen, and while this device controls the one in
    // the remote, the mouse and keys over it press there.
    struct Picture: NSViewRepresentable {
        let device: Device

        func makeNSView(context: Context) -> PictureView { PictureView(device) }

        func updateNSView(_ view: PictureView, context: Context) {}
    }

    final class PictureView: NSView {
        // names are the key names by Mac key code, as Presser presses them.
        private static let names = Dictionary(uniqueKeysWithValues: Presser.codes.map { ($1, $0) })
        // modifiers are the modifier keys, left and right, with the bit each sets
        // in modifierFlags while it is down.
        private static let modifiers: [UInt16: (name: String, bit: UInt)] = [
            56: ("shift", 0x2), 60: ("shift", 0x4), 59: ("ctrl", 0x1), 62: ("ctrl", 0x2000),
            58: ("alt", 0x20), 61: ("alt", 0x40), 55: ("cmd", 0x8), 54: ("cmd", 0x10),
        ]

        private let device: Device
        private let player = Player(AVSampleBufferDisplayLayer())
        private var held: UInt8 = 0
        private var wheel: CGFloat = 0  // pixels not sent yet
        private var movedAt = 0.0
        private var keys: Set<String> = []

        init(_ device: Device) {
            self.device = device
            super.init(frame: .zero)
            wantsLayer = true
            player.layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            layer?.addSublayer(player.layer)
            device.player = player
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
        }

        required init?(coder: NSCoder) { nil }

        override var acceptsFirstResponder: Bool { true }

        // The panel floats over other apps, so a drag there moves it, or a click
        // presses, without a first click to bring xenon forward.
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func viewDidMoveToWindow() {
            guard let window else { return }
            window.makeFirstResponder(self)
            // A key let go after the window loses focus never comes here, so let go of them all then.
            NotificationCenter.default.addObserver(
                self, selector: #selector(resigned), name: NSWindow.didResignKeyNotification, object: window)
        }

        @objc private func resigned() { for code in keys { key(code, down: false) } }

        override func mouseMoved(with event: NSEvent) { mouse(event, held) }
        override func mouseDragged(with event: NSEvent) { mouse(event, held) }
        override func rightMouseDragged(with event: NSEvent) { mouse(event, held) }
        override func otherMouseDragged(with event: NSEvent) { mouse(event, held) }
        // While only watching, a drag moves the panel and a double click makes it
        // full screen; the window's own background drag doesn't start while
        // xenon isn't the active app.
        override func mouseDown(with event: NSEvent) {
            guard device.controlled != nil else {
                if event.clickCount == 2 { WatchPanel.shared.toggleFullScreen() } else { window?.performDrag(with: event) }
                return
            }
            mouse(event, held | 1)
        }
        override func mouseUp(with event: NSEvent) { mouse(event, held & ~1) }
        override func rightMouseDown(with event: NSEvent) { mouse(event, held | 2) }
        override func rightMouseUp(with event: NSEvent) { mouse(event, held & ~2) }
        override func otherMouseDown(with event: NSEvent) { mouse(event, held | 4) }
        override func otherMouseUp(with event: NSEvent) { mouse(event, held & ~4) }

        override func scrollWheel(with event: NSEvent) {
            wheel += event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 40)  // pixels in a wheel's notch
            mouse(event, held)
        }

        override func keyDown(with event: NSEvent) {
            if event.keyCode == 53 {  // Esc stays here: it leaves full screen, then closes
                window?.cancelOperation(nil)
                return
            }
            if event.modifierFlags.isDisjoint(with: [.command, .control]), let text = Self.printable(event.characters) {
                device.send(["text": text])
            } else if let name = Self.names[event.keyCode] {
                key(name, down: true)
                if event.modifierFlags.contains(.command) { key(name, down: false) }  // macOS sends no key up while Command is down
            }
        }

        override func keyUp(with event: NSEvent) {
            if let name = Self.names[event.keyCode], keys.contains(name) { key(name, down: false) }
        }

        override func flagsChanged(with event: NSEvent) {
            if let (name, bit) = Self.modifiers[event.keyCode] { key(name, down: event.modifierFlags.rawValue & bit != 0) }
        }

        // Command keys go to the device controlled, not to this Mac's menus.
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard device.controlled != nil, event.type == .keyDown else { return super.performKeyEquivalent(with: event) }
            keyDown(with: event)
            return true
        }

        // mouse sends where the mouse is on the picture with buttons held: at
        // once when they change, else at most every moveEvery.
        private func mouse(_ event: NSEvent, _ buttons: UInt8) {
            guard buttons != held || event.timestamp - movedAt >= moveEvery else { return }
            held = buttons
            movedAt = event.timestamp
            let at = convert(event.locationInWindow, from: nil)
            let spot = player.spot(CGPoint(x: at.x, y: bounds.height - at.y), in: bounds)  // AppKit counts up from the bottom
            let pixels = wheel.rounded(.towardZero)
            wheel -= pixels
            device.send(["mouse": ["x": spot.x, "y": spot.y, "buttons": buttons, "wheel": Int(pixels)]])
        }

        private func key(_ name: String, down: Bool) {
            if down { keys.insert(name) } else { keys.remove(name) }
            device.send(["key": ["name": name, "down": down]])
        }

        // printable is characters when a key typed them, not when it is a
        // control or function key such as Return or an arrow.
        private static func printable(_ characters: String?) -> String? {
            guard let first = characters?.unicodeScalars.first, first.value >= 0x20, first.value != 0x7F,
                !(0xF700...0xF8FF).contains(first.value)
            else { return nil }
            return characters
        }
    }
#else
    // Picture is the watched screen, and while this device controls the one in
    // the remote, a finger on it presses there. It takes one finger, as Go
    // presses only the first.
    struct Picture: UIViewRepresentable {
        let device: Device

        func makeUIView(context: Context) -> PictureView { PictureView(device) }

        func updateUIView(_ view: PictureView, context: Context) {}
    }

    final class PictureView: UIView {
        override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }

        private let device: Device
        private lazy var player = Player(layer as! AVSampleBufferDisplayLayer)
        private lazy var corner = AVPictureInPictureController(
            contentSource: .init(sampleBufferDisplayLayer: player.layer, playbackDelegate: self))
        private var movedAt = 0.0
        private var away = false  // xenon went to the background since it was last in front

        init(_ device: Device) {
            self.device = device
            super.init(frame: .zero)
            device.player = player
            player.startCorner = { [weak self] in self?.corner.startPictureInPicture() }
            corner.delegate = self
            if device.watched != nil { keepInCorner() }
            NotificationCenter.default.addObserver(
                self, selector: #selector(wentAway), name: UIApplication.didEnterBackgroundNotification, object: nil)
            NotificationCenter.default.addObserver(
                self, selector: #selector(backInFront), name: UIApplication.didBecomeActiveNotification, object: nil)
        }

        required init?(coder: NSCoder) { nil }

        deinit {
            AudioSession.need(.alongside, false)
        }

        // keepInCorner lets the picture go on in a small window over other apps
        // once the person leaves xenon, which iOS allows only while audio plays.
        private func keepInCorner() {
            AudioSession.need(.alongside, true)
            corner.canStartPictureInPictureAutomaticallyFromInline = true
        }

        @objc private func wentAway() {
            away = true
        }

        // Coming back to xenon brings the picture back from the corner, where
        // it would leave only AVKit's placeholder over the watch view. Only after
        // xenon was away, so Small still works inside xenon.
        @objc private func backInFront() {
            guard away else { return }
            away = false
            if corner.isPictureInPictureActive {
                corner.stopPictureInPicture()
            }
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { finger(touches.first!, down: true) }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { finger(touches.first!, down: true, moved: true) }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { finger(touches.first!, down: false) }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { finger(touches.first!, down: false) }

        // finger sends where the finger is on the picture: at once when it lands
        // or lifts, else at most every moveEvery.
        private func finger(_ touch: UITouch, down: Bool, moved: Bool = false) {
            guard !moved || touch.timestamp - movedAt >= moveEvery else { return }
            movedAt = touch.timestamp
            let spot = player.spot(touch.location(in: self), in: bounds)
            device.send(["touch": ["finger": 0, "x": spot.x, "y": spot.y, "down": down]])
        }
    }

    // The watch view stays in place while its picture is in the corner, so the
    // corner's restore button can always bring it back.
    extension PictureView: AVPictureInPictureControllerDelegate {
        func pictureInPictureController(
            _ controller: AVPictureInPictureController,
            restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
        ) {
            completionHandler(true)
        }
    }

    // The picture in the corner is live: it has no end, never pauses, and
    // can't skip.
    extension PictureView: AVPictureInPictureSampleBufferPlaybackDelegate {
        func pictureInPictureController(_ controller: AVPictureInPictureController, setPlaying playing: Bool) {}

        func pictureInPictureControllerTimeRangeForPlayback(_ controller: AVPictureInPictureController) -> CMTimeRange {
            CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
        }

        func pictureInPictureControllerIsPlaybackPaused(_ controller: AVPictureInPictureController) -> Bool { false }

        func pictureInPictureController(_ controller: AVPictureInPictureController, didTransitionToRenderSize size: CMVideoDimensions) {}

        func pictureInPictureController(
            _ controller: AVPictureInPictureController, skipByInterval interval: CMTime, completion: @escaping () -> Void
        ) {
            completion()
        }
    }
#endif
