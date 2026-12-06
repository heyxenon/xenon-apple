import SwiftUI

// The version, and on the Mac its updates; the iPhone updates from the App Store.
struct GeneralPage: View {
    var body: some View {
        Form {
            Section {
                Label(Words.General.version(Bundle.main.shortVersion), image: "info")
                #if os(macOS)
                if Updater.enabled {
                    UpdateRow()
                }
                #endif
            }
        }
        .formStyle(.grouped)
        .readableWidth()
        .navigationTitle(Words.General.title)
    }
}

extension Bundle {
    var shortVersion: String {
        object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }
}

#if os(macOS)
// Check for updates, or Restart to update once Sparkle has one ready.
private struct UpdateRow: View {
    @Environment(Updater.self) private var updater

    var body: some View {
        ChoiceRow(icon: "download", title: title, detail: status, failed: failed, mark: .none, action: act) {
            if updater.state == .checking || updater.state == .installing {
                ProgressView()
                    .controlSize(.small)
            }
        }
    }

    private var title: String {
        if case .ready = updater.state {
            return Words.General.restart
        }
        return Words.General.check
    }

    private var status: String? {
        switch updater.state {
        case .idle: nil
        case .checking: Words.General.checking
        case .upToDate: Words.General.upToDate
        case .ready(let version): Words.General.ready(version)
        case .installing: Words.General.installing
        case .failed(let why): why
        }
    }

    private var failed: Bool {
        if case .failed = updater.state {
            return true
        }
        return false
    }

    private func act() {
        switch updater.state {
        case .ready: updater.restart()
        case .checking, .installing: break
        case .idle, .upToDate, .failed: updater.check()
        }
    }
}
#endif
