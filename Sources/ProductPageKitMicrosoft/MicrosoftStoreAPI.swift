public import Foundation
public import ProductPageKitHTTP

/// The Microsoft Store submission API, for one app registration.
///
/// An app has its published submission and at most one pending one, which a
/// new one starts as a copy of. Only a submission made here can be changed
/// here: one made or edited in Partner Center is finished there.
public struct MicrosoftStoreAPI: Sendable {
    let http: StoreAPI
    let transport: any StoreTransport
    let retry: Retry
    let pause: @Sendable (Duration) async throws -> Void

    /// - Parameter pause: waits between two looks at a submission being taken
    ///   in; a test passes over it.
    public init(credentials: MicrosoftCredentials, transport: any StoreTransport = URLSessionStoreTransport(), retry: Retry = Retry(),
                pause: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.transport = transport
        self.retry = retry
        self.pause = pause
        http = StoreAPI(host: Self.host, transport: transport, retry: retry) {
            TokenGrant(url: URL(string: "https://login.microsoftonline.com/\(credentials.tenantID)/oauth2/token")!, fields: [
                "grant_type": "client_credentials",
                "client_id": credentials.clientID,
                "client_secret": credentials.clientSecret,
                "resource": "https://\(Self.host)",
            ])
        }
    }

    static let host = "manage.devcenter.microsoft.com"

    static func path(storeID: String) -> String { "/v1.0/my/applications/\(storeID)" }

    /// The app's submissions: the pending one, and the one customers see.
    public struct Submissions: Sendable {
        public let pending: String?
        public let published: String?
    }

    public func submissions(storeID: String) async throws -> Submissions {
        struct Reference: Decodable { let id: String? }
        struct Application: Decodable {
            let pendingApplicationSubmission: Reference?
            let lastPublishedApplicationSubmission: Reference?
        }
        do {
            let app: Application = try await http.send(.get, Self.path(storeID: storeID)).decoded()
            return Submissions(pending: app.pendingApplicationSubmission?.id, published: app.lastPublishedApplicationSubmission?.id)
        } catch let error as StoreAPIError where error.status == 404 {
            throw MicrosoftAppUnavailable(storeID: storeID, reason: error.message)
        }
    }

    public func submission(_ id: String, storeID: String) async throws -> MicrosoftSubmission {
        let answer = try await http.send(.get, Self.path(storeID: storeID) + "/submissions/\(id)")
        return try MicrosoftSubmission(answer.decoded(), storeID: storeID)
    }

    /// Starts a submission from the published one.
    public func createSubmission(storeID: String) async throws -> MicrosoftSubmission {
        try await explained {
            try await MicrosoftSubmission(http.send(.post, Self.path(storeID: storeID) + "/submissions").decoded(), storeID: storeID)
        }
    }

    /// Saves `submission` whole.
    public func update(_ submission: MicrosoftSubmission) async throws {
        try await explained { _ = try await http.send(.put, submission.path, body: .json(submission.document)) }
    }

    /// Throws a pending submission away.
    public func delete(_ submission: MicrosoftSubmission) async throws {
        try await http.send(.delete, submission.path)
    }

    /// Puts the ZIP archive of every image `submission` waits for where it
    /// takes them from, over one put there before.
    public func upload(_ archive: Data, for submission: MicrosoftSubmission) async throws {
        guard let address = submission.document["fileUploadUrl"]?.string,
              // Microsoft's examples escape the plus signs the address has bare.
              let url = URL(string: address.replacingOccurrences(of: "+", with: "%2B"))
        else { throw NoUploadAddress(submission: submission.id) }
        try await BlobUpload(url: url, transport: transport, retry: retry).put(archive)
    }

    /// Hands the submission in, and returns once Microsoft has taken it for
    /// certification. One it refuses throws what is wrong with it.
    public func commit(_ submission: MicrosoftSubmission) async throws -> String {
        try await explained { _ = try await http.send(.post, submission.path + "/commit") }
        struct Detail: Decodable {
            let code: String?
            let details: String?
        }
        struct Details: Decodable { let errors: [Detail]? }
        struct Progress: Decodable {
            let status: String
            let statusDetails: Details?
        }
        for _ in 0..<Self.looks {
            let progress: Progress = try await http.send(.get, submission.path + "/status").decoded()
            switch progress.status {
            case "CommitStarted": try await pause(Self.betweenLooks)
            case "CommitFailed":
                throw MicrosoftSubmissionRefused(errors: (progress.statusDetails?.errors ?? []).map { detail in
                    [detail.code, detail.details].compactMap { $0 }.joined(separator: ": ")
                })
            default: return progress.status
            }
        }
        return "CommitStarted"
    }

    static let betweenLooks: Duration = .seconds(5)
    /// Ten minutes of them.
    static let looks = 120

    /// `request`, a refusal over the submission's state saying what to do.
    private func explained<Answer>(_ request: () async throws -> Answer) async throws -> Answer {
        do {
            return try await request()
        } catch let error as StoreAPIError where error.status == 409 {
            throw MicrosoftSubmissionConflict(reason: error.message)
        }
    }
}

/// The API knows no such app, or none this registration manages.
public struct MicrosoftAppUnavailable: Error, CustomStringConvertible {
    let storeID: String
    let reason: String

    public var description: String {
        "The Microsoft Store has no app \(storeID) for this app registration: \(reason)\nThe Store ID is under Product identity in Partner Center."
    }
}

/// The submission is not one the API may change now.
public struct MicrosoftSubmissionConflict: Error, CustomStringConvertible {
    let reason: String

    public var description: String {
        "The Microsoft Store refused: \(reason)\nA submission made or edited in Partner Center can only be finished there. Submit it or delete it, then push again."
    }
}

/// Microsoft did not take a submission that was handed in.
public struct MicrosoftSubmissionRefused: Error, CustomStringConvertible {
    let errors: [String]

    public var description: String {
        "The Microsoft Store did not take the submission:" + (errors.isEmpty ? " it gave no reason." : "\n" + errors.map { "  \($0)" }.joined(separator: "\n"))
    }
}

struct NoUploadAddress: Error, CustomStringConvertible {
    let submission: String
    var description: String { "The Microsoft Store gave submission \(submission) nowhere to upload images to." }
}
