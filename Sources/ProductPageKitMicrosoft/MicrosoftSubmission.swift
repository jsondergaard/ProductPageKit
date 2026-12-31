public import ProductPageKitCore

/// A submission as the API wrote it, with the listings changed here.
public struct MicrosoftSubmission: Equatable, Sendable {
    public let storeID: String
    public let id: String
    public private(set) var document: JSONValue

    public init(_ document: JSONValue, storeID: String) throws {
        guard let id = document["id"]?.string else { throw UnreadableSubmission() }
        self.storeID = storeID
        self.id = id
        self.document = document
    }

    var path: String { MicrosoftStoreAPI.path(storeID: storeID) + "/submissions/\(id)" }

    public var status: String { document["status"]?.string ?? "" }

    /// Whether Microsoft has it, so that nothing in it can change.
    public var isWithMicrosoft: Bool { Self.withMicrosoft.contains(status) }

    static let withMicrosoft: Set<String> = [
        "CommitStarted", "PreProcessing", "Certification", "Release", "PendingPublication", "Publishing",
    ]

    /// The languages it has a listing in, in lower case.
    public var languages: [String] { listings.keys.map { $0.lowercased() } }

    private var listings: [String: JSONValue] { document["listings"]?.object ?? [:] }

    /// The key a listing is under, whatever its case.
    private func key(_ language: String) -> String { listings.keys.first { $0.lowercased() == language } ?? language }

    private func listing(_ language: String) -> JSONValue? { listings[key(language)]?["baseListing"] }

    private mutating func change(_ language: String, _ change: (inout JSONValue) -> Void) {
        let key = key(language)
        var listing = listings[key] ?? .object(["platformOverrides": .object([:])])
        var base = listing["baseListing"] ?? .object(["images": .array([])])
        change(&base)
        listing["baseListing"] = base
        var listings = listings
        listings[key] = listing
        document["listings"] = .object(listings)
    }

    // MARK: - Text

    /// The API's names of the listing's text, and whether it keeps a list
    /// of what the catalog has one of per line.
    private static let texts: [(field: Field, name: String, isList: Bool)] = [
        (.microsoftTitle, "title", false),
        (.microsoftDescription, "description", false),
        (.microsoftReleaseNotes, "releaseNotes", false),
        (.microsoftFeatures, "features", true),
        (.microsoftSearchTerms, "keywords", true),
        (.microsoftShortDescription, "shortDescription", false),
    ]

    /// A language's text, without the fields that are empty.
    public func text(_ language: String) -> [Field: String] {
        guard let listing = listing(language) else { return [:] }
        return Dictionary(uniqueKeysWithValues: Self.texts.compactMap { field, name, isList in
            let value = isList ? listing[name]?.array?.compactMap(\.string).joined(separator: "\n") : listing[name]?.string
            return value.flatMap { $0.isEmpty ? nil : (field, $0) }
        })
    }

    /// Writes the fields `text` holds, leaving the listing's others as they
    /// are, or makes the listing.
    public mutating func write(_ text: [Field: String], language: String) {
        change(language) { listing in
            for (field, name, isList) in Self.texts {
                guard let value = text[field] else { continue }
                listing[name] = isList ? .array(Field.lines(of: value).map(JSONValue.string)) : .string(value)
            }
        }
    }

    // MARK: - Images

    private enum FileStatus {
        static let pendingUpload = "PendingUpload"
        static let pendingDelete = "PendingDelete"
    }

    private func images(_ language: String) -> [JSONValue] { listing(language)?["images"]?.array ?? [] }

    /// The names of the images a slot holds, in order.
    public func images(_ language: String, _ type: MicrosoftImageType) -> [String] {
        images(language).filter { $0.isImage(of: type) && $0["fileStatus"]?.string != FileStatus.pendingDelete }
            .map { $0["fileName"]?.string ?? "" }
    }

    /// Makes a slot hold exactly the files `names`, paths in the archive to
    /// upload. An image the Store has is only gone once it is marked, and
    /// one that waited for its file is dropped.
    public mutating func replaceImages(_ names: [String], language: String, type: MicrosoftImageType) {
        let kept = images(language).compactMap { image -> JSONValue? in
            guard image.isImage(of: type) else { return image }
            guard image["fileStatus"]?.string != FileStatus.pendingUpload else { return nil }
            var image = image
            image["fileStatus"] = .string(FileStatus.pendingDelete)
            return image
        }
        let added = names.map { name in
            JSONValue.object(["fileName": .string(name), "fileStatus": .string(FileStatus.pendingUpload), "imageType": .string(type.rawValue)])
        }
        change(language) { $0["images"] = .array(kept + added) }
    }

    /// Every image that waits for its file, which the archive has to hold.
    public var pendingImages: [String] {
        listings.keys.sorted().flatMap { language in
            images(language.lowercased()).filter { $0["fileStatus"]?.string == FileStatus.pendingUpload }.compactMap { $0["fileName"]?.string }
        }
    }
}

private extension JSONValue {
    func isImage(of type: MicrosoftImageType) -> Bool { self["imageType"]?.string == type.rawValue }
}

struct UnreadableSubmission: Error, CustomStringConvertible {
    var description: String { "The Microsoft Store answered with a submission that has no id." }
}
