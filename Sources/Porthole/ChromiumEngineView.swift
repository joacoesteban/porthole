import AppKit
import CEFShim

final class ChromiumEngineView: NSObject, BrowserEngineView, CEFBrowserViewDelegate {
    let engine: BrowserEngine = .chromium

    private let cefView: CEFBrowserView
    private weak var delegate: BrowserEngineDelegate?
    private var javaScriptEnabled = true
    private var mobileUserAgent: String?
    private var lastFindQuery = ""
    private var findCompletion: ((Bool) -> Void)?
    private var registeredBrowserID: Int?

    init(initialURL: URL = StartPage.url, initialFrame: NSRect, delegate: BrowserEngineDelegate) {
        self.delegate = delegate
        self.cefView = CEFBrowserView(initialURL: initialURL.absoluteString, initialFrame: initialFrame, delegate: nil)
        super.init()
        self.cefView.delegate = self
        if cefView.browserID > 0 {
            cefBrowserDidCreate(cefView.browserID)
        }
    }

    deinit {
        close()
    }

    var hostView: NSView { cefView }
    var managedWindow: NSWindow? { cefView.nativeWindow }

    var url: URL? {
        cefView.currentURLString.flatMap(URL.init(string:))
    }

    var title: String? {
        cefView.currentTitle
    }

    var canGoBack: Bool {
        cefView.canGoBack
    }

    var canGoForward: Bool {
        cefView.canGoForward
    }

    var pageZoom: CGFloat {
        get { cefView.zoomFactor }
        set { cefView.zoomFactor = newValue }
    }

    func resetZoom() {
        cefView.zoomFactor = 1.0
    }

    func load(_ url: URL) {
        ensureRegistered()
        applyScriptExecutionState(for: url)
        cefView.loadURLString(url.absoluteString)
    }

    func reload() {
        cefView.reload()
    }

    func reloadFromOrigin() {
        cefView.reloadIgnoreCache()
    }

    func goBack() {
        if cefView.canGoBack {
            cefView.goBack()
        } else if !isStartPage {
            delegate?.engineDidRequestStartPage()
        }
    }

    func goForward() {
        cefView.goForward()
    }

    func evaluateJavaScript(_ script: String) {
        cefView.executeJavaScript(script)
    }

    func callStartPage(event: String, payload: [String: Any]) {
        guard let eventJSON = encodeJSONString(event),
              let payloadData = try? JSONSerialization.data(withJSONObject: payload),
              let payloadJSON = String(data: payloadData, encoding: .utf8) else {
            return
        }
        cefView.executeJavaScript("window.startPage?.[\(eventJSON)]?.(\(payloadJSON));")
    }

    func setJavaScriptEnabled(_ enabled: Bool) {
        javaScriptEnabled = enabled
        applyScriptExecutionState(for: url)
        if !isStartPage {
            cefView.reload()
        }
    }

    func setMobileUserAgent(_ userAgent: String?) {
        mobileUserAgent = userAgent
        let ua = userAgent ?? ""
        if let json = encodeJSONObject(["userAgent": ua]) {
            cefView.executeDevToolsMethod("Emulation.setUserAgentOverride", jsonParams: json)
        }
        if !isStartPage {
            cefView.reload()
        }
    }

    func clearSiteData(host: String?, origin: String?, reload: Bool) {
        if let origin = origin, let json = encodeJSONObject(["origin": origin, "storageTypes": "all"]) {
            cefView.executeDevToolsMethod("Storage.clearDataForOrigin", jsonParams: json)
            cefView.clearCookies(forURL: origin) { [weak self] in
                if reload {
                    self?.cefView.reloadIgnoreCache()
                }
            }
            return
        }

        cefView.executeDevToolsMethod("Network.clearBrowserCache", jsonParams: nil)
        cefView.executeDevToolsMethod("Network.clearBrowserCookies", jsonParams: nil)
        if let current = url, let scheme = current.scheme, let currentHost = current.host {
            let currentOrigin = current.port.map { "\(scheme)://\(currentHost):\($0)" } ?? "\(scheme)://\(currentHost)"
            if let json = encodeJSONObject(["origin": currentOrigin, "storageTypes": "all"]) {
                cefView.executeDevToolsMethod("Storage.clearDataForOrigin", jsonParams: json)
            }
        }
        cefView.clearCookies(forURL: nil) { [weak self] in
            if reload {
                self?.cefView.reloadIgnoreCache()
            }
        }
    }

    func find(_ query: String, backwards: Bool, completion: @escaping (Bool) -> Void) {
        let isContinuation = (query == lastFindQuery)
        lastFindQuery = query
        findCompletion = completion
        cefView.findText(query, forward: !backwards, findNext: isContinuation)
    }

    func clearFind() {
        lastFindQuery = ""
        findCompletion = nil
        cefView.stopFinding(true)
    }

    func toggleInspector() {
        cefView.toggleDevTools()
    }

    func toggleElementSelection() {
        cefView.inspectElement()
    }

    func setFloating(_ floating: Bool) {
        cefView.setAlwaysOnTop(floating)
    }

    func setWindowTitle(_ title: String) {
        cefView.setWindowTitle(title)
    }

    func close() {
        if let id = registeredBrowserID {
            ChromiumRuntime.shared.unregister(browserID: id)
            registeredBrowserID = nil
        }
        cefView.delegate = nil
        cefView.closeBrowser()
    }

    func handleActionMessage(name: String, body: Any) {
        delegate?.engineDidReceiveScriptMessage(name: name, body: body)
    }

    private func ensureRegistered() {
        let id = cefView.browserID
        if id > 0, registeredBrowserID != id {
            if let old = registeredBrowserID {
                ChromiumRuntime.shared.unregister(browserID: old)
            }
            registeredBrowserID = id
            ChromiumRuntime.shared.register(view: self, browserID: id)
        }
    }

    private func applyScriptExecutionState(for targetURL: URL?) {
        let isStart = targetURL?.scheme == "porthole"
        let disabled = !isStart && !javaScriptEnabled
        if let json = encodeJSONObject(["value": disabled]) {
            cefView.executeDevToolsMethod("Emulation.setScriptExecutionDisabled", jsonParams: json)
        }
    }

    private func encodeJSONObject(_ object: [String: Any]) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: object) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func encodeJSONString(_ string: String) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: [string]),
              let raw = String(data: data, encoding: .utf8),
              raw.count >= 2 else { return nil }
        return String(raw.dropFirst().dropLast())
    }

    func cefBrowserDidCreate(_ browserID: Int) {
        if browserID > 0 {
            if let old = registeredBrowserID, old != browserID {
                ChromiumRuntime.shared.unregister(browserID: old)
            }
            registeredBrowserID = browserID
            ChromiumRuntime.shared.register(view: self, browserID: browserID)
        }
    }

    func cefBrowserDidCreateWindow(_ window: NSWindow) {
        delegate?.engineDidCreateManagedWindow(window)
    }

    func cefBrowserDidCloseWindow() {
        delegate?.engineDidCloseManagedWindow()
    }

    func cefBrowserDidUpdateTitle(_ title: String) {
        ensureRegistered()
        delegate?.engineDidUpdateTitle(title)
    }

    func cefBrowserDidUpdateURL(_ urlString: String) {
        ensureRegistered()
    }

    func cefBrowserDidStartLoad(_ urlString: String) {
        ensureRegistered()
        let parsed = URL(string: urlString)
        applyScriptExecutionState(for: parsed)
        delegate?.engineDidCommitNavigation(url: parsed)
    }

    func cefBrowserDidFinishLoad(_ urlString: String) {
        ensureRegistered()
        let parsed = URL(string: urlString)
        delegate?.engineDidFinishNavigation(url: parsed)
    }

    func cefBrowserDidUpdateFindMatch(_ matchFound: Bool) {
        findCompletion?(matchFound)
    }

    func cefBrowserDidRequestSelectPort(_ port: Int) {
        delegate?.engineDidRequestSelectPort(port)
    }

    func cefBrowserDidRequestOpenURL() {
        delegate?.engineDidRequestOpenURL()
    }

    func cefBrowserDidRequestStartPage() {
        delegate?.engineDidRequestStartPage()
    }

    func cefBrowserDidRequestCopyURL() {
        delegate?.engineDidRequestCopyURL()
    }

    func cefBrowserDidRequestOpenInBrowser() {
        delegate?.engineDidRequestOpenInBrowser()
    }
}
