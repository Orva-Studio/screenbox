import Cocoa
import Sparkle

/// Sparkle's standard updater, with gentle reminders: a scheduled check that
/// finds an update while ScreenBox isn't in front, or while drawing, badges the
/// menu bar icon instead of opening an alert that would land behind other
/// windows (or under the `.screenSaver`-level overlay).
final class Updater: NSObject, SPUStandardUserDriverDelegate {
    private var controller: SPUStandardUpdaterController!

    /// Whether an alert now would be buried, so it should wait as a badge.
    var isBusy: () -> Bool = { false }
    var onUpdateWaitingChanged: (() -> Void)?
    private(set) var isUpdateWaiting = false {
        didSet { if oldValue != isUpdateWaiting { onUpdateWaitingChanged?() } }
    }

    override init() {
        super.init()
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil,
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
