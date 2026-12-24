import AppKit
import WebKit

final class FindBarController: NSObject, NSTextFieldDelegate {
    private let panel: KeyablePanel
    private let searchField = NSTextField()
    private let statusLabel = NSTextField(labelWithString: "")
    private weak var targetWebView: WKWebView?
    private weak var parentWindow: NSWindow?

    override init() {
        let size = NSSize(width: 340, height: 42)
        panel = KeyablePanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true

        super.init()

        let container = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        container.material = .hudWindow
        container.blendingMode = .behindWindow
        container.state = .active
        container.wantsLayer = true
        container.layer?.cornerRadius = 10
        container.layer?.masksToBounds = true
        container.layer?.borderWidth = 1
        container.layer?.borderColor = NSColor.separatorColor.cgColor

        searchField.isBordered = false
        searchField.drawsBackground = false
        searchField.focusRingType = .none
        searchField.font = .systemFont(ofSize: 13)
        searchField.placeholderString = "Find in page…"
        searchField.delegate = self
        searchField.translatesAutoresizingMaskIntoConstraints = false

        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.setContentHuggingPriority(.required, for: .horizontal)
        statusLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        let prevButton = makeButton(title: "‹", action: #selector(findPrevious))
        let nextButton = makeButton(title: "›", action: #selector(findNext))
        let closeButton = makeButton(title: "✕", action: #selector(closeBar))

        container.addSubview(searchField)
        container.addSubview(statusLabel)
        container.addSubview(prevButton)
        container.addSubview(nextButton)
        container.addSubview(closeButton)

        NSLayoutConstraint.activate([
            searchField.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            searchField.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            searchField.trailingAnchor.constraint(lessThanOrEqualTo: statusLabel.leadingAnchor, constant: -6),

            statusLabel.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            statusLabel.trailingAnchor.constraint(equalTo: prevButton.leadingAnchor, constant: -6),

            prevButton.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            prevButton.trailingAnchor.constraint(equalTo: nextButton.leadingAnchor, constant: -2),
            prevButton.widthAnchor.constraint(equalToConstant: 24),

            nextButton.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            nextButton.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -4),
            nextButton.widthAnchor.constraint(equalToConstant: 24),

            closeButton.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            closeButton.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -8),
            closeButton.widthAnchor.constraint(equalToConstant: 24),
        ])

        panel.contentView = container
    }

    private func makeButton(title: String, action: Selector) -> NSButton {
        let btn = NSButton(title: title, target: self, action: action)
        btn.isBordered = false
        btn.font = .systemFont(ofSize: 14, weight: .medium)
        btn.translatesAutoresizingMaskIntoConstraints = false
        return btn
    }

    var isVisible: Bool {
        panel.isVisible
    }

    func show(for webView: WKWebView, in window: NSWindow) {
        self.targetWebView = webView
        self.parentWindow = window

        let parentFrame = window.frame
        let panelSize = panel.frame.size
        let x = parentFrame.maxX - panelSize.width - 18
        let y = parentFrame.maxY - panelSize.height - 18
        panel.setFrameOrigin(NSPoint(x: x, y: y))

        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(searchField)
        searchField.selectText(nil)
    }

    func dismiss() {
        panel.orderOut(nil)
        statusLabel.stringValue = ""
        targetWebView?.evaluateJavaScript("window.getSelection && window.getSelection().removeAllRanges()")
        parentWindow?.makeKeyAndOrderFront(nil)
    }

    @objc func findNext() {
        performFind(backwards: false)
    }

    @objc func findPrevious() {
        performFind(backwards: true)
    }

    @objc private func closeBar() {
        dismiss()
    }

    private func performFind(backwards: Bool) {
        let query = searchField.stringValue
        guard !query.isEmpty else {
            statusLabel.stringValue = ""
            targetWebView?.evaluateJavaScript("window.getSelection && window.getSelection().removeAllRanges()")
            return
        }
        guard let webView = targetWebView else { return }

        let config = WKFindConfiguration()
        config.backwards = backwards
        config.caseSensitive = false
        config.wraps = true

        webView.find(query, configuration: config) { [weak self] result in
            DispatchQueue.main.async {
                self?.statusLabel.stringValue = result.matchFound ? "" : "No matches"
            }
        }
    }

    func controlTextDidChange(_ obj: Notification) {
        performFind(backwards: false)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.insertNewline(_:)):
            let shiftHeld = NSApp.currentEvent?.modifierFlags.contains(.shift) ?? false
            performFind(backwards: shiftHeld)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            dismiss()
            return true
        default:
            return false
        }
    }
}
