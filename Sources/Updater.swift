import Cocoa
import Sparkle

/// Sparkle's standard updater, with gentle reminders: a scheduled check that
/// finds an update while ScreenBox isn't in front, or while drawing, badges the
/// menu bar icon instead of opening an alert that would land behind other
/// windows (or under the `.screenSaver`-level overlay).
final class Updater: NSObject, SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
    private var controller: SPUStandardUpdaterController!

    /// Set for this launch when Sparkle will open its "check automatically?"
    /// prompt, which it does on the second launch until it's answered. Drawing
    /// on launch would bury that prompt under the overlay.
    let willAskForPermission: Bool

    /// Set for this launch when Sparkle relaunched the app after installing an
    /// update, rather than the person opening it.
    let relaunchedAfterUpdate: Bool

    private static let relaunchMarker = "relaunchingAfterUpdate"

    /// Whether an alert now would be buried, so it should wait as a badge.
    var isBusy: () -> Bool = { false }
    var onUpdateWaitingChanged: (() -> Void)?
    private(set) var isUpdateWaiting = false {
        didSet { if oldValue != isUpdateWaiting { onUpdateWaitingChanged?() } }
    }

    override init() {
        // Read before Sparkle starts: starting is what marks the first launch.
        // These are Sparkle's own defaults keys; it keeps them in the app's domain.
        let defaults = UserDefaults.standard
        willAskForPermission = defaults.bool(forKey: "SUHasLaunchedBefore")
            && defaults.object(forKey: "SUEnableAutomaticChecks") == nil
        relaunchedAfterUpdate = defaults.bool(forKey: Self.relaunchMarker)
        defaults.removeObject(forKey: Self.relaunchMarker)

        super.init()
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self,
                                                  userDriverDelegate: self)
    }

    var canCheckForUpdates: Bool { controller.updater.canCheckForUpdates }

    var automaticallyChecksForUpdates: Bool {
        get { controller.updater.automaticallyChecksForUpdates }
        set { controller.updater.automaticallyChecksForUpdates = newValue }
    }

    func checkForUpdates() {
        // An accessory app isn't active just because its menu was clicked, so
        // Sparkle's window would open behind everything.
        NSApp.activate(ignoringOtherApps: true)
        controller.checkForUpdates(nil)
    }

    // MARK: SPUUpdaterDelegate

    func updaterWillRelaunchApplication(_ updater: SPUUpdater) {
        UserDefaults.standard.set(true, forKey: Self.relaunchMarker)
    }

    // MARK: SPUStandardUserDriverDelegate

    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
    ) -> Bool {
        immediateFocus && !isBusy()
    }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        if !handleShowingUpdate { isUpdateWaiting = true }
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        isUpdateWaiting = false
    }

    func standardUserDriverWillFinishUpdateSession() {
        isUpdateWaiting = false
    }
}
