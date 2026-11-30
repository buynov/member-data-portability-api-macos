import Foundation

public struct TokenValidationError: Error, Equatable, LocalizedError {
    public var message: String
    public var errorDescription: String? { message }
}

public enum TokenSanitizer {
    /// Strips wrapping quotes and a leading "Bearer" label. The token itself must not contain whitespace.
    public static func sanitize(_ raw: String) throws -> String {
        var token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if token.count >= 2 {
            let first = token.first
            let last = token.last
            if (first == "\"" && last == "\"") || (first == "'" && last == "'") {
                token = String(token.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        if token.lowercased().hasPrefix("bearer"),
           token.count > 6,
           token[token.index(token.startIndex, offsetBy: 6)].isWhitespace {
            token = String(token.dropFirst(6)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if token.isEmpty {
            throw TokenValidationError(message: "Enter an access token.")
        }
        if token.contains(where: \.isWhitespace) {
            throw TokenValidationError(message: "The token contains whitespace. Paste the token by itself, without the word Bearer.")
        }
        return token
    }
}
