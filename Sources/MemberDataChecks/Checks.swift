import Foundation
import MemberDataCore

struct CheckFailure: Error, CustomStringConvertible {
    var description: String
    init(_ description: String) { self.description = description }
}

func check(_ condition: Bool, _ message: String = "check failed", file: StaticString = #fileID, line: UInt = #line) throws {
    if !condition {
        throw CheckFailure("\(file):\(line): \(message)")
    }
}

func checkThrows<E: Error>(_ type: E.Type, file: StaticString = #fileID, line: UInt = #line, _ body: () throws -> Void) throws {
    do {
        try body()
    } catch is E {
        return
    } catch {
        throw CheckFailure("\(file):\(line): threw \(error), expected \(type)")
    }
    throw CheckFailure("\(file):\(line): expected \(type)")
}

func parserPreservesObjectOrderAndTypes() throws {
    let json = """
    {"paging":{"start":0,"count":10},"elements":[{"snapshotDomain":"PROFILE","snapshotData":[{"Websites":"","First Name":"Tom","Active":true,"Years":2,"Note":null}]}]}
    """
    let value = try JSONParser.parse(Data(json.utf8))
    guard case .object(let fields) = value else {
        throw CheckFailure("Expected an object")
    }
    try check(fields.map(\.key) == ["paging", "elements"])
    guard case .array(let elements) = fields[1].value,
          case .object(let element) = elements[0],
          case .array(let rows) = element.first(where: { $0.key == "snapshotData" })?.value,
          case .object(let row) = rows[0]
    else {
        throw CheckFailure("Unexpected snapshot shape")
    }
    try check(row.map(\.key) == ["Websites", "First Name", "Active", "Years", "Note"])
    try check(row[0].value == .string(""))
    try check(row[1].value == .string("Tom"))
    try check(row[2].value == .bool(true))
    try check(row[3].value == .number("2"))
    try check(row[4].value == .null)
}

func parserUnicodeAndEscapes() throws {
    let json = #"{"text":"line\n\uD83D\uDE00\t\"quoted\""}"#
    let value = try JSONParser.parse(Data(json.utf8))
    guard case .object(let fields) = value, case .string(let text) = fields[0].value else {
        throw CheckFailure("Expected a string")
    }
    try check(text == "line\n😀\t\"quoted\"")
}

func parserKeepsGoingAfterBadUnicodeEscape() throws {
    let json = #"{"name":"Ann\uZZ","note":"hi\uD800there","ok":"yes"}"#
    let value = try JSONParser.parse(Data(json.utf8))
    guard case .object(let fields) = value else {
        throw CheckFailure("Expected an object")
    }
    try check(fields.map { $0.key } == ["name", "note", "ok"])
    guard case .string(let name) = fields[0].value, case .string(let note) = fields[1].value else {
        throw CheckFailure("Expected strings")
    }
    try check(name.contains("Ann"))
    try check(name.contains("ZZ"))
    try check(note.contains("there"))
    try check(fields[2].value == .string("yes"))
}

func parserRejectsTrailingComma() throws {
    try checkThrows(JSONParseError.self) {
        _ = try JSONParser.parse(Data(#"{"a":1,}"#.utf8))
    }
}

func documentedDomainsAreExact() throws {
    let documented: Set<String> = [
        "ADS_CLICKED", "MEMBER_FOLLOWING", "LOGIN", "RICH_MEDIA", "SEARCHES", "INFERENCE_TAKEOUT",
        "ALL_COMMENTS", "CONTACTS", "EVENTS", "RECEIPTS", "AD_TARGETING", "REGISTRATION", "REVIEWS",
        "ARTICLES", "PATENTS", "GROUPS", "COMPANY_FOLLOWS", "INVITATIONS", "PHONE_NUMBERS", "CONNECTIONS",
        "EMAIL_ADDRESSES", "JOB_POSTINGS", "JOB_APPLICATIONS", "JOB_SEEKER_PREFERENCES", "LEARNING", "INBOX",
        "SAVED_JOBS", "SAVED_JOB_ALERTS", "PROFILE", "SKILLS", "POSITIONS", "EDUCATION", "TEST_SCORES",
        "CAUSES_YOU_CARE_ABOUT", "PUBLICATIONS", "PROJECTS", "ORGANIZATIONS", "LANGUAGES", "HONORS",
        "COURSES", "CERTIFICATIONS", "RECOMMENDATIONS", "ENDORSEMENTS", "MEMBER_SHARE_INFO",
        "SECURITY_CHALLENGE_PIPE", "TRUSTED_GRAPH", "MARKETPLACE_ENGAGEMENTS", "MARKETPLACE_PROVIDERS",
        "MARKETPLACE_OPPORTUNITIES", "ACTOR_SAVE_ITEM", "JOB_APPLICANT_SAVED_ANSWERS",
        "TALENT_QUESTION_SAVED_RESPONSE", "PROFILE_SUMMARY", "ALL_LIKES", "ALL_VOTES", "RECEIPTS_LBP",
        "EASYAPPLY_BLOCKING", "LEARNING_COACH_AI_TAKEOUT", "LEARNING_COACH_INBOX", "LEARNING_ROLEPLAY_INBOX",
        "VOLUNTEERING_EXPERIENCES", "ACCOUNT_HISTORY", "INSTANT_REPOSTS", "IDENTITY_CREDENTIALS_AND_ASSETS",
        "ADS_LAN", "PREMIUM_NOTES",
    ]
    try check(documented.count == 66)
    try check(Set(SnapshotDomain.allCases.map(\.rawValue)) == documented)
    try check(SnapshotDomain(rawValue: "VOLUNTEERING") == nil)
    try check(SnapshotDomain(rawValue: "GROUP_POST") == nil)
    try check(SnapshotDomain(rawValue: "GROUP_POSTS") == nil)
    try check(SnapshotDomain(rawValue: "MEMBER_HASHTAG") == nil)
    try check(SnapshotDomain(rawValue: "NAME_CHANGES") == nil)
    try check(SnapshotDomain(rawValue: "SAVED_PEOPLE_SEARCHES") == nil)
    try check(SnapshotDomain(rawValue: "easyapply-blocking") == nil)
    let titles = SnapshotDomain.allCases.map(\.title)
    try check(Set(titles).count == titles.count)
}

func sectionPresetsCoverEveryDomain() throws {
    let counts = Dictionary(grouping: SnapshotDomain.allCases, by: \.sectionPreset).mapValues(\.count)
    try check(counts[.profile] == 16)
    try check(counts[.network] == 11)
    try check(counts[.activity] == 9)
    try check(counts[.career] == 12)
    try check(counts[.account] == 18)
    try check(SnapshotDomain.allCases.allSatisfy { $0.sectionPreset != .all })
}

func tokenSanitizer() throws {
    try check(try TokenSanitizer.sanitize("  Bearer abc.def  ") == "abc.def")
    try check(try TokenSanitizer.sanitize("\"abc\"") == "abc")
    try check(try TokenSanitizer.sanitize("'abc'") == "abc")
    try checkThrows(TokenValidationError.self) { _ = try TokenSanitizer.sanitize("one two") }
    try checkThrows(TokenValidationError.self) { _ = try TokenSanitizer.sanitize("   ") }
}

func singlePageAndProbe() async throws {
    let body = """
    {"elements":[{"snapshotDomain":"PROFILE","snapshotData":[{"Websites":"","First Name":"Tom","Last Name":"Cruise"}]}],"paging":{"start":0,"count":10,"links":[]}}
    """
    let transport = ScriptedTransport(scripts: [(200, body)])
    let client = LinkedInClient(transport: transport, maxPages: 5, retry: .immediate)
    let fetched = try await collect(client.snapshots(for: .profile, token: " secret-token "))
    try check(fetched.records.count == 1)
    try check(fetched.records[0].fields.map { $0.key } == ["Websites", "First Name", "Last Name"])
    try check(fetched.warnings.isEmpty)
    try check(transport.urls.count == 2)
    try check(!transport.urls[0].absoluteString.contains("start="))
    try check(transport.urls[0].absoluteString.contains("domain=PROFILE"))
    try check(transport.urls[0].absoluteString.contains("q=criteria"))
    try check(transport.urls[1].absoluteString.contains("start=1"))
    try check(transport.headers["Authorization"] == "Bearer secret-token")
    try check(transport.headers["Linkedin-Version"] == "202312")
    try check(!transport.urls.contains { $0.absoluteString.contains("secret-token") })
}

func followsNextLinkThenStopsOnNoData() async throws {
    let first = """
    {"elements":[{"snapshotData":[{"First Name":"Ada"}]}],"paging":{"start":0,"links":[{"rel":"next","href":"/rest/memberSnapshotData?q=criteria&domain=PROFILE&start=1"}]}}
    """
    let second = """
    {"elements":[{"snapshotData":[{"First Name":"Grace"}]}],"paging":{"start":1,"links":[]}}
    """
    let transport = ScriptedTransport(scripts: [(200, first), (200, second)])
    let client = LinkedInClient(transport: transport, retry: .immediate)
    let fetched = try await collect(client.snapshots(for: .profile, token: "token"))
    try check(fetched.records.compactMap { field($0, "First Name") } == ["Ada", "Grace"])
    try check(transport.urls.count == 3)
    try check(transport.urls[1].absoluteString.contains("start=1"))
    try check(transport.urls[2].absoluteString.contains("start=2"))
}

func noDataOnFirstPageIsEmpty() async throws {
    let transport = ScriptedTransport(scripts: [(404, #"{"status":404,"message":"No data found for this domain and memberId."}"#)])
    let client = LinkedInClient(transport: transport, retry: .immediate)
    let fetched = try await collect(client.snapshots(for: .inbox, token: "token"))
    try check(fetched.records.isEmpty)
    try check(fetched.warnings.isEmpty)
    try check(transport.urls.count == 1)
}

func laterNoDataKeepsEarlierRecords() async throws {
    let first = #"{"elements":[{"snapshotData":[{"Company Name":"Microsoft"}]}]}"#
    let transport = ScriptedTransport(scripts: [
        (200, first),
        (404, #"{"message":"No data found for this memberId"}"#),
    ])
    let client = LinkedInClient(transport: transport, retry: .immediate)
    let fetched = try await collect(client.snapshots(for: .positions, token: "token"))
    try check(fetched.records.count == 1)
    try check(field(fetched.records[0], "Company Name") == "Microsoft")
}

func unauthorizedDoesNotContinue() async throws {
    let transport = ScriptedTransport(scripts: [(401, #"{"message":"Invalid access token"}"#)])
    let client = LinkedInClient(transport: transport, retry: .immediate)
    do {
        _ = try await collect(client.snapshots(for: .profile, token: "token"))
        try check(false, "expected LinkedIn to reject the token")
    } catch let error as LinkedInError {
        guard case .unauthorized = error else {
            throw CheckFailure("expected unauthorized, got \(error)")
        }
    } catch {
        try check(false, "unexpected error \(error)")
    }
    try check(transport.urls.count == 1)
}

func rateLimitRetries() async throws {
    let body = #"{"elements":[{"snapshotData":[{"First Name":"Tom"}]}]}"#
    let transport = ScriptedTransport(scripts: [
        (429, #"{"message":"Too many requests"}"#, ["Retry-After": "0"]),
        (200, body, [:]),
    ])
    let client = LinkedInClient(transport: transport, retry: .immediate)
    let fetched = try await collect(client.snapshots(for: .profile, token: "token"))
    try check(fetched.records.count == 1)
    try check(transport.urls.count >= 2)
}

func doesNotFollowOffHostNextLink() async throws {
    let body = """
    {"elements":[{"snapshotData":[{"First Name":"Tom"}]}],"paging":{"links":[{"rel":"next","href":"https://evil.example/rest/memberSnapshotData?q=criteria"}]}}
    """
    let transport = ScriptedTransport(scripts: [(200, body)])
    let client = LinkedInClient(transport: transport, retry: .immediate)
    let fetched = try await collect(client.snapshots(for: .profile, token: "token"))
    try check(fetched.records.count == 1)
    try check(transport.urls.count == 1)
    try check(fetched.warnings.count == 1)
}

func sameRowsWithDifferentPagingStop() async throws {
    let first = #"{"elements":[{"snapshotData":[{"First Name":"Ada","Status":"VISIBLE"}]}],"paging":{"start":0,"count":10,"links":[]}}"#
    let second = #"{"elements":[{"snapshotData":[{"Status":"VISIBLE","First Name":"Ada"}]}],"paging":{"start":1,"count":10,"links":[]}}"#
    let transport = ScriptedTransport(scripts: [(200, first), (200, second)])
    let client = LinkedInClient(transport: transport, maxPages: 5, retry: .immediate)
    let fetched = try await collect(client.snapshots(for: .recommendations, token: "token"))
    try check(fetched.records.count == 1)
    try check(field(fetched.records[0], "First Name") == "Ada")
    try check(fetched.warnings.count == 1)
    try check(transport.urls.count == 2)
}

func repeatedPageStops() async throws {
    let body = #"{"elements":[{"snapshotData":[{"First Name":"Tom"}]}]}"#
    let transport = ScriptedTransport { _ in
        HTTPResponse(status: 200, headers: [:], body: Data(body.utf8))
    }
    let client = LinkedInClient(transport: transport, maxPages: 5, retry: .immediate)
    let fetched = try await collect(client.snapshots(for: .profile, token: "token"))
    try check(fetched.records.count == 1)
    try check(fetched.warnings.count == 1)
    try check(transport.urls.count == 2)
}

func pageCap() async throws {
    let transport = ScriptedTransport { url in
        let start = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "start" }?.value ?? "0"
        let next = (Int(start) ?? 0) + 1
        let body = """
        {"elements":[{"snapshotData":[{"N":"\(start)"}]}],"paging":{"start":\(start),"links":[{"rel":"next","href":"/rest/memberSnapshotData?q=criteria&domain=PROFILE&start=\(next)"}]}}
        """
        return HTTPResponse(status: 200, headers: [:], body: Data(body.utf8))
    }
    let client = LinkedInClient(transport: transport, maxPages: 2, retry: .immediate)
    let fetched = try await collect(client.snapshots(for: .profile, token: "token"))
    try check(fetched.records.count == 2)
    try check(transport.urls.count == 2)
    try check(fetched.warnings.count == 1)
}

func exportSelectionOrderAndFormats() throws {
    let kept = SnapshotRecord(id: UUID(), fields: [
        JSONField(key: "First Name", value: .string("Tom")),
        JSONField(key: "Maiden Name", value: .string("")),
        JSONField(key: "Headline", value: .string("A *bold* title")),
        JSONField(key: "Years", value: .number("10")),
        JSONField(key: "Active", value: .bool(false)),
        JSONField(key: "Note", value: .string("Hello\nThere")),
    ])
    let dropped = SnapshotRecord(id: UUID(), fields: [JSONField(key: "First Name", value: .string("Skip"))])
    let position = SnapshotRecord(id: UUID(), fields: [JSONField(key: "Company Name", value: .string("Microsoft"))])
    let document = ExportDocument.make(
        from: [
            DomainExportInput(domain: .positions, include: true, records: [position], selectedIDs: [position.id]),
            DomainExportInput(domain: .profile, include: true, records: [kept, dropped], selectedIDs: [kept.id]),
            DomainExportInput(domain: .skills, include: true, records: [kept], selectedIDs: []),
            DomainExportInput(domain: .inbox, include: false, records: [kept], selectedIDs: [kept.id]),
        ],
        exportedAt: Date(timeIntervalSince1970: 1_577_937_845)
    )
    try check(document.domains.map(\.domain) == [.profile, .positions])
    try check(document.recordCount == 2)

    let json = ExportText.json(document)
    let parsed = try JSONParser.parse(Data(json.utf8))
    guard case .object(let root) = parsed,
          case .object(let domains) = root.first(where: { $0.key == "domains" })?.value
    else {
        throw CheckFailure("JSON shape")
    }
    try check(domains.map(\.key) == ["PROFILE", "POSITIONS"])
    guard case .array(let profiles) = domains[0].value, case .object(let profile) = profiles[0] else {
        throw CheckFailure("Profile records")
    }
    try check(profile.map(\.key) == ["First Name", "Maiden Name", "Headline", "Years", "Active", "Note"])
    try check(profile[1].value == .string(""))
    try check(profile[3].value == .number("10"))
    try check(profile[4].value == .bool(false))

    let markdown = ExportText.markdown(document)
    try check(markdown.contains("## Profile"))
    try check(markdown.contains("## Positions"))
    try check(!markdown.contains("Maiden Name"))
    try check(!markdown.contains("Skip"))
    try check(!markdown.contains("## Inbox"))
    try check(markdown.contains(#"\*bold\*"#))
    try check(markdown.contains("Hello\nThere"))
    try check(markdown.contains("- **Years:** 10"))
    try check(markdown.contains("- **Active:** false"))

    try assertYAML(ExportText.yaml(document), checks: """
    abort('name') unless doc.dig('domains', 'PROFILE', 0, 'First Name') == 'Tom'
    abort('maiden') unless doc.dig('domains', 'PROFILE', 0, 'Maiden Name') == ''
    abort('years') unless doc.dig('domains', 'PROFILE', 0, 'Years') == 10
    abort('active') unless doc.dig('domains', 'PROFILE', 0, 'Active') == false
    abort('note') unless doc.dig('domains', 'PROFILE', 0, 'Note') == "Hello\\nThere"
    abort('company') unless doc.dig('domains', 'POSITIONS', 0, 'Company Name') == 'Microsoft'
    abort('order') unless doc['domains'].keys.to_a == ['PROFILE', 'POSITIONS']
    """)
}

func sectionTextRoundTrip() throws {
    let note = SnapshotRecord(fields: [
        JSONField(key: "First Name", value: .string("Tom")),
        JSONField(key: "Years", value: .number("10")),
        JSONField(key: "Active", value: .bool(false)),
        JSONField(key: "Maiden Name", value: .string("")),
        JSONField(key: "Note", value: .string("Hello\nThere")),
    ])
    let position = SnapshotRecord(fields: [
        JSONField(key: "Company Name", value: .string("Microsoft")),
    ])
    let rendered = SectionText.render([note, position])
    try check(rendered.contains("First Name: Tom"))
    try check(!rendered.contains("Maiden Name"))
    try check(rendered.contains("\n---\n"))
    let parsed = SectionText.parse(rendered)
    try check(parsed.count == 2)
    try check(parsed[0].fields.map { $0.key } == ["First Name", "Years", "Active", "Note"])
    try check(parsed[0].fields[1].value == .number("10"))
    try check(parsed[0].fields[2].value == .bool(false))
    try check(parsed[0].fields[3].value == .string("Hello\nThere"))
    try check(parsed[1].fields[0].value == .string("Microsoft"))
    let prose = SectionText.records(from: "Just a paragraph.")
    try check(prose.count == 1)
    try check(prose[0].fields[0].key == "Text")
}

func assertYAML(_ yaml: String, checks: String) throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("member-data-\(UUID().uuidString).yaml")
    try yaml.write(to: url, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: url) }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/ruby")
    process.arguments = ["-ryaml", "-e", "doc = YAML.load_file('\(url.path)')\n" + checks]
    let pipe = Pipe()
    process.standardError = pipe
    process.standardOutput = pipe
    try process.run()
    process.waitUntilExit()
    if process.terminationStatus != 0 {
        let err = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        throw CheckFailure("Ruby could not read the YAML (\(process.terminationStatus)): \(err)\n\(yaml)")
    }
}

func field(_ record: SnapshotRecord, _ key: String) -> String? {
    guard case .string(let value) = record.fields.first(where: { $0.key == key })?.value else { return nil }
    return value
}

func collect(_ stream: AsyncThrowingStream<FetchEvent, Error>) async throws -> (records: [SnapshotRecord], warnings: [String]) {
    var records: [SnapshotRecord] = []
    var warnings: [String] = []
    for try await event in stream {
        switch event {
        case .page(let page, _):
            records.append(contentsOf: page)
        case .warning(let message):
            warnings.append(message)
        }
    }
    return (records, warnings)
}

final class ScriptedTransport: PageTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var scripts: [(status: Int, body: String, headers: [String: String])]
    private let handler: (@Sendable (URL) -> HTTPResponse)?
    private(set) var urls: [URL] = []
    private(set) var headers: [String: String] = [:]

    init(scripts: [(Int, String, [String: String])]) {
        self.scripts = scripts.map { (status: $0.0, body: $0.1, headers: $0.2) }
        self.handler = nil
    }

    convenience init(scripts: [(Int, String)]) {
        self.init(scripts: scripts.map { ($0.0, $0.1, [:]) })
    }

    init(handler: @escaping @Sendable (URL) -> HTTPResponse) {
        self.scripts = []
        self.handler = handler
    }

    func get(url: URL, headers: [String: String]) async throws -> HTTPResponse {
        nextResponse(url: url, headers: headers)
    }

    private func nextResponse(url: URL, headers: [String: String]) -> HTTPResponse {
        lock.lock()
        defer { lock.unlock() }
        urls.append(url)
        self.headers = headers
        if let handler {
            return handler(url)
        }
        if !scripts.isEmpty {
            let next = scripts.removeFirst()
            return HTTPResponse(status: next.status, headers: next.headers, body: Data(next.body.utf8))
        }
        let body = #"{"message":"No data found for this memberId"}"#
        return HTTPResponse(status: 404, headers: [:], body: Data(body.utf8))
    }
}

@main
struct MemberDataChecksMain {
    static func main() async {
        do {
            try parserPreservesObjectOrderAndTypes()
            try parserUnicodeAndEscapes()
            try parserRejectsTrailingComma()
            try parserKeepsGoingAfterBadUnicodeEscape()
            try documentedDomainsAreExact()
            try sectionPresetsCoverEveryDomain()
            try tokenSanitizer()
            try await singlePageAndProbe()
            try await followsNextLinkThenStopsOnNoData()
            try await noDataOnFirstPageIsEmpty()
            try await laterNoDataKeepsEarlierRecords()
            try await unauthorizedDoesNotContinue()
            try await rateLimitRetries()
            try await doesNotFollowOffHostNextLink()
            try await repeatedPageStops()
            try await sameRowsWithDifferentPagingStop()
            try await pageCap()
            try exportSelectionOrderAndFormats()
            try exportKeepsStoredTypes()
            try sectionTextRoundTrip()
            try jsonEdgesAndEncoding()
            try sectionTextEdges()
            try recommendationStatusSplitsReceivedFromGiven()
            try exportFromSectionText()
            try domainCatalog()
            try await snapshotFailuresAndShapes()
            try await appModelFiltersAndFetch()
            try await incompleteFetchesStayVisible()
            print("All checks passed")
        } catch {
            fputs(String(describing: error) + "\n", stderr)
            Foundation.exit(1)
        }
    }
}
