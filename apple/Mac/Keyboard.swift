import IOBluetooth

// One of Go's radio ops, e.g. {"do":"send","device":"iphone","reports":[{"id":1,"data":"AAAEAAAAAAA="}]};
// descriptor and each report's data come as base64.
struct RadioOp: Decodable {
    let action: String
    let device: String?
    let descriptor: Data?
    let reports: [Report]?
    let bell: String?
    let answer: String?

    struct Report: Decodable {
        let id: UInt8
        let data: Data
    }

    enum CodingKeys: String, CodingKey {
        case action = "do"
        case device, descriptor, reports, bell, answer
    }
}

// Keyboard makes this Mac a paired iPhone's Bluetooth keyboard and mouse: a
// classic HID record the iPhone finds in its Bluetooth settings, and the HID
// channels to it, control on PSM 17 and reports on interrupt PSM 19. The
// person pairs in the iPhone's and the Mac's own Bluetooth settings, never
// through xenon. It works only while no other device holds the iPhone's
// keyboard link. Go calls it on its own thread; IOBluetooth calls back on the
// main run loop, so everything else here runs on the main thread.
final class Keyboard: NSObject {
    private static let controlPSM: BluetoothL2CAPPSM = 0x11
    private static let interruptPSM: BluetoothL2CAPPSM = 0x13
    private static let keyboardClass: UInt32 = 0x0025C0  // limited discoverable, peripheral, keyboard and pointer
    private static let classLasts = 3600.0
    private static let reportSizes: [UInt8: Int] = [1: 8, 2: 4, 3: 2]  // keyboard, mouse and media, as Go's descriptor has them
    private static let linkWait = 30.0

    private var descriptor: Data?
    private var service: IOBluetoothSDPServiceRecord?
    private var watcher: IOBluetoothUserNotification?
    private var gone: IOBluetoothUserNotification?
    private var control: IOBluetoothL2CAPChannel?
    private var interrupt: IOBluetoothL2CAPChannel?
    private var open = Set<BluetoothL2CAPPSM>()
    private var callers: [String: IOBluetoothDevice] = [:]  // the devices that opened a HID channel to this Mac, by address

    private var link: IOBluetoothDevice? { interrupt?.device ?? control?.device }

    // names are the iPhones know took, their addresses by network name.
    private var names: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: "bluetoothNames") as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "bluetoothNames") }
    }

    // Go calls from its own thread; main.sync from the main thread would deadlock.
    private func onMain<Result>(_ work: () throws -> Result) rethrows -> Result {
        precondition(!Thread.isMainThread)
        return try DispatchQueue.main.sync(execute: work)
    }

    // show keeps the keyboard ready for an iPhone to pair with or link to; it asks nothing.
    func show(_ descriptor: Data) {
        onMain { publish(descriptor) }
    }

    // know takes as device the one paired iPhone that opened a HID channel
    // here and isn't known yet, as the doorbell that just answered can't tell
    // which bond it is; with several, it takes none rather than a wrong one.
    func know(_ device: String) throws {
        let known = Set(names.filter { $0.key != device }.values)
        let unknown: [String] = onMain {
            callers.filter { $0.value.isPaired() && !known.contains($0.key) }.map(\.key)
        }
        guard unknown.count == 1 else { throw ToolError(word: "bluetooth.not_paired", ["device": device]) }
        names[device] = unknown[0]
    }

    // link opens the keyboard's channels to device, or takes those it opens itself, within linkWait.
    func link(_ device: String, _ descriptor: Data) throws {
        let address: String = try onMain {
            guard IOBluetoothHostController.default()?.powerState == kBluetoothHCIPowerStateON else {
                throw ToolError(word: "bluetooth.off")
            }
            guard let iphone = paired(device) else { throw ToolError(word: "bluetooth.forgotten", ["device": device]) }
            publish(descriptor)
            if !linked(to: iphone.addressString) {
                dial(iphone)
            }
            return iphone.addressString
        }
        let end = Date(timeIntervalSinceNow: Self.linkWait)
        while !onMain({ linked(to: address) }) {
            guard Date() < end else {
                onMain { drop() }
                throw ToolError(word: "bluetooth.didnt_answer", ["device": device])
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
    }

    // send writes each report on the interrupt channel, as a HID input report.
    func send(_ reports: [RadioOp.Report], to device: String) throws {
        try onMain {
            guard let channel = interrupt, let address = names[device], linked(to: address) else {
                throw ToolError(word: "bluetooth.didnt_answer", ["device": device])
            }
            for report in reports {
                var bytes = [0xA1, report.id] + [UInt8](report.data)
                guard channel.writeSync(&bytes, length: UInt16(bytes.count)) == kIOReturnSuccess else {
                    throw ToolError(word: "bluetooth.didnt_answer", ["device": device])
                }
            }
        }
    }

    // unlink lets go of device's link; the bond stays, so it can link again.
    func unlink(_ device: String) {
        onMain {
            if let address = names[device], link?.addressString == address {
                drop()
            }
        }
    }

    // publish publishes the HID record once per descriptor and has the Mac
    // pass for a keyboard, which lapses after classLasts.
    private func publish(_ descriptor: Data) {
        if watcher == nil {
            watcher = IOBluetoothL2CAPChannel.register(forChannelOpenNotifications: self, selector: #selector(opened(_:channel:)))
            Timer.scheduledTimer(withTimeInterval: Self.classLasts / 2, repeats: true) { [weak self] _ in self?.announce() }
        }
        if service == nil || descriptor != self.descriptor {
            _ = service?.remove()
            service = IOBluetoothSDPServiceRecord.publishedServiceRecord(with: Self.record(descriptor))
            self.descriptor = service == nil ? nil : descriptor
        }
        announce()
    }

    // announce has an iPhone list this Mac as a keyboard rather than a
    // computer, through IOBluetooth's private setClassOfDevice:forTimeInterval:.
    private func announce() {
        let set = NSSelectorFromString("setClassOfDevice:forTimeInterval:")
        guard let host = IOBluetoothHostController.default(), host.responds(to: set) else { return }
        typealias SetClass = @convention(c) (AnyObject, Selector, UInt32, Double) -> Int32
        _ = unsafeBitCast(host.method(for: set), to: SetClass.self)(host, set, Self.keyboardClass, Self.classLasts)
    }

    // dial pages iphone and asks for the control channel; interrupt follows
    // once control is up. No pause after paging: macOS drops an idle link
    // about a second after it comes up.
    private func dial(_ iphone: IOBluetoothDevice) {
        if link?.addressString != iphone.addressString {
            drop()
        }
        if !iphone.isConnected() {
            _ = iphone.openConnection()
        }
        if control == nil {
            openChannel(Self.controlPSM, on: iphone)
        }
    }

    private func openChannel(_ psm: BluetoothL2CAPPSM, on device: IOBluetoothDevice) {
        var channel: IOBluetoothL2CAPChannel?
        _ = device.openL2CAPChannelAsync(&channel, withPSM: psm, delegate: self)
        if let channel {
            adopt(channel)
        }
    }

    private func linked(to address: String?) -> Bool {
        open.isSuperset(of: [Self.controlPSM, Self.interruptPSM]) && link?.isConnected() == true && link?.addressString == address
    }

    // paired is the iPhone know took as device, while it is still paired.
    private func paired(_ device: String) -> IOBluetoothDevice? {
        guard let address = names[device], let iphone = IOBluetoothDevice(addressString: address), iphone.isPaired() else { return nil }
        return iphone
    }

    // adopt claims channel, letting go of a link to another device: one keyboard link at a time.
    private func adopt(_ channel: IOBluetoothL2CAPChannel) {
        if let old = link?.addressString, old != channel.device?.addressString {
            drop()
        }
        channel.setDelegate(self)
        if channel.psm == Self.controlPSM {
            control = channel
        } else {
            interrupt = channel
        }
        gone?.unregister()
        gone = channel.device?.register(forDisconnectNotification: self, selector: #selector(disconnected(_:fromDevice:)))
    }

    // The fields are cleared first, so their close callbacks find them not ours.
    private func drop() {
        let (device, control, interrupt) = (link, control, interrupt)
        self.control = nil
        self.interrupt = nil
        open.removeAll()
        _ = interrupt?.close()
        _ = control?.close()
        _ = device?.closeConnection()
    }

    // One channel can come as two objects that aren't ==: the open request's and the open notification's.
    private func same(_ a: IOBluetoothL2CAPChannel?, _ b: IOBluetoothL2CAPChannel?) -> Bool {
        guard let a, let b else { return false }
        return a == b || (a.localChannelID == b.localChannelID && a.device?.addressString == b.device?.addressString)
    }

    // macOS closes a HID channel nobody claims, so every one to or from an
    // iPhone is claimed here; the Mac's own keyboards and mice, peripherals
    // (major class 5), are left to macOS.
    @objc private func opened(_ notification: IOBluetoothUserNotification, channel: IOBluetoothL2CAPChannel) {
        guard channel.psm == Self.controlPSM || channel.psm == Self.interruptPSM,
            let device = channel.device, (device.classOfDevice >> 8) & 0x1F != 0x05
        else { return }
        adopt(channel)
        if channel.isIncoming() {
            callers[device.addressString ?? ""] = device
            open.insert(channel.psm)
        }
    }

    // A dropped link doesn't always close its channels; the baseband disconnect is the sure sign.
    @objc private func disconnected(_ notification: IOBluetoothUserNotification, fromDevice device: IOBluetoothDevice) {
        guard device.addressString == link?.addressString else { return }
        control = nil
        interrupt = nil
        open.removeAll()
    }

    // record is the SDP record of a HID keyboard and mouse whose reports descriptor tells.
    private static func record(_ descriptor: Data) -> [AnyHashable: Any] {
        func number(_ value: Int, _ size: Int) -> NSDictionary {
            ["DataElementType": 1, "DataElementSize": size, "DataElementValue": value]
        }
        func uuid(_ value: UInt16) -> NSData { NSData(bytes: [UInt8(value >> 8), UInt8(value & 0xff)], length: 2) }
        func flag(_ on: Bool) -> NSDictionary { ["DataElementType": 5, "DataElementSize": 1, "DataElementValue": on ? 1 : 0] }
        let map: NSDictionary = ["DataElementType": 4, "DataElementValue": descriptor as NSData]
        return [
            "0001 - ServiceClassIDList": [uuid(0x1124)],
            "0004 - ProtocolDescriptorList": [[uuid(0x0100), number(0x11, 2)], [uuid(0x0011)]],
            "0005 - BrowseGroupList": [uuid(0x1002)],
            "0006 - LanguageBaseAttributeIDList": [number(0x656e, 2), number(0x006a, 2), number(0x0100, 2)],
            "0009 - BluetoothProfileDescriptorList": [[uuid(0x1124), number(0x0101, 2)]],
            "000D - AdditionalProtocolDescriptorLists": [[[uuid(0x0100), number(0x13, 2)], [uuid(0x0011)]]],
            "0100 - ServiceName": "xenon",
            "0101 - ServiceDescription": "Keyboard and mouse",
            "0102 - ProviderName": "xenon",
            "0201 - HIDParserVersion": number(0x0111, 2),
            "0202 - HIDDeviceSubclass": number(0xC0, 1),
            "0203 - HIDCountryCode": number(0x21, 1),
            "0204 - HIDVirtualCable": flag(true),
            "0205 - HIDReconnectInitiate": flag(true),
            "0206 - HIDDescriptorList": [[number(0x22, 1), map]],
            "0207 - HIDLANGIDBaseList": [[number(0x0409, 2), number(0x0100, 2)]],
            "0209 - HIDBatteryPower": flag(true),
            "020A - HIDRemoteWake": flag(true),
            "020C - HIDSupervisionTimeout": number(0x0C80, 2),
            "020D - HIDNormallyConnectable": flag(true),
            "020E - HIDBootDevice": flag(false),
        ]
    }
}

extension Keyboard: IOBluetoothL2CAPChannelDelegate {
    func l2capChannelOpenComplete(_ channel: IOBluetoothL2CAPChannel!, status: IOReturn) {
        guard status == kIOReturnSuccess else {
            _ = channel.close()  // else IOBluetooth tries again every few seconds
            return
        }
        guard same(channel, control) || same(channel, interrupt) else {
            _ = channel.close()  // a request from an earlier link, completing late
            return
        }
        open.insert(channel.psm)
        if channel.psm == Self.controlPSM, !channel.isIncoming(), interrupt == nil, let device = channel.device {
            openChannel(Self.interruptPSM, on: device)
        }
    }

    // A stale channel closing must not clear the live one.
    func l2capChannelClosed(_ channel: IOBluetoothL2CAPChannel!) {
        if same(channel, control) {
            control = nil
            open.remove(Self.controlPSM)
        }
        if same(channel, interrupt) {
            interrupt = nil
            open.remove(Self.interruptPSM)
        }
    }

    // The iPhone's HID requests on the control channel: a get report gets an
    // empty report of its id, or an invalid-id answer; a control message gets
    // none; a set report and the rest succeed; anything unknown is unsupported.
    func l2capChannelData(_ channel: IOBluetoothL2CAPChannel!, data: UnsafeMutableRawPointer!, length: Int) {
        guard channel.psm == Self.controlPSM, let data, length > 0 else { return }
        let bytes = Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: length))
        let kind = bytes[0]
        var answer: [UInt8]
        switch kind >> 4 {
        case 0x1:  // a control message, such as virtual cable unplug, wants no answer
            return
        case 0x4:
            let id = bytes.count > 1 ? bytes[1] : 1
            answer = Self.reportSizes[id].map { [0xA0 | (kind & 0x03), id] + Array(repeating: 0, count: $0) } ?? [0x02]
        case 0x6:
            answer = [0xA0, 0x01]  // report protocol
        case 0x5, 0x7, 0x9:
            answer = [0x00]
        default:
            answer = [0x03]
        }
        _ = channel.writeSync(&answer, length: UInt16(answer.count))
    }
}
