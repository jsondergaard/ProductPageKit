import Foundation
public import ProductPageKitHTTP

/// The Amazon App Submission API, for one security profile.
///
/// An app has at most one edit: its upcoming version, which the Developer
/// Console shows and edits too. Every write names the version of what it
/// changes by its ETag, so one made in between is not overwritten.
public struct AmazonAppstoreAPI: Sendable {
    let http: StoreAPI

    public init(credentials: AmazonCredentials, transport: any StoreTransport = URLSessionStoreTransport(), retry: Retry = Retry()) {
        http = StoreAPI(host: "developer.amazon.com", transport: transport, retry: retry) {
            TokenGrant(url: URL(string: "https://api.amazon.com/auth/o2/token")!, fields: [
                "grant_type": "client_credentials",
                "client_id": credentials.clientID,
                "client_secret": credentials.clientSecret,
                "scope": "appstore::apps:readwrite",
            ])
        }
    }

    struct EditResource: Decodable {
        let id: String?
        let status: String?
    }

    static func path(appID: String) -> String { "/api/appstore/v1/applications/\(appID)/edits" }

    /// The app's upcoming version, or nil when it has none. One Amazon is
    /// reviewing or publishing cannot be changed, and throws.
    public func openEdit(appID: String) async throws -> AmazonEdit? {
        let found: EditResource = try await explained(appID: appID) {
            try await http.send(.get, Self.path(appID: appID)).decoded()
        }
        guard let id = found.id else { return nil }
        if let status = found.status, status != Self.writable { throw AmazonVersionLocked(status: status) }
        return AmazonEdit(api: self, appID: appID, id: id)
    }

    /// Starts an upcoming version from the live one.
    public func createEdit(appID: String) async throws -> AmazonEdit {
        let created: EditResource = try await explained(appID: appID) {
            try await http.send(.post, Self.path(appID: appID)).decoded()
        }
        guard let id = created.id else {
            throw StoreAPIError(status: 200, method: "POST", path: Self.path(appID: appID), message: "the answer names no edit")
        }
        return AmazonEdit(api: self, appID: appID, id: id)
    }

    /// The status of an upcoming version that has not been submitted.
    static let writable = "IN_PROGRESS"

    /// `request`, a refusal saying what in the Developer Console causes it.
    private func explained<Answer>(appID: String, _ request: () async throws -> Answer) async throws -> Answer {
        do {
            return try await request()
        } catch let error as StoreAPIError where error.status == 404 {
            throw AmazonAppUnavailable(appID: appID, reason: error.message)
        } catch let error as StoreAPIError where error.status == 412 {
            throw AmazonVersionLocked(status: error.message)
        }
    }
}

/// The API knows no such app, or none it can change.
public struct AmazonAppUnavailable: Error, CustomStringConvertible {
    let appID: String
    let reason: String

    public var description: String {
        "Amazon's API has no app \(appID) for this security profile: \(reason)\nIt takes an app once its first version is live. Until then, `amazon export` writes the files to upload in the Developer Console."
    }
}

/// The upcoming version cannot be changed now.
public struct AmazonVersionLocked: Error, CustomStringConvertible {
    let status: String

    public var description: String {
        "The app's version in the Developer Console cannot be changed now: \(status). Wait until Amazon has reviewed and published it, or cancel the submission there."
    }
}
