import AppKit
import MemberDataApp
import MemberDataCore

func jsonEdgesAndEncoding() throws {
    let emptyObject = try JSONParser.parse(Data("{}".utf8))
    try check(emptyObject == .object([]))
    let emptyArray = try JSONParser.parse(Data("[]".utf8))
    try check(emptyArray == .array([]))

    let duplicate = try JSONParser.parse(Data(#"{"b":1,"a":2,"b":3}"#.utf8))
    guard case .object(let fields) = duplicate else { throw CheckFailure("Expected an object") }
    try check(fields.map(\.key) == ["b", "a"])
    try check(fields[0].value == .number("3"))

    let bom = try JSONParser.parse(Data("\u{FEFF}true".utf8))
    try check(bom == .bool(true))
    try check(try JSONParser.parse(Data("1.5e-2".utf8)) == .number("1.5e-2"))
    try check(try JSONParser.parse(Data("-0".utf8)) == .number("-0"))

    try checkThrows(JSONParseError.self) { _ = try JSONParser.parse(Data([0xFF])) }
    try checkThrows(JSONParseError.self) { _ = try JSONParser.parse(Data("<html>".utf8)) }
    try checkThrows(JSONParseError.self) { _ = try JSONParser.parse(Data("true false".utf8)) }
    try checkThrows(JSONParseError.self) { _ = try JSONParser.parse(Data("".utf8)) }
    try checkThrows(JSONParseError.self) { _ = try JSONParser.parse(Data("01".utf8)) }
    try checkThrows(JSONParseError.self) { _ = try JSONParser.parse(Data("1.".utf8)) }
    try checkThrows(JSONParseError.self) { _ = try JSONParser.parse(Data("\"\n\"".utf8)) }
    try checkThrows(JSONParseError.self) { _ = try JSONParser.parse(Data(#""\q""#.utf8)) }
    try checkThrows(JSONParseError.self) { _ = try JSONParser.parse(Data("[1,]".utf8)) }
    try checkThrows(JSONParseError.self) { _ = try JSONParser.parse(Data("{1:2}".utf8)) }

    let nested = JSONValue.object([
        JSONField(key: "Note", value: .string("a\nb")),
        JSONField(key: "Count", value: .number("2")),
        JSONField(key: "Tags", value: .array([.string("x")])),
    ])
    let pretty = nested.jsonText(pretty: true)
    let compact = nested.jsonText(pretty: false)
    try check(try JSONParser.parse(Data(pretty.utf8)) == nested)
    try check(try JSONParser.parse(Data(compact.utf8)) == nested)
    try check(JSONValue.number("nope").jsonText() == "\"nope\"")
    try check(JSONValue.null.isBlank)
    try check(JSONValue.string(" \n ").isBlank)
    try check(!JSONValue.bool(false).isBlank)
    try check(!JSONValue.number("0").isBlank)
    try check(JSONValue.array([.string("Ada"), .bool(true)]).searchText == "Ada true")

    try check(try TokenSanitizer.sanitize("bearer abc") == "abc")
    try check(try TokenSanitizer.sanitize("\"Bearer 'quoted'\"") == "'quoted'")
    try check(try TokenSanitizer.sanitize("bearerToken") == "bearerToken")
    try checkThrows(TokenValidationError.self) { _ = try TokenSanitizer.sanitize("\"\"") }
    try check(try TokenSanitizer.sanitize("'ab") == "'ab")
}

func recommendationStatusSplitsReceivedFromGiven() throws {
    let received = SnapshotRecord(fields: [
        JSONField(key: "First Name", value: .string("Ada")),
        JSONField(key: "Status", value: .string("VISIBLE")),
    ])
    let namedGiven = SnapshotRecord(fields: [
        JSONField(key: "Recommendee First Name", value: .string("Grace")),
        JSONField(key: "Status", value: .string("VISIBLE")),
        JSONField(key: "Text", value: .string("Well done")),
    ])
    let namedReceived = SnapshotRecord(fields: [
        JSONField(key: "Recommender First Name", value: .string("Lin")),
        JSONField(key: "Status", value: .string("VISIBLE")),
    ])
    try check(!RecommendationSide.received.matches(received))
    try check(!RecommendationSide.given.matches(received))
    try check(RecommendationSide.given.matches(namedGiven))
    try check(RecommendationSide.received.matches(namedReceived))
    try check(!RecommendationSide.given.matches(namedReceived))

    let sections = [
        ExportedSection(
            domain: .recommendations,
            content: SectionText.render([received]),
            title: RecommendationSide.received.title,
            summary: RecommendationSide.received.summary,
            exportName: RecommendationSide.received.exportName
        ),
        ExportedSection(
            domain: .recommendations,
            content: SectionText.render([namedGiven]),
            title: RecommendationSide.given.title,
            summary: RecommendationSide.given.summary,
            exportName: RecommendationSide.given.exportName
        ),
    ]
    let exportedAt = Date(timeIntervalSince1970: 0)
    let json = ExportText.json(ExportText.structured(sections: sections, exportedAt: exportedAt))
    try check(json.contains("\"RECOMMENDATIONS_RECEIVED\""))
    try check(json.contains("\"RECOMMENDATIONS_GIVEN\""))
    let markdown = ExportText.markdown(sections: sections, exportedAt: exportedAt)
    try check(markdown.contains("## Recommendations received"))
    try check(markdown.contains("## Recommendations given"))
    try check(markdown.contains("Status: VISIBLE"))
    try check(markdown.contains("Text: Well done"))
}

func sectionTextEdges() throws {
    let nested = SnapshotRecord(fields: [
        JSONField(key: "Meta", value: .object([JSONField(key: "City", value: .string("Sofia"))])),
        JSONField(key: "Tags", value: .array([.string("a"), .number("2")])),
    ])
    let blank = SnapshotRecord(fields: [JSONField(key: "Unused", value: .string("  "))])
    let rendered = SectionText.render([blank, nested])
    try check(!rendered.contains("Unused"))
    let parsed = SectionText.parse(rendered.replacingOccurrences(of: "\n", with: "\r\n"))
    try check(parsed.count == 1)
    try check(parsed[0].fields[0].value == nested.fields[0].value)
    try check(parsed[0].fields[1].value == nested.fields[1].value)

    let edited = """
    Name: Ada
    Score: 3
    Active: true
    Note:
      line one
      line two
    """
    let records = SectionText.parse(edited)
    try check(records.count == 1)
    try check(records[0].fields.map(\.key) == ["Name", "Score", "Active", "Note"])
    try check(records[0].fields[1].value == .number("3"))
    try check(records[0].fields[2].value == .bool(true))
    try check(records[0].fields[3].value == .string("line one\nline two"))
    try check(SectionText.records(from: "   ").isEmpty)
    try check(SectionText.records(from: "No colon here.").first?.fields.first?.key == "Text")
}

func exportFromSectionText() throws {
    let exportedAt = Date(timeIntervalSince1970: 1_577_937_845)
    let sections = [
        ExportedSection(domain: .skills, content: "Name: Swift\nYears: 10"),
        ExportedSection(domain: .profile, content: "   "),
        ExportedSection(domain: .inbox, content: "A paragraph about mail."),
    ]
    let document = ExportText.structured(sections: sections, exportedAt: exportedAt)
    try check(document.domains.map(\.domain) == [.skills, .inbox])
    try check(document.domains[0].records[0].fields[1].value == .number("10"))
    try check(document.domains[1].records[0].fields[0] == JSONField(key: "Text", value: .string("A paragraph about mail.")))

    let json = ExportText.json(document)
    let parsed = try JSONParser.parse(Data(json.utf8))
    guard case .object(let root) = parsed else { throw CheckFailure("JSON root") }
    try check(root.map(\.key) == ["exportedAt", "source", "linkedinVersion", "domains"])
    try check(root[0].value == .string("2020-01-02T04:04:05Z"))
    try check(root[1].value == .string(LinkedInSnapshotAPI.source))
    try check(root[2].value == .string("202312"))

    let markdown = ExportText.markdown(sections: [
        ExportedSection(domain: .skills, content: "Name: Swift\n"),
        ExportedSection(domain: .honors, content: "\n"),
    ], exportedAt: exportedAt)
    try check(markdown.contains("## Skills"))
    try check(markdown.contains("Name: Swift"))
    try check(markdown.contains("## Honors"))
    try check(markdown.contains("_No values._"))
    try check(markdown.contains("2020-01-02T04:04:05Z"))

    let fenced = ExportDocument(exportedAt: exportedAt, domains: [
        ExportDocument.Domain(domain: .profile, records: [
            SnapshotRecord(fields: [
                JSONField(key: "Empty", value: .null),
                JSONField(key: "Story", value: .string("one\n```\ntwo")),
                JSONField(key: "Meta", value: .object([JSONField(key: "City", value: .string("Sofia"))])),
            ]),
        ]),
    ])
    let rendered = ExportText.markdown(fenced)
    try check(rendered.contains("_No values._") == false)
    try check(rendered.contains("~~~~"))
    try check(rendered.contains("```json"))
    try check(rendered.contains("\"City\""))
    try check(!rendered.contains("**Empty:**"))

    try assertYAML(ExportText.yaml(document), checks: """
    abort('when') unless doc['exportedAt'] == '2020-01-02T04:04:05Z'
    abort('skill') unless doc.dig('domains', 'SKILLS', 0, 'Name') == 'Swift'
    abort('years') unless doc.dig('domains', 'SKILLS', 0, 'Years') == 10
    abort('mail') unless doc.dig('domains', 'INBOX', 0, 'Text') == 'A paragraph about mail.'
    abort('order') unless doc['domains'].keys.to_a == ['SKILLS', 'INBOX']
    """)

    try check(ExportFormat.json.accepts("JSON"))
    try check(ExportFormat.yaml.accepts("yml"))
    try check(ExportFormat.markdown.accepts("markdown"))
    try check(!ExportFormat.json.accepts("txt"))
    try check(ExportFormat.allCases.map(\.fileExtension) == ["md", "json", "yaml"])
}
