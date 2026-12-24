import AppKit

final class BrowserWindowController: NSWindowController, NSWindowDelegate, BrowserEngineDelegate {
    private(set) var engineView: BrowserEngineView!
    private var startPageGeneration = 0
    private var startPageProbes: [ProbeHandle] = []
    private(set) var isJavaScriptEnabled = true
    private(set) var isFloating = false
    private(set) var isMobileUserAgent = false
    private(set) var isOutlinesEnabled = false
    var onClose: ((BrowserWindowController) -> Void)?

    var engine: BrowserEngine {
        engineView.engine
    }

    init(initialURL: URL?, engine: BrowserEngine = .webkit, makeEngine: (BrowserEngine, BrowserEngineDelegate) -> BrowserEngineView = { _, delegate in WebKitEngineView(delegate: delegate) }) {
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

        super.init(window: window)

        window.delegate = self

        let view = makeEngine(engine, self)
        self.engineView = view
        window.contentView = view.hostView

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
        engineView?.close()
    }

    func replaceEngine(with newView: BrowserEngineView) {
        let targetURL = currentPageURL
        let zoom = engineView.pageZoom
        cancelStartPageFetches()
        engineView.close()

        engineView = newView
        window?.contentView = newView.hostView

        if !isJavaScriptEnabled {
            newView.setJavaScriptEnabled(false)
        }
        if isMobileUserAgent {
            newView.setMobileUserAgent(Self.mobileUserAgent)
        }
        if abs(zoom - 1.0) > 0.001 {
            newView.pageZoom = zoom
        }

        if let url = targetURL {
            load(url: url)
        } else {
            showStartPage()
        }
    }

    private func cancelStartPageFetches() {
        startPageGeneration += 1
        startPageProbes.forEach { $0.cancel() }
        startPageProbes.removeAll()
        PreviewRenderer.shared.cancel(owner: ObjectIdentifier(self))
    }

    private func notifyStartPage(_ event: String, _ payload: [String: Any] = [:]) {
        engineView.callStartPage(event: event, payload: payload)
    }

    private func scanServers(refreshingPreviews force: Bool) {
        cancelStartPageFetches()
        let gen = startPageGeneration
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let candidates = PortScanner.listeningPorts()
            DispatchQueue.main.async {
                guard let self = self, self.startPageGeneration == gen, self.engineView.isStartPage else { return }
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
                          self.engineView.isStartPage else { return }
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
        engineView.load(url)
    }

    func openPort(_ port: Int) {
        guard let url = URL(string: "http://localhost:\(port)") else { return }
        load(url: url)
    }

    func goBack() {
        engineView.goBack()
    }

    func goForward() {
        engineView.goForward()
    }

    func reload() {
        engineView.reload()
    }

    func reloadFromOrigin() {
        engineView.reloadFromOrigin()
    }

    func showStartPage() {
        engineView.load(StartPage.url)
    }

    func toggleJavaScript() {
        isJavaScriptEnabled.toggle()
        engineView.setJavaScriptEnabled(isJavaScriptEnabled)
    }

    func toggleFloating() {
        isFloating.toggle()
        window?.level = isFloating ? .floating : .normal
    }

    static let mobileUserAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    func toggleMobileUserAgent() {
        isMobileUserAgent.toggle()
        engineView.setMobileUserAgent(isMobileUserAgent ? Self.mobileUserAgent : nil)
    }

    func toggleOutlines() {
        isOutlinesEnabled.toggle()
        applyOutlines()
    }

    private func applyOutlines() {
        guard !engineView.isStartPage else { return }
        engineView.evaluateJavaScript(isOutlinesEnabled ? LayoutOverlay.enableScript : LayoutOverlay.disableScript)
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
        guard !engineView.isStartPage, let url = engineView.url, url.absoluteString != "about:blank" else {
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
        let shouldReload = !engineView.isStartPage
        if all {
            engineView.clearSiteData(host: nil, origin: nil, reload: shouldReload)
            return
        }
        let pageURL = currentPageURL
        let origin: String? = pageURL.flatMap { url in
            guard let scheme = url.scheme, let host = url.host else { return nil }
            if let port = url.port {
                return "\(scheme)://\(host):\(port)"
            }
            return "\(scheme)://\(host)"
        }
        engineView.clearSiteData(host: pageURL?.host, origin: origin, reload: shouldReload)
    }

    func toggleWebInspector() {
        engineView.toggleInspector()
    }

    func toggleElementSelection() {
        engineView.toggleElementSelection()
    }

    func promptForURL() {
        guard let window = window else { return }
        let alert = NSAlert()
        alert.messageText = "Open URL or Port"
        alert.addButton(withTitle: "Open")
        alert.addButton(withTitle: "Cancel")

        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 340, height: 24))
        input.placeholderString = "http://localhost:5174 or 5174"
        if let current = engineView.url?.absoluteString, current != "about:blank", !current.hasPrefix("porthole://") {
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

    func windowWillClose(_ notification: Notification) {
        cancelStartPageFetches()
        engineView.close()
        onClose?(self)
    }

    func engineDidUpdateTitle(_ title: String) {
        guard !title.isEmpty else { return }
        window?.title = title
    }

    func engineDidCommitNavigation(url: URL?) {
        if url?.scheme != "porthole" {
            cancelStartPageFetches()
        }
    }

    func engineDidFinishNavigation(url: URL?) {
        if url?.scheme == "porthole" {
            window?.title = "Porthole"
        } else if isOutlinesEnabled {
            applyOutlines()
        }
    }

    func engineDidReceiveScriptMessage(name: String, body: Any) {
        switch name {
        case "navigate":
            if let raw = body as? String, let url = parseURL(raw) {
                load(url: url)
            }
        case "scan":
            guard engineView.isStartPage else { return }
            scanServers(refreshingPreviews: body as? Bool ?? false)
        default:
            break
        }
    }

    func engineDidRequestSelectPort(_ port: Int) {
        openPort(port)
    }

    func engineDidRequestOpenURL() {
        promptForURL()
    }

    func engineDidRequestStartPage() {
        showStartPage()
    }

    func engineDidRequestCopyURL() {
        copyCurrentURL()
    }

    func engineDidRequestOpenInBrowser() {
        openInDefaultBrowser()
    }

    func engineCurrentPageURL() -> URL? {
        currentPageURL
    }
}
