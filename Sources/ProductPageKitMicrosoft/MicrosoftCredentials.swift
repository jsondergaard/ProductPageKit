public import ProductPageKitCore

/// A Microsoft Entra app registration, which Partner Center's User
/// management has as a Manager, and the directory it is in.
public struct MicrosoftCredentials: Sendable {
    public let tenantID: String
    public let clientID: String
    let clientSecret: String

    public init(tenantID: String, clientID: String, clientSecret: String) {
        self.tenantID = tenantID
        self.clientID = clientID
        self.clientSecret = clientSecret
    }

    /// `MICROSOFT_TENANT_ID`, `MICROSOFT_CLIENT_ID` and
    /// `MICROSOFT_CLIENT_SECRET`.
    public init(environment: Environment) throws {
        guard let tenant = environment[Self.tenantVariable], let id = environment[Self.idVariable],
              let secret = environment[Self.secretVariable]
        else { throw MissingMicrosoftCredentials() }
        self.init(tenantID: tenant, clientID: id, clientSecret: secret)
    }

    public static let tenantVariable = "MICROSOFT_TENANT_ID"
    public static let idVariable = "MICROSOFT_CLIENT_ID"
    public static let secretVariable = "MICROSOFT_CLIENT_SECRET"
}

public struct MissingMicrosoftCredentials: Error, CustomStringConvertible {
    public var description: String {
        "Missing \(MicrosoftCredentials.tenantVariable), \(MicrosoftCredentials.idVariable) and \(MicrosoftCredentials.secretVariable), a Microsoft Entra app registration's tenant ID, client ID and key. Put them in the repository's .env or export them. Partner Center's User management adds the registration, with the Manager role."
    }
}
