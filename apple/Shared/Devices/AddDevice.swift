import SwiftUI

// Adds a device that has no browser, such as a watch, by the code it shows;
// why it failed shows at the top of the page.
struct AddDevice: View {
    let device: Device
    @State private var asking = false
    @State private var code = ""

    var body: some View {
        Button {
            code = ""
            asking = true
        } label: {
            Label(Words.Devices.addTitle, image: "add")
        }
        .accessibilityLabel(Words.Devices.addTitle)
        .alert(Words.Devices.addTitle, isPresented: $asking) {
            TextField(Words.Devices.addCode, text: $code)
                #if os(iOS)
                    .keyboardType(.numberPad)
                #endif
            Button(Words.Devices.add) { device.call("devices.add", ["code": code]) }
            Button(Words.Common.cancel, role: .cancel) {}
        } message: {
            Text(Words.Devices.addHow)
        }
    }
}
