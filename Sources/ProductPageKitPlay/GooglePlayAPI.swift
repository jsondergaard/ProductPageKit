import Foundation
import ProductPageKitCore
public import ProductPageKitHTTP

/// The Google Play Developer Publishing API, for one service account.
///
/// Every read and write goes through an edit: a draft of the app's listing
/// that nothing outside it sees until it is committed.
public struct GooglePlayAPI: Sendable {
    let http: StoreAPI

    public init(credentials: PlayCredentials, transport: any StoreTransport = URLSessionStoreTransport(), retry: Retry = Retry()) {
        http = StoreAPI(host: "androidpublisher.googleapis.com", transport: transport, retry: retry) {
            TokenGrant(url: credentials.tokenURI, fields: [
                "grant_type": "urn:ietf:params:oauth:grant-type:jwt-bearer",
                "assertion": try Self.assertion(credentials, issuedAt: Date()),
            ])
        }
    }

    static let scope = "https://www.googleapis.com/auth/androidpublisher"

    /// Opens an edit of `packageName`'s listing.
    public func edit(packageName: String) async throws -> PlayEdit {
        struct Created: Decodable { let id: String }
        let created: Created = try await http.send(.post, "/androidpublisher/v3/applications/\(packageName)/edits",
                                                   body: .json([String: String]())).decoded()
        return PlayEdit(api: self, packageName: packageName, id: created.id)
    }

    /// The JWT the account signs to ask for a token: good for an hour, for
    /// the Publishing API's scope.
    static func assertion(_ credentials: PlayCredentials, issuedAt now: Date) throws -> String {
        let issued = Int(now.timeIntervalSince1970)
        let header = #"{"alg":"RS256","typ":"JWT"}"#
        let claims: [String: Any] = [
            "iss": credentials.clientEmail, "scope": scope, "aud": credentials.tokenURI.absoluteString,
            "iat": issued, "exp": issued + 3600,
        ]
        let signed = base64URL(Data(header.utf8)) + "." + base64URL(try JSONSerialization.data(withJSONObject: claims, options: .sortedKeys))
        return signed + "." + base64URL(try credentials.sign(Data(signed.utf8)))
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
