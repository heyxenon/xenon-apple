import SwiftUI

// Joining the network: Sign in while Go has a link for it, else joining.
// The sign-in page shows in a sheet, so once it's open the screen says it
// waits for it.
struct JoinScreen: View {
    let device: Device
    @State private var opened = false

    var body: some View {
        if let link = device.link {
            signIn(link)
        } else {
            ProgressView(Words.Join.joining)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Look.canvas)
        }
    }

    private func signIn(_ link: URL) -> some View {
        VStack(spacing: Look.Space.l) {
            Mark(size: 72, draws: true)
                .padding(.bottom, Look.Space.s)
            Text(about)
                .font(.look(.title2))
            Text(Words.Join.how)
                .foregroundStyle(Look.quiet)
            Button(Words.Join.signIn) {
                opened = true
                device.join(link) { opened = false }
            }
            .buttonStyle(.primary)
            .padding(.top, Look.Space.s)
            if opened {
                HStack(spacing: Look.Space.s) {
                    ProgressView()
                        .controlSize(.small)
                    Text(Words.Join.waiting)
                }
                .foregroundStyle(Look.quiet)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 420)
        .padding(Look.Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Look.canvas)
    }

    private var about: String {
        #if os(macOS)
            return Words.Join.aboutMac
        #else
            return Words.Join.aboutIphone
        #endif
    }
}
