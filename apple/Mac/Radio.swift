import Foundation
import IOBluetooth

// Radio makes this Mac another device's Bluetooth keyboard and mouse for Go's
// buddy. It lives on the main actor, as IOBluetooth wants.
@MainActor
final class Radio: NSObject, IOBluetoothL2CAPChannelDelegate, IOBluetoothDeviceInquiryDelegate {
    nonisolated private static let controlPSM: BluetoothL2CAPPSM = 0x11, interruptPSM: BluetoothL2CAPPSM = 0x13
    nonisolated private static let sizes: [UInt8: Int] = [1: 8, 2: 4, 3: 2, 4: 5, 5: 5]
    private static let pairing = 120.0, finding = 12.0, connecting = 30.0, answering = 5.0, settling = 3.0, noticing = 1.0, announcing = 1800.0
    private static let staleKey: Set<IOReturn> = [0x05, 0x06]
    private static let off = "Bluetooth is off.", unable = "This Mac can't be a Bluetooth keyboard."
    private static let away = "The device didn't answer over Bluetooth.", forgotten = "The device has forgotten this Mac. Pair it again."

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
    private var connected: IOReturn?
    private var found: [IOBluetoothDevice] = []
    private var watcher: IOBluetoothUserNotification?
    private var watch: IOBluetoothUserNotification?

    private var radio: IOBluetoothHostController? { IOBluetoothHostController.default() }
    private var powered: Bool { radio?.powerState == kBluetoothHCIPowerStateON }
    private var link: IOBluetoothDevice? { interrupt?.device ?? control?.device }
    private var linked: IOBluetoothDevice? { up(Self.interruptPSM) ? link : nil }

    private func up(_ psm: BluetoothL2CAPPSM) -> Bool { open.contains(psm) && link?.isConnected() == true }

    // run does op as Go's Host.Radio gives it and returns once done.
    // {"do":"pair","name":"iPhone","descriptor":"BQEJ…"} pairs with the device
    // with that Bluetooth name: one paired already, or one found within 12 s
    // and asked to pair, whose person accepts within 2 minutes.
    // {"do":"link","name":"iPhone","descriptor":"BQEJ…"} opens the keyboard
    // channels to that paired device within about 30 s. send sends reports on
    // them, unlink closes them, and forget also removes the pairing.
    func run(_ op: Data) async throws {
        let op = try JSONDecoder().decode(Op.self, from: op)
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

    private func pair(_ name: String, _ published: Bool) async throws {
        guard !name.isEmpty else { throw Failure("Which device? Its Bluetooth name is missing.") }
        guard powered else { throw Failure(Self.off) }
        guard published else { throw Failure(Self.unable) }
        // A pairing this Mac keeps may be one the other device forgot; connecting
        // with it renews it now, while the person is at both devices.
        var device = Self.paired(name)
        if device == nil { device = await discover(name) }
        guard let device else { throw Failure("\(name) isn't nearby.") }
        if device.isConnected() { device.closeConnection() }
        connected = nil
        if device.openConnection(self, withPageTimeout: 0, authenticationRequired: true) == kIOReturnSuccess {
            _ = await until(Self.pairing) { self.connected != nil }
        }
        guard device.isPaired(), connected == kIOReturnSuccess else { throw Failure("\(name) didn't pair.") }
    }

    private func link(_ device: IOBluetoothDevice?, _ published: Bool) async throws {
        guard powered else { throw Failure(Self.off) }
        guard published else { throw Failure(Self.unable) }
        guard let device, let address = device.addressString, device.isPaired() else { throw Failure(Self.forgotten) }
        if linked?.addressString == address { return }
        let end = Date(timeIntervalSinceNow: Self.connecting)
        while Date() < end {
            if let failed = await connect(device, address) { throw Failure(failed) }
            if await until(Self.answering, { self.linked?.addressString == address }) { return }
            // A connection still up may be waiting on the person to confirm a
            // pairing on both devices; paging again would ask them afresh.
            if device.isConnected() { continue }
            _ = await until(Self.settling) { false }
        }
        if link == nil { device.closeConnection() } else { drop() }
        throw Failure(Self.away)
    }

    private func connect(_ device: IOBluetoothDevice, _ address: String) async -> String? {
        if let old = link?.addressString, old != address { drop() }
        if !device.isConnected() {
            let paged = device.openConnection()
            let seen = await until(Self.noticing) { device.isConnected() }
            if paged != kIOReturnSuccess, stale(paged, device) { return Self.forgotten }
            guard seen else { return nil }
        }
        openChannel(Self.controlPSM, on: device)
        return nil
    }

    private func openChannel(_ psm: BluetoothL2CAPPSM, on device: IOBluetoothDevice) {
        var channel: IOBluetoothL2CAPChannel?
        device.openL2CAPChannelAsync(&channel, withPSM: psm, delegate: self)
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

    private func stale(_ status: IOReturn, _ device: IOBluetoothDevice) -> Bool {
        guard Self.staleKey.contains(status) else { return false }
        let remove = NSSelectorFromString("remove")
        if device.responds(to: remove) { _ = device.perform(remove) }
        return true
    }

    // publish publishes the keyboard's record once.
    private func publish(_ descriptor: Data?) -> Bool {
        if service != nil { return true }
        guard let descriptor, let service = IOBluetoothSDPServiceRecord.publishedServiceRecord(with: Self.record(descriptor)) else { return false }
        self.service = service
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
            _ = unsafeBitCast(radio.method(for: set), to: Announce.self)(radio, set, 0x0025C0, 3600)
        }
        if let found = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "IOBluetoothPreferenceSetDiscoverableState") {
            typealias Show = @convention(c) (Int32) -> Void
            unsafeBitCast(found, to: Show.self)(1)
        }
    }

    private func discover(_ name: String) async -> IOBluetoothDevice? {
        found = []
        guard let inquiry = IOBluetoothDeviceInquiry(delegate: self) else { return nil }
        inquiry.inquiryLength = 10
        inquiry.updateNewDeviceNames = true
        inquiry.start()
        _ = await until(Self.finding) { Self.named(name, in: self.found.map { $0.name ?? "" }) != nil }
        inquiry.stop()
        return Self.named(name, in: found.map { $0.name ?? "" }).map { found[$0] }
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

    private static func paired(_ name: String) -> IOBluetoothDevice? {
        let bonds = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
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

    @objc nonisolated func connectionComplete(_ device: IOBluetoothDevice!, status: IOReturn) {
        MainActor.assumeIsolated { connected = status }
    }

    nonisolated func deviceInquiryDeviceFound(_ sender: IOBluetoothDeviceInquiry!, device: IOBluetoothDevice!) {
        MainActor.assumeIsolated { if let device { found.append(device) } }
    }

    nonisolated func l2capChannelOpenComplete(_ channel: IOBluetoothL2CAPChannel!, status: IOReturn) {
        MainActor.assumeIsolated {
            guard status == kIOReturnSuccess else { return }
            guard same(channel, control) || same(channel, interrupt) else {
                channel.close() // a late duplicate of one already open
                return
            }
            open.insert(channel.psm)
            if channel.psm == Self.controlPSM, !channel.isIncoming(), interrupt == nil, let device = channel.device { openChannel(Self.interruptPSM, on: device) }
        }
    }

    nonisolated func l2capChannelClosed(_ channel: IOBluetoothL2CAPChannel!) {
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
