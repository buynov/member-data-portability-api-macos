import Foundation

public enum SectionText {
    /// Renders snapshot rows as editable text. Records are separated by a line that contains only `---`.
    public static func render(_ records: [SnapshotRecord]) -> String {
        records.compactMap { record -> String? in
            let lines = record.fields.compactMap { field -> String? in
                if field.value.isBlank { return nil }
                return line(key: field.key, value: field.value.inlineText)
            }
            return lines.isEmpty ? nil : lines.joined(separator: "\n")
        }
        .joined(separator: "\n---\n")
    }

    /// Turns edited section text back into records. A non-empty body that has no fields becomes one Text field.
    public static func records(from content: String) -> [SnapshotRecord] {
        let parsed = parse(content)
        if !parsed.isEmpty { return parsed }
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        return [SnapshotRecord(fields: [JSONField(key: "Text", value: .string(trimmed))])]
    }

    public static func parse(_ content: String) -> [SnapshotRecord] {
        let normalized = content
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        return normalized.components(separatedBy: "\n---\n").compactMap { chunk in
            var fields: [(String, [String])] = []
            for line in chunk.components(separatedBy: "\n") {
                if line.hasPrefix("  "), !fields.isEmpty {
                    fields[fields.count - 1].1.append(String(line.dropFirst(2)))
                    continue
                }
                guard let colon = line.firstIndex(of: ":"), !line.hasPrefix(" ") else { continue }
                let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
                guard !key.isEmpty else { continue }
                let rest = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                fields.append((key, rest.isEmpty ? [] : [rest]))
            }
            let jsonFields = fields.map { key, lines in
                JSONField(key: key, value: parseValue(lines.joined(separator: "\n")))
            }
            return jsonFields.isEmpty ? nil : SnapshotRecord(fields: jsonFields)
        }
    }

    private static func line(key: String, value: String) -> String {
        if value.contains("\n") {
            let indented = value.replacingOccurrences(of: "\n", with: "\n  ")
            return "\(key):\n  \(indented)"
        }
        return "\(key): \(value)"
    }

    private static func parseValue(_ raw: String) -> JSONValue {
        if raw == "true" { return .bool(true) }
        if raw == "false" { return .bool(false) }
        if JSONNumber.isValid(raw) { return .number(raw) }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{") || trimmed.hasPrefix("["),
           let parsed = try? JSONParser.parse(Data(trimmed.utf8)) {
            return parsed
        }
        return .string(raw)
    }
}

public struct ExportedSection: Sendable, Equatable {
    public var domain: SnapshotDomain
    public var content: String
    public var title: String
    public var summary: String
    public var exportName: String

    public init(domain: SnapshotDomain, content: String, title: String? = nil, summary: String? = nil, exportName: String? = nil) {
        self.domain = domain
        self.content = content
        self.title = title ?? domain.title
        self.summary = summary ?? domain.summary
        self.exportName = exportName ?? domain.rawValue
    }
}
