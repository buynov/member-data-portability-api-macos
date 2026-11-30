import AppKit
import Foundation
import MemberDataCore

public struct SessionLogEntry: Identifiable {
    public var id = UUID()
    public var time: Date
    public var message: String

    public init(id: UUID = UUID(), time: Date, message: String) {
        self.id = id
        self.time = time
        self.message = message
    }
}

public struct AppAlert: Identifiable {
    public var id = UUID()
    public var title: String
    public var message: String
    public var showsTokenButton = false

    public init(id: UUID = UUID(), title: String, message: String, showsTokenButton: Bool = false) {
        self.id = id
        self.title = title
        self.message = message
        self.showsTokenButton = showsTokenButton
    }
}

public enum DomainFilter: String, CaseIterable, Identifiable {
    case all
    case included
    case withData
    case failed

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: "All"
        case .included: "Included"
        case .withData: "With data"
        case .failed: "Failed"
        }
    }
}

public struct DomainState: Identifiable, Equatable {
    public var domain: SnapshotDomain
    public var includeInFetch: Bool = true
    public var phase: Phase = .idle
    public var records: [SnapshotRecord] = []
    public var selectedRecordIDs: Set<UUID> = []
    public var pagesFetched = 0
    public var warning: String?
    public var lastError: String?
    public var bodyText = ""
    public var receivedText = ""
    public var givenText = ""
    public var receivedIncluded = true
    public var givenIncluded = true

    public var id: String { domain.rawValue }

    public func records(matching side: RecommendationSide?) -> [SnapshotRecord] {
        guard domain == .recommendations, let side else { return records }
        return records.filter(side.matches)
    }

    public func text(matching side: RecommendationSide?) -> String {
        guard domain == .recommendations, let side else { return bodyText }
        switch side {
        case .received: return receivedText
        case .given: return givenText
        }
    }

    public func isIncluded(_ side: RecommendationSide?) -> Bool {
        guard domain == .recommendations, let side else { return includeInFetch }
        switch side {
        case .received: return receivedIncluded
        case .given: return givenIncluded
        }
    }

    public enum Phase: Equatable {
        case idle
        case fetching
        case loaded
        case failed
    }

    public var selectedRecordCount: Int {
        records.reduce(0) { count, record in
            count + (selectedRecordIDs.contains(record.id) ? 1 : 0)
        }
    }
}

@MainActor
public final class AppModel {
    public var token = ""
    public var rememberToken = false
    public var isShowingTokenSheet = false
    public var domains: [DomainState]
    public var selectedDomain: String?
    public var selectedRecordID: UUID?
    public var domainSearch = ""
    public var domainFilter: DomainFilter = .all
    public var recordSearch = ""
    public var hideEmptyFields = true
    public var isFetching = false
    public var statusMessage = "Choose domains, then fetch. Nothing is saved until you export."
    public var alert: AppAlert?
    public private(set) var sessionLogs: [SessionLogEntry] = []
    public var fetchGoal = 0
    public var fetchFinished = 0

    public var onChange: (@MainActor () async -> Void)?
    public var prepareExport: (@MainActor () -> Void)?
    private var fetchTask: Task<Void, Never>?
    private var fetchGeneration = 0
    private var notifyScheduled = false
    private var didLaunch = false
    public var client = LinkedInClient()

    public init() {
        domains = SnapshotDomain.allCases.map { DomainState(domain: $0) }
        selectedDomain = SnapshotDomain.profile.rawValue
    }

    public var selectedState: DomainState? {
        if let selectedDomain, let state = domains.first(where: { $0.domain.rawValue == selectedDomain }) {
            return state
        }
        return domains.first
    }

    public var selectedRecord: SnapshotRecord? {
        guard let state = selectedState, let selectedRecordID else { return nil }
        return state.records.first { $0.id == selectedRecordID }
    }

    public var exportRecordCount: Int {
        domains.reduce(0) { count, state in
            if state.domain == .recommendations {
                return count + RecommendationSide.allCases.filter { side in
                    state.isIncluded(side) && !state.text(matching: side).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                }.count
            }
            let included = state.includeInFetch && !state.bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            return count + (included ? 1 : 0)
        }
    }

    public func onLaunch() {
        guard !didLaunch else { return }
        didLaunch = true
        if let saved = KeychainStore.load(), !saved.isEmpty {
            token = saved
            rememberToken = true
            notify()
            fetchAll()
        } else {
            isShowingTokenSheet = true
            notify()
        }
    }

    public func consumeAlert() -> AppAlert? {
        let current = alert
        alert = nil
        return current
    }

    public func applyToken(_ raw: String, remember: Bool) -> String? {
        defer { notify() }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            token = ""
            rememberToken = false
            do {
                try KeychainStore.delete()
            } catch {
                return "The token was cleared in the app, but the Keychain item could not be removed. \(error.localizedDescription)"
            }
            return nil
        }
        let clean: String
        do {
            clean = try TokenSanitizer.sanitize(raw)
        } catch {
            return error.localizedDescription
        }
        token = clean
        rememberToken = remember
        if remember {
            do {
                try KeychainStore.save(clean)
            } catch {
                return "The token will be used for this session, but it could not be saved in the Keychain. \(error.localizedDescription)"
            }
        } else {
            do {
                try KeychainStore.delete()
            } catch {
                return "The token will be used for this session, but the old Keychain item could not be removed. \(error.localizedDescription)"
            }
        }
        return nil
    }

    public func visibleStates(in group: DomainGroup) -> [DomainState] {
        domains.filter { state in
            guard state.domain.group == group else { return false }
            switch domainFilter {
            case .all:
                break
            case .included:
                if !state.includeInFetch { return false }
            case .withData:
                if state.records.isEmpty { return false }
            case .failed:
                if state.phase != .failed { return false }
            }
            return state.domain.matches(domainSearch)
        }
    }

    public func setIncluded(_ domain: SnapshotDomain, _ included: Bool) {
        update(domain) { state in
            state.includeInFetch = included
            if state.domain == .recommendations {
                state.receivedIncluded = included
                state.givenIncluded = included
            }
            if included, !state.records.isEmpty, state.selectedRecordIDs.isEmpty {
                state.selectedRecordIDs = Set(state.records.map(\.id))
            }
        }
        updateStatus()
    }

    public func setIncluded(domains target: [SnapshotDomain], included: Bool) {
        for domain in target {
            update(domain) { state in
                state.includeInFetch = included
                if state.domain == .recommendations {
                    state.receivedIncluded = included
                    state.givenIncluded = included
                }
                if included, !state.records.isEmpty, state.selectedRecordIDs.isEmpty {
                    state.selectedRecordIDs = Set(state.records.map(\.id))
                }
            }
        }
        updateStatus()
    }

    public func setRecord(_ id: UUID, in domain: SnapshotDomain, selected: Bool) {
        update(domain) { state in
            if selected {
                state.selectedRecordIDs.insert(id)
                state.includeInFetch = true
            } else {
                state.selectedRecordIDs.remove(id)
            }
        }
        updateStatus()
    }

    public func setAllRecords(in domain: SnapshotDomain, selected: Bool) {
        update(domain) { state in
            state.selectedRecordIDs = selected ? Set(state.records.map(\.id)) : []
            if selected {
                state.includeInFetch = true
            }
        }
        updateStatus()
    }

    public func setRecords(_ ids: [UUID], in domain: SnapshotDomain, selected: Bool) {
        update(domain) { state in
            if selected {
                state.selectedRecordIDs.formUnion(ids)
                state.includeInFetch = true
            } else {
                state.selectedRecordIDs.subtract(ids)
            }
        }
        updateStatus()
    }

    public func setRecommendationIncluded(_ side: RecommendationSide, _ included: Bool) {
        update(.recommendations) { state in
            switch side {
            case .received: state.receivedIncluded = included
            case .given: state.givenIncluded = included
            }
            state.includeInFetch = state.receivedIncluded || state.givenIncluded
        }
        updateStatus()
    }

    public func setSectionText(_ text: String, domain: SnapshotDomain, side: RecommendationSide?) {
        guard let index = domains.firstIndex(where: { $0.domain == domain }) else { return }
        if domain == .recommendations, let side {
            switch side {
            case .received where domains[index].receivedText != text:
                domains[index].receivedText = text
            case .given where domains[index].givenText != text:
                domains[index].givenText = text
            default:
                break
            }
            return
        }
        setBodyText(text, for: domain)
    }

    public func exportSections() -> [ExportedSection] {
        domains.flatMap { state -> [ExportedSection] in
            if state.domain == .recommendations {
                return RecommendationSide.allCases.compactMap { side in
                    guard state.isIncluded(side) else { return nil }
                    return ExportedSection(
                        domain: state.domain,
                        content: state.text(matching: side),
                        title: side.title,
                        summary: side.summary,
                        exportName: side.exportName
                    )
                }
            }
            guard state.includeInFetch else { return [] }
            return [ExportedSection(domain: state.domain, content: state.bodyText)]
        }
    }

    public func setBodyText(_ text: String, for domain: SnapshotDomain) {
        guard let index = domains.firstIndex(where: { $0.domain == domain }) else { return }
        guard domains[index].bodyText != text else { return }
        var state = domains[index]
        state.bodyText = text
        domains[index] = state
    }

    public func focusSelection() {
        guard let state = selectedState else { return }
        if let selectedRecordID, state.records.contains(where: { $0.id == selectedRecordID }) {
            return
        }
        selectedRecordID = state.records.first?.id
    }

    public func fetchAll() {
        do {
            token = try TokenSanitizer.sanitize(token)
        } catch {
            alert = AppAlert(title: "Access token", message: error.localizedDescription, showsTokenButton: true)
            isShowingTokenSheet = true
            notify()
            return
        }
        startFetch(SnapshotDomain.allCases)
    }

    public func fetchButtonPressed() {
        fetchAll()
    }

    public func refetch(_ domain: SnapshotDomain) {
        guard !isFetching else { return }
        setIncluded(domain, true)
        startFetch([domain])
    }

    public func stopFetching() {
        fetchTask?.cancel()
    }

    public func export(_ format: ExportFormat) {
        prepareExport?()
        let sections = exportSections()
        let meaningful = sections.filter {
            !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard !meaningful.isEmpty else {
            alert = AppAlert(
                title: "Nothing to export",
                message: "Turn on at least one section that has text."
            )
            notify()
            return
        }
        let exportedAt = Date()
        let text: String
        switch format {
        case .json:
            text = ExportText.json(ExportText.structured(sections: meaningful, exportedAt: exportedAt))
        case .yaml:
            text = ExportText.yaml(ExportText.structured(sections: meaningful, exportedAt: exportedAt))
        case .markdown:
            text = ExportText.markdown(sections: meaningful, exportedAt: exportedAt)
        }
        switch ExportPanel.write(text: text, format: format) {
        case .saved(let url):
            statusMessage = "Exported \(meaningful.count) sections to \(url.lastPathComponent)."
        case .cancelled:
            break
        case .failed(let message):
            alert = AppAlert(title: "Could not export", message: message)
        }
        notify()
    }

    public func copySelectedRecord() {
        guard let record = selectedRecord else { return }
        let text = JSONValue.object(record.fields).jsonText(pretty: true)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        statusMessage = "Copied this record as JSON."
        notify()
    }

    private func makeExportDocument() -> ExportDocument {
        let inputs = domains.map { state in
            DomainExportInput(
                domain: state.domain,
                include: state.includeInFetch,
                records: state.records,
                selectedIDs: state.selectedRecordIDs
            )
        }
        return ExportDocument.make(from: inputs, exportedAt: Date())
    }

    private func startFetch(_ targets: [SnapshotDomain]) {
        fetchGeneration += 1
        let generation = fetchGeneration
        fetchTask?.cancel()
        let token = token
        isFetching = true
        fetchGoal = targets.count
        fetchFinished = 0
        log("Fetch started, \(targets.count) sections")
        updateStatus()
        fetchTask = Task {
            await runFetch(targets, token: token, generation: generation)
            guard generation == self.fetchGeneration else { return }
            let stopped = Task.isCancelled
            isFetching = false
            fetchTask = nil
            if stopped {
                log("Fetch stopped")
            } else {
                let records = domains.reduce(0) { $0 + $1.records.count }
                let failed = domains.filter { $0.phase == .failed }.count
                log("Fetch finished, \(records) records, \(failed) sections failed")
            }
            updateStatus()
        }
    }

    private func runFetch(_ targets: [SnapshotDomain], token: String, generation: Int) async {
        let limit = 3
        var iterator = targets.makeIterator()
        await withTaskGroup(of: Void.self) { group in
            func enqueue() {
                guard let domain = iterator.next() else { return }
                group.addTask {
                    await self.fetchOne(domain, token: token, generation: generation)
                }
            }
            for _ in 0..<limit {
                enqueue()
            }
            while await group.next() != nil {
                if Task.isCancelled { break }
                enqueue()
            }
            if Task.isCancelled {
                group.cancelAll()
            }
        }
    }

    private func fetchOne(_ domain: SnapshotDomain, token: String, generation: Int) async {
        defer {
            if generation == fetchGeneration {
                fetchFinished += 1
                updateStatus()
            }
        }
        guard generation == fetchGeneration else { return }
        update(domain) { state in
            state.phase = .fetching
            state.lastError = nil
            state.warning = nil
            state.records = []
            state.selectedRecordIDs = []
            state.pagesFetched = 0
            state.bodyText = ""
            state.receivedText = ""
            state.givenText = ""
        }
        log("\(domain.title): started")
        updateStatus()
        do {
            for try await event in client.snapshots(for: domain, token: token) {
                guard generation == fetchGeneration else { return }
                switch event {
                case .page(let records, let page):
                    update(domain) { state in
                        state.records.append(contentsOf: records)
                        state.selectedRecordIDs.formUnion(records.map(\.id))
                        state.pagesFetched = page
                    }
                    log("\(domain.title): page \(page), \(domains.first { $0.domain == domain }?.records.count ?? 0) records")
                case .warning(let message):
                    update(domain) { $0.warning = message }
                    log("\(domain.title): \(message)")
                }
                updateStatus()
            }
            guard generation == fetchGeneration else { return }
            let records = domains.first { $0.domain == domain }?.records ?? []
            let texts = await renderedTexts(for: domain, records: records)
            guard generation == fetchGeneration else { return }
            update(domain) { state in
                state.phase = .loaded
                state.bodyText = texts.body
                state.receivedText = texts.received
                state.givenText = texts.given
            }
            if domain == .recommendations {
                let received = records.filter(RecommendationSide.received.matches).count
                log("Recommendations: finished with \(received) received, \(records.count - received) given")
            } else {
                log(records.isEmpty ? "\(domain.title): no records" : "\(domain.title): finished with \(records.count) records")
            }
        } catch is CancellationError {
            guard generation == fetchGeneration else { return }
            let records = domains.first { $0.domain == domain }?.records ?? []
            let texts = await renderedTexts(for: domain, records: records)
            guard generation == fetchGeneration else { return }
            update(domain) { state in
                if state.phase == .fetching {
                    state.phase = records.isEmpty ? .idle : .loaded
                }
                state.bodyText = texts.body
                state.receivedText = texts.received
                state.givenText = texts.given
            }
            log("\(domain.title): cancelled")
        } catch let error as LinkedInError {
            guard generation == fetchGeneration else { return }
            let records = domains.first { $0.domain == domain }?.records ?? []
            let texts = await renderedTexts(for: domain, records: records)
            guard generation == fetchGeneration else { return }
            update(domain) { state in
                state.lastError = error.userMessage
                state.phase = records.isEmpty ? .failed : .loaded
                state.bodyText = texts.body
                state.receivedText = texts.received
                state.givenText = texts.given
            }
            log("\(domain.title): \(error.userMessage)")
            if case .unauthorized = error, alert == nil {
                alert = AppAlert(title: "LinkedIn did not accept the token", message: error.userMessage, showsTokenButton: true)
                stopFetching()
            } else if case .invalidToken = error, alert == nil {
                alert = AppAlert(title: "Access token", message: error.userMessage, showsTokenButton: true)
                stopFetching()
            }
        } catch {
            guard generation == fetchGeneration else { return }
            let records = domains.first { $0.domain == domain }?.records ?? []
            let texts = await renderedTexts(for: domain, records: records)
            guard generation == fetchGeneration else { return }
            update(domain) { state in
                state.lastError = error.localizedDescription
                state.phase = records.isEmpty ? .failed : .loaded
                state.bodyText = texts.body
                state.receivedText = texts.received
                state.givenText = texts.given
            }
            log("\(domain.title): \(error.localizedDescription)")
        }
    }

    private func renderedTexts(for domain: SnapshotDomain, records: [SnapshotRecord]) async -> (body: String, received: String, given: String) {
        guard domain == .recommendations else {
            return (await renderedBody(records), "", "")
        }
        async let received = renderedBody(records.filter(RecommendationSide.received.matches))
        async let given = renderedBody(records.filter(RecommendationSide.given.matches))
        return await ("", received, given)
    }

    private func renderedBody(_ records: [SnapshotRecord]) async -> String {
        guard !records.isEmpty else { return "" }
        return await Task.detached(priority: .userInitiated) {
            SectionText.render(records)
        }.value
    }

    private func log(_ message: String) {
        sessionLogs.append(SessionLogEntry(time: Date(), message: message))
    }

    private func update(_ domain: SnapshotDomain, _ body: (inout DomainState) -> Void) {
        guard let index = domains.firstIndex(where: { $0.domain == domain }) else { return }
        var state = domains[index]
        body(&state)
        domains[index] = state
    }

    private func updateStatus() {
        if isFetching {
            let active = domains.filter { $0.phase == .fetching }.prefix(2).map(\.domain.title)
            let names = active.isEmpty ? "" : " · \(active.joined(separator: ", "))"
            statusMessage = "Fetching \(fetchFinished) of \(fetchGoal)\(names)"
        } else {
            let fetchedRecords = domains.reduce(0) { $0 + $1.records.count }
            let failed = domains.filter { $0.phase == .failed }.count
            if fetchedRecords == 0 && failed == 0 {
                statusMessage = "Press Fetch to download every section. Nothing is saved until you export."
            } else {
                var parts = ["\(fetchedRecords) records fetched", "\(exportRecordCount) included"]
                if failed > 0 {
                    parts.append("\(failed) failed")
                }
                statusMessage = parts.joined(separator: " · ")
            }
        }
        notify()
    }

    private func notify() {
        guard !notifyScheduled else { return }
        notifyScheduled = true
        Task { @MainActor in
            self.notifyScheduled = false
            await self.onChange?()
        }
    }
}
