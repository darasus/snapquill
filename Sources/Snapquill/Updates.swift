import AppKit
import Combine
import SnipCore
import Sparkle

@MainActor
final class Updates: NSObject, ObservableObject, SPUUpdaterDelegate, @MainActor SPUStandardUserDriverDelegate {
    private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: self, userDriverDelegate: self
    )
    private let installed = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    private let preview = Bundle.main.object(forInfoDictionaryKey: "SnapquillPreview") as? Bool ?? false
    private let defaults = UserDefaults.standard
    private(set) var enabled = false
    var canRestart: () -> Bool = { true }

    @Published private(set) var canCheck = false
    @Published private(set) var available: ReleaseVersion?
    @Published private(set) var lastCheck: Date?
    @Published private(set) var failure: String?
    @Published var automatic = false {
        didSet {
            if enabled && automatic != controller.updater.automaticallyChecksForUpdates {
                controller.updater.automaticallyChecksForUpdates = automatic
            }
        }
    }

    var versionLabel: String {
        guard let installed else { return "Development build" }
        return "Version \(installed)" + (preview ? " Preview" : "")
    }

    var status: String {
        if !enabled { return "Updates are disabled in development builds" }
        if !canCheck { return "Updating…" }
        if failure != nil { return "Update failed" }
        if let available { return "Snapquill \(available) is available" }
        return lastCheck == nil ? "Check for a newer version" : "No updates available"
    }

    func start() {
        guard !enabled, !preview, Bundle.main.bundleIdentifier == "org.snapquill.Snapquill" else { return }
        let updater = controller.updater
        updater.clearFeedURLFromUserDefaults()
        if let previous = defaults.object(forKey: "checkAutomatically") as? Bool {
            updater.automaticallyChecksForUpdates = previous
            defaults.removeObject(forKey: "checkAutomatically")
        }
        defaults.removeObject(forKey: "lastRelease")
        if let installed, let current = ReleaseVersion(installed),
           let saved = defaults.string(forKey: "availableVersion").flatMap(ReleaseVersion.init), saved > current {
            available = saved
        }
        enabled = true
        controller.startUpdater()
        updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
        updater.publisher(for: \.automaticallyChecksForUpdates).assign(to: &$automatic)
        updater.publisher(for: \.lastUpdateCheckDate).assign(to: &$lastCheck)
    }

    func check() {
        guard canCheck else { return }
        failure = nil
        controller.checkForUpdates(nil)
    }

    func feedURLString(for updater: SPUUpdater) -> String? {
        #if arch(x86_64)
        // Migrate an Intel installation running under Rosetta to a native build.
        var translated: Int32 = 0
        var size = MemoryLayout.size(ofValue: translated)
        if sysctlbyname("sysctl.proc_translated", &translated, &size, nil, 0) == 0 && translated == 1 {
            return "https://github.com/darasus/snapquill/releases/latest/download/appcast-arm64.xml"
        }
        #endif
        return nil
    }

    // Scheduled checks show a badge until the user opens the standard install dialog.
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem,
                                                              andInImmediateFocus immediateFocus: Bool) -> Bool {
        false
    }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem,
                                                  state: SPUUserUpdateState) {
        failure = nil
        setAvailable(ReleaseVersion(update.versionString))
    }

    private func setAvailable(_ version: ReleaseVersion?) {
        available = version
        defaults.set(version?.description, forKey: "availableVersion")
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
        failure = nil
        setAvailable(nil)
    }

    func updater(_ updater: SPUUpdater, userDidMake choice: SPUUserUpdateChoice,
                 forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        if choice == .skip { setAvailable(nil) }
    }

    func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        let nsError = error as NSError
        if nsError.domain == SUSparkleErrorDomain {
            let code = SUError(rawValue: OSStatus(nsError.code))
            if code == .noUpdateError || code == .installationCanceledError { return }
        }
        failure = error.localizedDescription
    }

    func updaterShouldRelaunchApplication(_ updater: SPUUpdater) -> Bool {
        guard canRestart() else {
            let alert = NSAlert()
            alert.messageText = "Finish your work before updating"
            alert.informativeText = "Finish any capture or recording. Save and close open editors, then try the update again."
            alert.runModal()
            return false
        }
        return true
    }
}
