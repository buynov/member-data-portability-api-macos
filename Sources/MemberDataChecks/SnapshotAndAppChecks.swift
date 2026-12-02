import Foundation
import MemberDataApp
import MemberDataCore

func domainCatalog() throws {
    let presets: [SectionPreset: Set<String>] = [
        .profile: [
            "PROFILE", "PROFILE_SUMMARY", "POSITIONS", "EDUCATION", "SKILLS", "LANGUAGES",
            "CERTIFICATIONS", "COURSES", "PROJECTS", "HONORS", "PUBLICATIONS", "PATENTS",
            "TEST_SCORES", "ORGANIZATIONS", "VOLUNTEERING_EXPERIENCES", "CAUSES_YOU_CARE_ABOUT",
        ],
        .network: [
            "CONNECTIONS", "CONTACTS", "MEMBER_FOLLOWING", "COMPANY_FOLLOWS", "INVITATIONS",
            "ENDORSEMENTS", "RECOMMENDATIONS", "GROUPS", "EVENTS", "INBOX", "PREMIUM_NOTES",
        ],
        .activity: [
            "MEMBER_SHARE_INFO", "INSTANT_REPOSTS", "ALL_COMMENTS", "ALL_LIKES", "ALL_VOTES",
            "ARTICLES", "ACTOR_SAVE_ITEM", "SEARCHES", "RICH_MEDIA",
        ],
        .career: [
            "JOB_APPLICATIONS", "JOB_POSTINGS", "JOB_SEEKER_PREFERENCES", "SAVED_JOBS",
            "SAVED_JOB_ALERTS", "JOB_APPLICANT_SAVED_ANSWERS", "TALENT_QUESTION_SAVED_RESPONSE",
            "EASYAPPLY_BLOCKING", "LEARNING", "LEARNING_COACH_AI_TAKEOUT", "LEARNING_COACH_INBOX",
            "LEARNING_ROLEPLAY_INBOX",
        ],
        .account: [
            "REGISTRATION", "EMAIL_ADDRESSES", "PHONE_NUMBERS", "LOGIN", "ACCOUNT_HISTORY",
            "SECURITY_CHALLENGE_PIPE", "IDENTITY_CREDENTIALS_AND_ASSETS", "TRUSTED_GRAPH",
            "ADS_CLICKED", "ADS_LAN", "AD_TARGETING", "INFERENCE_TAKEOUT", "RECEIPTS",
            "RECEIPTS_LBP", "MARKETPLACE_ENGAGEMENTS", "MARKETPLACE_PROVIDERS",
            "MARKETPLACE_OPPORTUNITIES", "REVIEWS",
        ],
    ]
    for (preset, names) in presets {
        let actual = Set(SnapshotDomain.allCases.filter { $0.sectionPreset == preset }.map(\.rawValue))
        try check(actual == names, "\(preset.title) preset drifted")
    }
    try check(SectionPreset.allCases.map(\.title) == ["All", "Profile", "Network", "Activity", "Career", "Account"])

    let groups: [DomainGroup: Int] = [
        .profile: 17, .network: 9, .activity: 8, .messages: 2, .jobs: 8,
        .learning: 4, .account: 8, .ads: 4, .purchases: 2, .marketplace: 4,
    ]
    let grouped = Dictionary(grouping: SnapshotDomain.allCases, by: \.group).mapValues(\.count)
    for (group, count) in groups {
        try check(grouped[group] == count, "\(group.title) group count")
    }
    try check(SnapshotDomain.richMedia.group == .profile)
    try check(SnapshotDomain.richMedia.sectionPreset == .activity)
    try check(SnapshotDomain.inbox.group == .messages)
    try check(SnapshotDomain.inbox.sectionPreset == .network)

    let sensitive: Set<String> = [
        "CONTACTS", "SEARCHES", "INBOX", "PREMIUM_NOTES", "JOB_APPLICANT_SAVED_ANSWERS",
        "TALENT_QUESTION_SAVED_RESPONSE", "EASYAPPLY_BLOCKING", "LEARNING_COACH_AI_TAKEOUT",
        "LEARNING_COACH_INBOX", "LEARNING_ROLEPLAY_INBOX", "EMAIL_ADDRESSES", "PHONE_NUMBERS",
        "LOGIN", "ACCOUNT_HISTORY", "SECURITY_CHALLENGE_PIPE", "IDENTITY_CREDENTIALS_AND_ASSETS",
        "TRUSTED_GRAPH", "ADS_CLICKED", "ADS_LAN", "AD_TARGETING", "INFERENCE_TAKEOUT",
        "RECEIPTS", "RECEIPTS_LBP",
    ]
    try check(Set(SnapshotDomain.allCases.filter(\.isSensitive).map(\.rawValue)) == sensitive)
    try check(SnapshotDomain.allCases.allSatisfy { !$0.title.isEmpty && !$0.summary.isEmpty })
    try check(SnapshotDomain.inbox.matches("  "))
    try check(SnapshotDomain.inbox.matches("inbox"))
    try check(SnapshotDomain.learningCoachInbox.matches("chatbot"))
    try check(!SnapshotDomain.profile.matches("not-a-section"))

    try check(RetryPolicy.live.delayNanoseconds(1) == 1_000_000_000)
    try check(RetryPolicy.live.delayNanoseconds(2) == 2_000_000_000)
    try check(RetryPolicy.live.delayNanoseconds(3) == 4_000_000_000)
    try check(RetryPolicy.live.delayNanoseconds(4) == 8_000_000_000)
    try check(RetryPolicy.live.delayNanoseconds(5) == 8_000_000_000)
    try check(HTTPResponse(status: 429, headers: ["Retry-After": "1"], body: Data()).header("retry-after") == "1")

    try check(LinkedInError.unauthorized("").userMessage.contains("r_dma_portability_self_serve"))
    try check(LinkedInError.forbidden("").userMessage.contains("Member Data Portability"))
    try check(LinkedInError.nonexistentVersion("").userMessage.contains("202312"))
    try check(LinkedInError.rateLimited("").userMessage.contains("rate-limited"))
}

func snapshotFailuresAndShapes() async throws {
    let invalid = ScriptedTransport(scripts: Array<(Int, String)>())
    let invalidClient = LinkedInClient(transport: invalid, retry: .immediate)
    do {
        _ = try await collect(invalidClient.snapshots(for: .profile, token: "one two"))
        try check(false, "expected the token to be rejected")
    } catch let error as LinkedInError {
        guard case .invalidToken = error else { throw CheckFailure("expected invalidToken, got \(error)") }
    }
    try check(invalid.urls.isEmpty)

    try await expectStatus(403, body: "{}", error: { if case .forbidden = $0 { return true }; return false })
    try await expectStatus(426, body: #"{"message":"nonexistent version"}"#, error: { if case .nonexistentVersion = $0 { return true }; return false })
    try await expectStatus(
        400,
        body: #"{"code":"INVALID","message":"The following domain is not supported"}"#,
        error: { if case .http(400, let message) = $0 { return message.contains("not supported") }; return false }
    )
    try await expectStatus(404, body: #"{"message":"Not found"}"#, error: { if case .http(404, _) = $0 { return true }; return false })

    let serverError = ScriptedTransport(scripts: Array(repeating: (500, #"{"message":"unavailable"}"#), count: 4))
    let failing = LinkedInClient(transport: serverError, retry: .immediate)
    do {
        _ = try await collect(failing.snapshots(for: .profile, token: "token"))
        try check(false, "expected the server error to surface")
    } catch let error as LinkedInError {
        guard case .http(500, let message) = error, message.contains("unavailable") else {
            throw CheckFailure("expected HTTP 500, got \(error)")
        }
    }
    try check(serverError.urls.count == 4)

    let recovered = ScriptedTransport(scripts: [
        (500, #"{"message":"unavailable"}"#),
        (200, #"{"elements":[{"snapshotData":[{"Name":"Ada"}]}]}"#),
    ])
    let recoveredClient = LinkedInClient(transport: recovered, retry: .immediate)
    let recoveredPage = try await collect(recoveredClient.snapshots(for: .skills, token: "token"))
    try check(field(recoveredPage.records[0], "Name") == "Ada")
    try check(recovered.headers["Content-Type"] == "application/json")

    let flaky = FlakyTransport(failures: 2)
    let flakyClient = LinkedInClient(transport: flaky, retry: .immediate)
    let flakyPage = try await collect(flakyClient.snapshots(for: .skills, token: "token"))
    try check(flakyPage.records.count == 1)
    try check(flakyPage.warnings.count == 1)
    try check(flaky.calls == 4)

    let objectRow = #"{"elements":[{"snapshotData":{"Company Name":"Microsoft"}}]}"#
    let objectFetched = try await collect(LinkedInClient(transport: ScriptedTransport(scripts: [(200, objectRow)]), retry: .immediate).snapshots(for: .positions, token: "token"))
    try check(field(objectFetched.records[0], "Company Name") == "Microsoft")

    let scalarRow = #"{"elements":[{"snapshotData":["plain"]}]}"#
    let scalarFetched = try await collect(LinkedInClient(transport: ScriptedTransport(scripts: [(200, scalarRow)]), retry: .immediate).snapshots(for: .articles, token: "token"))
    try check(scalarFetched.records[0].fields[0].key == "Value")
    try check(scalarFetched.records[0].fields[0].value == .string("plain"))

    let singleElement = #"{"elements":{"snapshotData":[{"A":"b"}]}}"#
    let singleFetched = try await collect(LinkedInClient(transport: ScriptedTransport(scripts: [(200, singleElement)]), retry: .immediate).snapshots(for: .articles, token: "token"))
    try check(field(singleFetched.records[0], "A") == "b")

    let declaredEmpty = #"{"message":"No data found for this memberId"}"#
    let emptyFetched = try await collect(LinkedInClient(transport: ScriptedTransport(scripts: [(200, declaredEmpty)]), retry: .immediate).snapshots(for: .events, token: "token"))
    try check(emptyFetched.records.isEmpty)
    try check(emptyFetched.warnings.isEmpty)

    let noRows = #"{"elements":[{"snapshotData":[]}]}"#
    let noRowsTransport = ScriptedTransport(scripts: [(200, noRows)])
    let noRowsFetched = try await collect(LinkedInClient(transport: noRowsTransport, retry: .immediate).snapshots(for: .events, token: "token"))
    try check(noRowsFetched.records.isEmpty)
    try check(noRowsFetched.warnings.isEmpty)
    try check(noRowsTransport.urls.count == 1)

    let unrecognizedBody = #"{"elements":[{"snapshotDomain":"PROFILE"}]}"#
    let unrecognizedTransport = ScriptedTransport(scripts: [(200, unrecognizedBody)])
    let unrecognized = try await collect(LinkedInClient(transport: unrecognizedTransport, retry: .immediate).snapshots(for: .profile, token: "token"))
    try check(unrecognized.records.isEmpty)
    try check(unrecognized.warnings.count == 1)
    try check(unrecognized.warnings[0].contains("snapshot rows"))
    try check(unrecognizedTransport.urls.count == 1)

    let paged = #"{"elements":[{"snapshotData":[{"N":"1"}]}],"paging":{"start":4,"links":[]}}"#
    let pagedTransport = ScriptedTransport(scripts: [(200, paged)])
    _ = try await collect(LinkedInClient(transport: pagedTransport, retry: .immediate).snapshots(for: .profile, token: "token"))
    try check(pagedTransport.urls.count == 2)
    try check(pagedTransport.urls[1].absoluteString.contains("start=5"))

    let wrongPath = #"{"elements":[{"snapshotData":[{"N":"1"}]}],"paging":{"links":[{"rel":"next","href":"https://api.linkedin.com/v2/memberSnapshotData"}]}}"#
    let wrongPathFetched = try await collect(LinkedInClient(transport: ScriptedTransport(scripts: [(200, wrongPath)]), retry: .immediate).snapshots(for: .profile, token: "token"))
    try check(wrongPathFetched.records.count == 1)
    try check(wrongPathFetched.warnings.count == 1)

    let repeatedURL = #"{"elements":[{"snapshotData":[{"N":"1"}]}],"paging":{"links":[{"rel":"next","href":"/rest/memberSnapshotData?q=criteria&domain=PROFILE"}]}}"#
    let repeatedTransport = ScriptedTransport(scripts: [(200, repeatedURL)])
    let repeatedFetched = try await collect(LinkedInClient(transport: repeatedTransport, retry: .immediate).snapshots(for: .profile, token: "token"))
    try check(repeatedFetched.warnings.count == 1)
    try check(repeatedTransport.urls.count == 1)

    let webPage = ScriptedTransport(scripts: [(200, "<html>denied</html>")])
    do {
        _ = try await collect(LinkedInClient(transport: webPage, retry: .immediate).snapshots(for: .profile, token: "token"))
        try check(false, "expected a decode error")
    } catch let error as LinkedInError {
        guard case .decoding(let message) = error, message.contains("web page") else {
            throw CheckFailure("expected a web page decode error, got \(error)")
        }
    }
}

@MainActor
func exportKeepsStoredTypes() throws {
    let model = AppModel()
    guard let profile = model.domains.firstIndex(where: { $0.domain == .profile }) else {
        throw CheckFailure("Profile section missing")
    }
    model.domains[profile].records = [
        SnapshotRecord(fields: [
            JSONField(key: "Zip Code", value: .string("94086")),
            JSONField(key: "Headline", value: .string("true")),
            JSONField(key: "Note", value: .string(#"{"City":"Sofia"}"#)),
            JSONField(key: "Years", value: .number("10")),
            JSONField(key: "Active", value: .bool(false)),
            JSONField(key: "Maiden Name", value: .string("")),
            JSONField(key: "Meta", value: .object([JSONField(key: "City", value: .string("Sofia"))])),
        ]),
    ]
    guard let skills = model.domains.firstIndex(where: { $0.domain == .skills }) else {
        throw CheckFailure("Skills section missing")
    }
    model.domains[skills].includeInFetch = false
    model.domains[skills].records = [
        SnapshotRecord(fields: [JSONField(key: "Name", value: .string("Swift"))]),
    ]
    guard let recommendations = model.domains.firstIndex(where: { $0.domain == .recommendations }) else {
        throw CheckFailure("Recommendations section missing")
    }
    model.domains[recommendations].records = [
        SnapshotRecord(fields: [
            JSONField(key: "First Name", value: .string("Ada")),
            JSONField(key: "Status", value: .string("VISIBLE")),
        ]),
        SnapshotRecord(fields: [
            JSONField(key: "First Name", value: .string("Grace")),
            JSONField(key: "Text", value: .string("Well done")),
        ]),
    ]

    let document = model.exportDocument(exportedAt: Date(timeIntervalSince1970: 1_577_937_845))
    try check(document.domains.map(\.exportName) == ["PROFILE", "RECOMMENDATIONS"])
    let fields = document.domains[0].records[0].fields
    try check(fields.map(\.key) == ["Zip Code", "Headline", "Note", "Years", "Active", "Meta"])
    try check(fields[0].value == .string("94086"))
    try check(fields[1].value == .string("true"))
    try check(fields[2].value == .string(#"{"City":"Sofia"}"#))
    try check(fields[3].value == .number("10"))
    try check(fields[4].value == .bool(false))
    guard case .object(let meta) = fields[5].value else {
        throw CheckFailure("Meta should stay an object")
    }
    try check(meta.first?.value == .string("Sofia"))

    let json = ExportText.json(document)
    let parsed = try JSONParser.parse(Data(json.utf8))
    guard case .object(let root) = parsed,
          case .object(let domains) = root.first(where: { $0.key == "domains" })?.value,
          case .array(let profiles) = domains.first(where: { $0.key == "PROFILE" })?.value,
          case .object(let profileFields) = profiles.first
    else {
        throw CheckFailure("JSON shape")
    }
    try check(profileFields.first { $0.key == "Zip Code" }?.value == .string("94086"))
    try check(profileFields.first { $0.key == "Headline" }?.value == .string("true"))
    try check(profileFields.contains { $0.key == "Maiden Name" } == false)
    try check(domains.map(\.key) == ["PROFILE", "RECOMMENDATIONS"])
    guard case .array(let recommendations) = domains.first(where: { $0.key == "RECOMMENDATIONS" })?.value else {
        throw CheckFailure("Recommendations missing")
    }
    try check(recommendations.count == 2)

    let yaml = ExportText.yaml(document)
    try check(yaml.contains("\"Zip Code\": \"94086\""))
    try check(yaml.contains("\"Headline\": \"true\""))
    try check(!yaml.contains("Maiden Name"))
    try check(yaml.contains("\"RECOMMENDATIONS\""))
    try check(yaml.contains("Well done"))
    try check(!yaml.contains("RECOMMENDATIONS_GIVEN"))
    try check(!yaml.contains("RECOMMENDATIONS_RECEIVED"))
}

@MainActor
func appModelFiltersAndFetch() async throws {
        let model = AppModel()
        try check(model.domains.count == SnapshotDomain.allCases.count)
        try check(model.domains.allSatisfy(\.includeInFetch))
        try check(model.exportRecordCount == 0)

        model.token = "one two"
        model.fetchAll()
        try check(model.alert?.title == "Access token")
        try check(!model.isFetching)
        try check(model.sessionLogs.isEmpty)
        model.alert = nil

        let record = SnapshotRecord(fields: [JSONField(key: "Name", value: .string("Ada"))])
        guard let index = model.domains.firstIndex(where: { $0.domain == .skills }) else {
            throw CheckFailure("Skills section missing")
        }
        model.domains[index].records = [record]
        model.domains[index].selectedRecordIDs = []
        model.domains[index].includeInFetch = false
        model.setIncluded(.skills, true)
        try check(model.domains[index].selectedRecordIDs == [record.id])
        model.setRecord(record.id, in: .skills, selected: false)
        try check(model.domains[index].selectedRecordIDs.isEmpty)
        try check(model.domains[index].includeInFetch)
        model.setAllRecords(in: .skills, selected: true)
        try check(model.domains[index].selectedRecordIDs == [record.id])
        model.setRecords([record.id], in: .skills, selected: false)
        try check(model.domains[index].selectedRecordIDs.isEmpty)

        model.setBodyText("Name: Ada", for: .skills)
        try check(model.exportRecordCount == 1)
        guard let recommendations = model.domains.firstIndex(where: { $0.domain == .recommendations }) else {
            throw CheckFailure("Recommendations section missing")
        }
        model.domains[recommendations].bodyText = "First Name: Ada\nStatus: VISIBLE"
        try check(model.exportRecordCount == 2)
        let exported = model.exportSections().filter { $0.domain == .recommendations }
        try check(exported.map(\.title) == ["Recommendations"])
        try check(exported.first?.content.contains("Status: VISIBLE") == true)
        model.domains[recommendations].bodyText = ""
        model.setIncluded(.skills, false)
        try check(model.exportRecordCount == 0)
        model.domainFilter = .included
        try check(!model.visibleStates(in: .profile).contains { $0.domain == .skills })
        model.domainFilter = .withData
        try check(model.visibleStates(in: .profile).contains { $0.domain == .skills })
        model.domains[index].phase = .failed
        model.domainFilter = .failed
        try check(model.visibleStates(in: .profile).map(\.domain) == [.skills])
        model.domainFilter = .all
        model.domainSearch = "chatbot"
        try check(model.visibleStates(in: .learning).map(\.domain) == [.learningCoachAITakeout, .learningCoachInbox])
        model.domainSearch = ""
        model.selectedRecordID = UUID()
        model.selectedDomain = SnapshotDomain.skills.rawValue
        model.focusSelection()
        try check(model.selectedRecordID == record.id)

        let body = #"{"elements":[{"snapshotData":[{"Name":"Swift"}]}]}"#
        let transport = ScriptedTransport(scripts: [(200, body)])
        model.client = LinkedInClient(transport: transport, maxPages: 3, retry: .immediate)
        model.token = "token"
        model.refetch(.skills)
        let deadline = Date().addingTimeInterval(8)
        while Date() < deadline, model.isFetching || !model.sessionLogs.contains(where: { $0.message.hasPrefix("Fetch finished") }) {
            try await Task.sleep(for: .milliseconds(20))
        }
        try check(!model.isFetching, model.sessionLogs.map(\.message).joined(separator: " | "))
        try check(model.domains[index].phase == .loaded)
        try check(model.domains[index].records.count == 1)
        try check(model.domains[index].bodyText.contains("Name: Swift"))
        try check(model.exportRecordCount == 1)
        try check(model.statusMessage == "1 records fetched · 1 included")
        try check(model.sessionLogs.contains { $0.message == "Skills: finished with 1 records" })
        try check(transport.urls.count == 2)

        let rejected = ScriptedTransport(scripts: [(401, #"{"message":"Invalid access token"}"#)])
        model.client = LinkedInClient(transport: rejected, retry: .immediate)
        model.refetch(.inbox)
        let rejectedDeadline = Date().addingTimeInterval(8)
        while Date() < rejectedDeadline, model.isFetching {
            try await Task.sleep(for: .milliseconds(20))
        }
        let inbox = model.domains.first { $0.domain == .inbox }
        try check(inbox?.phase == .failed)
        try check(inbox?.lastError?.contains("Invalid access token") == true)
        try check(model.alert?.showsTokenButton == true)
        try check(!model.isFetching)
        try check(rejected.urls.count == 1)
}

@MainActor
func incompleteFetchesStayVisible() async throws {
    let first = #"{"elements":[{"snapshotData":[{"Name":"Ada"}]}],"paging":{"start":0,"links":[{"rel":"next","href":"/rest/memberSnapshotData?q=criteria&domain=SKILLS&start=1"}]}}"#
    let failure = (500, #"{"message":"unavailable"}"#)
    let transport = ScriptedTransport(scripts: [(200, first), failure, failure, failure, failure])
    let model = AppModel()
    model.token = "token"
    model.client = LinkedInClient(transport: transport, retry: .immediate)
    model.refetch(.skills)
    let deadline = Date().addingTimeInterval(8)
    while Date() < deadline, model.isFetching || !model.sessionLogs.contains(where: { $0.message.hasPrefix("Fetch finished") }) {
        try await Task.sleep(for: .milliseconds(20))
    }
    let skills = model.domains.first { $0.domain == .skills }
    try check(skills?.phase == .failed, model.sessionLogs.map(\.message).joined(separator: " | "))
    try check(skills?.records.count == 1)
    try check(skills?.lastError?.contains("unavailable") == true)
    try check(skills?.bodyText.contains("Name: Ada") == true)
    try check(model.statusMessage.contains("failed"))

    let unrecognizedModel = AppModel()
    unrecognizedModel.token = "token"
    unrecognizedModel.client = LinkedInClient(
        transport: ScriptedTransport(scripts: [(200, #"{"elements":[{"snapshotDomain":"PROFILE"}]}"#)]),
        retry: .immediate
    )
    unrecognizedModel.refetch(.profile)
    let unrecognizedDeadline = Date().addingTimeInterval(8)
    while Date() < unrecognizedDeadline, unrecognizedModel.isFetching || !unrecognizedModel.sessionLogs.contains(where: { $0.message.hasPrefix("Fetch finished") }) {
        try await Task.sleep(for: .milliseconds(20))
    }
    let profile = unrecognizedModel.domains.first { $0.domain == .profile }
    try check(profile?.phase == .loaded)
    try check(profile?.records.isEmpty == true)
    try check(profile?.warning?.contains("snapshot rows") == true)
    try check(profile?.lastError == nil)

    let stalled = StallTransport()
    let cancelModel = AppModel()
    cancelModel.token = "token"
    cancelModel.client = LinkedInClient(transport: stalled, maxPages: 3, retry: .immediate)
    cancelModel.refetch(.inbox)
    let started = Date().addingTimeInterval(8)
    while Date() < started, (cancelModel.domains.first { $0.domain == .inbox }?.records.isEmpty != false) {
        try await Task.sleep(for: .milliseconds(20))
    }
    try check(cancelModel.domains.first { $0.domain == .inbox }?.records.count == 1)
    cancelModel.stopFetching()
    let stopped = Date().addingTimeInterval(8)
    while Date() < stopped, cancelModel.isFetching {
        try await Task.sleep(for: .milliseconds(20))
    }
    let inbox = cancelModel.domains.first { $0.domain == .inbox }
    try check(!cancelModel.isFetching)
    try check(inbox?.phase == .loaded)
    try check(inbox?.records.count == 1)
    try check(inbox?.warning == "Download stopped before this section finished.")
    try check(inbox?.lastError == nil)
}

private final class StallTransport: PageTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var callCount = 0

    func get(url: URL, headers: [String: String]) async throws -> HTTPResponse {
        let call: Int = {
            lock.lock()
            defer { lock.unlock() }
            callCount += 1
            return callCount
        }()
        if call == 1 {
            let body = #"{"elements":[{"snapshotData":[{"Name":"Ada"}]}]}"#
            return HTTPResponse(status: 200, headers: [:], body: Data(body.utf8))
        }
        try await Task.sleep(nanoseconds: 30_000_000_000)
        throw CancellationError()
    }
}

private func expectStatus(_ status: Int, body: String, error matches: (LinkedInError) -> Bool) async throws {
    let transport = ScriptedTransport(scripts: [(status, body)])
    let client = LinkedInClient(transport: transport, retry: .immediate)
    do {
        _ = try await collect(client.snapshots(for: .login, token: "token"))
        try check(false, "expected HTTP \(status)")
    } catch let error as LinkedInError {
        try check(matches(error), "unexpected \(error)")
    }
    try check(transport.urls.count == 1)
}

private final class FlakyTransport: PageTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var failures: Int
    private(set) var calls = 0

    init(failures: Int) {
        self.failures = failures
    }

    func get(url: URL, headers: [String: String]) async throws -> HTTPResponse {
        if takeFailure() {
            throw URLError(.cannotConnectToHost)
        }
        let body = #"{"elements":[{"snapshotData":[{"Name":"Ada"}]}]}"#
        return HTTPResponse(status: 200, headers: [:], body: Data(body.utf8))
    }

    private func takeFailure() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        calls += 1
        let shouldFail = failures > 0
        if shouldFail { failures -= 1 }
        return shouldFail
    }
}
