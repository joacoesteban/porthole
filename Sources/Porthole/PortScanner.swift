import Darwin
import Foundation

struct OpenPort {
    let port: Int
    let process: String
    var scheme: String = "http"
    var title: String? = nil

    var url: URL? {
        URL(string: "\(scheme)://localhost:\(port)")
    }
}

enum PortScanner {
    private static let excludedPrefixes = ["/System/", "/usr/libexec/", "/usr/sbin/"]

    private static func isSystemProcess(pid: Int32) -> Bool {
        var buffer = [CChar](repeating: 0, count: 4096)
        let len = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard len > 0 else { return false }
        let path = String(cString: buffer)
        return excludedPrefixes.contains { path.hasPrefix($0) }
    }

    static func listeningPorts() -> [OpenPort] {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        task.arguments = ["-nP", "-iTCP", "-sTCP:LISTEN", "-Fn", "-Fc"]

        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice

        do {
            try task.run()
        } catch {
            return []
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()

        guard let output = String(data: data, encoding: .utf8) else { return [] }

        var currentProcess = ""
        var skipCurrentPID = false
        var byPort: [Int: String] = [:]

        for line in output.split(separator: "\n") {
            guard let tag = line.first else { continue }
            let value = String(line.dropFirst())

            switch tag {
            case "p":
                if let pid = Int32(value) {
                    skipCurrentPID = isSystemProcess(pid: pid)
                } else {
                    skipCurrentPID = false
                }
            case "c":
                currentProcess = value
            case "n":
                guard !skipCurrentPID else { continue }
                if let colon = value.lastIndex(of: ":"),
                   let port = Int(value[value.index(after: colon)...]),
                   byPort[port] == nil {
                    byPort[port] = currentProcess
                }
            default:
                break
            }
        }

        return byPort
            .map { OpenPort(port: $0.key, process: $0.value) }
            .sorted { $0.port < $1.port }
    }
}

func parseURL(_ raw: String) -> URL? {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    if trimmed.allSatisfy(\.isNumber) {
        return URL(string: "http://localhost:\(trimmed)")
    }
    if trimmed.contains("://") {
        return URL(string: trimmed)
    }
    return URL(string: "http://\(trimmed)")
}

enum LocalhostTrust {
    static func respond(
        to challenge: URLAuthenticationChallenge,
        completionHandler: (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let space = challenge.protectionSpace
        guard space.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = space.serverTrust,
              ["localhost", "127.0.0.1", "::1"].contains(space.host) else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }
}
