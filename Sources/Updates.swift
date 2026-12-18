#if DISTRIBUTION
import AppKit
import Sparkle

@MainActor
final class AppUpdates: NSObject {
    private let controller = SPUStandardUpdaterController(
        startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil
    )
    private var updater: SPUUpdater { controller.updater }

    func add(to menu: NSMenu) {
        menu.addItem(withTitle: "检查更新…", action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)),
                     keyEquivalent: "").target = controller
        let options = NSMenu(title: "软件更新")
        let parent = menu.addItem(withTitle: "软件更新", action: nil, keyEquivalent: "")
        parent.submenu = options
        options.addItem(withTitle: "自动检查更新", action: #selector(toggleChecks), keyEquivalent: "").target = self
        options.addItem(withTitle: "自动下载并安装", action: #selector(toggleInstall), keyEquivalent: "").target = self
    }

    @objc private func toggleChecks() {
        if updater.automaticallyChecksForUpdates { updater.automaticallyDownloadsUpdates = false }
        updater.automaticallyChecksForUpdates.toggle()
    }

    @objc private func toggleInstall() {
        guard updater.automaticallyChecksForUpdates else { return }
        updater.automaticallyDownloadsUpdates.toggle()
    }
}

extension AppUpdates: NSMenuItemValidation {
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let checks = updater.automaticallyChecksForUpdates
        if item.action == #selector(toggleInstall) {
            item.state = checks && updater.automaticallyDownloadsUpdates ? .on : .off
            return checks
        }
        item.state = checks ? .on : .off
        return true
    }
}
#endif
