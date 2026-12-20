import SwiftUI

// The version, on the full Mac its updates, and the licences; store builds update from the App Store.
struct GeneralPage: View {
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label(Words.General.version(Bundle.main.shortVersion), image: "info")
                    #if os(macOS) && !STORE
                        if Updater.enabled {
                            UpdateRows()
                        }
                    #endif
                }
                Section {
                    NavigationLink {
                        LicencesPage()
                    } label: {
                        Label(Words.General.licences, image: "document")
                    }
                    #if os(iOS)
                        Link(destination: URL(string: "https://heyxenon.com/privacy/")!) {
                            Label(Words.General.privacy, image: "lock")
                        }
                    #endif
                }
            }
            .formStyle(.grouped)
            .readableWidth()
            .navigationTitle(Words.General.title)
        }
    }
}

extension Bundle {
    var shortVersion: String {
        object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }
}

#if os(macOS) && !STORE
    // Check for updates with how the person's check went, then, once Sparkle has
    // downloaded one, the new version with Restart to update.
    private struct UpdateRows: View {
        @Environment(Updater.self) private var updater

        var body: some View {
            ChoiceRow(
                icon: "download", title: Words.General.check, detail: checkLine, failed: checkFailed,
                mark: .none, action: updater.checkNow
            ) {
                if updater.check == .checking {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            // Sparkle starts no new check while a downloaded update waits.
            .disabled(updater.check == .checking || updater.ready != nil)
            if let version = updater.ready {
                ChoiceRow(
                    icon: "check", title: Words.General.ready(version),
                    detail: updater.installing ? Words.General.installing : nil, mark: .none, action: updater.restart
                ) {
                    if updater.installing {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Button(Words.General.restart, action: updater.restart)
                            .buttonStyle(.primary)
                    }
                }
                .disabled(updater.installing)
            }
        }

        private var checkLine: String? {
            switch updater.check {
            case nil: nil
            case .checking: Words.General.checking
            case .upToDate: Words.General.upToDate
            case .failed(let why): why
            }
        }

        private var checkFailed: Bool {
            if case .failed = updater.check {
                return true
            }
            return false
        }
    }
#endif
