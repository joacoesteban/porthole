import AppKit
import CEFShim

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSMenuItemValidation {
    private let initialURL: URL?
    private let initialEngineOverride: BrowserEngine?
    private var controllers: [BrowserWindowController] = []
    private let portPicker = PortPickerController()
    private let findBar = FindBarController()
    private let chromiumInstaller = ChromiumInstallController()
    private var didFinishLaunching = false
    private var pendingURLs: [URL] = []

    init(initialURL: URL?, engineOverride: BrowserEngine?) {
        self.initialURL = initialURL
        self.initialEngineOverride = engineOverride
    }

    private static let crossUserPromptKey = "PortholeCrossUserPromptDismissed"

    func applicationDidFinishLaunching(_ notification: Notification) {
        didFinishLaunching = true
        ChromiumRuntime.shared.performPendingUninstallIfNeeded()
        setupMenu()
        if !pendingURLs.isEmpty {
            let urls = pendingURLs
            pendingURLs.removeAll()
            for url in urls {
                openWindow(url: url)
            }
        } else {
            openWindow(url: initialURL, engine: initialEngineOverride)
        }
        NSApp.activate(ignoringOtherApps: true)
        promptForCrossUserDiscoveryIfNeeded()
    }

    func applicationWillTerminate(_ notification: Notification) {
        ChromiumRuntime.shared.shutdown()
        ChromiumRuntime.shared.performPendingUninstallIfNeeded()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let webURLs = urls.filter { url in
            guard let scheme = url.scheme?.lowercased() else { return false }
            return scheme == "http" || scheme == "https"
        }
        guard !webURLs.isEmpty else { return }

        if !didFinishLaunching {
            pendingURLs.append(contentsOf: webURLs)
            return
        }

        for (index, url) in webURLs.enumerated() {
            if index == 0, let controller = activeController, controller.engineView.isStartPage {
                controller.load(url: url)
                controller.window?.makeKeyAndOrderFront(nil)
            } else {
                openWindow(url: url)
            }
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    private func promptForCrossUserDiscoveryIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: Self.crossUserPromptKey) else { return }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let alreadyEnabled = PortScanner.hasCrossUserAccess
            DispatchQueue.main.async {
                guard let self = self, !alreadyEnabled else { return }
                self.presentCrossUserDiscoveryPrompt(markDismissed: true)
            }
        }
    }

    @objc private func enableCrossUserDiscovery() {
        presentCrossUserDiscoveryPrompt(markDismissed: true)
    }

    private func presentCrossUserDiscoveryPrompt(markDismissed: Bool) {
        let alert = NSAlert()
        alert.messageText = "Discover Other Users’ Ports?"
        alert.informativeText =
            "By default, Porthole only sees servers started by your user. Enabling this adds a narrow sudoers rule for lsof so Porthole can also list local servers opened by other users on this Mac (such as background agents)."
        alert.addButton(withTitle: "Enable")
        alert.addButton(withTitle: "Not Now")

        let handleResponse: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            if markDismissed {
                UserDefaults.standard.set(true, forKey: Self.crossUserPromptKey)
            }
            guard response == .alertFirstButtonReturn else { return }
            self?.runCrossUserInstall()
        }

        if let window = activeController?.window {
            alert.beginSheetModal(for: window, completionHandler: handleResponse)
        } else {
            handleResponse(alert.runModal())
        }
    }

    private func runCrossUserInstall() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = PortScanner.installCrossUserSudoers()
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch outcome {
                case .installed:
                    self.controllers
                        .filter { $0.engineView.isStartPage }
                        .forEach { $0.showStartPage() }
                case .cancelled:
                    break
                case .failed(let message):
                    let err = NSAlert()
                    err.alertStyle = .warning
                    err.messageText = "Couldn’t Enable Cross-User Port Discovery"
                    err.informativeText = message
                    err.runModal()
                }
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            openWindow(url: nil)
        }
        return true
    }

    private func resolveLaunchEngine(_ requested: BrowserEngine?) -> BrowserEngine {
        let target = requested ?? BrowserEngine.defaultEngine
        guard target == .chromium else { return .webkit }
        guard ChromiumRuntime.shared.isInstalled else { return .webkit }
        do {
            try ChromiumRuntime.shared.ensureInitialized()
            return .chromium
        } catch {
            fputs("Falling back to WebKit: \(error.localizedDescription)\n", stderr)
            return .webkit
        }
    }

    private func makeEngineView(engine: BrowserEngine, initialURL: URL, initialFrame: NSRect, delegate: BrowserEngineDelegate) -> BrowserEngineView {
        switch engine {
        case .webkit:
            return WebKitEngineView(delegate: delegate)
        case .chromium:
            return ChromiumEngineView(initialURL: initialURL, initialFrame: initialFrame, delegate: delegate)
        }
    }

    @discardableResult
    private func openWindow(url: URL?, engine requested: BrowserEngine? = nil) -> BrowserWindowController {
        let engine = resolveLaunchEngine(requested)
        var initialFrame = BrowserWindowController.defaultWindowFrame()
        if let lastWindow = controllers.last?.window {
            initialFrame.origin.x = lastWindow.frame.origin.x + 24
            initialFrame.origin.y = lastWindow.frame.origin.y - 24
        }
        let controller = BrowserWindowController(initialURL: url, engine: engine, initialFrame: initialFrame) { [weak self] resolved, startURL, frame, delegate in
            self?.makeEngineView(engine: resolved, initialURL: startURL, initialFrame: frame, delegate: delegate)
                ?? WebKitEngineView(delegate: delegate)
        }
        controller.onClose = { [weak self] closed in
            self?.controllers.removeAll { $0 === closed }
        }
        controllers.append(controller)
        controller.showWindow(nil)
        return controller
    }

    private var activeController: BrowserWindowController? {
        if let keyWindow = NSApp.keyWindow {
            return controllers.first { $0.window === keyWindow }
        }
        return controllers.last
    }

    private func ensureChromiumReady(in window: NSWindow?, onReady: @escaping () -> Void) {
        if ChromiumRuntime.shared.isInstalled {
            do {
                try ChromiumRuntime.shared.ensureInitialized()
                onReady()
            } catch {
                presentChromiumError(title: "Couldn’t Start Chromium", message: error.localizedDescription, in: window)
            }
            return
        }

        guard !ChromiumRuntime.shared.isDownloading else { return }

        let alert = NSAlert()
        alert.messageText = "Download Chromium Runtime?"
        alert.informativeText =
            "Porthole stays WebKit-only by default. Opting into Chromium downloads the arm64 Chromium Embedded Framework (~105 MB download, ~330 MB extracted) into ~/Library/Application Support/Porthole. You can switch back to WebKit or remove it at any time."
        alert.addButton(withTitle: "Download & Switch")
        alert.addButton(withTitle: "Cancel")

        let handleChoice: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard response == .alertFirstButtonReturn, let self = self else { return }
            self.chromiumInstaller.presentInstall(in: window) { [weak self] result in
                guard let self = self else { return }
                switch result {
                case .success:
                    do {
                        try ChromiumRuntime.shared.ensureInitialized()
                        onReady()
                    } catch {
                        self.presentChromiumError(title: "Couldn’t Start Chromium", message: error.localizedDescription, in: window)
                    }
                case .failure(let error):
                    if case ChromiumRuntime.RuntimeError.cancelled = error {
                        return
                    }
                    self.presentChromiumError(title: "Chromium Download Failed", message: error.localizedDescription, in: window)
                }
            }
        }

        if let window = window {
            alert.beginSheetModal(for: window, completionHandler: handleChoice)
        } else {
            handleChoice(alert.runModal())
        }
    }

    private func presentChromiumError(title: String, message: String, in window: NSWindow?) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        if let window = window {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }

    private func switchActiveWindow(to target: BrowserEngine) {
        let controller = activeController ?? openWindow(url: nil)
        guard controller.engine != target else { return }

        switch target {
        case .webkit:
            controller.replaceEngine { _, _, delegate in
                WebKitEngineView(delegate: delegate)
            }
        case .chromium:
            ensureChromiumReady(in: controller.window) { [weak controller] in
                guard let controller = controller else { return }
                controller.replaceEngine { url, frame, delegate in
                    ChromiumEngineView(initialURL: url, initialFrame: frame, delegate: delegate)
                }
            }
        }
    }

    @objc private func selectWebKitEngine() {
        switchActiveWindow(to: .webkit)
    }

    @objc private func selectChromiumEngine() {
        switchActiveWindow(to: .chromium)
    }

    @objc private func toggleEngine() {
        let current = activeController?.engine ?? .webkit
        switchActiveWindow(to: current == .webkit ? .chromium : .webkit)
    }

    @objc private func toggleDefaultChromium() {
        if BrowserEngine.defaultEngine == .chromium {
            BrowserEngine.defaultEngine = .webkit
            return
        }
        ensureChromiumReady(in: activeController?.window) {
            BrowserEngine.defaultEngine = .chromium
        }
    }

    @objc private func removeChromiumRuntime() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Remove Chromium Runtime?"
        let detail = ChromiumRuntime.shared.isInitialized
            ? "Open Chromium windows will switch back to WebKit, and the downloaded Chromium Embedded Framework and profile data will be deleted when Porthole quits."
            : "Deletes the downloaded Chromium Embedded Framework and profile data from ~/Library/Application Support/Porthole."
        alert.informativeText = detail
        alert.addButton(withTitle: "Remove")
        alert.addButton(withTitle: "Cancel")

        let handleChoice: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard response == .alertFirstButtonReturn, let self = self else { return }
            BrowserEngine.defaultEngine = .webkit
            for controller in self.controllers where controller.engine == .chromium {
                controller.replaceEngine { _, _, delegate in
                    WebKitEngineView(delegate: delegate)
                }
            }
            do {
                _ = try ChromiumRuntime.shared.uninstall()
            } catch {
                self.presentChromiumError(title: "Couldn’t Remove Chromium Runtime", message: error.localizedDescription, in: self.activeController?.window)
            }
        }

        if let window = activeController?.window {
            alert.beginSheetModal(for: window, completionHandler: handleChoice)
        } else {
            handleChoice(alert.runModal())
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let ports = PortScanner.listeningPorts()
        menu.removeAllItems()

        if ports.isEmpty {
            let empty = NSMenuItem(title: "No listening ports", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
            return
        }

        let activePort = activeController?.engineView.url?.port
        for entry in ports {
            let title = "\(entry.port) — \(entry.process)"
            let item = NSMenuItem(title: title, action: #selector(selectPortFromMenu(_:)), keyEquivalent: "")
            item.target = self
            item.tag = entry.port
            if entry.port == activePort {
                item.state = .on
            }
            menu.addItem(item)
        }
    }

    @objc private func selectPortFromMenu(_ sender: NSMenuItem) {
        if let controller = activeController {
            controller.openPort(sender.tag)
        } else if let url = URL(string: "http://localhost:\(sender.tag)") {
            openWindow(url: url)
        }
    }

    @objc private func newWindow() {
        openWindow(url: nil)
    }

    @objc private func openURL() {
        let controller = activeController ?? openWindow(url: nil)
        controller.promptForURL()
    }

    @objc private func togglePortPicker() {
        if portPicker.isVisible {
            portPicker.dismiss()
            return
        }
        let controller = activeController ?? openWindow(url: nil)
        guard let window = controller.window else { return }
        portPicker.show(relativeTo: window, activePort: controller.engineView.url?.port) { [weak controller] url in
            controller?.load(url: url)
        }
    }

    @objc private func showStartPage() {
        let controller = activeController ?? openWindow(url: nil)
        controller.showStartPage()
    }

    @objc private func reloadPage() {
        activeController?.reload()
    }

    @objc private func hardReloadPage() {
        activeController?.reloadFromOrigin()
    }

    @objc private func goBack() {
        activeController?.goBack()
    }

    private static let zoomSteps: [CGFloat] = [0.5, 0.67, 0.75, 0.8, 0.9, 1.0, 1.1, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0]

    @objc private func zoomIn() {
        guard let engineView = activeController?.engineView else { return }
        if let next = Self.zoomSteps.first(where: { $0 > engineView.pageZoom + 0.001 }) {
            engineView.pageZoom = next
        }
    }

    @objc private func zoomOut() {
        guard let engineView = activeController?.engineView else { return }
        if let prev = Self.zoomSteps.last(where: { $0 < engineView.pageZoom - 0.001 }) {
            engineView.pageZoom = prev
        }
    }

    @objc private func resetZoom() {
        activeController?.engineView.resetZoom()
    }

    @objc private func goForward() {
        activeController?.goForward()
    }

    @objc private func toggleJavaScript() {
        activeController?.toggleJavaScript()
    }

    @objc private func toggleFloating() {
        activeController?.toggleFloating()
    }

    @objc private func toggleMobileUserAgent() {
        activeController?.toggleMobileUserAgent()
    }

    @objc private func toggleOutlines() {
        activeController?.toggleOutlines()
    }

    private static let viewportPresets: [(title: String, width: CGFloat, height: CGFloat, key: String)] = [
        ("Mobile (390×844)", 390, 844, "1"),
        ("Tablet (768×1024)", 768, 1024, "2"),
        ("Desktop (1280×800)", 1280, 800, "3"),
        ("Wide (1440×900)", 1440, 900, "4"),
    ]

    @objc private func selectViewportPreset(_ sender: NSMenuItem) {
        let index = sender.tag
        guard index >= 0 && index < Self.viewportPresets.count else { return }
        let preset = Self.viewportPresets[index]
        activeController?.resizeViewport(width: preset.width, height: preset.height)
    }

    @objc private func copyCurrentURL() {
        activeController?.copyCurrentURL()
    }

    @objc private func openInDefaultBrowser() {
        activeController?.openInDefaultBrowser()
    }

    @objc private func clearSiteData() {
        activeController?.clearSiteData(all: false)
    }

    @objc private func clearAllSiteData() {
        activeController?.clearSiteData(all: true)
    }

    @objc private func showFindBar() {
        guard let controller = activeController, let window = controller.window else { return }
        findBar.show(for: controller.engineView, in: window)
    }

    @objc private func findNext() {
        if findBar.isVisible {
            findBar.findNext()
        } else {
            showFindBar()
        }
    }

    @objc private func findPrevious() {
        if findBar.isVisible {
            findBar.findPrevious()
        } else {
            showFindBar()
        }
    }

    @objc private func toggleWebInspector() {
        activeController?.toggleWebInspector()
    }

    @objc private func toggleElementSelection() {
        activeController?.toggleElementSelection()
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(selectWebKitEngine) {
            menuItem.state = (activeController?.engine == .webkit) ? .on : .off
            return activeController != nil
        }
        if menuItem.action == #selector(selectChromiumEngine) {
            menuItem.title = ChromiumRuntime.shared.isInstalled ? "Chromium" : "Chromium…"
            menuItem.state = (activeController?.engine == .chromium) ? .on : .off
            return activeController != nil && !ChromiumRuntime.shared.isDownloading
        }
        if menuItem.action == #selector(toggleEngine) {
            let next: BrowserEngine = (activeController?.engine == .chromium) ? .webkit : .chromium
            let suffix = (next == .chromium && !ChromiumRuntime.shared.isInstalled) ? "…" : ""
            menuItem.title = "Switch to \(next.displayName)\(suffix)"
            return activeController != nil && !ChromiumRuntime.shared.isDownloading
        }
        if menuItem.action == #selector(toggleDefaultChromium) {
            menuItem.state = BrowserEngine.defaultEngine == .chromium ? .on : .off
            return !ChromiumRuntime.shared.isDownloading
        }
        if menuItem.action == #selector(removeChromiumRuntime) {
            if ChromiumRuntime.shared.isPendingUninstall {
                menuItem.title = "Chromium Removal Pending Quit"
                return false
            }
            menuItem.title = "Remove Chromium Runtime…"
            return ChromiumRuntime.shared.isInstalled && !ChromiumRuntime.shared.isDownloading
        }
        if menuItem.action == #selector(toggleJavaScript) {
            guard let controller = activeController else {
                menuItem.state = .off
                return false
            }
            menuItem.state = controller.isJavaScriptEnabled ? .on : .off
            return true
        }
        if menuItem.action == #selector(toggleFloating) {
            guard let controller = activeController else {
                menuItem.state = .off
                return false
            }
            menuItem.state = controller.isFloating ? .on : .off
            return true
        }
        if menuItem.action == #selector(toggleMobileUserAgent) {
            guard let controller = activeController else {
                menuItem.state = .off
                return false
            }
            menuItem.state = controller.isMobileUserAgent ? .on : .off
            return true
        }
        if menuItem.action == #selector(toggleOutlines) {
            guard let controller = activeController else {
                menuItem.state = .off
                return false
            }
            menuItem.state = controller.isOutlinesEnabled ? .on : .off
            return true
        }
        if menuItem.action == #selector(copyCurrentURL) || menuItem.action == #selector(openInDefaultBrowser) {
            return activeController?.currentPageURL != nil
        }
        if menuItem.action == #selector(enableCrossUserDiscovery) {
            let enabled = PortScanner.hasCrossUserAccess
            menuItem.state = enabled ? .on : .off
            return !enabled
        }
        return true
    }

    private func setupMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        let crossUserItem = appMenu.addItem(withTitle: "Discover Other Users’ Ports…", action: #selector(enableCrossUserDiscovery), keyEquivalent: "")
        crossUserItem.target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Porthole", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Porthole", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: "File")
        let newWinItem = fileMenu.addItem(withTitle: "New Window", action: #selector(newWindow), keyEquivalent: "n")
        newWinItem.target = self
        let pickerItem = fileMenu.addItem(withTitle: "Port Picker…", action: #selector(togglePortPicker), keyEquivalent: "p")
        pickerItem.target = self
        let openURLItem = fileMenu.addItem(withTitle: "Open URL…", action: #selector(openURL), keyEquivalent: "l")
        openURLItem.target = self
        let startPageItem = NSMenuItem(title: "Start Page", action: #selector(showStartPage), keyEquivalent: "L")
        startPageItem.keyEquivalentModifierMask = [.command, .shift]
        startPageItem.target = self
        fileMenu.addItem(startPageItem)
        fileMenu.addItem(.separator())
        let copyURLItem = NSMenuItem(title: "Copy URL", action: #selector(copyCurrentURL), keyEquivalent: "C")
        copyURLItem.keyEquivalentModifierMask = [.command, .shift]
        copyURLItem.target = self
        fileMenu.addItem(copyURLItem)
        let openBrowserItem = NSMenuItem(title: "Open in Default Browser", action: #selector(openInDefaultBrowser), keyEquivalent: "o")
        openBrowserItem.keyEquivalentModifierMask = [.command, .option]
        openBrowserItem.target = self
        fileMenu.addItem(openBrowserItem)
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileItem.submenu = fileMenu
        mainMenu.addItem(fileItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(.separator())
        let findItem = editMenu.addItem(withTitle: "Find…", action: #selector(showFindBar), keyEquivalent: "f")
        findItem.target = self
        let findNextItem = editMenu.addItem(withTitle: "Find Next", action: #selector(findNext), keyEquivalent: "g")
        findNextItem.target = self
        let findPrevItem = NSMenuItem(title: "Find Previous", action: #selector(findPrevious), keyEquivalent: "G")
        findPrevItem.keyEquivalentModifierMask = [.command, .shift]
        findPrevItem.target = self
        editMenu.addItem(findPrevItem)
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        let viewItem = NSMenuItem()
        let viewMenu = NSMenu(title: "View")
        let reloadItem = viewMenu.addItem(withTitle: "Reload", action: #selector(reloadPage), keyEquivalent: "r")
        reloadItem.target = self
        let hardReload = NSMenuItem(title: "Hard Reload", action: #selector(hardReloadPage), keyEquivalent: "R")
        hardReload.keyEquivalentModifierMask = [.command, .shift]
        hardReload.target = self
        viewMenu.addItem(hardReload)
        viewMenu.addItem(.separator())
        let backItem = viewMenu.addItem(withTitle: "Back", action: #selector(goBack), keyEquivalent: "[")
        backItem.target = self
        let forwardItem = viewMenu.addItem(withTitle: "Forward", action: #selector(goForward), keyEquivalent: "]")
        forwardItem.target = self
        viewMenu.addItem(.separator())
        let actualSizeItem = viewMenu.addItem(withTitle: "Actual Size", action: #selector(resetZoom), keyEquivalent: "0")
        actualSizeItem.target = self
        let zoomInItem = viewMenu.addItem(withTitle: "Zoom In", action: #selector(zoomIn), keyEquivalent: "=")
        zoomInItem.target = self
        let zoomInPlusItem = NSMenuItem(title: "Zoom In", action: #selector(zoomIn), keyEquivalent: "+")
        zoomInPlusItem.keyEquivalentModifierMask = [.command, .shift]
        zoomInPlusItem.isAlternate = true
        zoomInPlusItem.target = self
        viewMenu.addItem(zoomInPlusItem)
        let zoomOutItem = viewMenu.addItem(withTitle: "Zoom Out", action: #selector(zoomOut), keyEquivalent: "-")
        zoomOutItem.target = self
        viewMenu.addItem(.separator())

        let engineItem = NSMenuItem(title: "Engine", action: nil, keyEquivalent: "")
        let engineMenu = NSMenu(title: "Engine")
        let webkitItem = engineMenu.addItem(withTitle: "WebKit", action: #selector(selectWebKitEngine), keyEquivalent: "")
        webkitItem.target = self
        let chromiumItem = engineMenu.addItem(withTitle: "Chromium…", action: #selector(selectChromiumEngine), keyEquivalent: "")
        chromiumItem.target = self
        let toggleEngineItem = NSMenuItem(title: "Switch Engine", action: #selector(toggleEngine), keyEquivalent: "E")
        toggleEngineItem.keyEquivalentModifierMask = [.command, .shift]
        toggleEngineItem.target = self
        engineMenu.addItem(toggleEngineItem)
        engineMenu.addItem(.separator())
        let defaultChromiumItem = engineMenu.addItem(withTitle: "Use Chromium by Default", action: #selector(toggleDefaultChromium), keyEquivalent: "")
        defaultChromiumItem.target = self
        let removeChromiumItem = engineMenu.addItem(withTitle: "Remove Chromium Runtime…", action: #selector(removeChromiumRuntime), keyEquivalent: "")
        removeChromiumItem.target = self
        engineItem.submenu = engineMenu
        viewMenu.addItem(engineItem)

        viewMenu.addItem(.separator())
        let jsItem = viewMenu.addItem(withTitle: "JavaScript", action: #selector(toggleJavaScript), keyEquivalent: "")
        jsItem.target = self
        let mobileUAItem = viewMenu.addItem(withTitle: "Mobile User Agent", action: #selector(toggleMobileUserAgent), keyEquivalent: "")
        mobileUAItem.target = self
        let outlinesItem = viewMenu.addItem(withTitle: "Element Outlines", action: #selector(toggleOutlines), keyEquivalent: "b")
        outlinesItem.target = self
        viewMenu.addItem(.separator())
        let inspectItem = NSMenuItem(title: "Toggle Web Inspector", action: #selector(toggleWebInspector), keyEquivalent: "i")
        inspectItem.keyEquivalentModifierMask = [.command, .option]
        inspectItem.target = self
        viewMenu.addItem(inspectItem)
        let selectElementItem = NSMenuItem(title: "Select Element", action: #selector(toggleElementSelection), keyEquivalent: "c")
        selectElementItem.keyEquivalentModifierMask = [.command, .option]
        selectElementItem.target = self
        viewMenu.addItem(selectElementItem)
        viewMenu.addItem(.separator())
        let clearDataItem = NSMenuItem(title: "Clear Site Data", action: #selector(clearSiteData), keyEquivalent: "\u{08}")
        clearDataItem.keyEquivalentModifierMask = [.command, .shift]
        clearDataItem.target = self
        viewMenu.addItem(clearDataItem)
        let clearAllDataItem = NSMenuItem(title: "Clear All Site Data", action: #selector(clearAllSiteData), keyEquivalent: "\u{08}")
        clearAllDataItem.keyEquivalentModifierMask = [.command, .shift, .option]
        clearAllDataItem.isAlternate = true
        clearAllDataItem.target = self
        viewMenu.addItem(clearAllDataItem)
        viewItem.submenu = viewMenu
        mainMenu.addItem(viewItem)

        let portsItem = NSMenuItem()
        let portsMenu = NSMenu(title: "Ports")
        portsMenu.delegate = self
        portsItem.submenu = portsMenu
        mainMenu.addItem(portsItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(.separator())
        let floatItem = NSMenuItem(title: "Float on Top", action: #selector(toggleFloating), keyEquivalent: "t")
        floatItem.keyEquivalentModifierMask = [.command, .option]
        floatItem.target = self
        windowMenu.addItem(floatItem)

        let viewportItem = NSMenuItem(title: "Viewport", action: nil, keyEquivalent: "")
        let viewportMenu = NSMenu(title: "Viewport")
        for (index, preset) in Self.viewportPresets.enumerated() {
            let item = NSMenuItem(title: preset.title, action: #selector(selectViewportPreset(_:)), keyEquivalent: preset.key)
            item.keyEquivalentModifierMask = [.command, .option]
            item.tag = index
            item.target = self
            viewportMenu.addItem(item)
        }
        viewportItem.submenu = viewportMenu
        windowMenu.addItem(viewportItem)

        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)

        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
    }
}

let args = Array(CommandLine.arguments.dropFirst())
let rawArg = args.first { !$0.hasPrefix("-") }
let initialURL = rawArg.flatMap(parseURL)
let engineOverride: BrowserEngine? = args.contains("--chromium")
    ? .chromium
    : (args.contains("--webkit") ? .webkit : nil)

let app = PortholeApplication.shared
app.setActivationPolicy(.regular)
let delegate = AppDelegate(initialURL: initialURL, engineOverride: engineOverride)
app.delegate = delegate
app.run()
