import AppKit

final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class PortPickerController: NSObject, NSWindowDelegate, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private let panel: KeyablePanel
    private let searchField = NSTextField()
    private let tableView = NSTableView()
    private var allPorts: [OpenPort] = []
    private var filteredPorts: [OpenPort] = []
    private var activePort: Int?
    private weak var parentWindow: NSWindow?
    private var onSelectURL: ((URL) -> Void)?
    private var fetchGeneration = 0
    private var probeHandles: [ProbeHandle] = []

    override init() {
        let size = NSSize(width: 520, height: 340)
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

        panel.delegate = self

        let container = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        container.material = .hudWindow
        container.blendingMode = .behindWindow
        container.state = .active
        container.wantsLayer = true
        container.layer?.cornerRadius = 12
        container.layer?.masksToBounds = true
        container.layer?.borderWidth = 1
        container.layer?.borderColor = NSColor.separatorColor.cgColor

        searchField.isBordered = false
        searchField.drawsBackground = false
        searchField.focusRingType = .none
        searchField.font = .systemFont(ofSize: 16)
        searchField.placeholderString = "Search ports or enter URL…"
        searchField.delegate = self
        searchField.translatesAutoresizingMaskIntoConstraints = false

        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("port"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.backgroundColor = .clear
        tableView.rowHeight = 34
        tableView.intercellSpacing = .zero
        tableView.selectionHighlightStyle = .regular
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.action = #selector(rowClicked)

        let scrollView = NSScrollView()
        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(searchField)
        container.addSubview(separator)
        container.addSubview(scrollView)

        NSLayoutConstraint.activate([
            searchField.topAnchor.constraint(equalTo: container.topAnchor, constant: 14),
            searchField.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            searchField.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),

            separator.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 12),
            separator.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: container.trailingAnchor),

            scrollView.topAnchor.constraint(equalTo: separator.bottomAnchor, constant: 4),
            scrollView.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 6),
            scrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -6),
            scrollView.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -6),
        ])

        panel.contentView = container
    }

    var isVisible: Bool {
        panel.isVisible
    }

    func show(relativeTo window: NSWindow, activePort: Int?, onSelectURL: @escaping (URL) -> Void) {
        cancelFetches()
        self.parentWindow = window
        self.activePort = activePort
        self.onSelectURL = onSelectURL

        allPorts = []
        searchField.stringValue = ""
        applyFilter(preserveSelectedPort: nil)

        let parentFrame = window.frame
        let panelSize = panel.frame.size
        let x = parentFrame.midX - panelSize.width / 2
        let y = parentFrame.maxY - panelSize.height - 80
        panel.setFrameOrigin(NSPoint(x: x, y: y))

        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(searchField)

        probePorts()
    }

    func dismiss() {
        cancelFetches()
        panel.orderOut(nil)
        parentWindow?.makeKeyAndOrderFront(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        cancelFetches()
        panel.orderOut(nil)
    }

    private func cancelFetches() {
        fetchGeneration += 1
        probeHandles.forEach { $0.cancel() }
        probeHandles.removeAll()
    }

    private func probePorts() {
        let gen = fetchGeneration
        for entry in PortScanner.listeningPorts() {
            let port = entry.port
            let proc = entry.process
            let handle = PortProber.shared.probe(port: port) { [weak self] result in
                guard let result = result else { return }
                DispatchQueue.main.async {
                    guard let self = self, self.fetchGeneration == gen else { return }
                    guard !self.allPorts.contains(where: { $0.port == port }) else { return }
                    let resolved = OpenPort(
                        port: port,
                        process: proc,
                        scheme: result.scheme,
                        title: result.title
                    )
                    self.allPorts.append(resolved)
                    self.allPorts.sort { $0.port < $1.port }
                    let selectedPort = self.currentlySelectedPort()
                    self.applyFilter(preserveSelectedPort: selectedPort)
                }
            }
            probeHandles.append(handle)
        }
    }

    private func currentlySelectedPort() -> Int? {
        let row = tableView.selectedRow
        guard row >= 0 && row < filteredPorts.count else { return nil }
        return filteredPorts[row].port
    }

    private func applyFilter(preserveSelectedPort: Int? = nil) {
        let query = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if query.isEmpty {
            filteredPorts = allPorts
        } else {
            filteredPorts = allPorts.filter {
                String($0.port).contains(query)
                    || $0.process.lowercased().contains(query)
                    || ($0.title?.lowercased().contains(query) ?? false)
            }
        }
        tableView.reloadData()
        guard !filteredPorts.isEmpty else { return }
        if let port = preserveSelectedPort,
           let idx = filteredPorts.firstIndex(where: { $0.port == port }) {
            tableView.selectRowIndexes(IndexSet(integer: idx), byExtendingSelection: false)
        } else {
            tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            tableView.scrollRowToVisible(0)
        }
    }

    private func confirmSelection() {
        let row = tableView.selectedRow
        if row >= 0 && row < filteredPorts.count {
            if let url = filteredPorts[row].url {
                let handler = onSelectURL
                dismiss()
                handler?(url)
            }
            return
        }

        if let url = parseURL(searchField.stringValue) {
            let handler = onSelectURL
            dismiss()
            handler?(url)
        }
    }

    @objc private func rowClicked() {
        let row = tableView.clickedRow
        guard row >= 0 && row < filteredPorts.count else { return }
        tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        confirmSelection()
    }

    func controlTextDidChange(_ obj: Notification) {
        applyFilter()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.moveDown(_:)):
            guard !filteredPorts.isEmpty else { return true }
            let next = min(max(tableView.selectedRow, -1) + 1, filteredPorts.count - 1)
            tableView.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
            tableView.scrollRowToVisible(next)
            return true
        case #selector(NSResponder.moveUp(_:)):
            guard !filteredPorts.isEmpty else { return true }
            let prev = max(tableView.selectedRow - 1, 0)
            tableView.selectRowIndexes(IndexSet(integer: prev), byExtendingSelection: false)
            tableView.scrollRowToVisible(prev)
            return true
        case #selector(NSResponder.insertNewline(_:)):
            confirmSelection()
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            dismiss()
            return true
        default:
            return false
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        filteredPorts.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let entry = filteredPorts[row]
        let cellID = NSUserInterfaceItemIdentifier("PortRow")
        let cell = (tableView.makeView(withIdentifier: cellID, owner: self) as? NSTableCellView) ?? {
            let v = NSTableCellView()
            v.identifier = cellID

            let portLabel = NSTextField(labelWithString: "")
            portLabel.font = .monospacedSystemFont(ofSize: 13, weight: .semibold)
            portLabel.setContentHuggingPriority(.required, for: .horizontal)
            portLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
            portLabel.translatesAutoresizingMaskIntoConstraints = false
            portLabel.tag = 1

            let titleLabel = NSTextField(labelWithString: "")
            titleLabel.font = .systemFont(ofSize: 13)
            titleLabel.textColor = .labelColor
            titleLabel.lineBreakMode = .byTruncatingTail
            titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            titleLabel.translatesAutoresizingMaskIntoConstraints = false
            titleLabel.tag = 2

            let procLabel = NSTextField(labelWithString: "")
            procLabel.font = .systemFont(ofSize: 12)
            procLabel.textColor = .secondaryLabelColor
            procLabel.lineBreakMode = .byTruncatingTail
            procLabel.setContentHuggingPriority(.required, for: .horizontal)
            procLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
            procLabel.translatesAutoresizingMaskIntoConstraints = false
            procLabel.tag = 3

            let activeLabel = NSTextField(labelWithString: "")
            activeLabel.font = .systemFont(ofSize: 10, weight: .bold)
            activeLabel.textColor = .controlAccentColor
            activeLabel.setContentHuggingPriority(.required, for: .horizontal)
            activeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
            activeLabel.translatesAutoresizingMaskIntoConstraints = false
            activeLabel.tag = 4

            v.addSubview(portLabel)
            v.addSubview(titleLabel)
            v.addSubview(procLabel)
            v.addSubview(activeLabel)

            NSLayoutConstraint.activate([
                portLabel.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 10),
                portLabel.centerYAnchor.constraint(equalTo: v.centerYAnchor),
                portLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 56),

                titleLabel.leadingAnchor.constraint(equalTo: portLabel.trailingAnchor, constant: 10),
                titleLabel.centerYAnchor.constraint(equalTo: v.centerYAnchor),
                titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: procLabel.leadingAnchor, constant: -10),

                procLabel.centerYAnchor.constraint(equalTo: v.centerYAnchor),
                procLabel.trailingAnchor.constraint(equalTo: activeLabel.leadingAnchor, constant: -6),

                activeLabel.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -10),
                activeLabel.centerYAnchor.constraint(equalTo: v.centerYAnchor),
            ])
            return v
        }()

        (cell.viewWithTag(1) as? NSTextField)?.stringValue = ":\(entry.port)"
        (cell.viewWithTag(2) as? NSTextField)?.stringValue = entry.title ?? ""
        (cell.viewWithTag(3) as? NSTextField)?.stringValue = entry.scheme == "https" ? "https · \(entry.process)" : entry.process
        (cell.viewWithTag(4) as? NSTextField)?.stringValue = entry.port == activePort ? "●" : ""
        return cell
    }
}
