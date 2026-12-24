import AppKit
import WebKit

struct Preview {
    let id = UUID().uuidString
    let jpeg: Data
    let icon: String
    let title: String
    let tint: String
    let source: String
    let capturedAt = Date()

    var url: String { "porthole://start/preview/\(id)" }
}

struct Swatch {
    private typealias Pixel = (red: Double, green: Double, blue: Double)

    private static let hueBins = 18
    // Channel spread, 0 to 255. Greys and near-greys below it carry no usable hue.
    private static let minimumChroma = 20.0

    private let pixels: [Pixel]

    init?(_ image: CGImage) {
        let (width, height) = (64, 40)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(
                      data: buffer.baseAddress,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: width * 4,
                      space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        pixels = stride(from: 0, to: bytes.count, by: 4).map {
            (Double(bytes[$0]), Double(bytes[$0 + 1]), Double(bytes[$0 + 2]))
        }
    }

    var isBlank: Bool {
        [pixels.map(\.red), pixels.map(\.green), pixels.map(\.blue)].allSatisfy {
            ($0.max() ?? 0) - ($0.min() ?? 0) < 4
        }
    }

    var tint: String {
        let vivid = pixels.filter { Self.chroma($0) >= Self.minimumChroma }
        let bins = Dictionary(grouping: vivid, by: Self.hueBin)
        guard let dominant = bins.values.max(by: { Self.weight($0) < Self.weight($1) }) else { return "" }
        let total = Self.weight(dominant)
        let channel = { (value: (Pixel) -> Double) in
            Int(dominant.reduce(0) { $0 + value($1) * Self.chroma($1) } / total)
        }
        return "rgb(\(channel(\.red)) \(channel(\.green)) \(channel(\.blue)))"
    }

    private static func chroma(_ pixel: Pixel) -> Double {
        max(pixel.red, pixel.green, pixel.blue) - min(pixel.red, pixel.green, pixel.blue)
    }

    private static func weight(_ pixels: [Pixel]) -> Double {
        pixels.reduce(0) { $0 + chroma($1) }
    }

    private static func hueBin(_ pixel: Pixel) -> Int {
        let angle = atan2(3.0.squareRoot() * (pixel.green - pixel.blue), 2 * pixel.red - pixel.green - pixel.blue)
        return Int((angle + .pi) / (2 * .pi) * Double(hueBins)) % hueBins
    }
}

enum PreviewOutcome {
    case ready(Preview)
    case unavailable(String)
}

final class PreviewRenderer: NSObject, WKNavigationDelegate {
    static let shared = PreviewRenderer()

    private struct Key: Hashable {
        let port: Int
        let dark: Bool
    }

    private final class Job {
        let key: Key
        let url: URL
        let source: String
        let force: Bool
        let owner: ObjectIdentifier
        let requestedAt = Date()
        let completion: (PreviewOutcome) -> Void
        var committed = false
        var settling = false

        init(key: Key, url: URL, source: String, force: Bool, owner: ObjectIdentifier, completion: @escaping (PreviewOutcome) -> Void) {
            self.key = key
            self.url = url
            self.source = source
            self.force = force
            self.owner = owner
            self.completion = completion
        }
    }

    private static let viewport = NSSize(width: 1280, height: 800)
    private static let snapshotWidth = 400
    private static let freshness: TimeInterval = 20
    private static let loadTimeout: TimeInterval = 8
    // A hanging asset delays `load` indefinitely, so a committed page is captured without it.
    private static let loadPatience: TimeInterval = 4
    // Client-rendered pages often paint after `load`; a blank frame is retried at each delay.
    private static let settleDelays: [TimeInterval] = [0.5, 1.2, 2.5]

    private var cache: [Key: Preview] = [:]
    private var queue: [Job] = []
    private var current: Job?
    private var stage: NSWindow?
    private var webView: WKWebView?

    private static var isDark: Bool {
        NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    private static func source(of entry: OpenPort) -> String {
        "\(entry.scheme) \(entry.process) \(entry.title ?? "")"
    }

    func cached(_ entry: OpenPort) -> Preview? {
        cache[Key(port: entry.port, dark: Self.isDark)].flatMap {
            $0.source == Self.source(of: entry) ? $0 : nil
        }
    }

    func jpeg(id: String) -> Data? {
        cache.values.first { $0.id == id }?.jpeg
    }

    func request(_ entry: OpenPort, force: Bool, owner: AnyObject, completion: @escaping (PreviewOutcome) -> Void) {
        guard let url = entry.url else {
            completion(.unavailable("Invalid address"))
            return
        }
        queue.append(Job(
            key: Key(port: entry.port, dark: Self.isDark),
            url: url,
            source: Self.source(of: entry),
            force: force,
            owner: ObjectIdentifier(owner),
            completion: completion
        ))
        advance()
    }

    func cancel(owner: ObjectIdentifier) {
        queue.removeAll { $0.owner == owner }
        guard current?.owner == owner else { return }
        current = nil
        discardWebView()
        advance()
    }

    private func advance() {
        guard current == nil else { return }
        guard !queue.isEmpty else {
            discardWebView()
            return
        }
        let job = queue.removeFirst()
        if let preview = cache[job.key], preview.source == job.source, isFresh(preview, for: job) {
            job.completion(.ready(preview))
            advance()
            return
        }

        current = job
        makeWebView().load(URLRequest(url: job.url, timeoutInterval: Self.loadTimeout))
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.loadPatience) { [weak self] in
            guard let self = self, self.current === job, job.committed, !job.settling else { return }
            self.settle(job)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.loadTimeout) { [weak self] in
            guard let self = self, self.current === job, !job.settling else { return }
            self.finish(job, with: .unavailable("Timed out"))
        }
    }

    private func isFresh(_ preview: Preview, for job: Job) -> Bool {
        if job.force { return preview.capturedAt > job.requestedAt }
        return Date().timeIntervalSince(preview.capturedAt) < Self.freshness
    }

    private func makeWebView() -> WKWebView {
        discardWebView()

        let config = WKWebViewConfiguration()
        config.mediaTypesRequiringUserActionForPlayback = .all
        config.preferences.javaScriptCanOpenWindowsAutomatically = false

        let frame = NSRect(origin: NSPoint(x: -20_000, y: -20_000), size: Self.viewport)
        let view = WKWebView(frame: NSRect(origin: .zero, size: Self.viewport), configuration: config)
        view.navigationDelegate = self
        disableOcclusionDetection(of: view)

        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isExcludedFromWindowsMenu = true
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.transient, .ignoresCycle]
        window.contentView = view
        window.orderBack(nil)

        stage = window
        webView = view
        return view
    }

    // WebKit reports an offscreen window as hidden, which suspends requestAnimationFrame
    // and leaves animated pages unpainted. Only a private setter turns that off.
    private func disableOcclusionDetection(of view: WKWebView) {
        typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
        let selector = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
        guard view.responds(to: selector) else { return }
        unsafeBitCast(view.method(for: selector), to: Setter.self)(view, selector, false)
    }

    private func discardWebView() {
        webView?.navigationDelegate = nil
        webView?.stopLoading()
        stage?.contentView = nil
        stage?.close()
        webView = nil
        stage = nil
    }

    private func finish(_ job: Job, with outcome: PreviewOutcome) {
        guard current === job else { return }
        if case .ready(let preview) = outcome {
            cache[job.key] = preview
        } else {
            cache[job.key] = nil
        }
        current = nil
        job.completion(outcome)
        advance()
    }

    private func settle(_ job: Job, attempt: Int = 0) {
        job.settling = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.settleDelays[attempt]) { [weak self] in
            guard let self = self, self.current === job else { return }
            self.capture(job, attempt: attempt)
        }
    }

    private func capture(_ job: Job, attempt: Int) {
        let config = WKSnapshotConfiguration()
        config.snapshotWidth = NSNumber(value: Self.snapshotWidth)
        webView?.takeSnapshot(with: config) { [weak self] image, _ in
            guard let self = self, self.current === job else { return }
            guard let frame = image?.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  let swatch = Swatch(frame),
                  !swatch.isBlank,
                  let jpeg = NSBitmapImageRep(cgImage: frame)
                      .representation(using: .jpeg, properties: [.compressionFactor: 0.82]) else {
                guard attempt + 1 < Self.settleDelays.count else {
                    self.finish(job, with: .unavailable("Blank page"))
                    return
                }
                self.settle(job, attempt: attempt + 1)
                return
            }
            self.describePage { icon, title in
                self.finish(job, with: .ready(Preview(
                    jpeg: jpeg,
                    icon: icon,
                    title: title,
                    tint: swatch.tint,
                    source: job.source
                )))
            }
        }
    }

    private func describePage(completion: @escaping (_ icon: String, _ title: String) -> Void) {
        let script = "[document.querySelector('link[rel~=\"icon\"]')?.href ?? '', document.title]"
        webView?.evaluateJavaScript(script) { result, _ in
            let values = result as? [String] ?? []
            completion(values.first ?? "", values.dropFirst().first ?? "")
        }
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard webView === self.webView, let job = current else { return }
        job.committed = true
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === self.webView, let job = current, !job.settling else { return }
        settle(job)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        fail(webView, error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        fail(webView, error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === self.webView, let job = current else { return }
        finish(job, with: .unavailable("Page crashed"))
    }

    private func fail(_ webView: WKWebView, _ error: Error) {
        // A page that redirects itself while loading cancels its first navigation.
        guard webView === self.webView, let job = current, (error as NSError).code != NSURLErrorCancelled else { return }
        finish(job, with: .unavailable("Didn’t load"))
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        decisionHandler(navigationResponse.canShowMIMEType ? .allow : .cancel)
    }

    func webView(
        _ webView: WKWebView,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        LocalhostTrust.respond(to: challenge, completionHandler: completionHandler)
    }
}
