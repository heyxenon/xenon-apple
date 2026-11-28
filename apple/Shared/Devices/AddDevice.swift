import SwiftUI

// Adds a device that has no browser, such as a watch, by the code it shows.
struct AddDevice: View {
    let device: Device
    @State private var code = ""
    @State private var adding = false
    @State private var refused: String?

    var body: some View {
        Section {
            HStack(spacing: Look.Space.s) {
                TextField(Words.Devices.addCode, text: $code)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                    .onChange(of: code) { _, typed in
                        code = String(typed.filter { $0.isASCII && $0.isNumber }.prefix(codeLength))
                    }
                    .onSubmit(add)
                Button(adding ? Words.Devices.adding : Words.Devices.add, action: add)
                    .disabled(code.count != codeLength || adding)
            }
            if let refused {
                Text(refused)
                    .foregroundStyle(Look.fail)
            }
        } header: {
            Text(Words.Devices.addTitle)
        } footer: {
            Text(Words.Devices.addHow)
        }
    }

    private func add() {
        guard code.count == codeLength, !adding else { return }
        adding = true
        refused = nil
        Task {
            do {
                try await device.add(code: code)
                code = ""
            } catch {
                refused = error.said
            }
            adding = false
        }
    }
}

private let codeLength = 6

extension Device {
    // Adds the device showing code to this network.
    @MainActor
    func add(code: String) async throws {
        try await xenon?.runInBackground("devices.add", ["code": code])
    }
}
