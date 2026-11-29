import Foundation
import IOBluetooth

// Radio makes this Mac another device's Bluetooth keyboard and mouse for Go's
// buddy. It lives on the main actor, as IOBluetooth wants.
@MainActor
final class Radio: NSObject, IOBluetoothL2CAPChannelDelegate {
    nonisolated private static let controlPSM: BluetoothL2CAPPSM = 0x11, interruptPSM: BluetoothL2CAPPSM = 0x13
    nonisolated private static let sizes: [UInt8: Int] = [1: 8, 2: 4, 3: 2, 4: 5, 5: 5]
    private static let pairing = 120.0, connecting = 30.0, noticing = 1.5, announcing = 1800.0
    private static let off = "Bluetooth is off.", unable = "This Mac can't be a Bluetooth keyboard."
    private static let away = "The device didn't answer over Bluetooth. Is it near, with Bluetooth on? If it keeps failing, pair it again in xenon's Devices on it.", forgotten = "The device has forgotten this Mac. Pair it again."

    private struct Op: Decodable {
        let `do`: String
        let name: String
        let descriptor: Data?
        let reports: [Report]?
    }

    private struct Report: Decodable {
        let id: UInt8
        let data: Data
    }

    private var control: IOBluetoothL2CAPChannel?
    private var interrupt: IOBluetoothL2CAPChannel?
    private var open = Set<BluetoothL2CAPPSM>()
    private var service: IOBluetoothSDPServiceRecord?
    private var watcher: IOBluetoothUserNotification?
    private var watch: IOBluetoothUserNotification?

    private var radio: IOBluetoothHostController? { IOBluetoothHostController.default() }
    private var powered: Bool { radio?.powerState == kBluetoothHCIPowerStateON }
    private var link: IOBluetoothDevice? { interrupt?.device ?? control?.device }
    private var linked: IOBluetoothDevice? { up(Self.interruptPSM) ? link : nil }

    private func up(_ psm: BluetoothL2CAPPSM) -> Bool { open.contains(psm) && link?.isConnected() == true }

    // run does op as Go's Host.Radio gives it and returns once done.
    // {"do":"pair","name":"iphone","descriptor":"BQEJ…"} pairs with the device
    // Go calls iphone: one paired already, or the one whose person taps this
    // Mac in its Bluetooth settings within 2 minutes, which then goes by name.
    // {"do":"link","name":"iphone","descriptor":"BQEJ…"} opens the keyboard
    // channels to that paired device within about 30 s. send sends reports on
    // them, unlink closes them, and forget also removes the pairing.
    func run(_ op: Data) async throws {
        let op = try JSONDecoder().decode(Op.self, from: op)
        if op.do != "send" { NSLog("radio %@ %@", op.do, op.name) } // a send is too frequent to log
        do {
            try await run(op)
        } catch {
            NSLog("radio %@ %@ failed: %@", op.do, op.name, error.localizedDescription)
            throw error
        }
    }

    private func run(_ op: Op) async throws {
        let published = publish(op.descriptor)
        let host = Self.paired(op.name)
        switch op.do {
        case "pair": try await pair(op.name, published)
        case "link": try await link(host, published)
        case "send": try send(host, op.reports ?? [])
        case "unlink": if host == nil || link?.addressString == host?.addressString { drop() }
        case "forget": try forget(host)
        default: throw Failure(Self.unable)
        }
    }

    // pair makes the device Go calls name this Mac's keyboard host. Only a
    // pairing the device starts, from its own Bluetooth settings, makes it take
    // this Mac as a keyboard: one this Mac starts leaves its HID channels
    // refused. So any bond with it goes, and this Mac waits 2 minutes for the
    // device that pairs and connects, showing itself as a keyboard meanwhile.
    private func pair(_ name: String, _ published: Bool) async throws {
        guard !name.isEmpty else { throw Failure("Which device? Its Bluetooth name is missing.") }
        guard powered else { throw Failure(Self.off) }
        guard published else { throw Failure(Self.unable) }
        let old = Self.paired(name)
        try forget(old)
        // Removing a bond takes a moment, so the old one is left out by hand.
        let others = Set(Self.bonds.compactMap(\.addressString)).subtracting([old?.addressString ?? ""])
        announce()
        var newcomer: IOBluetoothDevice? { Self.bonds.first { $0.isConnected() && !others.contains($0.addressString ?? "") } }
        guard await until(Self.pairing, { newcomer != nil }), let newcomer, let address = newcomer.addressString else {
            throw Failure("\(name) didn't pair. On it, forget this Mac in Settings › Bluetooth if it's listed, then tap it there.")
        }
        NSLog("radio paired %@ as %@", address, name)
        Self.names[name] = address
    }

    // link pages the device once and opens the keyboard's channels on that
    // link; a second page while the first waits would ask for a code again.
    private func link(_ device: IOBluetoothDevice?, _ published: Bool) async throws {
        guard powered else { throw Failure(Self.off) }
        guard published else { throw Failure(Self.unable) }
        guard let device, let address = device.addressString, device.isPaired() else { throw Failure(Self.forgotten) }
        if linked?.addressString == address { return }
        if let old = link?.addressString, old != address { drop() }
        if !device.isConnected() {
            NSLog("radio paged %@: %#x", address, device.openConnection())
            _ = await until(Self.noticing) { device.isConnected() }
        }
        openChannel(Self.controlPSM, on: device)
        if await until(Self.connecting, { self.linked?.addressString == address }) { return }
        drop()
        device.closeConnection()
        throw Failure(Self.away)
    }

    private func openChannel(_ psm: BluetoothL2CAPPSM, on device: IOBluetoothDevice) {
        var channel: IOBluetoothL2CAPChannel?
        let asked = device.openL2CAPChannelAsync(&channel, withPSM: psm, delegate: self)
        NSLog("radio channel %d asked: %#x", Int(psm), asked)
        if let channel { adopt(channel) }
    }

    private func send(_ host: IOBluetoothDevice?, _ reports: [Report]) throws {
        guard let host, linked?.addressString == host.addressString, let channel = interrupt else { throw Failure(Self.away) }
        for report in reports {
            var bytes = [0xA1, report.id] + report.data
            guard channel.writeSync(&bytes, length: UInt16(bytes.count)) == kIOReturnSuccess else { throw Failure(Self.away) }
        }
    }

    private func forget(_ host: IOBluetoothDevice?) throws {
        guard let host else { return }
        if link?.addressString == host.addressString { drop() }
        let remove = NSSelectorFromString("remove")
        guard host.responds(to: remove) else { throw Failure(Self.unable) }
        host.perform(remove)
    }

    private func drop() {
        let (device, control, interrupt) = (link, control, interrupt)
        self.control = nil
        self.interrupt = nil
        open.removeAll()
        interrupt?.close()
        control?.close()
        device?.closeConnection()
    }

    // publish publishes the keyboard's record once.
    private func publish(_ descriptor: Data?) -> Bool {
        if service != nil { return true }
        guard let descriptor, let service = IOBluetoothSDPServiceRecord.publishedServiceRecord(with: Self.record(descriptor)) else { return false }
        self.service = service
        NSLog("radio published the keyboard's record")
        watcher = IOBluetoothL2CAPChannel.register(forChannelOpenNotifications: self, selector: #selector(opened(_:channel:)))
        announce()
        // announce's class of device lasts an hour, so it is renewed every half hour.
        Timer.scheduledTimer(withTimeInterval: Self.announcing, repeats: true) { _ in
            MainActor.assumeIsolated { self.announce() }
        }
        return true
    }

    private func announce() {
        guard let radio else { return }
        let set = NSSelectorFromString("setClassOfDevice:forTimeInterval:")
        if radio.responds(to: set) {
            typealias Announce = @convention(c) (AnyObject, Selector, UInt32, Double) -> Int32
            let set = unsafeBitCast(radio.method(for: set), to: Announce.self)(radio, set, 0x0025C0, 3600)
            NSLog("radio announced as a keyboard: %#x, class now %#x", set, radio.classOfDevice())
        }
        if let found = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "IOBluetoothPreferenceSetDiscoverableState") {
            typealias Show = @convention(c) (Int32) -> Void
            unsafeBitCast(found, to: Show.self)(1)
        }
    }

    private func adopt(_ channel: IOBluetoothL2CAPChannel) {
        if let old = link?.addressString, old != channel.device?.addressString { drop() }
        channel.setDelegate(self)
        if channel.psm == Self.controlPSM { control = channel } else { interrupt = channel }
        watch?.unregister()
        watch = channel.device?.register(forDisconnectNotification: self, selector: #selector(gone(_:fromDevice:)))
    }

    private func same(_ a: IOBluetoothL2CAPChannel?, _ b: IOBluetoothL2CAPChannel?) -> Bool {
        guard let a, let b else { return false }
        return a == b || (a.localChannelID == b.localChannelID && a.device?.addressString == b.device?.addressString)
    }

    private func until(_ seconds: Double, _ ready: () -> Bool) async -> Bool {
        let end = Date(timeIntervalSinceNow: seconds)
        while !ready() {
            guard Date() < end, (try? await Task.sleep(for: .milliseconds(100))) != nil else { return false }
        }
        return true
    }

    private static var bonds: [IOBluetoothDevice] { IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? [] }

    // names are the devices pair took, by the name Go gave each.
    private static var names: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: "bluetoothNames") as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "bluetoothNames") }
    }

    // paired is the bonded device pair took under name, or else the one
    // whose Bluetooth name has name's words.
    private static func paired(_ name: String) -> IOBluetoothDevice? {
        if let address = names[name], let device = bonds.first(where: { $0.addressString == address }) { return device }
        return named(name, in: bonds.map { $0.name ?? "" }).map { bonds[$0] }
    }

    private static func words(_ name: String) -> [String] {
        name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    private static func named(_ target: String, in names: [String]) -> Int? {
        let said = words(target)
        var wants = [said.joined()]
        if said.count > 1, let last = said.last, last.allSatisfy(\.isNumber) { wants.append(said.dropLast().joined()) }
        for want in wants {
            if let found = names.firstIndex(where: { words($0).joined() == want }) ?? names.firstIndex(where: { words($0).contains(want) }) { return found }
        }
        return nil
    }

    // opened takes the host's own channels; a keyboard or mouse of this Mac's
    // (class 0x05) opens the same PSMs.
    @objc nonisolated func opened(_ notification: IOBluetoothUserNotification, channel: IOBluetoothL2CAPChannel) {
        MainActor.assumeIsolated {
            guard channel.psm == Self.controlPSM || channel.psm == Self.interruptPSM, let device = channel.device, (device.classOfDevice >> 8) & 0x1F != 0x05 else { return }
            NSLog("radio channel %d from %@, incoming %d", Int(channel.psm), device.name ?? "?", channel.isIncoming() ? 1 : 0)
            adopt(channel)
            if channel.isIncoming() { open.insert(channel.psm) }
        }
    }

    @objc nonisolated func gone(_ notification: IOBluetoothUserNotification, fromDevice device: IOBluetoothDevice) {
        MainActor.assumeIsolated {
            guard device.addressString == link?.addressString else { return }
            control = nil
            interrupt = nil
            open.removeAll()
        }
    }

    nonisolated func l2capChannelOpenComplete(_ channel: IOBluetoothL2CAPChannel!, status: IOReturn) {
        NSLog("radio channel %d opened: %#x", Int(channel.psm), status)
        MainActor.assumeIsolated {
            guard status == kIOReturnSuccess else {
                channel.close() // else IOBluetooth tries again every few seconds, each try a code prompt
                return
            }
            guard same(channel, control) || same(channel, interrupt) else {
                channel.close() // a late duplicate of one already open
                return
            }
            open.insert(channel.psm)
            if channel.psm == Self.controlPSM, !channel.isIncoming(), interrupt == nil, let device = channel.device { openChannel(Self.interruptPSM, on: device) }
        }
    }

    nonisolated func l2capChannelClosed(_ channel: IOBluetoothL2CAPChannel!) {
        NSLog("radio channel %d closed", Int(channel.psm))
        MainActor.assumeIsolated {
            if same(channel, control) {
                control = nil
                open.remove(Self.controlPSM)
            }
            if same(channel, interrupt) {
                interrupt = nil
                open.remove(Self.interruptPSM)
            }
        }
    }

    // l2capChannelData answers the host's HIDP transactions on the control
    // channel: a get report gets an empty report, a set succeeds.
    nonisolated func l2capChannelData(_ channel: IOBluetoothL2CAPChannel!, data: UnsafeMutableRawPointer!, length: Int) {
        guard let data, length > 0 else { return }
        let bytes = Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: length))
        guard channel.psm == Self.controlPSM, let kind = bytes.first else { return }
        var answer: [UInt8]
        switch kind >> 4 {
        case 0x1: return
        case 0x4:
            let id = bytes.count > 1 ? bytes[1] : 1
            answer = Self.sizes[id].map { [0xA0 | (kind & 0x03), id] + Array(repeating: 0, count: $0) } ?? [0x02]
        case 0x6: answer = [0xA0, 0x01]
        case 0x5, 0x7, 0x9: answer = [0x00]
        default: answer = [0x03]
        }
        channel.writeSync(&answer, length: UInt16(answer.count))
    }
}

private struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
