import Foundation
import os

public enum LinkedInSnapshotAPI {
    /// The snapshot endpoint rejects every version other than this one.
    public static let version = "202312"
    public static let source = "LinkedIn Member Snapshot API"
    public static let baseURL = URL(string: "https://api.linkedin.com")!
}

public struct SnapshotRecord: Equatable, Sendable, Identifiable {
    public let id: UUID
    public var fields: [JSONField]

    public init(id: UUID = UUID(), fields: [JSONField]) {
        self.id = id
        self.fields = fields
    }
}

public enum FetchEvent: Sendable {
    case page(records: [SnapshotRecord], page: Int)
    case warning(String)
}

public struct HTTPResponse: Equatable, Sendable {
    public var status: Int
    public var headers: [String: String]
    public var body: Data

    public init(status: Int, headers: [String: String], body: Data) {
        self.status = status
        self.headers = headers
        self.body = body
    }

    public func header(_ name: String) -> String? {
        headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
    }
}

public protocol PageTransport: Sendable {
    func get(url: URL, headers: [String: String]) async throws -> HTTPResponse
}

public struct URLSessionTransport: PageTransport {
    private let session: URLSession

    public init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 120
            configuration.timeoutIntervalForResource = 300
            configuration.waitsForConnectivity = false
            configuration.httpCookieStorage = nil
            configuration.urlCache = nil
            let queue = OperationQueue()
            queue.maxConcurrentOperationCount = 4
            queue.qualityOfService = .userInitiated
            self.session = URLSession(configuration: configuration, delegate: nil, delegateQueue: queue)
        }
    }

    public func get(url: URL, headers: [String: String]) async throws -> HTTPResponse {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 120
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch let error as URLError {
            throw LinkedInError.transport(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw LinkedInError.transport("LinkedIn did not return an HTTP response.")
        }
        var headerMap: [String: String] = [:]
        for (key, value) in http.allHeaderFields {
            headerMap[String(describing: key)] = String(describing: value)
        }
        return HTTPResponse(status: http.statusCode, headers: headerMap, body: data)
    }
}

public struct RetryPolicy: Sendable {
    public var maxAttempts: Int
    public var delayNanoseconds: @Sendable (Int) -> UInt64

    public init(maxAttempts: Int, delayNanoseconds: @escaping @Sendable (Int) -> UInt64) {
        self.maxAttempts = maxAttempts
        self.delayNanoseconds = delayNanoseconds
    }

    public static let live = RetryPolicy(maxAttempts: 4) { attempt in
        let seconds = min(8, 1 << max(0, attempt - 1))
        return UInt64(seconds) * 1_000_000_000
    }

    public static let immediate = RetryPolicy(maxAttempts: 4) { _ in 0 }
}

public enum LinkedInError: Error, Equatable, Sendable, LocalizedError {
    case invalidToken(String)
    case unauthorized(String)
    case forbidden(String)
    case rateLimited(String)
    case nonexistentVersion(String)
    case http(status: Int, message: String)
    case transport(String)
    case decoding(String)

    public var errorDescription: String? { userMessage }

    public var userMessage: String {
        switch self {
        case .invalidToken(let message):
            message
        case .unauthorized(let message):
            if message.isEmpty {
                "LinkedIn rejected the access token. Generate a new token with the r_dma_portability_self_serve scope and try again."
            } else {
                "LinkedIn rejected the access token. \(message)"
            }
        case .forbidden(let message):
            if message.isEmpty {
                "This token cannot read member snapshot data. The LinkedIn app needs the Member Data Portability API (Member) product."
            } else {
                "LinkedIn refused access. \(message)"
            }
        case .rateLimited(let message):
            message.isEmpty ? "LinkedIn rate-limited the request. Wait a moment and try again." : message
        case .nonexistentVersion(let message):
            if message.isEmpty {
                "LinkedIn refused the API version. Snapshot requests must use Linkedin-Version \(LinkedInSnapshotAPI.version)."
            } else {
                "LinkedIn refused the API version. \(message)"
            }
        case .http(let status, let message):
            message.isEmpty ? "LinkedIn returned HTTP \(status)." : "LinkedIn returned HTTP \(status): \(message)"
        case .transport(let message):
            "Could not reach LinkedIn. \(message)"
        case .decoding(let message):
            message
        }
    }
}

public struct LinkedInClient: Sendable {
    public var transport: any PageTransport
    public var baseURL: URL
    public var version: String
    public var maxPages: Int
    public var retry: RetryPolicy

    public init(
        transport: any PageTransport = URLSessionTransport(),
        baseURL: URL = LinkedInSnapshotAPI.baseURL,
        version: String = LinkedInSnapshotAPI.version,
        maxPages: Int = 100,
        retry: RetryPolicy = .live
    ) {
        self.transport = transport
        self.baseURL = baseURL
        self.version = version
        self.maxPages = maxPages
        self.retry = retry
    }

    public func snapshots(for domain: SnapshotDomain, token: String) -> AsyncThrowingStream<FetchEvent, Error> {
        let client = self
        return AsyncThrowingStream(bufferingPolicy: .unbounded) { continuation in
            let task = Task.detached {
                do {
                    try await client.collect(domain: domain, token: token, continuation: continuation)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private func collect(
        domain: SnapshotDomain,
        token rawToken: String,
        continuation: AsyncThrowingStream<FetchEvent, Error>.Continuation
    ) async throws {
        let token: String
        do {
            token = try TokenSanitizer.sanitize(rawToken)
        } catch let error as TokenValidationError {
            throw LinkedInError.invalidToken(error.message)
        } catch {
            throw LinkedInError.invalidToken(error.localizedDescription)
        }

        var url = try makeURL(domain: domain, start: nil)
        var seen: Set<String> = []
        var seenRows: Set<String> = []
        var previousBody: Data?
        var pages = 0

        while pages < maxPages {
            try Task.checkCancellation()
            if !seen.insert(url.absoluteString).inserted {
                continuation.yield(.warning("Stopped \(domain.title) because LinkedIn repeated a page."))
                return
            }

            let fetched = try await request(url, token: token, domain: domain)
            switch fetched {
            case .noData:
                return
            case .data(let body):
                if let previousBody, previousBody == body {
                    continuation.yield(.warning("Stopped \(domain.title) because LinkedIn repeated a page."))
                    return
                }
                previousBody = body
                let page: ParsedPage
                do {
                    page = try parsePage(body)
                } catch let error as JSONParseError {
                    throw LinkedInError.decoding("Could not read \(domain.title). \(error.message)")
                } catch {
                    throw LinkedInError.decoding("Could not read \(domain.title).")
                }
                pages += 1
                if page.unrecognized && page.records.isEmpty {
                    continuation.yield(.warning("Stopped \(domain.title) because the response did not contain snapshot rows."))
                    return
                }
                let fresh = page.records.filter { seenRows.insert(rowSignature($0)).inserted }
                if !page.records.isEmpty && fresh.isEmpty {
                    continuation.yield(.warning("Stopped \(domain.title) because LinkedIn repeated a page."))
                    return
                }
                if !fresh.isEmpty {
                    continuation.yield(.page(records: fresh, page: pages))
                }
                if let next = page.nextURL {
                    guard isSnapshotURL(next) else {
                        continuation.yield(.warning("Stopped \(domain.title) because the next page URL was not the member snapshot endpoint."))
                        return
                    }
                    url = next
                    continue
                }
                if page.records.isEmpty {
                    return
                }
                // paging.total is not a reliable end. Probe the next page index until LinkedIn
                // reports that the member has no more data, or a page comes back empty or repeated.
                let start = (page.startIndex ?? (pages - 1)) + 1
                url = try makeURL(domain: domain, start: start)
            }
        }
        continuation.yield(.warning("Stopped \(domain.title) after \(maxPages) pages."))
    }

    private func request(_ url: URL, token: String, domain: SnapshotDomain) async throws -> PageFetch {
        let headers = [
            "Authorization": "Bearer \(token)",
            "Linkedin-Version": version,
            "Content-Type": "application/json",
        ]
        var lastError: LinkedInError?
        let attempts = max(1, retry.maxAttempts)
        for attempt in 1...attempts {
            try Task.checkCancellation()
            do {
                let response = try await transport.get(url: url, headers: headers)
                if isNoData(status: response.status, body: response.body) {
                    return .noData
                }
                if response.status == 429 || (500...599).contains(response.status) {
                    let error = classify(response, domain: domain)
                    lastError = error
                    if attempt == attempts { throw error }
                    logger.error("Snapshot \(domain.rawValue, privacy: .public) HTTP \(response.status, privacy: .public), retrying")
                    try await sleep(attempt: attempt, response: response)
                    continue
                }
                if !(200...299).contains(response.status) {
                    throw classify(response, domain: domain)
                }
                if response.body.count > 80_000_000 {
                    throw LinkedInError.decoding("A page from \(domain.title) was larger than 80 MB, so it was not loaded.")
                }
                return .data(response.body)
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as LinkedInError {
                if isRetryable(error), attempt < attempts {
                    lastError = error
                    logger.error("Snapshot \(domain.rawValue, privacy: .public) retryable failure")
                    try await sleep(attempt: attempt, response: nil)
                    continue
                }
                throw error
            } catch {
                let wrapped = LinkedInError.transport(error.localizedDescription)
                if attempt < attempts {
                    lastError = wrapped
                    try await sleep(attempt: attempt, response: nil)
                    continue
                }
                throw wrapped
            }
        }
        throw lastError ?? LinkedInError.transport("LinkedIn did not respond.")
    }

    private func sleep(attempt: Int, response: HTTPResponse?) async throws {
        var nanos = retry.delayNanoseconds(attempt)
        if let header = response?.header("Retry-After"), let seconds = Double(header) {
            let capped = min(20, max(0, seconds))
            nanos = UInt64(capped * 1_000_000_000)
        }
        if nanos > 0 {
            try await Task.sleep(nanoseconds: nanos)
        }
    }

    private func isRetryable(_ error: LinkedInError) -> Bool {
        switch error {
        case .rateLimited, .transport:
            true
        case .http(let status, _):
            (500...599).contains(status)
        default:
            false
        }
    }

    private func classify(_ response: HTTPResponse, domain: SnapshotDomain) -> LinkedInError {
        let message = errorMessage(from: response.body)
        switch response.status {
        case 401:
            return .unauthorized(message)
        case 403:
            return .forbidden(message)
        case 426:
            return .nonexistentVersion(message)
        case 429:
            return .rateLimited(message)
        default:
            return .http(status: response.status, message: message)
        }
    }

    private func isNoData(status: Int, body: Data) -> Bool {
        guard status == 404 else { return false }
        let text = String(data: body, encoding: .utf8)?.lowercased() ?? ""
        return text.contains("no data found")
    }

    private func errorMessage(from body: Data) -> String {
        let fallback = String(data: body, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard let value = try? JSONParser.parse(body), case .object(let fields) = value else {
            return String(fallback.prefix(300))
        }
        let code = fields.first { $0.key == "code" || $0.key == "serviceErrorCode" }?.value.inlineText
        let message = fields.first { $0.key == "message" || $0.key == "serviceErrorMessage" }?.value.inlineText
        let combined: String
        if let code, let message, !message.isEmpty, code != message {
            combined = "\(code): \(message)"
        } else {
            combined = message ?? code ?? fallback
        }
        return String(combined.prefix(300))
    }

    private func makeURL(domain: SnapshotDomain, start: Int?) throws -> URL {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw LinkedInError.transport("The LinkedIn base URL is invalid.")
        }
        components.path = "/rest/memberSnapshotData"
        var items = [
            URLQueryItem(name: "q", value: "criteria"),
            URLQueryItem(name: "domain", value: domain.rawValue),
        ]
        if let start {
            items.append(URLQueryItem(name: "start", value: String(start)))
        }
        components.queryItems = items
        guard let url = components.url else {
            throw LinkedInError.transport("Could not build the snapshot URL.")
        }
        return url
    }

    private func isSnapshotURL(_ url: URL) -> Bool {
        url.scheme == "https"
            && url.host?.lowercased() == baseURL.host?.lowercased()
            && url.path == "/rest/memberSnapshotData"
    }

    private func parsePage(_ data: Data) throws -> ParsedPage {
        let root = try JSONParser.parse(data)
        guard case .object(let fields) = root else {
            throw JSONParseError(message: "Snapshot response was not a JSON object.", offset: 0)
        }
        if let message = fields.first(where: { $0.key == "message" })?.value.inlineText.lowercased(),
           message.contains("no data found"),
           !fields.contains(where: { $0.key == "elements" }) {
            return ParsedPage(records: [], nextURL: nil, startIndex: nil, unrecognized: false)
        }
        let elementsValue = fields.first { $0.key == "elements" }?.value
        let elements: [JSONValue]
        switch elementsValue {
        case .array(let values):
            elements = values
        case .object:
            elements = [elementsValue].compactMap { $0 }
        case .none, .null:
            elements = []
        default:
            throw JSONParseError(message: "Snapshot elements were not a list.", offset: 0)
        }

        var records: [SnapshotRecord] = []
        var unrecognized = false
        for element in elements {
            guard case .object(let elementFields) = element else {
                unrecognized = true
                continue
            }
            let dataValue = elementFields.first { $0.key == "snapshotData" }?.value
            switch dataValue {
            case .array(let rows):
                for row in rows {
                    records.append(record(from: row))
                }
            case .object:
                if let dataValue {
                    records.append(record(from: dataValue))
                }
            default:
                unrecognized = true
            }
        }

        let paging = fields.first { $0.key == "paging" }?.value
        return ParsedPage(
            records: records,
            nextURL: nextURL(in: paging),
            startIndex: startIndex(in: paging),
            unrecognized: unrecognized && records.isEmpty
        )
    }

    /// Paging metadata can change while the rows stay the same. Compare the row contents, not the whole response.
    private func rowSignature(_ record: SnapshotRecord) -> String {
        let ordered = record.fields.sorted { $0.key < $1.key }
        return JSONValue.object(ordered).jsonText(pretty: false)
    }

    private func record(from value: JSONValue) -> SnapshotRecord {
        switch value {
        case .object(let fields):
            return SnapshotRecord(fields: fields)
        default:
            return SnapshotRecord(fields: [JSONField(key: "Value", value: value)])
        }
    }

    private func nextURL(in paging: JSONValue?) -> URL? {
        guard case .object(let fields) = paging,
              case .array(let links) = fields.first(where: { $0.key == "links" })?.value
        else { return nil }
        for link in links {
            guard case .object(let linkFields) = link else { continue }
            let rel = linkFields.first { $0.key == "rel" }?.value
            guard case .string(let relation) = rel, relation == "next" else { continue }
            guard case .string(let href) = linkFields.first(where: { $0.key == "href" })?.value else { continue }
            return resolve(href)
        }
        return nil
    }

    private func startIndex(in paging: JSONValue?) -> Int? {
        guard case .object(let fields) = paging else { return nil }
        guard case .number(let number) = fields.first(where: { $0.key == "start" })?.value else { return nil }
        return Int(number)
    }

    private func resolve(_ href: String) -> URL? {
        if let absolute = URL(string: href), absolute.host != nil {
            return absolute
        }
        return URL(string: href, relativeTo: baseURL)?.absoluteURL
    }
}

private enum PageFetch {
    case data(Data)
    case noData
}

private struct ParsedPage {
    var records: [SnapshotRecord]
    var nextURL: URL?
    var startIndex: Int?
    var unrecognized: Bool
}

private let logger = Logger(subsystem: "local.memberdata", category: "snapshot")
