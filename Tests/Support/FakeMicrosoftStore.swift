public import Foundation
public import HTTPTypes
public import ProductPageKitHTTP
public import ProductPageKitMicrosoft

/// The Microsoft Store submission API, its token endpoint and the storage
/// its archives go to, in memory: one app with a published submission and at
/// most one pending one. A token's lifetime is text, as Microsoft's is.
public final class FakeMicrosoftStore: StoreTransport, @unchecked Sendable {
    private let lock = NSLock()
    private let published: JSONValue?
    private var pending: JSONValue?
    private var log: [String] = []
    private var blocks: [String: Data] = [:]
    private var stored: Data?
    private var failing: (method: String, path: String, status: Int)?
    private var looks = 0

    public static let storeID = "9NBLGGH4R315"
    public static let credentials = MicrosoftCredentials(tenantID: "tenant", clientID: "client", clientSecret: "test+secret/1=")

    /// - Parameters:
    ///   - published: the published submission's listings, or nil for an app
    ///     without one.
    ///   - pending: the pending submission's listings and status.
    public init(_ published: [String: JSONValue]? = [:], pending: (listings: [String: JSONValue], status: String)? = nil) {
        self.published = published.map { Self.submission("1", "Published", $0) }
        self.pending = pending.map { Self.submission("2", $0.status, $0.listings) }
    }

    /// The pending submission.
    public var submission: MicrosoftSubmission? {
        lock.withLock { pending.flatMap { try? MicrosoftSubmission($0, storeID: Self.storeID) } }
    }
    /// The archive last put together in the storage.
    public var archive: Data? { lock.withLock { stored } }
    /// `METHOD path` of every request but the token's, in order.
    public var requests: [String] { lock.withLock { log } }

    /// Has the next `method` to a path containing `path` answered with
    /// `status`.
    public func fail(_ method: String, _ path: String, status: Int = 400) { lock.withLock { failing = (method, path, status) } }

    /// What the errors of a refused hand-in say, or nil to take it.
    public var refusal: String?

    public static func listing(_ values: [String: JSONValue], images: [(name: String, type: String, status: String)] = []) -> JSONValue {
        let images = images.map { JSONValue.object(["fileName": .string($0.name), "fileStatus": .string($0.status), "id": .string("id-\($0.name)"),
                                                    "imageType": .string($0.type)]) }
        return .object(["baseListing": .object(values.merging(["images": .array(images)]) { $1 }), "platformOverrides": .object([:])])
    }

    private static func submission(_ id: String, _ status: String, _ listings: [String: JSONValue]) -> JSONValue {
        .object(["id": .string(id), "status": .string(status), "listings": .object(listings), "applicationCategory": .string("Entertainment"),
                 "pricing": .object(["priceId": .string("Free"), "sales": .array([])]), "targetPublishDate": .null, "automaticBackupEnabled": .bool(false),
                 "allowanceRatio": .number(0.5),
                 "fileUploadUrl": .string("https://store.blob.core.windows.net/ingestion/\(id)?sv=2014-02-14&sr=b&sig=a+b%3D&sp=rwl")])
    }

    public func send(_ request: HTTPRequest, body: Data?) async throws -> (HTTPResponse, Data) {
        lock.withLock { answer(request, body: body ?? Data()) }
    }

    private func answer(_ request: HTTPRequest, body: Data) -> (HTTPResponse, Data) {
        let method = request.method.rawValue, path = request.path ?? ""
        if request.authority == "login.microsoftonline.com" { return token(path, body) }
        log.append("\(method) \(path)")
        if let failing, failing.method == method, path.contains(failing.path) {
            self.failing = nil
            return error(failing.status, "scripted failure")
        }
        if request.authority == "store.blob.core.windows.net" { return store(path, body) }
        let app = "/v1.0/my/applications/\(Self.storeID)"
        guard request.headerFields[.authorization] == "Bearer test" else { return error(401, "no token") }
        guard path.hasPrefix(app) else { return error(404, "Application not found") }
        let route = path.dropFirst(app.count).split(separator: "/").map(String.init)
        switch (method, route.count) {
        case ("GET", 0):
            var resource: [String: JSONValue] = ["id": .string(Self.storeID)]
            if published != nil { resource["lastPublishedApplicationSubmission"] = .object(["id": .string("1")]) }
            if pending != nil { resource["pendingApplicationSubmission"] = .object(["id": .string("2")]) }
            return json(.object(resource))
        case ("POST", 1):
            guard pending == nil, let published else { return error(409, "InvalidState") }
            pending = Self.submission("2", "PendingCommit", published["listings"]?.object ?? [:])
            return json(pending!)
        case ("GET", 2): return (route[1] == "1" ? published : pending).map { json($0) } ?? error(404, "Submission not found")
        case ("PUT", 2):
            pending = try? JSONDecoder().decode(JSONValue.self, from: body)
            return json(pending!)
        case ("DELETE", 2):
            pending = nil
            return (HTTPResponse(status: .noContent), Data())
        case ("POST", 3):
            pending!["status"] = .string("CommitStarted")
            return json(.object(["status": .string("CommitStarted")]))
        case ("GET", 3):
            looks += 1
            if looks > 1 { pending!["status"] = .string(refusal == nil ? "PreProcessing" : "CommitFailed") }
            let errors = refusal.map { [JSONValue.object(["code": .string("MissingFiles"), "details": .string($0)])] } ?? []
            return json(.object(["status": pending!["status"]!, "statusDetails": .object(["errors": .array(errors)])]))
        default: return error(400, "unexpected request")
        }
    }

    /// Azure's Put Block and Put Block List.
    private func store(_ path: String, _ body: Data) -> (HTTPResponse, Data) {
        let query = URLComponents(string: path)?.queryItems ?? []
        func value(_ name: String) -> String? { query.first { $0.name == name }?.value }
        guard path.contains("sig=a%2Bb%3D") else { return error(403, "AuthenticationFailed") }
        if value("comp") == "block", let id = value("blockid") {
            blocks[id] = body
        } else if value("comp") == "blocklist" {
            let ids = String(decoding: body, as: UTF8.self).matches(of: /<Latest>([^<]+)<\/Latest>/).map { String($0.1) }
            guard ids.allSatisfy({ blocks[$0] != nil }) else { return error(400, "InvalidBlockList") }
            stored = ids.reduce(into: Data()) { $0 += blocks[$1]! }
        } else {
            return error(400, "unexpected upload")
        }
        return (HTTPResponse(status: .created), Data())
    }

    private func token(_ path: String, _ body: Data) -> (HTTPResponse, Data) {
        guard path == "/tenant/oauth2/token",
              body == Data("grant_type=client_credentials&client_id=client&client_secret=test%2Bsecret%2F1%3D&resource=https%3A%2F%2Fmanage.devcenter.microsoft.com".utf8)
        else { return json(.object(["error": .string("invalid_client"), "error_description": .string("Invalid client secret")]), status: 401) }
        return json(.object(["access_token": .string("test"), "expires_in": .string("3599")]))
    }

    private func json(_ value: JSONValue, status: Int = 200) -> (HTTPResponse, Data) {
        (HTTPResponse(status: .init(code: status)), try! JSONEncoder().encode(value))
    }

    private func error(_ status: Int, _ message: String) -> (HTTPResponse, Data) {
        (HTTPResponse(status: .init(code: status)), Data(message.utf8))
    }
}
