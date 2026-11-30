import Foundation

public struct JSONParseError: Error, Equatable, CustomStringConvertible, Sendable {
    public var message: String
    public var offset: Int

    public var description: String { "\(message) (at \(offset))" }
}

public struct JSONParser {
    private let text: String
    private var index: String.Index

    public static func parse(_ data: Data) throws -> JSONValue {
        guard var text = String(data: data, encoding: .utf8) else {
            throw JSONParseError(message: "Response is not valid UTF-8.", offset: 0)
        }
        if text.hasPrefix("\u{FEFF}") {
            text.removeFirst()
        }
        let trimmedStart = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedStart.hasPrefix("<") {
            throw JSONParseError(message: "LinkedIn returned a web page instead of JSON.", offset: 0)
        }
        var parser = JSONParser(text: text)
        let value = try parser.parseValue()
        try parser.skipWhitespace()
        if parser.index != text.endIndex {
            throw parser.failure("Unexpected characters after JSON.")
        }
        return value
    }

    private init(text: String) {
        self.text = text
        self.index = text.startIndex
    }

    private mutating func parseValue() throws -> JSONValue {
        try skipWhitespace()
        guard let character = peek() else {
            throw failure("Unexpected end of JSON.")
        }
        switch character {
        case "{":
            return .object(try parseObject())
        case "[":
            return .array(try parseArray())
        case "\"":
            return .string(try parseString())
        case "t":
            try consumeWord("true")
            return .bool(true)
        case "f":
            try consumeWord("false")
            return .bool(false)
        case "n":
            try consumeWord("null")
            return .null
        case "-", "0", "1", "2", "3", "4", "5", "6", "7", "8", "9":
            return .number(try parseNumber())
        default:
            throw failure("Unexpected character \(character).")
        }
    }

    private mutating func parseObject() throws -> [JSONField] {
        try consume("{")
        try skipWhitespace()
        var fields: [JSONField] = []
        if peek() == "}" {
            try consume("}")
            return fields
        }
        while true {
            try skipWhitespace()
            guard peek() == "\"" else { throw failure("Object key must be a string.") }
            let key = try parseString()
            try skipWhitespace()
            try consume(":")
            let value = try parseValue()
            if let existing = fields.firstIndex(where: { $0.key == key }) {
                fields[existing].value = value
            } else {
                fields.append(JSONField(key: key, value: value))
            }
            try skipWhitespace()
            if peek() == "," {
                try consume(",")
                continue
            }
            try consume("}")
            return fields
        }
    }

    private mutating func parseArray() throws -> [JSONValue] {
        try consume("[")
        try skipWhitespace()
        var values: [JSONValue] = []
        if peek() == "]" {
            try consume("]")
            return values
        }
        while true {
            values.append(try parseValue())
            try skipWhitespace()
            if peek() == "," {
                try consume(",")
                continue
            }
            try consume("]")
            return values
        }
    }

    private mutating func parseString() throws -> String {
        try consume("\"")
        var scalars: [Unicode.Scalar] = []
        while let character = peek() {
            if character == "\"" {
                advance()
                return String(String.UnicodeScalarView(scalars))
            }
            if character == "\\" {
                advance()
                guard let escaped = peek() else { throw failure("Unfinished escape sequence.") }
                advance()
                switch escaped {
                case "\"": scalars.append("\"")
                case "\\": scalars.append("\\")
                case "/": scalars.append("/")
                case "b": scalars.append("\u{0008}")
                case "f": scalars.append("\u{000C}")
                case "n": scalars.append("\n")
                case "r": scalars.append("\r")
                case "t": scalars.append("\t")
                case "u":
                    scalars.append(contentsOf: parseUnicodeEscape())
                default:
                    throw failure("Invalid escape sequence.")
                }
                continue
            }
            if character.unicodeScalars.contains(where: { $0.value < 0x20 }) {
                throw failure("Unescaped control character in string.")
            }
            scalars.append(contentsOf: character.unicodeScalars)
            advance()
        }
        throw failure("Unterminated string.")
    }

    private mutating func parseNumber() throws -> String {
        let start = index
        if peek() == "-" { advance() }
        guard let first = peek(), isDigit(first) else { throw failure("Invalid number.") }
        if first == "0" {
            advance()
            if let next = peek(), isDigit(next) {
                throw failure("Invalid number.")
            }
        } else {
            while let next = peek(), isDigit(next) { advance() }
        }
        if peek() == "." {
            advance()
            guard let digit = peek(), isDigit(digit) else { throw failure("Invalid number.") }
            while let next = peek(), isDigit(next) { advance() }
        }
        if peek() == "e" || peek() == "E" {
            advance()
            if peek() == "+" || peek() == "-" { advance() }
            guard let digit = peek(), isDigit(digit) else { throw failure("Invalid number.") }
            while let next = peek(), isDigit(next) { advance() }
        }
        return String(text[start..<index])
    }

    /// One bad escape must not discard the rest of a snapshot. Invalid sequences become U+FFFD.
    private mutating func parseUnicodeEscape() -> String.UnicodeScalarView {
        guard let unit = readHexIfPresent() else {
            return String.UnicodeScalarView(["\u{FFFD}"])
        }
        if let scalar = Unicode.Scalar(unit) {
            return String.UnicodeScalarView([scalar])
        }
        let marker = index
        if peek() == "\\" {
            advance()
            if peek() == "u" {
                advance()
                if let low = readHexIfPresent(), (0xDC00...0xDFFF).contains(low), (0xD800...0xDBFF).contains(unit) {
                    let combined = 0x10000 + ((unit - 0xD800) << 10) + (low - 0xDC00)
                    if let scalar = Unicode.Scalar(combined) {
                        return String.UnicodeScalarView([scalar])
                    }
                }
            }
        }
        index = marker
        return String.UnicodeScalarView(["\u{FFFD}"])
    }

    private mutating func readHexIfPresent() -> UInt32? {
        let start = index
        var value: UInt32 = 0
        for _ in 0..<4 {
            guard let character = peek(), let digit = hexValue(character) else {
                index = start
                return nil
            }
            advance()
            value = value * 16 + digit
        }
        return value
    }

    private mutating func readHex() throws -> UInt32 {
        var value: UInt32 = 0
        for _ in 0..<4 {
            guard let character = peek(), let digit = hexValue(character) else {
                throw failure("Invalid Unicode escape.")
            }
            advance()
            value = value * 16 + digit
        }
        return value
    }

    private mutating func consumeWord(_ word: String) throws {
        for character in word {
            guard peek() == character else { throw failure("Expected \(word).") }
            advance()
        }
    }

    private mutating func consume(_ expected: Character) throws {
        guard peek() == expected else { throw failure("Expected \(expected).") }
        advance()
    }

    private mutating func skipWhitespace() throws {
        while let character = peek(), character == " " || character == "\n" || character == "\r" || character == "\t" {
            advance()
        }
    }

    private func peek() -> Character? {
        guard index < text.endIndex else { return nil }
        return text[index]
    }

    private mutating func advance() {
        index = text.index(after: index)
    }

    private func failure(_ message: String) -> JSONParseError {
        JSONParseError(message: message, offset: text.distance(from: text.startIndex, to: index))
    }

    private func isDigit(_ character: Character) -> Bool {
        guard let ascii = character.asciiValue else { return false }
        return ascii >= 48 && ascii <= 57
    }

    private func hexValue(_ character: Character) -> UInt32? {
        guard let ascii = character.asciiValue else { return nil }
        switch ascii {
        case 48...57: return UInt32(ascii - 48)
        case 65...70: return UInt32(ascii - 55)
        case 97...102: return UInt32(ascii - 87)
        default: return nil
        }
    }
}
