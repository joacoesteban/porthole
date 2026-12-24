import AppKit
import CEFShim
import CryptoKit
import Foundation

final class ChromiumRuntime: NSObject {
    static let shared = ChromiumRuntime()

    static let cefVersion = "156.0.35+gee5e2fa+chromium-156.0.8078.149"
    private static let downloadURL = URL(
        string: "https://cef-builds.spotifycdn.com/cef_binary_156.0.35%2Bgee5e2fa%2Bchromium-156.0.8078.149_macosarm64_minimal.tar.xz"
    )!
    private static let expectedSHA1 = "14032aaff696366d738ad54868cb7e52f4c610cb"
    private static let pendingUninstallKey = "PortholePendingChromiumUninstall"

    private static let helperVariants: [(name: String, bundleSuffix: String)] = [
        ("Porthole Helper", "helper"),
        ("Porthole Helper (Alerts)", "helper.alerts"),
        ("Porthole Helper (GPU)", "helper.gpu"),
        ("Porthole Helper (Plugin)", "helper.plugin"),
        ("Porthole Helper (Renderer)", "helper.renderer"),
    ]

    enum InstallPhase {
        case downloading(received: Int64, expected: Int64)
        case verifying
        case extracting
        case preparingHelpers
    }

    enum UninstallOutcome {
        case removed
        case scheduledForQuit
    }

    enum RuntimeError: LocalizedError {
        case unsupportedArchitecture
        case helperBinaryMissing
        case checksumMismatch(expected: String, actual: String)
        case extractionFailed(String)
        case codesignFailed(String)
        case cancelled
        case initializationFailed(String)

        var errorDescription: String? {
            switch self {
            case .unsupportedArchitecture:
                return "Chromium runtime download is currently configured for Apple Silicon (arm64) Macs."
            case .helperBinaryMissing:
                return "PortholeHelper binary was not found in the application bundle."
            case .checksumMismatch(let expected, let actual):
                return "Downloaded Chromium archive failed SHA-1 verification (expected \(expected), got \(actual))."
            case .extractionFailed(let detail):
                return "Failed to extract Chromium runtime: \(detail)"
            case .codesignFailed(let detail):
                return "Failed to sign Chromium helper apps: \(detail)"
            case .cancelled:
                return "Download cancelled."
            case .initializationFailed(let detail):
                return "Failed to initialize Chromium: \(detail)"
            }
        }
    }

    private final class WeakChromiumView {
        weak var value: ChromiumEngineView?
        init(_ value: ChromiumEngineView) { self.value = value }
    }

    private final class DownloadAttempt: NSObject, URLSessionDownloadDelegate {
        private let lock = NSLock()
        private let runtime: ChromiumRuntime
        private let progress: (InstallPhase) -> Void
        private let completion: (Result<Void, Error>) -> Void
        private let onFinished: (DownloadAttempt) -> Void
        private var session: URLSession?
        private var task: URLSessionDownloadTask?
        private var finished = false
        private var cancelled = false

        init(
            runtime: ChromiumRuntime,
            progress: @escaping (InstallPhase) -> Void,
            completion: @escaping (Result<Void, Error>) -> Void,
            onFinished: @escaping (DownloadAttempt) -> Void
        ) {
            self.runtime = runtime
            self.progress = progress
            self.completion = completion
            self.onFinished = onFinished
            super.init()
        }

        func start() {
            let session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
            let task = session.downloadTask(with: ChromiumRuntime.downloadURL)
            lock.lock()
            if cancelled {
                lock.unlock()
                session.invalidateAndCancel()
                return
            }
            self.session = session
            self.task = task
            lock.unlock()
            task.resume()
        }

        func cancel() {
            lock.lock()
            let alreadyFinished = finished
            cancelled = true
            finished = true
            let currentTask = task
            let currentSession = session
            task = nil
            session = nil
            lock.unlock()

            currentTask?.cancel()
            currentSession?.invalidateAndCancel()
            if !alreadyFinished {
                DispatchQueue.main.async {
                    self.onFinished(self)
                    self.completion(.failure(RuntimeError.cancelled))
                }
            }
        }

        private var isActive: Bool {
            lock.lock()
            defer { lock.unlock() }
            return !cancelled && !finished
        }

        private func emitProgress(_ phase: InstallPhase) {
            guard isActive else { return }
            DispatchQueue.main.async {
                guard self.isActive else { return }
                self.progress(phase)
            }
        }

        private func complete(_ result: Result<Void, Error>) {
            lock.lock()
            if finished {
                lock.unlock()
                return
            }
            finished = true
            let currentSession = session
            task = nil
            session = nil
            lock.unlock()

            currentSession?.finishTasksAndInvalidate()
            DispatchQueue.main.async {
                self.onFinished(self)
                self.completion(result)
            }
        }

        func urlSession(
            _ session: URLSession,
            downloadTask: URLSessionDownloadTask,
            didWriteData bytesWritten: Int64,
            totalBytesWritten: Int64,
            totalBytesExpectedToWrite: Int64
        ) {
            emitProgress(.downloading(received: totalBytesWritten, expected: totalBytesExpectedToWrite))
        }

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
            guard isActive else { return }

            let tempArchive = FileManager.default.temporaryDirectory
                .appendingPathComponent("porthole-cef-\(UUID().uuidString).tar.xz")
            do {
                try FileManager.default.moveItem(at: location, to: tempArchive)
            } catch {
                complete(.failure(error))
                return
            }

            DispatchQueue.global(qos: .userInitiated).async {
                let fm = FileManager.default
                defer { try? fm.removeItem(at: tempArchive) }

                do {
                    guard self.isActive else { return }
                    self.emitProgress(.verifying)
                    let actualSHA1 = try self.runtime.sha1Hex(of: tempArchive)
                    guard actualSHA1 == ChromiumRuntime.expectedSHA1 else {
                        throw RuntimeError.checksumMismatch(expected: ChromiumRuntime.expectedSHA1, actual: actualSHA1)
                    }

                    guard self.isActive else { return }
                    self.emitProgress(.extracting)
                    let stagingDir = self.runtime.chromiumRootDirectory
                        .appendingPathComponent(".staging-\(UUID().uuidString)", isDirectory: true)
                    try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
                    defer { try? fm.removeItem(at: stagingDir) }

                    let extractResult = self.runtime.runProcess(
                        "/usr/bin/tar",
                        arguments: [
                            "-xf", tempArchive.path,
                            "-C", stagingDir.path,
                            "--strip-components=2",
                            "*/Release/Chromium Embedded Framework.framework",
                        ]
                    )
                    guard extractResult.status == 0 else {
                        throw RuntimeError.extractionFailed(extractResult.stderr)
                    }

                    let extractedFramework = stagingDir
                        .appendingPathComponent("Chromium Embedded Framework.framework", isDirectory: true)
                    guard fm.fileExists(atPath: extractedFramework.appendingPathComponent("Chromium Embedded Framework").path) else {
                        throw RuntimeError.extractionFailed("Chromium Embedded Framework binary missing after extraction.")
                    }

                    guard self.isActive else { return }
                    self.emitProgress(.preparingHelpers)
                    try self.runtime.installHelperBundles(into: stagingDir)

                    guard self.isActive else { return }
                    if fm.fileExists(atPath: self.runtime.runtimeDirectory.path) {
                        try fm.removeItem(at: self.runtime.runtimeDirectory)
                    }
                    try fm.moveItem(at: stagingDir, to: self.runtime.runtimeDirectory)
                    self.complete(.success(()))
                } catch {
                    self.complete(.failure(error))
                }
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            guard let error = error else { return }
            let nsError = error as NSError
            let finalError: Error = (nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled)
                ? RuntimeError.cancelled
                : error
            complete(.failure(finalError))
        }
    }

    private var fm: FileManager { .default }
    private var activeDownload: DownloadAttempt?
    private var browserDelegates: [Int: WeakChromiumView] = [:]

    var baseDirectory: URL {
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("Porthole", isDirectory: true)
    }

    var chromiumRootDirectory: URL {
        baseDirectory.appendingPathComponent("Chromium", isDirectory: true)
    }

    var runtimeDirectory: URL {
        chromiumRootDirectory.appendingPathComponent(Self.cefVersion, isDirectory: true)
    }

    var frameworkDirectory: URL {
        runtimeDirectory.appendingPathComponent("Chromium Embedded Framework.framework", isDirectory: true)
    }

    var frameworkBinary: URL {
        frameworkDirectory.appendingPathComponent("Chromium Embedded Framework")
    }

    var helperExecutablePath: URL {
        runtimeDirectory
            .appendingPathComponent("Porthole Helper.app", isDirectory: true)
            .appendingPathComponent("Contents/MacOS/Porthole Helper")
    }

    var cacheDirectory: URL {
        baseDirectory.appendingPathComponent("ChromiumProfile", isDirectory: true)
    }

    private var helperStampURL: URL {
        runtimeDirectory.appendingPathComponent(".helper-sha256")
    }

    var isPendingUninstall: Bool {
        get { UserDefaults.standard.bool(forKey: Self.pendingUninstallKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.pendingUninstallKey) }
    }

    var isInstalled: Bool {
        fm.fileExists(atPath: frameworkBinary.path)
            && fm.fileExists(atPath: helperExecutablePath.path)
    }

    var isInitialized: Bool {
        CEFManager.shared.isInitialized
    }

    var isDownloading: Bool {
        activeDownload != nil
    }

    func register(view: ChromiumEngineView, browserID: Int) {
        browserDelegates[browserID] = WeakChromiumView(view)
        browserDelegates = browserDelegates.filter { $0.value.value != nil }
    }

    func unregister(browserID: Int) {
        browserDelegates.removeValue(forKey: browserID)
    }

    func ensureInitialized() throws {
        guard isInstalled else {
            throw RuntimeError.initializationFailed("Chromium runtime is not installed.")
        }
        isPendingUninstall = false
        try refreshHelpersIfNeeded()

        if CEFManager.shared.isInitialized {
            return
        }

        try fm.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)

        CEFManager.shared.portsProvider = {
            PortScanner.listeningPorts().map { CEFContextMenuPort(port: $0.port, process: $0.process) }
        }
        CEFManager.shared.schemeRequestHandler = { [weak self] browserID, urlString, method, body in
            self?.handleSchemeRequest(browserID: browserID, urlString: urlString, method: method, body: body)
        }

        let mainBundlePath: String? = Bundle.main.bundlePath.hasSuffix(".app") ? Bundle.main.bundlePath : nil
        do {
            try CEFManager.shared.initialize(
                withFrameworkPath: frameworkDirectory.path,
                subprocessPath: helperExecutablePath.path,
                cachePath: cacheDirectory.path,
                mainBundlePath: mainBundlePath
            )
        } catch {
            throw RuntimeError.initializationFailed(error.localizedDescription)
        }
    }

    func shutdown() {
        CEFManager.shared.shutdown()
    }

    func uninstall() throws -> UninstallOutcome {
        if isInitialized {
            isPendingUninstall = true
            return .scheduledForQuit
        }
        try removeRuntimeFiles()
        isPendingUninstall = false
        return .removed
    }

    func performPendingUninstallIfNeeded() {
        guard isPendingUninstall, !isInitialized else { return }
        do {
            try removeRuntimeFiles()
            isPendingUninstall = false
        } catch {
            fputs("Deferred Chromium removal failed: \(error.localizedDescription)\n", stderr)
        }
    }

    private func removeRuntimeFiles() throws {
        if fm.fileExists(atPath: chromiumRootDirectory.path) {
            try fm.removeItem(at: chromiumRootDirectory)
        }
        if fm.fileExists(atPath: cacheDirectory.path) {
            try fm.removeItem(at: cacheDirectory)
        }
    }

    func downloadAndInstall(
        progress: @escaping (InstallPhase) -> Void,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        #if !arch(arm64)
        completion(.failure(RuntimeError.unsupportedArchitecture))
        return
        #endif

        guard locateHelperBinary() != nil else {
            completion(.failure(RuntimeError.helperBinaryMissing))
            return
        }

        cancelDownload()
        isPendingUninstall = false

        let attempt = DownloadAttempt(
            runtime: self,
            progress: progress,
            completion: completion,
            onFinished: { [weak self] finishedAttempt in
                if self?.activeDownload === finishedAttempt {
                    self?.activeDownload = nil
                }
            }
        )
        activeDownload = attempt
        attempt.start()
    }

    func cancelDownload() {
        let current = activeDownload
        activeDownload = nil
        current?.cancel()
    }

    private func sha1Hex(of fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        var hasher = Insecure.SHA1()
        while autoreleasepool(invoking: {
            let chunk = handle.readData(ofLength: 1024 * 1024)
            guard !chunk.isEmpty else { return false }
            hasher.update(data: chunk)
            return true
        }) {}
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func sha256Hex(of fileURL: URL) throws -> String {
        let data = try Data(contentsOf: fileURL)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func locateHelperBinary() -> URL? {
        let execURL = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        let execDir = execURL.deletingLastPathComponent()
        let candidates = [
            Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/PortholeHelper"),
            execDir.appendingPathComponent("../Helpers/PortholeHelper").standardizedFileURL,
            execDir.appendingPathComponent("PortholeHelper"),
        ]
        return candidates.first { fm.isExecutableFile(atPath: $0.path) }
    }

    private func refreshHelpersIfNeeded() throws {
        guard let source = locateHelperBinary() else {
            throw RuntimeError.helperBinaryMissing
        }
        let currentHash = try sha256Hex(of: source)
        let savedHash = (try? String(contentsOf: helperStampURL, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        let allExist = Self.helperVariants.allSatisfy { variant in
            let bin = runtimeDirectory
                .appendingPathComponent("\(variant.name).app/Contents/MacOS/\(variant.name)")
            return fm.isExecutableFile(atPath: bin.path)
        }
        if savedHash == currentHash && allExist {
            return
        }
        try installHelperBundles(into: runtimeDirectory)
    }

    private func installHelperBundles(into directory: URL) throws {
        guard let source = locateHelperBinary() else {
            throw RuntimeError.helperBinaryMissing
        }
        let hash = try sha256Hex(of: source)

        for variant in Self.helperVariants {
            let appURL = directory.appendingPathComponent("\(variant.name).app", isDirectory: true)
            let contentsURL = appURL.appendingPathComponent("Contents", isDirectory: true)
            let macosURL = contentsURL.appendingPathComponent("MacOS", isDirectory: true)

            if fm.fileExists(atPath: appURL.path) {
                try fm.removeItem(at: appURL)
            }
            try fm.createDirectory(at: macosURL, withIntermediateDirectories: true)

            let binaryDest = macosURL.appendingPathComponent(variant.name)
            try fm.copyItem(at: source, to: binaryDest)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binaryDest.path)

            let plist = """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
            <plist version="1.0">
            <dict>
              <key>CFBundleDevelopmentRegion</key>
              <string>en</string>
              <key>CFBundleExecutable</key>
              <string>\(variant.name)</string>
              <key>CFBundleIdentifier</key>
              <string>dev.local.porthole.\(variant.bundleSuffix)</string>
              <key>CFBundleInfoDictionaryVersion</key>
              <string>6.0</string>
              <key>CFBundleName</key>
              <string>\(variant.name)</string>
              <key>CFBundlePackageType</key>
              <string>APPL</string>
              <key>CFBundleShortVersionString</key>
              <string>1.0</string>
              <key>CFBundleVersion</key>
              <string>1</string>
              <key>LSBackgroundOnly</key>
              <true/>
              <key>LSUIElement</key>
              <true/>
            </dict>
            </plist>
            """
            try plist.write(to: contentsURL.appendingPathComponent("Info.plist"), atomically: true, encoding: .utf8)

            let sign = runProcess("/usr/bin/codesign", arguments: ["--force", "--sign", "-", appURL.path])
            guard sign.status == 0 else {
                throw RuntimeError.codesignFailed(sign.stderr)
            }
        }

        try hash.write(to: directory.appendingPathComponent(".helper-sha256"), atomically: true, encoding: .utf8)
    }

    private func runProcess(_ executable: String, arguments: [String]) -> (status: Int32, stderr: String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments
        let errPipe = Pipe()
        proc.standardError = errPipe
        proc.standardOutput = FileHandle.nullDevice
        do {
            try proc.run()
        } catch {
            return (-1, error.localizedDescription)
        }
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        return (proc.terminationStatus, String(data: errData, encoding: .utf8) ?? "")
    }

    private func handleSchemeRequest(browserID: Int, urlString: String, method: String, body: Data?) -> CEFSchemeResponse? {
        guard let url = URL(string: urlString) else { return nil }
        let path = url.path

        if path.hasPrefix("/action/") {
            let name = String(path.dropFirst("/action/".count))
            var payload: Any = NSNull()
            if let body = body,
               let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
               let value = json["value"] {
                payload = value
            }
            DispatchQueue.main.async { [weak self] in
                guard let view = self?.browserDelegates[browserID]?.value else { return }
                view.handleActionMessage(name: name, body: payload)
            }
            return CEFSchemeResponse(mimeType: "application/json", statusCode: 200, data: Data("{}".utf8))
        }

        if path.hasPrefix("/preview/") {
            guard let jpeg = PreviewRenderer.shared.jpeg(id: url.lastPathComponent) else {
                return CEFSchemeResponse(mimeType: "text/plain", statusCode: 404, data: Data())
            }
            return CEFSchemeResponse(mimeType: "image/jpeg", statusCode: 200, data: jpeg)
        }

        return CEFSchemeResponse(mimeType: "text/html", statusCode: 200, data: Data(StartPage.html.utf8))
    }
}
