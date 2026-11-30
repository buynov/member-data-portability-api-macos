import Foundation

public struct DomainExportInput: Sendable {
    public var domain: SnapshotDomain
    public var include: Bool
    public var records: [SnapshotRecord]
    public var selectedIDs: Set<UUID>

    public init(domain: SnapshotDomain, include: Bool, records: [SnapshotRecord], selectedIDs: Set<UUID>) {
        self.domain = domain
        self.include = include
        self.records = records
        self.selectedIDs = selectedIDs
    }
}

public struct ExportDocument: Sendable, Equatable {
    public struct Domain: Sendable, Equatable {
        public var domain: SnapshotDomain
        public var records: [SnapshotRecord]
        public var exportName: String

        public init(domain: SnapshotDomain, records: [SnapshotRecord], exportName: String? = nil) {
            self.domain = domain
            self.records = records
            self.exportName = exportName ?? domain.rawValue
        }
    }

    public var exportedAt: Date
    public var domains: [Domain]

    public init(exportedAt: Date, domains: [Domain]) {
        self.exportedAt = exportedAt
        self.domains = domains
    }

    public var recordCount: Int {
        domains.reduce(0) { $0 + $1.records.count }
    }

    public static func make(from inputs: [DomainExportInput], exportedAt: Date) -> ExportDocument {
        let order = Dictionary(uniqueKeysWithValues: SnapshotDomain.allCases.enumerated().map { ($1, $0) })
        let domains = inputs.compactMap { input -> Domain? in
            guard input.include else { return nil }
            let records = input.records.filter { input.selectedIDs.contains($0.id) }
            guard !records.isEmpty else { return nil }
            return Domain(domain: input.domain, records: records)
        }
        .sorted { (order[$0.domain] ?? 0) < (order[$1.domain] ?? 0) }
        return ExportDocument(exportedAt: exportedAt, domains: domains)
    }

    func jsonValue() -> JSONValue {
        let domainFields = domains.map { domain in
            JSONField(
                key: domain.exportName,
                value: .array(domain.records.map { .object($0.fields) })
            )
        }
        return .object([
            JSONField(key: "exportedAt", value: .string(Self.iso8601(exportedAt))),
            JSONField(key: "source", value: .string(LinkedInSnapshotAPI.source)),
            JSONField(key: "linkedinVersion", value: .string(LinkedInSnapshotAPI.version)),
            JSONField(key: "domains", value: .object(domainFields)),
        ])
    }

    static func iso8601(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(
            format: "%04d-%02d-%02dT%02d:%02d:%02dZ",
            parts.year ?? 0,
            parts.month ?? 0,
            parts.day ?? 0,
            parts.hour ?? 0,
            parts.minute ?? 0,
            parts.second ?? 0
        )
    }
}

public enum ExportText {
    public static func json(_ document: ExportDocument) -> String {
        document.jsonValue().jsonText(pretty: true) + "\n"
    }

    public static func yaml(_ document: ExportDocument) -> String {
        YAML.encode(document.jsonValue()) + "\n"
    }

    public static func structured(sections: [ExportedSection], exportedAt: Date) -> ExportDocument {
        let domains = sections.compactMap { section -> ExportDocument.Domain? in
            let records = SectionText.records(from: section.content)
            guard !records.isEmpty else { return nil }
            return ExportDocument.Domain(domain: section.domain, records: records, exportName: section.exportName)
        }
        return ExportDocument(exportedAt: exportedAt, domains: domains)
    }

    public static func markdown(sections: [ExportedSection], exportedAt: Date) -> String {
        var lines = [
            "# LinkedIn member data",
            "",
            "Exported \(ExportDocument.iso8601(exportedAt)) from the \(LinkedInSnapshotAPI.source) (version \(LinkedInSnapshotAPI.version)).",
            "",
        ]
        for section in sections {
            lines.append("## \(section.title)")
            lines.append("")
            lines.append("`\(section.exportName)`. \(section.summary)")
            lines.append("")
            let body = section.content.trimmingCharacters(in: .whitespacesAndNewlines)
            lines.append(body.isEmpty ? "_No values._" : section.content.trimmingCharacters(in: .newlines))
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    public static func markdown(_ document: ExportDocument) -> String {
        var lines: [String] = []
        lines.append("# LinkedIn member data")
        lines.append("")
        lines.append("Exported \(ExportDocument.iso8601(document.exportedAt)) from the \(LinkedInSnapshotAPI.source) (version \(LinkedInSnapshotAPI.version)).")
        lines.append("")
        lines.append("Empty values are left out of this file. JSON and YAML exports keep them.")
        lines.append("")
        for domain in document.domains {
            lines.append("## \(domain.domain.title)")
            lines.append("")
            lines.append("`\(domain.domain.rawValue)`. \(domain.domain.summary)")
            lines.append("")
            let count = domain.records.count
            lines.append(count == 1 ? "1 record." : "\(count) records.")
            lines.append("")
            for (offset, record) in domain.records.enumerated() {
                lines.append("### Record \(offset + 1)")
                lines.append("")
                let visible = record.fields.filter { !$0.value.isBlank }
                if visible.isEmpty {
                    lines.append("_No values._")
                    lines.append("")
                    continue
                }
                for field in visible {
                    lines.append(contentsOf: markdownField(field))
                }
                lines.append("")
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func markdownField(_ field: JSONField) -> [String] {
        let label = "**\(escape(field.key)):**"
        switch field.value {
        case .string(let string) where string.contains("\n") || string.contains("\r"):
            let normalized = string.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            let fence = normalized.contains("```") ? "~~~~" : "```"
            return ["- \(label)", "", fence, normalized, fence]
        case .object, .array:
            return ["- \(label)", "", "```json", field.value.jsonText(pretty: true), "```"]
        default:
            return ["- \(label) \(escape(field.value.inlineText))"]
        }
    }

    private static func escape(_ text: String) -> String {
        var out = ""
        for character in text {
            if "\\`*_{}[]()#+-!<>|".contains(character) {
                out.append("\\")
            }
            out.append(character)
        }
        return out
    }
}

enum YAML {
    static func encode(_ value: JSONValue) -> String {
        render(value, indent: 0)
    }

    private static func render(_ value: JSONValue, indent: Int) -> String {
        switch value {
        case .array(let values) where !values.isEmpty:
            renderArray(values, indent: indent)
        case .object(let fields) where !fields.isEmpty:
            renderObject(fields, indent: indent)
        default:
            scalar(value, indent: indent)
        }
    }

    private static func renderObject(_ fields: [JSONField], indent: Int) -> String {
        let pad = String(repeating: " ", count: indent)
        return fields.map { field in
            let key = yamlKey(field.key)
            if isBlock(field.value) {
                if case .string(let string) = field.value {
                    return "\(pad)\(key): \(blockScalar(string, indent: indent + 2))"
                }
                return "\(pad)\(key):\n\(render(field.value, indent: indent + 2))"
            }
            return "\(pad)\(key): \(scalar(field.value, indent: indent + 2))"
        }
        .joined(separator: "\n")
    }

    private static func renderArray(_ values: [JSONValue], indent: Int) -> String {
        let pad = String(repeating: " ", count: indent)
        return values.map { value -> String in
            switch value {
            case .object(let fields) where !fields.isEmpty:
                let rendered = renderObject(fields, indent: indent + 2)
                let lines = rendered.components(separatedBy: "\n")
                let prefixCount = indent + 2
                guard let first = lines.first, first.prefix(prefixCount).allSatisfy({ $0 == " " }) else {
                    return "\(pad)- \(rendered)"
                }
                var result = "\(pad)- \(first.dropFirst(prefixCount))"
                for line in lines.dropFirst() {
                    result += "\n\(line)"
                }
                return result
            case .array(let nested) where !nested.isEmpty:
                return "\(pad)-\n\(renderArray(nested, indent: indent + 2))"
            default:
                return "\(pad)- \(scalar(value, indent: indent + 2))"
            }
        }
        .joined(separator: "\n")
    }

    private static func isBlock(_ value: JSONValue) -> Bool {
        switch value {
        case .array(let values):
            !values.isEmpty
        case .object(let fields):
            !fields.isEmpty
        case .string(let string):
            string.contains("\n") || string.contains("\r")
        default:
            false
        }
    }

    private static func scalar(_ value: JSONValue, indent: Int) -> String {
        switch value {
        case .null:
            "null"
        case .bool(true):
            "true"
        case .bool(false):
            "false"
        case .number(let number):
            JSONNumber.isValid(number) ? number : quote(number)
        case .string(let string) where string.contains("\n") || string.contains("\r"):
            blockScalar(string, indent: indent)
        case .string(let string):
            quote(string)
        case .array:
            "[]"
        case .object:
            "{}"
        }
    }

    private static func blockScalar(_ string: String, indent: Int) -> String {
        let normalized = string
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let pad = String(repeating: " ", count: indent)
        let lines = normalized.components(separatedBy: "\n")
        let body = lines.map { line in line.isEmpty ? "" : pad + line }.joined(separator: "\n")
        let indicator = normalized.hasSuffix("\n") ? "|" : "|-"
        return "\(indicator)\n\(body)"
    }

    private static func yamlKey(_ key: String) -> String {
        quote(key)
    }

    private static func quote(_ string: String) -> String {
        var out = "\""
        for scalar in string.unicodeScalars {
            switch scalar {
            case "\\":
                out += "\\\\"
            case "\"":
                out += "\\\""
            case "\n":
                out += "\\n"
            case "\r":
                out += "\\r"
            case "\t":
                out += "\\t"
            default:
                if scalar.value < 0x20 {
                    out += String(format: "\\u%04x", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        out += "\""
        return out
    }
}
