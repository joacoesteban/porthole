import AppKit
import WebKit

final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    private weak var target: WKScriptMessageHandler?

    init(_ target: WKScriptMessageHandler) {
        self.target = target
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

final class LocalWebView: WKWebView {
    var onSelectPort: ((Int) -> Void)?
    var onOpenURL: (() -> Void)?
    var onStartPage: (() -> Void)?
    var onCopyURL: (() -> Void)?
    var onOpenInBrowser: (() -> Void)?

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        super.willOpenMenu(menu, with: event)

        let portsMenu = NSMenu(title: "Open Ports")
        populate(portsMenu, with: PortScanner.listeningPorts())

        let portsItem = NSMenuItem(title: "Open Ports", action: nil, keyEquivalent: "")
        portsItem.submenu = portsMenu

        let openURLItem = NSMenuItem(title: "Open URL…", action: #selector(triggerOpenURL), keyEquivalent: "")
        openURLItem.target = self

        let startPageItem = NSMenuItem(title: "Start Page", action: #selector(triggerStartPage), keyEquivalent: "")
        startPageItem.target = self

        menu.addItem(.separator())
        menu.addItem(portsItem)
        menu.addItem(openURLItem)
        menu.addItem(startPageItem)

        if !isStartPage, let current = url, current.absoluteString != "about:blank" {
            let copyItem = NSMenuItem(title: "Copy URL", action: #selector(triggerCopyURL), keyEquivalent: "")
            copyItem.target = self
            let browserItem = NSMenuItem(title: "Open in Default Browser", action: #selector(triggerOpenInBrowser), keyEquivalent: "")
            browserItem.target = self
            menu.addItem(copyItem)
            menu.addItem(browserItem)
        }
    }

    func populate(_ menu: NSMenu, with ports: [OpenPort]) {
        menu.removeAllItems()

        if ports.isEmpty {
            let empty = NSMenuItem(title: "No listening ports", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
            return
        }

        let activePort = url?.port
        for entry in ports {
            let title = "\(entry.port) — \(entry.process)"
            let item = NSMenuItem(title: title, action: #selector(selectPort(_:)), keyEquivalent: "")
            item.target = self
            item.tag = entry.port
            if entry.port == activePort {
                item.state = .on
            }
            menu.addItem(item)
        }
    }

    @objc private func selectPort(_ sender: NSMenuItem) {
        onSelectPort?(sender.tag)
    }

    @objc private func triggerOpenURL() {
        onOpenURL?()
    }

    @objc private func triggerStartPage() {
        onStartPage?()
    }

    @objc private func triggerCopyURL() {
        onCopyURL?()
    }

    @objc private func triggerOpenInBrowser() {
        onOpenInBrowser?()
    }

    var isStartPage: Bool {
        url?.scheme == "porthole"
    }

    @discardableResult
    override func goBack() -> WKNavigation? {
        if canGoBack {
            return super.goBack()
        }
        if !isStartPage {
            onStartPage?()
        }
        return nil
    }

    override func goBack(_ sender: Any?) {
        _ = goBack()
    }
}

final class BrowserWindowController: NSWindowController, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    let webView: LocalWebView
    private let schemeHandler = StartPageSchemeHandler()
    private var titleObservation: NSKeyValueObservation?
    private var startPageGeneration = 0
    private var startPageProbes: [ProbeHandle] = []
    private(set) var isJavaScriptEnabled = true
    private(set) var isFloating = false
    private(set) var isMobileUserAgent = false
    private(set) var isOutlinesEnabled = false
    var onClose: ((BrowserWindowController) -> Void)?

    init(initialURL: URL?) {
        let config = WKWebViewConfiguration()
        config.preferences.setValue(true, forKey: "developerExtrasEnabled")
        config.setURLSchemeHandler(schemeHandler, forURLScheme: "porthole")

        let view = LocalWebView(frame: .zero, configuration: config)
        self.webView = view

        let rect = NSRect(x: 0, y: 0, width: 1200, height: 800)
        let window = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = initialURL?.absoluteString ?? "Porthole"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        if !window.setFrameUsingName("PortholeMainWindow") {
            window.center()
        }
        window.setFrameAutosaveName("PortholeMainWindow")
        window.contentView = view

        super.init(window: window)

        window.delegate = self

        let weakHandler = WeakScriptHandler(self)
        config.userContentController.add(weakHandler, name: "navigate")
        config.userContentController.add(weakHandler, name: "scan")

        view.navigationDelegate = self
        view.uiDelegate = self
        view.allowsBackForwardNavigationGestures = true
        view.allowsMagnification = true
        if #available(macOS 13.3, *) {
            view.isInspectable = true
        }
        view.onSelectPort = { [weak self] port in
            self?.openPort(port)
        }
        view.onOpenURL = { [weak self] in
            self?.promptForURL()
        }
        view.onStartPage = { [weak self] in
            self?.showStartPage()
        }
        view.onCopyURL = { [weak self] in
            self?.copyCurrentURL()
        }
        view.onOpenInBrowser = { [weak self] in
            self?.openInDefaultBrowser()
        }

        titleObservation = view.observe(\.title, options: [.new]) { [weak self] webView, _ in
            guard let title = webView.title, !title.isEmpty else { return }
            self?.window?.title = title
        }

        if let url = initialURL {
            load(url: url)
        } else {
            showStartPage()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        cancelStartPageFetches()
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "navigate")
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "scan")
    }

    private func cancelStartPageFetches() {
        startPageGeneration += 1
        startPageProbes.forEach { $0.cancel() }
        startPageProbes.removeAll()
        PreviewRenderer.shared.cancel(owner: ObjectIdentifier(self))
    }

    private func notifyStartPage(_ event: String, _ payload: [String: Any] = [:]) {
        webView.callAsyncJavaScript(
            "window.startPage?.[event](payload)",
            arguments: ["event": event, "payload": payload],
            in: nil,
            in: .page
        )
    }

    private func scanServers(refreshingPreviews force: Bool) {
        cancelStartPageFetches()
        let gen = startPageGeneration
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let candidates = PortScanner.listeningPorts()
            DispatchQueue.main.async {
                guard let self = self, self.startPageGeneration == gen, self.webView.isStartPage else { return }
                self.probe(candidates, generation: gen, refreshingPreviews: force)
            }
        }
    }

    private func probe(_ candidates: [OpenPort], generation gen: Int, refreshingPreviews force: Bool) {
        guard !candidates.isEmpty else {
            notifyStartPage("finish")
            return
        }

        var remaining = candidates.count
        startPageProbes = candidates.map { candidate in
            PortProber.shared.probe(port: candidate.port) { [weak self] result in
                DispatchQueue.main.async {
                    guard let self = self,
                          self.startPageGeneration == gen,
                          self.webView.isStartPage else { return }
                    if let result = result {
                        self.present(candidate, result, refreshingPreview: force)
                    }
                    remaining -= 1
                    if remaining == 0 {
                        self.notifyStartPage("finish")
                    }
                }
            }
        }
    }

    private func present(_ candidate: OpenPort, _ result: ProbeResult, refreshingPreview force: Bool) {
        let port = candidate.port
        var server: [String: Any] = [
            "port": port,
            "process": candidate.process,
            "scheme": result.scheme,
            "title": result.title ?? "",
            "status": result.status,
        ]
        if let excerpt = result.excerpt {
            server["response"] = [
                "reason": result.status == 200
                    ? "OK"
                    : HTTPURLResponse.localizedString(forStatusCode: result.status).capitalized,
                "type": result.contentType,
                "body": excerpt,
            ]
            notifyStartPage("server", server)
            return
        }
        notifyStartPage("server", server)

        let entry = OpenPort(port: port, process: candidate.process, scheme: result.scheme, title: result.title)
        if let preview = PreviewRenderer.shared.cached(entry) {
            notifyStartPage("cached", payload(for: preview, port: port))
        }
        PreviewRenderer.shared.request(entry, force: force, owner: self) { [weak self] outcome in
            guard let self = self else { return }
            switch outcome {
            case .ready(let preview):
                self.notifyStartPage("preview", self.payload(for: preview, port: port))
            case .unavailable(let reason):
                self.notifyStartPage("unavailable", ["port": port, "reason": reason])
            }
        }
    }

    private func payload(for preview: Preview, port: Int) -> [String: Any] {
        ["port": port, "url": preview.url, "icon": preview.icon, "title": preview.title, "tint": preview.tint]
    }

    func load(url: URL) {
        cancelStartPageFetches()
        window?.title = url.absoluteString
        webView.load(URLRequest(url: url))
    }

    func openPort(_ port: Int) {
        guard let url = URL(string: "http://localhost:\(port)") else { return }
        load(url: url)
    }

    func goBack() {
        webView.goBack()
    }

    func showStartPage() {
        webView.load(URLRequest(url: StartPage.url))
    }

    func toggleJavaScript() {
        isJavaScriptEnabled.toggle()
        if !webView.isStartPage {
            webView.reload()
        }
    }

    func toggleFloating() {
        isFloating.toggle()
        window?.level = isFloating ? .floating : .normal
    }

    private static let mobileUserAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    func toggleMobileUserAgent() {
        isMobileUserAgent.toggle()
        webView.customUserAgent = isMobileUserAgent ? Self.mobileUserAgent : nil
        if !webView.isStartPage {
            webView.reload()
        }
    }

    func toggleOutlines() {
        isOutlinesEnabled.toggle()
        applyOutlines()
    }

    private func applyOutlines() {
        guard !webView.isStartPage else { return }
        if isOutlinesEnabled {
            let js = """
            (function() {
              if (document.getElementById('__porthole_outlines__')) return;
              const style = document.createElement('style');
              style.id = '__porthole_outlines__';
              style.textContent = '*, *::before, *::after { outline: 1px solid rgba(255, 69, 58, 0.55) !important; outline-offset: -1px !important; }';
              (document.head || document.documentElement).appendChild(style);
            })();
            """
            webView.evaluateJavaScript(js)
        } else {
            webView.evaluateJavaScript("document.getElementById('__porthole_outlines__')?.remove();")
        }
    }

    func resizeViewport(width: CGFloat, height: CGFloat) {
        guard let window = window else { return }
        var frame = window.frame
        let topY = frame.maxY
        var targetWidth = width
        var targetHeight = height

        if let visible = window.screen?.visibleFrame {
            targetWidth = min(targetWidth, visible.width)
            targetHeight = min(targetHeight, visible.height)
            frame.size = NSSize(width: targetWidth, height: targetHeight)
            frame.origin.y = max(visible.minY, min(topY - targetHeight, visible.maxY - targetHeight))
            frame.origin.x = max(visible.minX, min(frame.origin.x, visible.maxX - targetWidth))
        } else {
            frame.size = NSSize(width: targetWidth, height: targetHeight)
            frame.origin.y = topY - targetHeight
        }

        window.setFrame(frame, display: true, animate: true)
    }

    var currentPageURL: URL? {
        guard !webView.isStartPage, let url = webView.url, url.absoluteString != "about:blank" else {
            return nil
        }
        return url
    }

    func copyCurrentURL() {
        guard let url = currentPageURL else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(url.absoluteString, forType: .string)
    }

    func openInDefaultBrowser() {
        guard let url = currentPageURL else { return }
        NSWorkspace.shared.open(url)
    }

    func clearSiteData(all: Bool = false) {
        let store = webView.configuration.websiteDataStore
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        let shouldReload = !webView.isStartPage

        if all || currentPageURL?.host == nil {
            store.removeData(ofTypes: types, modifiedSince: .distantPast) { [weak self] in
                if shouldReload {
                    self?.webView.reloadFromOrigin()
                }
            }
            return
        }

        let host = currentPageURL!.host!.lowercased()
        store.fetchDataRecords(ofTypes: types) { [weak self] records in
            let matching = records.filter { $0.displayName.lowercased() == host }
            store.removeData(ofTypes: types, for: matching) {
                if shouldReload {
                    self?.webView.reloadFromOrigin()
                }
            }
        }
    }

    private var webInspector: NSObject? {
        webView.responds(to: Selector(("_inspector")))
            ? webView.value(forKey: "_inspector") as? NSObject
            : nil
    }

    func toggleWebInspector() {
        guard let inspector = webInspector else { return }
        let isVisible = (inspector.value(forKey: "isVisible") as? Bool) ?? false
        let action = Selector((isVisible ? "close" : "show"))
        if inspector.responds(to: action) {
            _ = inspector.perform(action)
        }
    }

    func toggleElementSelection() {
        guard let inspector = webInspector else { return }
        let isVisible = (inspector.value(forKey: "isVisible") as? Bool) ?? false
        if !isVisible, inspector.responds(to: Selector(("show"))) {
            _ = inspector.perform(Selector(("show")))
        }
        let action = Selector(("toggleElementSelection"))
        if inspector.responds(to: action) {
            _ = inspector.perform(action)
        }
    }

    func promptForURL() {
        guard let window = window else { return }
        let alert = NSAlert()
        alert.messageText = "Open URL or Port"
        alert.addButton(withTitle: "Open")
        alert.addButton(withTitle: "Cancel")

        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 340, height: 24))
        input.placeholderString = "http://localhost:5174 or 5174"
        if let current = webView.url?.absoluteString, current != "about:blank", !current.hasPrefix("porthole://") {
            input.stringValue = current
        }
        alert.accessoryView = input
        alert.window.initialFirstResponder = input

        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn,
                  let url = parseURL(input.stringValue) else { return }
            self?.load(url: url)
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        switch message.name {
        case "navigate":
            if let raw = message.body as? String, let url = parseURL(raw) {
                load(url: url)
            }
        case "scan":
            guard webView.isStartPage else { return }
            scanServers(refreshingPreviews: message.body as? Bool ?? false)
        default:
            break
        }
    }

    func windowWillClose(_ notification: Notification) {
        cancelStartPageFetches()
        onClose?(self)
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        preferences: WKWebpagePreferences,
        decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void
    ) {
        let isStart = navigationAction.request.url?.scheme == "porthole"
        preferences.allowsContentJavaScript = isStart || isJavaScriptEnabled
        decisionHandler(.allow, preferences)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        if webView.url?.scheme != "porthole" {
            cancelStartPageFetches()
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if webView.url?.scheme == "porthole" {
            window?.title = "Porthole"
        } else if isOutlinesEnabled {
            applyOutlines()
        }
    }

    func webView(
        _ webView: WKWebView,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        LocalhostTrust.respond(to: challenge, completionHandler: completionHandler)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        fputs("Navigation failed: \(error.localizedDescription)\n", stderr)
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if navigationAction.targetFrame == nil {
            webView.load(navigationAction.request)
        }
        return nil
    }
}
