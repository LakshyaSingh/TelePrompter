import AppKit
import Combine
import Sparkle

/// In-app updates: Sparkle downloads the new version from GitHub, checks its signature, swaps the app and relaunches it.
/// The daily check never interrupts; it only shows a row in the menu and in Settings until someone clicks it.
final class UpdateChecker: NSObject, ObservableObject {
    static let shared = UpdateChecker()

    @Published private(set) var newVersion: String?
    @Published private(set) var lastCheck: Date?
    private lazy var controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
    private var preference: AnyCancellable?

    func start() {
        controller.startUpdater()
        lastCheck = controller.updater.lastUpdateCheckDate
        preference = PrefsStore.shared.$prefs.map(\.checkForUpdates).removeDuplicates().sink { [weak self] on in
            self?.controller.updater.automaticallyChecksForUpdates = on
        }
    }

    /// Looks for an update, or brings the one already found to the front.
    func check() { controller.checkForUpdates(nil) }
}

extension UpdateChecker: SPUUpdaterDelegate {
    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) { newVersion = item.displayVersionString }
    func updaterDidNotFindUpdate(_ updater: SPUUpdater) { newVersion = nil }
    func updater(_ updater: SPUUpdater, userDidMake choice: SPUUserUpdateChoice, forUpdate item: SUAppcastItem, state: SPUUserUpdateState) {
        if choice == .skip { newVersion = nil }
    }
    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor check: SPUUpdateCheck, error: Error?) { lastCheck = updater.lastUpdateCheckDate }
}

extension UpdateChecker: SPUStandardUserDriverDelegate {
    var supportsGentleScheduledUpdateReminders: Bool { true }
    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool { false }
}
