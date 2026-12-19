import SwiftUI

// Before the first chat: who answers, what goes to them, and that AI can be
// wrong. Agree keeps it from showing again.
struct AINotice: View {
    let device: Device
    let agree: () -> Void

    var body: some View {
        VStack(spacing: Look.Space.l) {
            Mark(size: 72, draws: true)
                .padding(.bottom, Look.Space.s)
            Text(Words.Start.aiTitle)
                .font(.look(.title2))
            Text(whereItGoes)
            if !answersHere {
                Text(Words.Start.aiData)
                    .foregroundStyle(Look.quiet)
            }
            Text(Words.Start.aiWrong)
                .foregroundStyle(Look.quiet)
            Button(Words.Start.aiAgree, action: agree)
                .buttonStyle(.primary)
                .padding(.top, Look.Space.s)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 420)
        .padding(Look.Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Look.canvas)
        .task { await device.loadSources() }
    }

    // A model on this device keeps what the person asks on their devices.
    private var answersHere: Bool {
        device.thinkOn == nil && device.local != nil
    }

    private var whereItGoes: String {
        if let thinkOn = device.thinkOn {
            return Words.Start.aiDevice(device.shownName(of: thinkOn))
        }
        if answersHere {
            return Words.Start.aiLocal
        }
        guard let source = device.sources.first(where: \.inUse) else { return Words.Start.aiLater }
        return Words.Start.aiProvider(source.name)
    }
}
