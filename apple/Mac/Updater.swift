import Sparkle

// Sparkle checks for a newer xenon each day and downloads it quietly; this
// tells the General page how that goes and installs it when asked.
@MainActor @Observable
final class Updater: NSObject, SPUUpdaterDelegate {
    // The person's own check or install; Sparkle's daily checks show nothing.
    enum Check: Equatable {
        case checking, upToDate
        case failed(String)
    }

    private(set) var check: Check?
    private(set) var ready: String?  // the downloaded version, installed on quit or by restart()
    private(set) var installing = false
    @ObservationIgnored private var controller: SPUStandardUpdaterController!
    @ObservationIgnored private var installNow: (() -> Void)?

    // Only release builds update; project.yml's SELF_UPDATE sets this key.
    static let enabled = Bundle.main.object(forInfoDictionaryKey: "SUEnableAutomaticChecks") as? String == "YES"

    override init() {
        super.init()
        controller = SPUStandardUpdaterController(startingUpdater: Self.enabled, updaterDelegate: self, userDriverDelegate: nil)
    }

    // In the background, so the page shows the result instead of Sparkle's windows.
    func checkNow() {
        check = .checking
        controller.updater.checkForUpdatesInBackground()
    }

    func restart() {
        guard let installNow else { return }
        installing = true
        Delegate.reopening = true  // the update quits xenon, which shouldn't ask first
        installNow()
    }

    func updater(
        _ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
        immediateInstallationBlock: @escaping () -> Void
    ) -> Bool {
        installNow = immediateInstallationBlock
        ready = item.displayVersionString
        if check == .checking {
            check = nil
        }
        return true
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: any Error) {
        if check == .checking {
            check = .upToDate
        }
    }

    func updater(_ updater: SPUUpdater, didAbortWithError error: any Error) {
        let code = SUError(rawValue: OSStatus((error as NSError).code))
        guard installing || check == .checking, code != .noUpdateError, code != .installationCanceledError else { return }
        installing = false
        Delegate.reopening = false
        check = .failed(Self.said(code))
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        if check == .checking {
            check = nil
        }
    }

    private static func said(_ code: SUError?) -> String {
        switch code {
        case .appcastParseError:  // what a list without xenon's signature fails with
            return Words.General.updateUnsigned
        case .appcastError, .downloadError:
            return Words.General.updateUnreachable
        case .unarchivingError, .signatureError, .validationError:
            return Words.General.updateDamaged
        case .temporaryDirectoryError, .fileCopyFailure:
            return Words.General.updateFailed
        default:
            return Words.General.installFailed
        }
    }
}
