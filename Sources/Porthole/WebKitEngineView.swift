import AppKit
import WebKit

private final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    private weak var target: WKScriptMessageHandler?

    init(_ target: WKScriptMessageHandler) {
        self.target = target
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

private final class LocalWebView: WKWebView {
    weak var engineDelegate: BrowserEngineDelegate?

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

    private func populate(_ menu: NSMenu, with ports: [OpenPort]) {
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
        engineDelegate?.engineDidRequestSelectPort(sender.tag)
    }

    @objc private func triggerOpenURL() {
        engineDelegate?.engineDidRequestOpenURL()
    }

    @objc private func triggerStartPage() {
        engineDelegate?.engineDidRequestStartPage()
    }

    @objc private func triggerCopyURL() {
        engineDelegate?.engineDidRequestCopyURL()
    }

    @objc private func triggerOpenInBrowser() {
        engineDelegate?.engineDidRequestOpenInBrowser()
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
            engineDelegate?.engineDidRequestStartPage()
        }
        return nil
    }

    override func goBack(_ sender: Any?) {
        _ = goBack()
    }
}

final class WebKitEngineView: NSObject, BrowserEngineView, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    let engine: BrowserEngine = .webkit

    private let webView: LocalWebView
    private let schemeHandler = StartPageSchemeHandler()
    private var titleObservation: NSKeyValueObservation?
    private weak var delegate: BrowserEngineDelegate?
    private var javaScriptEnabled = true

    init(delegate: BrowserEngineDelegate) {
        self.delegate = delegate

        let config = WKWebViewConfiguration()
        config.preferences.setValue(true, forKey: "developerExtrasEnabled")
        config.setURLSchemeHandler(schemeHandler, forURLScheme: "porthole")

        let view = LocalWebView(frame: .zero, configuration: config)
        self.webView = view

        super.init()

        let weakHandler = WeakScriptHandler(self)
        config.userContentController.add(weakHandler, name: "navigate")
        config.userContentController.add(weakHandler, name: "scan")

        view.engineDelegate = delegate
        view.navigationDelegate = self
        view.uiDelegate = self
        view.allowsBackForwardNavigationGestures = true
        view.allowsMagnification = true
        if #available(macOS 13.3, *) {
            view.isInspectable = true
        }

        titleObservation = view.observe(\.title, options: [.new]) { [weak self] webView, _ in
            guard let title = webView.title, !title.isEmpty else { return }
            self?.delegate?.engineDidUpdateTitle(title)
        }
    }

    deinit {
        close()
    }

    var hostView: NSView { webView }
    var url: URL? { webView.url }
    var title: String? { webView.title }
    var canGoBack: Bool { webView.canGoBack }
    var canGoForward: Bool { webView.canGoForward }

    var pageZoom: CGFloat {
        get { webView.pageZoom }
        set { webView.pageZoom = newValue }
    }

    func resetZoom() {
        webView.pageZoom = 1.0
        webView.magnification = 1.0
    }

    func load(_ url: URL) {
        webView.load(URLRequest(url: url))
    }

    func reload() {
        webView.reload()
    }

    func reloadFromOrigin() {
        webView.reloadFromOrigin()
    }

    func goBack() {
        webView.goBack()
    }

    func goForward() {
        webView.goForward()
    }

    func evaluateJavaScript(_ script: String) {
        webView.evaluateJavaScript(script)
    }

    func callStartPage(event: String, payload: [String: Any]) {
        webView.callAsyncJavaScript(
            "window.startPage?.[event](payload)",
            arguments: ["event": event, "payload": payload],
            in: nil,
            in: .page
        )
    }

    func setJavaScriptEnabled(_ enabled: Bool) {
        javaScriptEnabled = enabled
        if !isStartPage {
            webView.reload()
        }
    }

    func setMobileUserAgent(_ userAgent: String?) {
        webView.customUserAgent = userAgent
        if !isStartPage {
            webView.reload()
        }
    }

    func clearSiteData(host: String?, origin: String?, reload: Bool) {
        let store = webView.configuration.websiteDataStore
        let types = WKWebsiteDataStore.allWebsiteDataTypes()

        guard let host = host?.lowercased() else {
            store.removeData(ofTypes: types, modifiedSince: .distantPast) { [weak self] in
                if reload {
                    self?.webView.reloadFromOrigin()
                }
            }
            return
        }

        store.fetchDataRecords(ofTypes: types) { [weak self] records in
            let matching = records.filter { $0.displayName.lowercased() == host }
            store.removeData(ofTypes: types, for: matching) {
                if reload {
                    self?.webView.reloadFromOrigin()
                }
            }
        }
    }

    func find(_ query: String, backwards: Bool, completion: @escaping (Bool) -> Void) {
        let config = WKFindConfiguration()
        config.backwards = backwards
        config.caseSensitive = false
        config.wraps = true
        webView.find(query, configuration: config) { result in
            DispatchQueue.main.async {
                completion(result.matchFound)
            }
        }
    }

    func clearFind() {
        webView.evaluateJavaScript("window.getSelection && window.getSelection().removeAllRanges()")
    }

    private var webInspector: NSObject? {
        webView.responds(to: Selector(("_inspector")))
            ? webView.value(forKey: "_inspector") as? NSObject
            : nil
    }

    func toggleInspector() {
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

    func close() {
        titleObservation?.invalidate()
        titleObservation = nil
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.engineDelegate = nil
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "navigate")
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "scan")
        webView.stopLoading()
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.engineDidReceiveScriptMessage(name: message.name, body: message.body)
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        preferences: WKWebpagePreferences,
        decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void
    ) {
        let isStart = navigationAction.request.url?.scheme == "porthole"
        preferences.allowsContentJavaScript = isStart || javaScriptEnabled
        decisionHandler(.allow, preferences)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        delegate?.engineDidCommitNavigation(url: webView.url)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        delegate?.engineDidFinishNavigation(url: webView.url)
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
