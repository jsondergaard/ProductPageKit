public import Foundation
public import HTTPTypes
import HTTPTypesFoundation

/// Sends one request and returns the answer, whatever its status: URLSession,
/// or a fake in tests.
public protocol StoreTransport: Sendable {
    func send(_ request: HTTPRequest, body: Data?) async throws -> (HTTPResponse, Data)
}

public struct URLSessionStoreTransport: StoreTransport {
    public init() {}

    public func send(_ request: HTTPRequest, body: Data?) async throws -> (HTTPResponse, Data) {
        let (data, response) = if let body {
            try await URLSession.shared.upload(for: request, from: body)
        } else {
            try await URLSession.shared.data(for: request)
        }
        return (response, data)
    }
}

/// A store's JSON API on one host, called with an OAuth access token. A busy
/// answer is sent again as `retry` allows, and a response of 400 or more
/// throws `StoreAPIError` with the store's own explanation.
public struct StoreAPI: Sendable {
    public struct Body: Sendable {
        let data: Data
        let contentType: String

        public init(_ data: Data, contentType: String) {
            self.data = data
            self.contentType = contentType
        }

        public static func json(_ value: some Encodable) throws -> Body {
            Body(try JSONEncoder().encode(value), contentType: "application/json")
        }
    }

    /// An answer below 400.
    public struct Answer: Sendable {
        let method: HTTPRequest.Method
        let path: String
        let data: Data
        /// The version of what was read, which a write to it names.
        public let etag: String?

        /// The body, an empty one read as `{}`.
        public func decoded<Value: Decodable>(_ type: Value.Type = Value.self) throws -> Value {
            do {
                return try JSONDecoder().decode(Value.self, from: data.isEmpty ? Data("{}".utf8) : data)
            } catch {
                throw StoreAPIError(status: 200, method: method.rawValue, path: path,
                                    message: "the answer could not be read: \(String(decoding: data, as: UTF8.self))")
            }
        }
    }

    let host: String
    let transport: any StoreTransport
    let retry: Retry
    let tokens: AccessTokens

    /// - Parameter grant: the request that trades the account's credentials
    ///   for an access token.
    public init(host: String, transport: any StoreTransport, retry: Retry, grant: @escaping @Sendable () throws -> TokenGrant) {
        self.host = host
        self.transport = transport
        self.retry = retry
        tokens = AccessTokens(grant: grant)
    }

    @discardableResult
    public func send(_ method: HTTPRequest.Method, _ path: String, query: String? = nil, ifMatch: String? = nil,
                     body: Body? = nil) async throws -> Answer {
        let token = try await tokens.current(transport: transport, retry: retry)
        var request = HTTPRequest(method: method, scheme: "https", authority: host, path: path + (query.map { "?\($0)" } ?? ""))
        request.headerFields[.authorization] = "Bearer \(token)"
        request.headerFields[.contentType] = body?.contentType
        request.headerFields[.ifMatch] = ifMatch
        let (response, data) = try await retry.send(method) { try await transport.send(request, body: body?.data) }
        guard response.status.code < 400 else {
            throw StoreAPIError(status: response.status.code, method: method.rawValue, path: path, message: StoreAPIError.message(in: data))
        }
        return Answer(method: method, path: path, data: data, etag: response.headerFields[.eTag])
    }
}

/// A request for an access token: form fields sent to `url`.
public struct TokenGrant: Sendable {
    let url: URL
    let fields: KeyValuePairs<String, String>

    public init(url: URL, fields: KeyValuePairs<String, String>) {
        self.url = url
        self.fields = fields
    }

    var body: Data {
        Data(fields.map { "\(Self.escaped($0.key))=\(Self.escaped($0.value))" }.joined(separator: "&").utf8)
    }

    /// Everything but RFC 3986's unreserved characters, percent-encoded.
    private static func escaped(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: unreserved)!
    }

    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
}

/// Access tokens for one account, each kept until shortly before it
/// expires. Requests that need one while it is being fetched wait for that
/// fetch rather than starting their own.
actor AccessTokens {
    private let grant: @Sendable () throws -> TokenGrant
    private var token: (value: String, expires: Date)?
    private var fetching: Task<(value: String, expires: Date), any Error>?

    init(grant: @escaping @Sendable () throws -> TokenGrant) {
        self.grant = grant
    }

    func current(transport: any StoreTransport, retry: Retry, now: Date = Date()) async throws -> String {
        if let token, token.expires.timeIntervalSince(now) > 60 { return token.value }
        let fetch = fetching ?? Task { [grant] in try await Self.fetch(grant(), transport: transport, retry: retry, now: now) }
        fetching = fetch
        defer { fetching = nil }
        let fetched = try await fetch.value
        token = fetched
        return fetched.value
    }

    private static func fetch(_ grant: TokenGrant, transport: any StoreTransport, retry: Retry,
                              now: Date) async throws -> (value: String, expires: Date) {
        var request = HTTPRequest(method: .post, scheme: grant.url.scheme, authority: grant.url.host(), path: grant.url.path())
        request.headerFields[.contentType] = "application/x-www-form-urlencoded"
        let (response, data) = try await retry.send(.post) { try await transport.send(request, body: grant.body) }
        struct Granted: Decodable {
            let access_token: String
            /// Seconds, which Microsoft Entra writes as text.
            let expires_in: Int

            enum CodingKeys: CodingKey { case access_token, expires_in }

            init(from decoder: any Decoder) throws {
                let values = try decoder.container(keyedBy: CodingKeys.self)
                access_token = try values.decode(String.self, forKey: .access_token)
                if let text = try? values.decode(String.self, forKey: .expires_in), let seconds = Int(text) {
                    expires_in = seconds
                } else {
                    expires_in = try values.decode(Int.self, forKey: .expires_in)
                }
            }
        }
        guard response.status.code < 400, let granted = try? JSONDecoder().decode(Granted.self, from: data) else {
            throw StoreAPIError(status: response.status.code, method: "POST", path: grant.url.absoluteString,
                                message: StoreAPIError.message(in: data))
        }
        return (granted.access_token, now.addingTimeInterval(TimeInterval(granted.expires_in)))
    }
}

/// A response of 400 or more, with the store's explanation.
public struct StoreAPIError: Error, CustomStringConvertible {
    public let status: Int
    public let method: String
    public let path: String
    public let message: String

    public init(status: Int, method: String, path: String, message: String) {
        self.status = status
        self.method = method
        self.path = path
        self.message = message
    }

    public var description: String { "\(method) \(path) -> \(status): \(message)" }

    /// The message of an API's or a token endpoint's error body, or the body
    /// itself.
    static func message(in data: Data) -> String {
        struct Body: Decodable {
            struct Detail: Decodable { let message: String? }
            let error: Detail?
        }
        struct TokenError: Decodable { let error_description: String? }
        let decoder = JSONDecoder()
        return (try? decoder.decode(Body.self, from: data))?.error?.message
            ?? (try? decoder.decode(TokenError.self, from: data))?.error_description
            ?? String(decoding: data, as: UTF8.self)
    }
}
