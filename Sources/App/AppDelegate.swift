import AppKit
import Combine

@main
final class AppDelegate: NSObject, NSApplicationDelegate {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }

    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenu.build()
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
        StatusController.shared.install()
        HotKeys.shared.register()
        _ = RemoteInput.shared
        UpdateChecker.shared.start()

        PrefsStore.shared.$prefs.map(\.showDockIcon).removeDuplicates().sink { show in
            NSApp.setActivationPolicy(show ? .regular : .accessory)
        }.store(in: &cancellables)

        // First launch: open the demo script so people can try it right away.
        if !PrefsStore.shared.prefs.didOnboard {
            PrefsStore.shared.prefs.didOnboard = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                guard !PrompterModel.shared.hasScript else { return }   // opened with a file
                PrompterWindowController.shared.open(script: DemoScript.script)
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SettingsWindowController.shared.show(page: nil)
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        PrompterModel.shared.close()
    }

    /// Files opened from Finder with Open With, or dropped on the Dock icon.
    func application(_ application: NSApplication, open urls: [URL]) {
        if let url = urls.first(where: \.isFileURL) { AppActions.open(file: url) }
    }

    // MARK: Services — "Start TelePrompter" on selected text in any app

    @objc func startTeleprompterService(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let text = pboard.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            error.pointee = "No text was selected." as NSString
            return
        }
        DispatchQueue.main.async { AppActions.start(text: text) }
    }

    // Menu actions
    @objc func showSettings(_ sender: Any?) { SettingsWindowController.shared.show(page: nil) }
    @objc func showAbout(_ sender: Any?) { SettingsWindowController.shared.show(page: .about) }
    @objc func showHelp(_ sender: Any?) { SettingsWindowController.shared.show(page: .help) }
    @objc func startFromClipboard(_ sender: Any?) { AppActions.startFromClipboard() }
    @objc func openFile(_ sender: Any?) { AppActions.chooseFile() }
    @objc func checkForUpdates(_ sender: Any?) {
        UpdateChecker.shared.check()
        SettingsWindowController.shared.show(page: .about)
    }
}

enum MainMenu {
    static func build() -> NSMenu {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let app = NSMenu()
        app.addItem(withTitle: "About TelePrompter", action: #selector(AppDelegate.showAbout(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Settings…", action: #selector(AppDelegate.showSettings(_:)), keyEquivalent: ",")
        app.addItem(withTitle: "Check for Updates…", action: #selector(AppDelegate.checkForUpdates(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Start from Clipboard", action: #selector(AppDelegate.startFromClipboard(_:)), keyEquivalent: "n")
        app.addItem(withTitle: "Open File…", action: #selector(AppDelegate.openFile(_:)), keyEquivalent: "o")
        app.addItem(.separator())
        let services = NSMenuItem(title: "Services", action: nil, keyEquivalent: "")
        let servicesMenu = NSMenu()
        services.submenu = servicesMenu
        NSApp.servicesMenu = servicesMenu
        app.addItem(services)
        app.addItem(.separator())
        app.addItem(withTitle: "Hide TelePrompter", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let others = app.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        others.keyEquivalentModifierMask = [.command, .option]
        app.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Quit TelePrompter", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = app
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        let viewItem = NSMenuItem()
        let view = NSMenu(title: "View")
        let fs = view.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        fs.keyEquivalentModifierMask = [.command, .control]
        viewItem.submenu = view
        main.addItem(viewItem)

        let windowItem = NSMenuItem()
        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        window.addItem(.separator())
        window.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        windowItem.submenu = window
        NSApp.windowsMenu = window
        main.addItem(windowItem)

        let helpItem = NSMenuItem()
        let help = NSMenu(title: "Help")
        help.addItem(withTitle: "TelePrompter Help", action: #selector(AppDelegate.showHelp(_:)), keyEquivalent: "?")
        helpItem.submenu = help
        NSApp.helpMenu = help
        main.addItem(helpItem)
        return main
    }
}
