import AppKit

final class ChromiumInstallController: NSObject {
    private let panel: NSPanel
    private let titleLabel = NSTextField(labelWithString: "Installing Chromium Runtime")
    private let statusLabel = NSTextField(labelWithString: "Starting download…")
    private let progressBar = NSProgressIndicator()
    private let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)
    private weak var parentWindow: NSWindow?
    private var activeAttemptID: UUID?

    override init() {
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 136),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        panel.title = "Chromium Runtime"
        panel.isReleasedWhenClosed = false

        super.init()

        let content = NSView(frame: panel.contentRect(forFrameRect: panel.frame))
        panel.contentView = content

        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        progressBar.style = .bar
        progressBar.isIndeterminate = true
        progressBar.minValue = 0
        progressBar.maxValue = 1
        progressBar.translatesAutoresizingMaskIntoConstraints = false

        cancelButton.target = self
        cancelButton.action = #selector(cancelInstall)
        cancelButton.bezelStyle = .rounded
        cancelButton.keyEquivalent = "\u{1b}"
        cancelButton.translatesAutoresizingMaskIntoConstraints = false

        content.addSubview(titleLabel)
        content.addSubview(statusLabel)
        content.addSubview(progressBar)
        content.addSubview(cancelButton)

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: content.topAnchor, constant: 18),
            titleLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            titleLabel.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),

            progressBar.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 12),
            progressBar.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            progressBar.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),

            statusLabel.topAnchor.constraint(equalTo: progressBar.bottomAnchor, constant: 8),
            statusLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: cancelButton.leadingAnchor, constant: -12),

            cancelButton.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
            cancelButton.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            cancelButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 76),
        ])
    }

    func presentInstall(in window: NSWindow?, completion: @escaping (Result<Void, Error>) -> Void) {
        let attemptID = UUID()
        self.activeAttemptID = attemptID
        self.parentWindow = window
        statusLabel.stringValue = "Connecting…"
        progressBar.isIndeterminate = true
        progressBar.startAnimation(nil)
        cancelButton.isEnabled = true

        if let window = window {
            window.beginSheet(panel)
        } else {
            panel.center()
            panel.makeKeyAndOrderFront(nil)
        }

        ChromiumRuntime.shared.downloadAndInstall(
            progress: { [weak self] phase in
                guard self?.activeAttemptID == attemptID else { return }
                self?.update(phase)
            },
            completion: { [weak self] result in
                guard self?.activeAttemptID == attemptID else { return }
                self?.dismiss()
                completion(result)
            }
        )
    }

    private func update(_ phase: ChromiumRuntime.InstallPhase) {
        switch phase {
        case .downloading(let received, let expected):
            if expected > 0 {
                progressBar.isIndeterminate = false
                progressBar.doubleValue = Double(received) / Double(expected)
                statusLabel.stringValue = "Downloading… \(formatMB(received)) / \(formatMB(expected))"
            } else {
                progressBar.isIndeterminate = true
                statusLabel.stringValue = "Downloading… \(formatMB(received))"
            }
        case .verifying:
            progressBar.isIndeterminate = true
            progressBar.startAnimation(nil)
            cancelButton.isEnabled = false
            statusLabel.stringValue = "Verifying checksum…"
        case .extracting:
            progressBar.isIndeterminate = true
            statusLabel.stringValue = "Extracting Chromium Embedded Framework…"
        case .preparingHelpers:
            progressBar.isIndeterminate = true
            statusLabel.stringValue = "Preparing helper apps…"
        }
    }

    private func formatMB(_ bytes: Int64) -> String {
        String(format: "%.1f MB", Double(bytes) / 1_048_576.0)
    }

    private func dismiss() {
        activeAttemptID = nil
        progressBar.stopAnimation(nil)
        if let window = parentWindow, panel.sheetParent === window {
            window.endSheet(panel)
        } else {
            panel.orderOut(nil)
        }
        parentWindow = nil
    }

    @objc private func cancelInstall() {
        ChromiumRuntime.shared.cancelDownload()
        dismiss()
    }
}
