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
    private static let excludedProcesses: Set<String> = [
        "launchd", "kdc", "mDNSResponder", "ControlCenter", "rapportd",
    ]
    private static let lsofArgs = ["-nP", "-iTCP", "-sTCP:LISTEN", "-Fn", "-Fc"]

    private static func isSystemProcess(pid: Int32, name: String) -> Bool {
        if excludedProcesses.contains(name) { return true }
        var buffer = [CChar](repeating: 0, count: 4096)
        let len = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard len > 0 else { return false }
        let path = String(cString: buffer)
        return excludedPrefixes.contains { path.hasPrefix($0) }
    }

    private static func run(_ executable: String, arguments: [String]) -> Data? {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: executable)
        task.arguments = arguments

        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice

        do {
            try task.run()
        } catch {
            return nil
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        return task.terminationStatus == 0 ? data : nil
    }

    static var hasCrossUserAccess: Bool {
        run("/usr/bin/sudo", arguments: ["-n", "/usr/sbin/lsof"] + lsofArgs) != nil
    }

    enum SudoersInstallOutcome {
        case installed
        case cancelled
        case failed(String)
    }

    static func installCrossUserSudoers() -> SudoersInstallOutcome {
        let user = NSUserName()
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        guard !user.isEmpty, user.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            return .failed("Unsupported username: \(user)")
        }

        let shell = """
        tmp=$(mktemp /tmp/porthole-lsof.XXXXXX) && \
        trap 'rm -f "$tmp"' EXIT && \
        printf '%s ALL=(root) NOPASSWD: /usr/sbin/lsof -nP -iTCP -sTCP\\\\:LISTEN -Fn -Fc\\n' '\(user)' > "$tmp" && \
        /usr/sbin/visudo -cf "$tmp" && \
        /usr/bin/install -o root -g wheel -m 0440 "$tmp" /etc/sudoers.d/porthole-lsof
        """

        let escaped = shell
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = NSAppleScript(source: "do shell script \"\(escaped)\" with administrator privileges")

        var errorInfo: NSDictionary?
        _ = script?.executeAndReturnError(&errorInfo)
        if let info = errorInfo {
            let code = (info[NSAppleScript.errorNumber] as? Int) ?? 0
            if code == -128 {
                return .cancelled
            }
            let message = (info[NSAppleScript.errorMessage] as? String) ?? "Unknown error (\(code))"
            return .failed(message)
        }

        return hasCrossUserAccess ? .installed : .failed("Rule installed, but non-interactive sudo lsof still failed.")
    }

    static func listeningPorts() -> [OpenPort] {
        let data = run("/usr/bin/sudo", arguments: ["-n", "/usr/sbin/lsof"] + lsofArgs)
            ?? run("/usr/sbin/lsof", arguments: lsofArgs)
        guard let data = data else { return [] }

        guard let output = String(data: data, encoding: .utf8) else { return [] }

        var currentPID: Int32 = 0
        var currentProcess = ""
        var byPort: [Int: String] = [:]

        for line in output.split(separator: "\n") {
            guard let tag = line.first else { continue }
            let value = String(line.dropFirst())

            switch tag {
            case "p":
                currentPID = Int32(value) ?? 0
                currentProcess = ""
            case "c":
                currentProcess = value
            case "n":
                guard !isSystemProcess(pid: currentPID, name: currentProcess) else { continue }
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
