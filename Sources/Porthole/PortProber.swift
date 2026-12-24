import Foundation

struct ProbeResult {
    let scheme: String
    let title: String?
    let status: Int
    let contentType: String
    let excerpt: String?
}

final class ProbeHandle {
    private let lock = NSLock()
    private var cancelled = false
    private var task: URLSessionDataTask?

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func setTask(_ newTask: URLSessionDataTask?) {
        lock.lock()
        let wasCancelled = cancelled
        task = newTask
        lock.unlock()
        if wasCancelled {
            newTask?.cancel()
        }
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let current = task
        task = nil
        lock.unlock()
        current?.cancel()
    }
}

final class PortProber: NSObject, URLSessionDelegate {
    static let shared = PortProber()

    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 0.5
        config.timeoutIntervalForResource = 0.8
        config.httpMaximumConnectionsPerHost = 2
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()

    private static let titleRegex = try? NSRegularExpression(
        pattern: "<title[^>]*>(.*?)</title>",
        options: [.caseInsensitive, .dotMatchesLineSeparators]
    )

    // Bytes. Framework default errors ("Cannot GET /") fall below it, designed error pages above.
    private static let bareErrorSize = 1_024

    func probe(port: Int, completion: @escaping (ProbeResult?) -> Void) -> ProbeHandle {
        let handle = ProbeHandle()
        tryScheme("http", port: port, handle: handle) { [weak self] result in
            if let result = result {
                completion(result)
                return
            }
            guard let self = self, !handle.isCancelled else {
                completion(nil)
                return
            }
            self.tryScheme("https", port: port, handle: handle, completion: completion)
        }
        return handle
    }

    private func tryScheme(
        _ scheme: String,
        port: Int,
        handle: ProbeHandle,
        completion: @escaping (ProbeResult?) -> Void
    ) {
        guard let url = URL(string: "\(scheme)://localhost:\(port)/") else {
            completion(nil)
            return
        }
        var request = URLRequest(url: url)
        request.setValue("text/html", forHTTPHeaderField: "Accept")

        let task = session.dataTask(with: request) { data, response, _ in
            guard let http = response as? HTTPURLResponse else {
                completion(nil)
                return
            }
            let html: String? = data.flatMap { raw in
                let prefix = raw.prefix(32_768)
                return String(data: prefix, encoding: .utf8) ?? String(data: prefix, encoding: .isoLatin1)
            }
            if scheme == "http", http.statusCode == 400,
               let body = html?.lowercased(), body.contains("https") {
                completion(nil)
                return
            }
            let contentType = http.mimeType ?? "unknown"
            let isPage = ["text/html", "application/xhtml+xml"].contains(contentType)
            let isBareError = http.statusCode >= 400 && (data?.count ?? 0) < Self.bareErrorSize
            completion(ProbeResult(
                scheme: scheme,
                title: html.flatMap { Self.extractTitle(from: $0) },
                status: http.statusCode,
                contentType: contentType,
                excerpt: isPage && !isBareError ? nil : Self.excerpt(of: html ?? "", isPage: isPage)
            ))
        }
        handle.setTask(task)
        task.resume()
    }

    private static func excerpt(of body: String, isPage: Bool) -> String {
        let text = isPage
            ? body
                .replacingOccurrences(of: "(?is)<(head|style|script)\\b.*?</\\1>|<[^>]+>", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            : body
        return String(text.prefix(4_096))
    }

    private static func extractTitle(from source: String) -> String? {
        guard let regex = titleRegex else { return nil }
        let html = source.replacingOccurrences(
            of: "(?is)<!--.*?-->|<script\\b.*?</script>",
            with: "",
            options: .regularExpression
        )
        let range = NSRange(html.startIndex..., in: html)
        guard let match = regex.firstMatch(in: html, range: range),
              let titleRange = Range(match.range(at: 1), in: html) else {
            return nil
        }
        let raw = String(html[titleRange])
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
        let collapsed = raw
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return collapsed.isEmpty ? nil : collapsed
    }

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        LocalhostTrust.respond(to: challenge, completionHandler: completionHandler)
    }
}
