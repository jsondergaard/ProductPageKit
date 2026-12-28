public import Foundation
public import HTTPTypes
public import ProductPageKitAmazon
public import ProductPageKitCore
public import ProductPageKitHTTP

/// Amazon's App Submission API and its token endpoint, in memory: one app
/// with at most one edit, whose every write has to name the ETag of what it
/// changes. Tokens are granted only to the test profile.
public final class FakeAmazonAppstore: StoreTransport, @unchecked Sendable {
    public struct State: Equatable, Sendable {
        public var defaultLanguage = "en-US"
        public var listings: [String: AmazonListing] = [:]
        /// By language, then by slot.
        public var images: [String: [AmazonImageType: [Data]]] = [:]

        public init() {}
    }

    public struct Edit: Equatable, Sendable {
        public let id: String
        public var status = "IN_PROGRESS"
        public var state: State
    }

    private let lock = NSLock()
    private let published: State?
    private var current: Edit?
    /// How often each resource was written, which is its ETag.
    private var versions: [String: Int] = [:]
    private var log: [String] = []
    private var counter = 0
    private var failing: (method: String, path: String)?

    public static let appID = "com.example.app"
    public static let credentials = AmazonCredentials(clientID: "amzn1.application-oa2-client.test", clientSecret: "test+secret/1=")

    /// - Parameters:
    ///   - published: the live version, or nil for an app without one.
    ///   - open: the upcoming version, when it has one.
    public init(_ published: State? = State(), open: State? = nil) {
        self.published = published
        current = open.map { Edit(id: "edit-open", state: $0) }
    }

    /// The upcoming version, submitted or not.
    public var edit: Edit? { lock.withLock { current } }
    /// `METHOD path` of every API request, in order, from the app's edits on.
    public var requests: [String] { lock.withLock { log } }

    /// Answers the first request whose method is `method` and whose path
    /// contains `path` with a refusal.
    public func fail(_ method: String, _ path: String) {
        lock.withLock { failing = (method, path) }
    }

    public func send(_ request: HTTPRequest, body: Data?) async throws -> (HTTPResponse, Data) {
        lock.withLock { answer(request, body: body ?? Data()) }
    }

    private func answer(_ request: HTTPRequest, body: Data) -> (HTTPResponse, Data) {
        let method = request.method.rawValue, path = request.path ?? ""
        if request.authority == "api.amazon.com" { return token(request, body) }
        guard request.authority == "developer.amazon.com", request.headerFields[.authorization] == "Bearer Atc|test" else {
            return error(401, "no token")
        }
        let base = "/api/appstore/v1/applications/\(Self.appID)"
        guard path.hasPrefix(base + "/edits"), let published else { return error(404, "Application not found") }
        log.append("\(method) \(path.dropFirst(base.count))")
        if let failing, failing.method == method, path.contains(failing.path) {
            self.failing = nil
            return error(400, "scripted failure")
        }
        let parts = path.dropFirst(base.count + "/edits".count).split(separator: "/").map(String.init)
        guard let id = parts.first else {
            switch method {
            case "GET": return current.map(resource) ?? (HTTPResponse(status: .ok), Data())
            case "POST" where current == nil:
                counter += 1
                let edit = Edit(id: "edit-\(counter)", state: published)
                current = edit
                return resource(edit)
            default: return error(412, "An active edit already exists")
            }
        }
        guard var edit = current, edit.id == id else { return error(404, "Edit not found") }
        let route = Array(parts.dropFirst())
        let key = route.filter { $0 != "upload" && $0 != "commit" }.joined(separator: "/")
        let etag = "\"\(key)-\(versions[key, default: 0])\""
        let exists = route.first != "listings" || route.count != 2 || edit.state.listings[route[1]] != nil
        if method != "GET", route != ["validate"], exists, request.headerFields[.ifMatch] != etag {
            return error(412, "The ETag does not match")
        }
        guard method == "GET" || edit.status == "IN_PROGRESS" else { return error(403, "The edit is in review") }

        let answer: (HTTPResponse, Data)
        switch (method, route.first, route.count) {
        case ("GET", nil, 0):
            answer = resource(edit)
        case ("DELETE", nil, 0):
            current = nil
            return (HTTPResponse(status: .noContent), Data())
        case ("POST", "validate", 1):
            let problems = Self.problems(edit.state)
            answer = problems.isEmpty ? resource(edit) : error(403, problems.joined(separator: "; "))
        case ("POST", "commit", 1):
            let problems = Self.problems(edit.state)
            guard problems.isEmpty else { return error(403, problems.joined(separator: "; ")) }
            edit.status = "REVIEW"
            answer = resource(edit)
        case ("GET", "details", 1):
            answer = json(["defaultLanguage": edit.state.defaultLanguage])
        case ("GET", "listings", 1):
            answer = json(["listings": edit.state.listings])
        case ("GET", "listings", 2):
            guard let listing = edit.state.listings[route[1]] else { return error(404, "No listing for \(route[1])") }
            answer = json(listing)
        case ("PUT", "listings", 2):
            guard let listing = try? JSONDecoder().decode(AmazonListing.self, from: body), listing.language == route[1] else {
                return error(400, "bad listing")
            }
            edit.state.listings[route[1]] = listing
            answer = json(listing)
        case (_, "listings", 3...4):
            guard edit.state.listings[route[1]] != nil, let type = AmazonImageType(rawValue: route[2]) else { return error(404, "No such slot") }
            var held = edit.state.images[route[1]]?[type] ?? []
            switch (method, route.count) {
            case ("GET", 3): break
            case ("DELETE", 3): held = []
            case ("POST", 4) where route[3] == "upload" && request.headerFields[.contentType] == "application/octet-stream":
                held = type.holdsOne ? [body] : held + [body]
            default: return error(404, "no route \(method) \(path)")
            }
            edit.state.images[route[1], default: [:]][type] = held
            let images = held.indices.map { ["id": "image-\($0)"] }
            answer = type.holdsOne ? json(images.first.map { ["image": $0] } ?? [:]) : json(["images": images])
        default:
            return error(404, "no route \(method) \(path)")
        }
        current = edit
        if method != "GET" { versions[key, default: 0] += 1 }
        var response = answer.0
        response.headerFields[.eTag] = "\"\(key)-\(versions[key, default: 0])\""
        return (response, answer.1)
    }

    /// What Amazon finds missing when a version is submitted.
    private static func problems(_ state: State) -> [String] {
        state.listings.keys.sorted().flatMap { language in
            let slots: [AmazonImageType] = [.tabletScreenshots, .fireTVScreenshots]
            return ((state.listings[language]?.recentChanges ?? "").isEmpty ? ["error_release_notes_incomplete \(language)"] : [])
                + slots.filter { (state.images[language]?[$0] ?? []).count < 3 }.map { "error_\($0.rawValue)_incomplete \(language)" }
        }
    }

    private func token(_ request: HTTPRequest, _ body: Data) -> (HTTPResponse, Data) {
        var form = URLComponents()
        form.percentEncodedQuery = String(decoding: body, as: UTF8.self)
        let fields = Dictionary(uniqueKeysWithValues: (form.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        guard request.path == "/auth/o2/token", fields == [
            "grant_type": "client_credentials", "client_id": Self.credentials.clientID, "client_secret": "test+secret/1=",
            "scope": "appstore::apps:readwrite",
        ] else {
            return json(["error": "invalid_client", "error_description": "Client authentication failed"], status: 401)
        }
        return json(Token(access_token: "Atc|test", expires_in: 3600))
    }

    private struct Token: Encodable {
        let access_token: String
        let expires_in: Int
    }

    private func resource(_ edit: Edit) -> (HTTPResponse, Data) { json(["id": edit.id, "status": edit.status]) }

    private func json(_ value: some Encodable, status: Int = 200) -> (HTTPResponse, Data) {
        (HTTPResponse(status: .init(code: status)), try! JSONEncoder().encode(value))
    }

    private func error(_ status: Int, _ message: String) -> (HTTPResponse, Data) {
        (HTTPResponse(status: .init(code: status)), Data(message.utf8))
    }
}
