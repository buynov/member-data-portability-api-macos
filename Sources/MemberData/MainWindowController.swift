import AppKit
import MemberDataCore

@MainActor
final class MainWindowController: NSWindowController, NSToolbarDelegate, NSSearchFieldDelegate {
    private let model: AppModel
    private var sections: [String: SectionEditor] = [:]
    private var headings: [DomainGroup: NSTextField] = [:]
    private let statusLabel = NSTextField(labelWithString: "")
    private let logText = NSTextView()
    private var renderedLogCount = 0
    private var fetchToolbarItem: NSToolbarItem?
    private var resizeMeasureGeneration = 0
    private let scopeCheckbox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let searchField: NSSearchField = {
        let field = NSSearchField()
        field.placeholderString = "Filter by section title"
        field.sendsSearchStringImmediately = true
        field.sendsWholeSearchString = true
        return field
    }()
    private let hideEmptyButton = NSButton(checkboxWithTitle: "Hide empty sections", target: nil, action: nil)
    private let presetPopup = NSPopUpButton()
    private let collapseAllButton = NSButton(title: "Collapse all", target: nil, action: nil)
    private let expandAllButton = NSButton(title: "Expand all", target: nil, action: nil)
    private let noMatchLabel: NSTextField = {
        let label = NSTextField(labelWithString: "No sections to show.")
        label.textColor = .secondaryLabelColor
        label.isHidden = true
        return label
    }()

    init(model: AppModel) {
        self.model = model
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 920, height: 800),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "LinkedIn Member Data"
        window.minSize = NSSize(width: 640, height: 520)
        window.setFrameAutosaveName("MemberDataMain")
        window.toolbarStyle = .unified
        super.init(window: window)
        model.prepareExport = { [weak self] in
            self?.syncEditors()
        }
        window.toolbar = makeToolbar()
        window.contentViewController = makeContent()
        window.center()
        NotificationCenter.default.addObserver(self, selector: #selector(windowWillStartLiveResize(_:)), name: NSWindow.willStartLiveResizeNotification, object: window)
        NotificationCenter.default.addObserver(self, selector: #selector(windowDidEndLiveResize(_:)), name: NSWindow.didEndLiveResizeNotification, object: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    func refresh() async {
        for state in model.domains {
            for editor in editors(for: state.domain) {
                let incoming = state.text(matching: editor.side)
                let heavy = incoming != editor.text && max(incoming.count, editor.text.count) > 1_500
                let visible = isEditorVisible(editor)
                editor.isHidden = !visible
                editor.apply(state)
                if heavy, visible {
                    await yieldToRunLoop()
                }
            }
        }
        applyFilter()
        statusLabel.stringValue = model.statusMessage
        updateFetchButton()
        updateLogs()
        presentPending()
    }

    private func yieldToRunLoop() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async {
                continuation.resume()
            }
        }
    }

    @objc private func windowWillStartLiveResize(_ notification: Notification) {
        resizeMeasureGeneration += 1
        for editor in sections.values {
            editor.freezeBodyForResize()
        }
    }

    @objc private func windowDidEndLiveResize(_ notification: Notification) {
        resizeMeasureGeneration += 1
        let generation = resizeMeasureGeneration
        let editors = sections.values.sorted { $0.isOnScreen && !$1.isOnScreen }
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                self?.measureBodies(editors, index: 0, generation: generation)
            }
        }
    }

    private func measureBodies(_ editors: [SectionEditor], index: Int, generation: Int) {
        guard generation == resizeMeasureGeneration else { return }
        var next = index
        let start = ContinuousClock.now
        while next < editors.count, start.duration(to: .now) < .milliseconds(12) {
            editors[next].remeasureBody()
            next += 1
        }
        guard next < editors.count else { return }
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                self?.measureBodies(editors, index: next, generation: generation)
            }
        }
    }

    private func updateLogs() {
        let logs = model.sessionLogs
        guard logs.count != renderedLogCount else { return }
        let formatter = Self.logTimeFormatter
        let start = renderedLogCount
        let chunk = logs[start...].map { "\(formatter.string(from: $0.time))  \($0.message)" }.joined(separator: "\n") + "\n"
        renderedLogCount = logs.count
        if start == 0 {
            logText.string = chunk
        } else if let storage = logText.textStorage {
            storage.append(NSAttributedString(string: chunk, attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
                .foregroundColor: NSColor.labelColor,
            ]))
        }
        logText.scrollToEndOfDocument(nil)
    }

    func syncEditors() {
        for editor in sections.values {
            model.setSectionText(editor.text, domain: editor.domain, side: editor.side)
        }
    }

    func showTokenSheet() {
        guard let window, window.attachedSheet == nil else { return }
        window.beginSheet(makeTokenSheet())
    }

    private func presentPending() {
        guard let window else { return }
        if let alert = model.consumeAlert() {
            model.isShowingTokenSheet = false
            let panel = NSAlert()
            panel.messageText = alert.title
            panel.informativeText = alert.message
            panel.addButton(withTitle: "OK")
            if alert.showsTokenButton {
                panel.addButton(withTitle: "Edit Token")
            }
            panel.beginSheetModal(for: window) { [weak self] response in
                if alert.showsTokenButton, response == .alertSecondButtonReturn {
                    self?.showTokenSheet()
                }
            }
            return
        }
        if model.isShowingTokenSheet {
            model.isShowingTokenSheet = false
            showTokenSheet()
        }
    }

    private func makeContent() -> NSViewController {
        let controller = NSViewController()
        let root = NSView()
        controller.view = root

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.autohidesScrollers = true

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 22
        stack.detachesHiddenViews = true

        let intro = NSTextField(wrappingLabelWithString: "Each checked section is included when you export, and its text can be edited. Unchecked sections stay in the document, grayed out, and are left out of the file.")
        intro.textColor = .secondaryLabelColor
        intro.font = .systemFont(ofSize: NSFont.systemFontSize)
        stack.addArrangedSubview(intro)
        stack.addArrangedSubview(noMatchLabel)

        for group in DomainGroup.allCases {
            let heading = NSTextField(labelWithString: group.title.uppercased())
            heading.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
            heading.textColor = .secondaryLabelColor
            headings[group] = heading
            stack.addArrangedSubview(heading)
            heading.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            stack.setCustomSpacing(8, after: heading)
            for domain in SnapshotDomain.allCases where domain.group == group {
                let sides: [RecommendationSide?] = domain == .recommendations
                    ? RecommendationSide.allCases.map { Optional($0) }
                    : [nil]
                for side in sides {
                    let editor = SectionEditor(domain: domain, side: side)
                    editor.onToggle = { [weak self] included in
                        if let side {
                            self?.model.setRecommendationIncluded(side, included)
                        } else {
                            self?.model.setIncluded(domain, included)
                        }
                    }
                    sections[Self.sectionKey(domain, side)] = editor
                    stack.addArrangedSubview(editor)
                    editor.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
                }
            }
        }
        intro.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        let document = NSView()
        scroll.documentView = document
        document.translatesAutoresizingMaskIntoConstraints = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(stack)
        NSLayoutConstraint.activate([
            document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            document.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            document.trailingAnchor.constraint(equalTo: scroll.contentView.trailingAnchor),
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            stack.topAnchor.constraint(equalTo: document.topAnchor, constant: 8),
            stack.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: 40),
            stack.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -40),
            stack.bottomAnchor.constraint(equalTo: document.bottomAnchor, constant: -36),
        ])
        stack.setContentHuggingPriority(.required, for: .vertical)
        stack.setContentCompressionResistancePriority(.required, for: .vertical)

        logText.isEditable = false
        logText.isSelectable = true
        logText.isRichText = false
        logText.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        logText.textColor = .labelColor
        logText.drawsBackground = false
        logText.textContainerInset = NSSize(width: 40, height: 28)
        logText.isVerticallyResizable = true
        logText.isHorizontallyResizable = false
        logText.autoresizingMask = [.width]
        logText.minSize = NSSize(width: 0, height: 0)
        logText.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        logText.textContainer?.widthTracksTextView = true
        logText.string = "Fetch activity for this session will appear here."
        let logScroll = NSScrollView()
        logScroll.hasVerticalScroller = true
        logScroll.drawsBackground = false
        logScroll.documentView = logText

        scopeCheckbox.allowsMixedState = true
        scopeCheckbox.target = self
        scopeCheckbox.action = #selector(toggleVisibleInclusion(_:))
        scopeCheckbox.toolTip = "Include or exclude every section currently shown"
        scopeCheckbox.setAccessibilityLabel("Include all sections shown")
        scopeCheckbox.setContentHuggingPriority(.required, for: .horizontal)
        scopeCheckbox.setContentCompressionResistancePriority(.required, for: .horizontal)
        searchField.target = self
        searchField.action = #selector(filterChanged(_:))
        searchField.delegate = self
        searchField.setAccessibilityLabel("Filter by section title")
        searchField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        searchField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        hideEmptyButton.target = self
        hideEmptyButton.action = #selector(filterChanged(_:))
        hideEmptyButton.toolTip = "Hide sections that have no records"
        hideEmptyButton.setContentHuggingPriority(.required, for: .horizontal)
        hideEmptyButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        presetPopup.removeAllItems()
        for preset in SectionPreset.allCases {
            presetPopup.addItem(withTitle: preset.title)
        }
        presetPopup.target = self
        presetPopup.action = #selector(filterChanged(_:))
        presetPopup.setAccessibilityLabel("Section group")
        presetPopup.setContentHuggingPriority(.required, for: .horizontal)
        presetPopup.setContentCompressionResistancePriority(.required, for: .horizontal)
        for button in [collapseAllButton, expandAllButton] {
            button.bezelStyle = .rounded
            button.controlSize = .small
            button.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            button.target = self
            button.setContentHuggingPriority(.required, for: .horizontal)
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        collapseAllButton.action = #selector(collapseAll(_:))
        expandAllButton.action = #selector(expandAll(_:))

        let filter = NSStackView(views: [scopeCheckbox, searchField, hideEmptyButton, presetPopup, collapseAllButton, expandAllButton])
        filter.orientation = .horizontal
        filter.alignment = .centerY
        filter.spacing = 16
        filter.translatesAutoresizingMaskIntoConstraints = false

        let data = NSView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        data.addSubview(filter)
        data.addSubview(scroll)
        NSLayoutConstraint.activate([
            filter.topAnchor.constraint(equalTo: data.topAnchor, constant: 4),
            filter.leadingAnchor.constraint(equalTo: data.leadingAnchor, constant: 40),
            filter.trailingAnchor.constraint(equalTo: data.trailingAnchor, constant: -40),
            searchField.widthAnchor.constraint(greaterThanOrEqualToConstant: 140),
            scroll.topAnchor.constraint(equalTo: filter.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: data.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: data.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: data.bottomAnchor),
        ])

        let tabs = NSTabView()
        let dataTab = NSTabViewItem(identifier: "data")
        dataTab.label = "Data"
        dataTab.view = data
        let logsTab = NSTabViewItem(identifier: "logs")
        logsTab.label = "Logs"
        logsTab.view = logScroll
        tabs.addTabViewItem(dataTab)
        tabs.addTabViewItem(logsTab)

        statusLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        for view in [tabs, statusLabel] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        NSLayoutConstraint.activate([
            tabs.topAnchor.constraint(equalTo: root.topAnchor, constant: 8),
            tabs.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            tabs.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            statusLabel.topAnchor.constraint(equalTo: tabs.bottomAnchor, constant: 6),
            statusLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
            statusLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24),
            statusLabel.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -8),
        ])
        return controller
    }

    private static let logTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    private func makeToolbar() -> NSToolbar {
        let toolbar = NSToolbar(identifier: "MemberDataToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconAndLabel
        return toolbar
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.init("token"), .init("fetch"), .flexibleSpace, .init("export")]
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.init("token"), .init("fetch"), .flexibleSpace, .init("export")]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        switch itemIdentifier.rawValue {
        case "token":
            return buttonItem(itemIdentifier, title: "Token", symbol: "key", action: #selector(AppDelegate.showToken(_:)))
        case "fetch":
            let item = buttonItem(itemIdentifier, title: "Fetch", symbol: "arrow.clockwise", action: #selector(AppDelegate.fetch(_:)))
            fetchToolbarItem = item
            return item
        case "export":
            let item = NSMenuToolbarItem(itemIdentifier: itemIdentifier)
            item.label = "Export"
            item.image = NSImage(systemSymbolName: "square.and.arrow.up", accessibilityDescription: "Export")
            let menu = NSMenu()
            menu.addItem(menuItem("Markdown…", #selector(AppDelegate.exportMarkdown(_:))))
            menu.addItem(menuItem("JSON…", #selector(AppDelegate.exportJSON(_:))))
            menu.addItem(menuItem("YAML…", #selector(AppDelegate.exportYAML(_:))))
            item.menu = menu
            return item
        default:
            return nil
        }
    }

    func controlTextDidChange(_ notification: Notification) {
        guard notification.object as AnyObject === searchField else { return }
        applyFilter()
    }

    @objc private func filterChanged(_ sender: Any?) {
        applyFilter()
    }

    @objc private func collapseAll(_ sender: Any?) {
        setAllCollapsed(true)
    }

    @objc private func expandAll(_ sender: Any?) {
        setAllCollapsed(false)
    }

    private func setAllCollapsed(_ collapsed: Bool) {
        for editor in sections.values {
            editor.setCollapsed(collapsed)
        }
    }

    private func applyFilter() {
        var visibleGroups = Set<DomainGroup>()
        for editor in sections.values {
            let visible = isEditorVisible(editor)
            editor.isHidden = !visible
            if visible {
                visibleGroups.insert(editor.domain.group)
            }
        }
        for (group, heading) in headings {
            heading.isHidden = !visibleGroups.contains(group)
        }
        noMatchLabel.isHidden = !visibleGroups.isEmpty
        updateScopeCheckbox()
    }

    @objc private func toggleVisibleInclusion(_ sender: NSButton) {
        let visible = visibleEditors()
        guard !visible.isEmpty else {
            updateScopeCheckbox()
            return
        }
        let includeAll = !visible.allSatisfy { editor in
            model.domains.first { $0.domain == editor.domain }?.isIncluded(editor.side) ?? false
        }
        for editor in visible {
            if let side = editor.side {
                model.setRecommendationIncluded(side, includeAll)
            } else {
                model.setIncluded(editor.domain, includeAll)
            }
        }
        updateScopeCheckbox()
    }

    private func updateScopeCheckbox() {
        let visible = visibleEditors()
        scopeCheckbox.isEnabled = !visible.isEmpty
        let included = visible.filter { editor in
            model.domains.first { $0.domain == editor.domain }?.isIncluded(editor.side) ?? false
        }.count
        if visible.isEmpty || included == 0 {
            scopeCheckbox.state = .off
        } else if included == visible.count {
            scopeCheckbox.state = .on
        } else {
            scopeCheckbox.state = .mixed
        }
    }

    private func visibleEditors() -> [SectionEditor] {
        sections.values.filter(isEditorVisible)
    }

    private func editors(for domain: SnapshotDomain) -> [SectionEditor] {
        if domain == .recommendations {
            return RecommendationSide.allCases.compactMap { sections[Self.sectionKey(domain, $0)] }
        }
        guard let editor = sections[domain.rawValue] else { return [] }
        return [editor]
    }

    private static func sectionKey(_ domain: SnapshotDomain, _ side: RecommendationSide?) -> String {
        guard let side else { return domain.rawValue }
        return "\(domain.rawValue):\(side.rawValue)"
    }

    private func isEditorVisible(_ editor: SectionEditor) -> Bool {
        guard let state = model.domains.first(where: { $0.domain == editor.domain }) else { return false }
        let query = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            let matches = editor.sectionTitle.localizedStandardContains(query)
                || state.domain.rawValue.localizedStandardContains(query)
                || editor.sectionSummary.localizedStandardContains(query)
            if !matches { return false }
        }
        if hideEmptyButton.state == .on,
           state.records(matching: editor.side).isEmpty,
           state.phase != .fetching,
           state.phase != .failed {
            return false
        }
        if selectedPreset != .all, state.domain.sectionPreset != selectedPreset {
            return false
        }
        return true
    }

    private var selectedPreset: SectionPreset {
        let index = presetPopup.indexOfSelectedItem
        guard SectionPreset.allCases.indices.contains(index) else { return .all }
        return SectionPreset.allCases[index]
    }

    private func updateFetchButton() {
        let stopping = model.isFetching
        fetchToolbarItem?.label = stopping ? "Stop" : "Fetch"
        fetchToolbarItem?.paletteLabel = stopping ? "Stop" : "Fetch"
        fetchToolbarItem?.toolTip = stopping ? "Stop the download" : "Download every section"
        let symbol = stopping ? "stop.circle" : "arrow.clockwise"
        fetchToolbarItem?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: fetchToolbarItem?.label)
    }

    private func buttonItem(_ identifier: NSToolbarItem.Identifier, title: String, symbol: String, action: Selector) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.label = title
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        item.action = action
        item.target = AppDelegate.shared
        return item
    }

    private func menuItem(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = AppDelegate.shared
        return item
    }

    private func makeTokenSheet() -> NSWindow {
        let sheet = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 560),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        sheet.title = "Access token"
        let content = NSView(frame: sheet.contentRect(forFrameRect: sheet.frame))
        sheet.contentView = content

        let title = NSTextField(labelWithString: "Access token")
        title.font = .systemFont(ofSize: 18, weight: .semibold)
        let intro = wrapping("Paste a member access token from LinkedIn's OAuth Token Generator. The app sends it only to api.linkedin.com and then downloads every snapshot section.")
        let steps = wrapping("Create the token for an app that has Member Data Portability API (Member), with the scope r_dma_portability_self_serve. LinkedIn currently lets members in the European Economic Area and Switzerland consent to that token.")
        steps.textColor = .secondaryLabelColor
        let docs = NSButton(title: "How LinkedIn describes this API", target: self, action: #selector(openDocs(_:)))
        docs.bezelStyle = .inline
        docs.isBordered = false
        docs.contentTintColor = .controlAccentColor

        let secure = NSSecureTextField()
        let plain = NSTextField()
        secure.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        plain.font = secure.font
        plain.isHidden = true
        secure.stringValue = model.token
        plain.stringValue = model.token
        let reveal = NSButton(checkboxWithTitle: "Show token", target: self, action: #selector(toggleReveal(_:)))
        let remember = NSButton(checkboxWithTitle: "Save in Keychain", target: nil, action: nil)
        remember.state = model.rememberToken ? .on : .off
        let note = wrapping("Fetched data stays in memory until you quit. Snapshot requests use Linkedin-Version 202312, the only version that endpoint accepts.")
        note.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        note.textColor = .secondaryLabelColor
        let error = NSTextField(wrappingLabelWithString: "")
        error.textColor = .systemRed
        error.maximumNumberOfLines = 0
        let clear = NSButton(title: "Clear", target: self, action: #selector(clearTokenDraft(_:)))
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancelToken(_:)))
        let done = NSButton(title: "Done", target: self, action: #selector(commitToken(_:)))
        done.keyEquivalent = "\r"
        cancel.keyEquivalent = "\u{1b}"
        for button in [clear, cancel, done] { button.bezelStyle = .rounded }

        objc_setAssociatedObject(sheet, TokenAssociation.secure, secure, .OBJC_ASSOCIATION_RETAIN)
        objc_setAssociatedObject(sheet, TokenAssociation.plain, plain, .OBJC_ASSOCIATION_RETAIN)
        objc_setAssociatedObject(sheet, TokenAssociation.remember, remember, .OBJC_ASSOCIATION_RETAIN)
        objc_setAssociatedObject(sheet, TokenAssociation.error, error, .OBJC_ASSOCIATION_RETAIN)

        let buttons = NSStackView(views: [clear, NSView(), cancel, done])
        buttons.orientation = .horizontal
        let tokenStack = NSStackView(views: [title, intro, steps, docs, secure, plain, reveal, remember, note, error, buttons])
        tokenStack.orientation = .vertical
        tokenStack.alignment = .leading
        tokenStack.spacing = 10
        tokenStack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(tokenStack)
        for field in [intro, steps, note, error, secure, plain] {
            field.setContentHuggingPriority(.defaultLow, for: .horizontal)
            field.widthAnchor.constraint(equalTo: tokenStack.widthAnchor).isActive = true
        }
        buttons.widthAnchor.constraint(equalTo: tokenStack.widthAnchor).isActive = true
        NSLayoutConstraint.activate([
            tokenStack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            tokenStack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            tokenStack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            tokenStack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -20),
        ])
        return sheet
    }

    @objc private func openDocs(_ sender: Any?) {
        NSWorkspace.shared.open(docsURL)
    }

    @objc private func toggleReveal(_ sender: NSButton) {
        guard let sheet = window?.attachedSheet,
              let secure = objc_getAssociatedObject(sheet, TokenAssociation.secure) as? NSTextField,
              let plain = objc_getAssociatedObject(sheet, TokenAssociation.plain) as? NSTextField
        else { return }
        if sender.state == .on {
            plain.stringValue = secure.stringValue
            secure.isHidden = true
            plain.isHidden = false
        } else {
            secure.stringValue = plain.stringValue
            plain.isHidden = true
            secure.isHidden = false
        }
    }

    @objc private func clearTokenDraft(_ sender: Any?) {
        guard let sheet = window?.attachedSheet else { return }
        (objc_getAssociatedObject(sheet, TokenAssociation.secure) as? NSTextField)?.stringValue = ""
        (objc_getAssociatedObject(sheet, TokenAssociation.plain) as? NSTextField)?.stringValue = ""
        (objc_getAssociatedObject(sheet, TokenAssociation.remember) as? NSButton)?.state = .off
        (objc_getAssociatedObject(sheet, TokenAssociation.error) as? NSTextField)?.stringValue = ""
    }

    @objc private func cancelToken(_ sender: Any?) {
        guard let window, let sheet = window.attachedSheet else { return }
        window.endSheet(sheet)
    }

    @objc private func commitToken(_ sender: Any?) {
        guard let window, let sheet = window.attachedSheet else { return }
        let secure = objc_getAssociatedObject(sheet, TokenAssociation.secure) as? NSTextField
        let plain = objc_getAssociatedObject(sheet, TokenAssociation.plain) as? NSTextField
        let remember = (objc_getAssociatedObject(sheet, TokenAssociation.remember) as? NSButton)?.state == .on
        let draft = (plain?.isHidden == false ? plain?.stringValue : secure?.stringValue) ?? ""
        if let message = model.applyToken(draft, remember: remember) {
            let tokenWasAccepted = !model.token.isEmpty && message.contains("Keychain")
            if !tokenWasAccepted {
                (objc_getAssociatedObject(sheet, TokenAssociation.error) as? NSTextField)?.stringValue = message
                return
            }
        }
        window.endSheet(sheet)
        if !model.token.isEmpty {
            model.fetchAll()
        }
    }
}

@MainActor
private final class SectionEditor: NSView {
    let domain: SnapshotDomain
    let side: RecommendationSide?
    var onToggle: ((Bool) -> Void)?

    private let checkbox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let titleButton = NSButton()
    private let statsLabel = NSTextField(labelWithString: "")
    private let detail = NSTextField(wrappingLabelWithString: "")
    private let body = PlainTextBlock()
    private var bodyHeight: NSLayoutConstraint?
    private var measuredWidth: CGFloat = 0
    private var bodyByteCount = 0
    private var isCollapsed = false

    var text: String { body.text }
    var sectionTitle: String { side?.title ?? domain.title }
    var sectionSummary: String { side?.summary ?? domain.summary }

    init(domain: SnapshotDomain, side: RecommendationSide? = nil) {
        self.domain = domain
        self.side = side
        super.init(frame: .zero)
        checkbox.target = self
        checkbox.action = #selector(toggled(_:))
        checkbox.setAccessibilityLabel("Include \(sectionTitle)")
        checkbox.setContentHuggingPriority(.required, for: .horizontal)
        checkbox.setContentCompressionResistancePriority(.required, for: .horizontal)

        titleButton.title = sectionTitle
        titleButton.font = .systemFont(ofSize: 17, weight: .semibold)
        titleButton.alignment = .left
        titleButton.isBordered = false
        titleButton.imagePosition = .imageLeading
        titleButton.imageScaling = .scaleNone
        titleButton.contentTintColor = .labelColor
        titleButton.target = self
        titleButton.action = #selector(toggleCollapsed(_:))
        titleButton.setContentHuggingPriority(.defaultLow, for: .horizontal)
        titleButton.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        (titleButton.cell as? NSButtonCell)?.lineBreakMode = .byTruncatingTail

        statsLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        statsLabel.textColor = .secondaryLabelColor
        statsLabel.alignment = .right
        statsLabel.lineBreakMode = .byTruncatingTail
        statsLabel.setContentHuggingPriority(.required, for: .horizontal)
        statsLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        statsLabel.isHidden = true

        detail.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        detail.textColor = .secondaryLabelColor
        detail.maximumNumberOfLines = 2

        body.setContentHuggingPriority(.defaultLow, for: .horizontal)
        body.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        body.setContentHuggingPriority(.defaultLow, for: .vertical)
        body.setContentCompressionResistancePriority(.defaultLow, for: .vertical)

        let titleRow = NSStackView(views: [checkbox, titleButton, statsLabel])
        titleRow.orientation = .horizontal
        titleRow.alignment = .centerY
        titleRow.spacing = 8
        titleRow.detachesHiddenViews = true

        let column = NSStackView(views: [titleRow, detail, body])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 6
        column.detachesHiddenViews = true
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        detail.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let height = body.heightAnchor.constraint(equalToConstant: 0)
        bodyHeight = height
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: topAnchor),
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
            titleRow.widthAnchor.constraint(equalTo: column.widthAnchor),
            detail.widthAnchor.constraint(equalTo: column.widthAnchor),
            body.widthAnchor.constraint(equalTo: column.widthAnchor),
            height,
        ])
        updateDisclosure()
        setIncluded(true)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    func apply(_ state: DomainState) {
        let included = state.isIncluded(side)
        let recordCount = state.records(matching: side).count
        checkbox.state = included ? .on : .off
        let status = statusLine(state, recordCount: recordCount)
        if detail.stringValue != status {
            detail.stringValue = status
        }
        let text = state.text(matching: side)
        if body.text != text {
            body.text = text
            measuredWidth = 0
            bodyByteCount = text.utf8.count
        }
        let stats = titleStats(count: recordCount)
        if statsLabel.stringValue != stats {
            statsLabel.stringValue = stats
        }
        statsLabel.isHidden = stats.isEmpty
        body.isHidden = isCollapsed || text.isEmpty
        setIncluded(included)
        updateBodyHeight()
    }

    override func layout() {
        super.layout()
        guard !inLiveResize, measuredWidth == 0 else { return }
        updateBodyHeight()
    }

    func freezeBodyForResize() {
        body.freezeWidth()
    }

    func remeasureBody() {
        guard !isHidden, !body.isHidden else { return }
        measuredWidth = 0
        updateBodyHeight()
    }

    var isOnScreen: Bool {
        guard let clip = enclosingScrollView?.contentView, window != nil else { return false }
        return convert(bounds, to: clip).intersects(clip.bounds.insetBy(dx: 0, dy: -240))
    }

    @objc private func toggled(_ sender: NSButton) {
        onToggle?(sender.state == .on)
    }

    func setCollapsed(_ collapsed: Bool) {
        guard isCollapsed != collapsed else { return }
        isCollapsed = collapsed
        updateDisclosure()
        body.isHidden = isCollapsed || body.text.isEmpty
        if !body.isHidden {
            measuredWidth = 0
            updateBodyHeight()
        }
    }

    @objc private func toggleCollapsed(_ sender: NSButton) {
        setCollapsed(!isCollapsed)
    }

    private func updateDisclosure() {
        titleButton.image = isCollapsed ? Self.collapsedChevron : Self.expandedChevron
        let verb = isCollapsed ? "Expand" : "Collapse"
        titleButton.setAccessibilityLabel("\(verb) \(domain.title)")
    }

    private static let expandedChevron = chevron("chevron.down")
    private static let collapsedChevron = chevron("chevron.right")

    private static func chevron(_ name: String) -> NSImage? {
        let configuration = NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
    }

    private func titleStats(count: Int) -> String {
        guard count > 0 else { return "" }
        let noun = count == 1 ? "record" : "records"
        var parts = ["\(count.formatted()) \(noun)"]
        if bodyByteCount > 0 {
            let unit = bodyByteCount == 1 ? "byte" : "bytes"
            parts.append("\(bodyByteCount.formatted()) \(unit)")
        }
        return parts.joined(separator: " · ")
    }

    private func setIncluded(_ included: Bool) {
        body.textColor = included ? .labelColor : .disabledControlTextColor
    }

    private func updateBodyHeight() {
        let width = body.bounds.width
        guard width > 1, abs(width - measuredWidth) > 0.5 else { return }
        measuredWidth = width
        bodyHeight?.constant = body.text.isEmpty ? 0 : body.height(for: width)
    }

    private func statusLine(_ state: DomainState, recordCount: Int) -> String {
        var parts = [state.domain.rawValue]
        switch state.phase {
        case .idle:
            parts.append("Not fetched yet")
        case .fetching:
            parts.append("Fetching…")
        case .failed where recordCount == 0:
            parts.append(state.lastError ?? "Could not fetch this section")
        case .loaded where recordCount == 0:
            parts.append("No records")
        case .loaded, .failed:
            break
        }
        if let warning = state.warning {
            parts.append(warning)
        }
        if state.phase == .failed, recordCount > 0, let error = state.lastError {
            parts.append(error)
        }
        return parts.joined(separator: " · ")
    }
}

@MainActor
private final class PlainTextBlock: NSTextView {
    private let bodyFont = NSFont.systemFont(ofSize: 13)
    private var bodyColor: NSColor = .labelColor

    var text: String {
        get { string }
        set {
            guard newValue != string else { return }
            string = newValue
            applyBodyAttributes()
        }
    }

    override var textColor: NSColor? {
        get { bodyColor }
        set {
            let color = newValue ?? .labelColor
            guard color != bodyColor else { return }
            bodyColor = color
            applyBodyAttributes()
        }
    }

    override var acceptsFirstResponder: Bool { !string.isEmpty }

    init() {
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = false
        container.heightTracksTextView = false
        container.lineFragmentPadding = 0
        layout.allowsNonContiguousLayout = true
        layout.addTextContainer(container)
        super.init(frame: .zero, textContainer: container)
        isEditable = false
        isSelectable = true
        isRichText = false
        drawsBackground = false
        isVerticallyResizable = false
        isHorizontallyResizable = false
        textContainerInset = .zero
        font = bodyFont
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    func freezeWidth() {
        guard let container = textContainer, bounds.width > 1 else { return }
        let size = NSSize(width: bounds.width, height: CGFloat.greatestFiniteMagnitude)
        guard container.containerSize.width != size.width else { return }
        container.containerSize = size
    }

    func height(for width: CGFloat) -> CGFloat {
        guard width > 1, !string.isEmpty, let layout = layoutManager, let container = textContainer else { return 0 }
        container.containerSize = NSSize(width: width, height: CGFloat.greatestFiniteMagnitude)
        layout.ensureLayout(for: container)
        return ceil(layout.usedRect(for: container).height)
    }

    private func applyBodyAttributes() {
        guard let storage = textStorage, storage.length > 0 else { return }
        storage.setAttributes([
            .font: bodyFont,
            .foregroundColor: bodyColor,
        ], range: NSRange(location: 0, length: storage.length))
    }
}

private let docsURL = URL(string: "https://learn.microsoft.com/en-us/linkedin/dma/member-data-portability/member-data-portability-member/?view=li-dma-data-portability-2026-11")!

@MainActor
private enum TokenAssociation {
    private static let secureObject = TokenAssociationKey()
    private static let plainObject = TokenAssociationKey()
    private static let rememberObject = TokenAssociationKey()
    private static let errorObject = TokenAssociationKey()

    static var secure: UnsafeMutableRawPointer { Unmanaged.passUnretained(secureObject).toOpaque() }
    static var plain: UnsafeMutableRawPointer { Unmanaged.passUnretained(plainObject).toOpaque() }
    static var remember: UnsafeMutableRawPointer { Unmanaged.passUnretained(rememberObject).toOpaque() }
    static var error: UnsafeMutableRawPointer { Unmanaged.passUnretained(errorObject).toOpaque() }
}

private final class TokenAssociationKey {}

@MainActor
private func wrapping(_ text: String) -> NSTextField {
    let field = NSTextField(wrappingLabelWithString: text)
    field.maximumNumberOfLines = 0
    return field
}
