import Sparkle

// Sparkle checks for a newer xenon each day and downloads it quietly; this
// tells the General page how that goes and installs it when asked.
@MainActor @Observable
final class Updater: NSObject, SPUUpdaterDelegate {
    enum State: Equatable {
        case idle, checking, upToDate, installing
        case ready(version: String)
        case failed(String)
    }

    private(set) var state = State.idle
    @ObservationIgnored private var controller: SPUStandardUpdaterController!
    @ObservationIgnored private var installNow: (() -> Void)?

    // Only release builds update; project.yml's SELF_UPDATE sets this key.
    static let enabled = Bundle.main.object(forInfoDictionaryKey: "SUEnableAutomaticChecks") as? String == "YES"

    override init() {
        super.init()
        controller = SPUStandardUpdaterController(startingUpdater: Self.enabled, updaterDelegate: self, userDriverDelegate: nil)
    }

    // In the background, so the page shows the result instead of Sparkle's windows.
    func check() {
        state = .checking
        controller.updater.checkForUpdatesInBackground()
    }

    func restart() {
        guard let installNow else { return }
        state = .installing
        Delegate.reopening = true // the update quits xenon, which shouldn't ask first
        installNow()
    }

    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
                 immediateInstallationBlock: @escaping () -> Void) -> Bool {
        installNow = immediateInstallationBlock
        state = .ready(version: item.displayVersionString)
        return true
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: any Error) {
        state = .upToDate
    }

    func updater(_ updater: SPUUpdater, didAbortWithError error: any Error) {
        let code = (error as NSError).code
        let notFailures = [SUError.noUpdateError, .installationCanceledError].map { Int($0.rawValue) }
        guard !notFailures.contains(code) else { return }
        Delegate.reopening = false
        state = .failed(Self.said(code))
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        if state == .checking {
            state = .idle
        }
    }

    // Sparkle numbers its errors by phase: 3000s while unpacking and checking the signature, 4000s while installing.
    private static func said(_ code: Int) -> String {
        switch code {
        case 3000..<4000: Words.General.updateDamaged
        case 4000..<5000: Words.General.installFailed
        default: Words.General.updateUnreachable
        }
    }
}
