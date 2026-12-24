import AppKit

enum BrowserEngine: String {
    case webkit
    case chromium

    private static let defaultEngineKey = "PortholeDefaultBrowserEngine"

    static var defaultEngine: BrowserEngine {
        get {
            guard let raw = UserDefaults.standard.string(forKey: defaultEngineKey),
                  let engine = BrowserEngine(rawValue: raw) else {
                return .webkit
            }
            return engine
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: defaultEngineKey)
        }
    }

    var displayName: String {
        switch self {
        case .webkit: return "WebKit"
        case .chromium: return "Chromium"
        }
    }
}

protocol BrowserEngineDelegate: AnyObject {
    func engineDidCreateManagedWindow(_ window: NSWindow)
    func engineDidCloseManagedWindow()
    func engineDidUpdateTitle(_ title: String)
    func engineDidCommitNavigation(url: URL?)
    func engineDidFinishNavigation(url: URL?)
    func engineDidReceiveScriptMessage(name: String, body: Any)
    func engineDidRequestSelectPort(_ port: Int)
    func engineDidRequestOpenURL()
    func engineDidRequestStartPage()
    func engineDidRequestCopyURL()
    func engineDidRequestOpenInBrowser()
    func engineCurrentPageURL() -> URL?
}

protocol BrowserEngineView: AnyObject {
    var engine: BrowserEngine { get }
    var hostView: NSView { get }
    var managedWindow: NSWindow? { get }
    var url: URL? { get }
    var title: String? { get }
    var isStartPage: Bool { get }
    var canGoBack: Bool { get }
    var canGoForward: Bool { get }
    var pageZoom: CGFloat { get set }

    func resetZoom()
    func load(_ url: URL)
    func reload()
    func reloadFromOrigin()
    func goBack()
    func goForward()
    func evaluateJavaScript(_ script: String)
    func callStartPage(event: String, payload: [String: Any])
    func setJavaScriptEnabled(_ enabled: Bool)
    func setMobileUserAgent(_ userAgent: String?)
    func clearSiteData(host: String?, origin: String?, reload: Bool)
    func find(_ query: String, backwards: Bool, completion: @escaping (Bool) -> Void)
    func clearFind()
    func toggleInspector()
    func toggleElementSelection()
    func setFloating(_ floating: Bool)
    func setWindowTitle(_ title: String)
    func close()
}

extension BrowserEngineView {
    var managedWindow: NSWindow? { nil }
    var isStartPage: Bool {
        url?.scheme == "porthole"
    }
    func setFloating(_ floating: Bool) {}
    func setWindowTitle(_ title: String) {}
}
