import Foundation

extension Radio {
    // record is the SDP record of a HID keyboard and mouse whose reports
    // descriptor tells, on control PSM 0x11 and interrupt PSM 0x13.
    static func record(_ descriptor: Data) -> [AnyHashable: Any] {
        func number(_ value: Int, _ size: Int) -> NSDictionary { ["DataElementType": 1, "DataElementSize": size, "DataElementValue": value] }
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
