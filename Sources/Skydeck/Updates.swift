import Combine
import Sparkle
import SwiftUI

/// New versions, through Sparkle: it reads the feed attached to the latest GitHub release
/// and only accepts updates signed with our key.
final class Updates: NSObject, ObservableObject {
    static let shared = Updates()
    private static let quietKey = "relaunchedByUpdate"

    /// The version waiting for the user, shown as a dot on the options button and a row in the settings.
    @Published private(set) var available: String?
    /// True while the launcher or its settings are open: not the moment to relaunch.
    var busy: () -> Bool = { false }
    /// The launcher gets out of the way: the update windows would open behind it.
    var makeRoom: () -> Void = {}
    /// The last update window is gone.
    var finished: () -> Void = {}
    /// From the user's click until Sparkle closes its last window.
    private(set) var showing = false

    private var controller: SPUStandardUpdaterController?
    private var changes: Set<AnyCancellable> = []
    private var waiting: Timer?

    func start() {
        // `swift run` has no bundle, so no feed either.
        guard Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil, controller == nil else { return }
        let c = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: self)
        controller = c
        c.updater.publisher(for: \.automaticallyChecksForUpdates).map { _ in }
            .merge(with: c.updater.publisher(for: \.automaticallyDownloadsUpdates).map { _ in },
                   c.updater.publisher(for: \.canCheckForUpdates).map { _ in })
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.objectWillChange.send() }
            .store(in: &changes)
    }

    var checks: Bool {
        get { controller?.updater.automaticallyChecksForUpdates ?? false }
        set { controller?.updater.automaticallyChecksForUpdates = newValue }
    }

    var installs: Bool {
        get { controller?.updater.automaticallyDownloadsUpdates ?? false }
        set { controller?.updater.automaticallyDownloadsUpdates = newValue }
    }

    var canCheck: Bool { controller?.updater.canCheckForUpdates ?? false }

    /// Also brings back an update found earlier.
    func check() {
        guard canCheck else { return }
        showing = true
        makeRoom()
        controller?.updater.checkForUpdates()
    }

    /// Whether this launch follows a silent update: then the launcher must not pop up by itself.
    static func relaunchedQuietly() -> Bool {
        defer { UserDefaults.standard.removeObject(forKey: quietKey) }
        return UserDefaults.standard.bool(forKey: quietKey)
    }
}

extension Updates: SPUUpdaterDelegate {
    /// A launcher is hardly ever quit, so a silent update goes in as soon as nobody is using it.
    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
                 immediateInstallationBlock install: @escaping () -> Void) -> Bool {
        waiting?.invalidate()
        waiting = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] timer in
            guard let self, !self.busy() else { return }
            timer.invalidate()
            UserDefaults.standard.set(true, forKey: Self.quietKey)
            install()
        }
        return true
    }
}

extension Updates: SPUStandardUserDriverDelegate {
    var supportsGentleScheduledUpdateReminders: Bool { true }

    // No window out of nowhere: the dot is enough until the user asks.
    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem,
                                                              andInImmediateFocus immediateFocus: Bool) -> Bool { false }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem,
                                                   state: SPUUserUpdateState) {
        available = update.displayVersionString
        if handleShowingUpdate { makeRoom() }   // reopened while checking
    }

    func standardUserDriverWillShowModalAlert() { makeRoom() }

    func standardUserDriverWillFinishUpdateSession() {
        available = nil
        guard showing else { return }
        // Sparkle closes its windows right after this call.
        DispatchQueue.main.async { [weak self] in
            self?.showing = false
            self?.finished()
        }
    }
}
