public import Foundation
import HTTPTypes
public import ProductPageKitCore
import ProductPageKitHTTP

/// An app's upcoming version. A change is saved in it at once, where the
/// Developer Console shows it, and reaches customers after `commit` and
/// Amazon's review.
public struct AmazonEdit: Sendable {
    let api: AmazonAppstoreAPI
    public let appID: String
    public let id: String

    private var path: String { "\(AmazonAppstoreAPI.path(appID: appID))/\(id)" }

    /// The language shown where a listing has no translation, which cannot
    /// be changed.
    public func defaultLanguage() async throws -> String? {
        struct Details: Decodable { let defaultLanguage: String? }
        let details: Details = try await api.http.send(.get, path + "/details").decoded()
        return details.defaultLanguage.map(Self.hyphenated)
    }

    /// Every language's listing text, by language.
    public func listings() async throws -> [String: AmazonListing] {
        struct Page: Decodable { let listings: [String: AmazonListing]? }
        let page: Page = try await api.http.send(.get, path + "/listings").decoded()
        return Dictionary((page.listings ?? [:]).map { (Self.hyphenated($0), $1) }) { first, _ in first }
    }

    /// Amazon's guide writes `en_US` where the API answers `en-US`.
    private static func hyphenated(_ language: String) -> String { language.replacingOccurrences(of: "_", with: "-") }

    /// Writes the fields `text` holds of a language's listing, leaving the
    /// others as they are, or creates the listing. The API takes whole
    /// listings alone, so the one there is read first.
    public func updateListing(language: String, _ text: AmazonListing) async throws {
        let path = path + "/listings/\(language)"
        let current: StoreAPI.Answer?
        do {
            current = try await api.http.send(.get, path)
        } catch let error as StoreAPIError where error.status == 404 {
            current = nil
        }
        var listing = try current?.decoded(AmazonListing.self) ?? AmazonListing()
        listing.fill(from: text)
        listing.language = language
        try await api.http.send(.put, path, ifMatch: current?.etag, body: .json(listing))
    }

    /// How many images a slot holds in one language.
    public func imageCount(language: String, type: AmazonImageType) async throws -> Int {
        try await slot(language, type).count
    }

    /// Makes a slot hold exactly `images`, in order. Amazon tells nothing of
    /// an image it holds but an id, so every one is sent.
    public func replaceImages(_ images: [Data], language: String, type: AmazonImageType) async throws {
        let path = slotPath(language, type)
        // An upload to a slot of one replaces what it holds.
        if !type.holdsOne {
            let held = try await slot(language, type)
            if held.count > 0 { try await api.http.send(.delete, path, ifMatch: held.etag) }
        }
        for image in images {
            // Each upload changes the slot, and so its ETag.
            try await api.http.send(.post, path + "/upload", ifMatch: try await slot(language, type).etag,
                                    body: .init(image, contentType: "application/octet-stream"))
        }
    }

    private func slotPath(_ language: String, _ type: AmazonImageType) -> String { path + "/listings/\(language)/\(type.rawValue)" }

    private func slot(_ language: String, _ type: AmazonImageType) async throws -> (count: Int, etag: String?) {
        struct Image: Decodable { let id: String? }
        struct Assets: Decodable {
            let image: Image?
            let images: [Image]?
        }
        let answer = try await api.http.send(.get, slotPath(language, type))
        let assets: Assets = try answer.decoded()
        return ((assets.images ?? [assets.image].compactMap { $0 }).count { $0.id != nil }, answer.etag)
    }

    /// Asks Amazon whether the version is complete; what is missing throws.
    public func validate() async throws {
        try await api.http.send(.post, path + "/validate")
    }

    /// Submits the version for review, after which nothing can change it.
    public func commit() async throws {
        try await api.http.send(.post, path + "/commit", ifMatch: try await etag())
    }

    /// Throws the version away with everything in it.
    public func delete() async throws {
        try await api.http.send(.delete, path, ifMatch: try await etag())
    }

    private func etag() async throws -> String? { try await api.http.send(.get, path).etag }
}

/// A language's listing text. A nil field is one Amazon has no value for,
/// or, in an update, one to leave as it is.
public struct AmazonListing: Codable, Equatable, Sendable {
    public var language: String?
    public var title: String?
    public var shortDescription: String?
    public var fullDescription: String?
    /// What's new in the version, which Amazon asks of an update alone.
    public var recentChanges: String?
    public var featureBullets: [String]?
    /// In no order: Amazon keeps a set.
    public var keywords: [String]?

    public init(language: String? = nil, title: String? = nil, shortDescription: String? = nil, fullDescription: String? = nil,
                recentChanges: String? = nil, featureBullets: [String]? = nil, keywords: [String]? = nil) {
        self.language = language
        self.title = title
        self.shortDescription = shortDescription
        self.fullDescription = fullDescription
        self.recentChanges = recentChanges
        self.featureBullets = featureBullets
        self.keywords = keywords
    }

    mutating func fill(from text: AmazonListing) {
        title = text.title ?? title
        shortDescription = text.shortDescription ?? shortDescription
        fullDescription = text.fullDescription ?? fullDescription
        recentChanges = text.recentChanges ?? recentChanges
        featureBullets = text.featureBullets ?? featureBullets
        keywords = text.keywords ?? keywords
    }
}
