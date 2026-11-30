import Foundation

public struct JSONField: Equatable, Sendable {
    public var key: String
    public var value: JSONValue

    public init(key: String, value: JSONValue) {
        self.key = key
        self.value = value
    }
}

public enum JSONValue: Equatable, Sendable {
    case null
    case bool(Bool)
    case number(String)
    case string(String)
    case array([JSONValue])
    case object([JSONField])

    public var isBlank: Bool {
        switch self {
        case .null:
            true
        case .string(let string):
            string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        default:
            false
        }
    }

    public var searchText: String {
        switch self {
        case .null:
            "null"
        case .bool(let value):
            value ? "true" : "false"
        case .number(let number):
            number
        case .string(let string):
            string
        case .array(let values):
            values.map(\.searchText).joined(separator: " ")
        case .object(let fields):
            fields.map { "\($0.key) \($0.value.searchText)" }.joined(separator: " ")
        }
    }

    public var inlineText: String {
        switch self {
        case .null:
            "null"
        case .bool(let value):
            value ? "true" : "false"
        case .number(let number):
            number
        case .string(let string):
            string
        case .array, .object:
            jsonText(pretty: true)
        }
    }

    public func jsonText(pretty: Bool = true) -> String {
        JSONText.render(self, indent: 0, pretty: pretty)
    }
}

enum JSONText {
    static func render(_ value: JSONValue, indent: Int, pretty: Bool) -> String {
        let pad = String(repeating: " ", count: indent)
        let inner = String(repeating: " ", count: indent + 2)
        switch value {
        case .null:
            return "null"
        case .bool(let flag):
            return flag ? "true" : "false"
        case .number(let number):
            return JSONNumber.isValid(number) ? number : quote(number)
        case .string(let string):
            return quote(string)
        case .array(let values):
            if values.isEmpty { return "[]" }
            if !pretty {
                return "[\(values.map { render($0, indent: 0, pretty: false) }.joined(separator: ","))]"
            }
            let parts = values.map { "\(inner)\(render($0, indent: indent + 2, pretty: true))" }
            return "[\n\(parts.joined(separator: ",\n"))\n\(pad)]"
        case .object(let fields):
            if fields.isEmpty { return "{}" }
            if !pretty {
                let parts = fields.map { "\(quote($0.key)):\(render($0.value, indent: 0, pretty: false))" }
                return "{\(parts.joined(separator: ","))}"
            }
            let parts = fields.map {
                "\(inner)\(quote($0.key)): \(render($0.value, indent: indent + 2, pretty: true))"
            }
            return "{\n\(parts.joined(separator: ",\n"))\n\(pad)}"
        }
    }

    static func quote(_ string: String) -> String {
        var out = "\""
        for scalar in string.unicodeScalars {
            switch scalar {
            case "\"":
                out += "\\\""
            case "\\":
                out += "\\\\"
            case "\n":
                out += "\\n"
            case "\r":
                out += "\\r"
            case "\t":
                out += "\\t"
            case "\u{0008}":
                out += "\\b"
            case "\u{000C}":
                out += "\\f"
            default:
                if scalar.value < 0x20 {
                    out += String(format: "\\u%04X", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        out += "\""
        return out
    }
}

enum JSONNumber {
    static func isValid(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        var index = text.startIndex
        if text[index] == "-" {
            index = text.index(after: index)
            if index == text.endIndex { return false }
        }
        if text[index] == "0" {
            index = text.index(after: index)
        } else if isDigit(text[index]) {
            while index < text.endIndex, isDigit(text[index]) {
                index = text.index(after: index)
            }
        } else {
            return false
        }
        if index < text.endIndex, text[index] == "." {
            index = text.index(after: index)
            guard index < text.endIndex, isDigit(text[index]) else { return false }
            while index < text.endIndex, isDigit(text[index]) {
                index = text.index(after: index)
            }
        }
        if index < text.endIndex, text[index] == "e" || text[index] == "E" {
            index = text.index(after: index)
            if index < text.endIndex, text[index] == "+" || text[index] == "-" {
                index = text.index(after: index)
            }
            guard index < text.endIndex, isDigit(text[index]) else { return false }
            while index < text.endIndex, isDigit(text[index]) {
                index = text.index(after: index)
            }
        }
        return index == text.endIndex
    }

    private static func isDigit(_ character: Character) -> Bool {
        guard let ascii = character.asciiValue else { return false }
        return ascii >= 48 && ascii <= 57
    }
}
