public import ProductPageKitCore

/// A security profile's client ID and secret, which the Developer Console's
/// API Access page has attached to the App Submission API.
public struct AmazonCredentials: Sendable {
    public let clientID: String
    let clientSecret: String

    public init(clientID: String, clientSecret: String) {
        self.clientID = clientID
        self.clientSecret = clientSecret
    }

    /// `AMAZON_CLIENT_ID` and `AMAZON_CLIENT_SECRET`.
    public init(environment: Environment) throws {
        guard let id = environment[Self.idVariable], let secret = environment[Self.secretVariable] else {
            throw MissingAmazonCredentials()
        }
        self.init(clientID: id, clientSecret: secret)
    }

    public static let idVariable = "AMAZON_CLIENT_ID"
    public static let secretVariable = "AMAZON_CLIENT_SECRET"
}

public struct MissingAmazonCredentials: Error, CustomStringConvertible {
    public var description: String {
        "Missing \(AmazonCredentials.idVariable) and \(AmazonCredentials.secretVariable), a security profile's client ID and secret. Put them in the repository's .env or export them. The profile needs the App Submission API, which the Developer Console's API Access page attaches."
    }
}
