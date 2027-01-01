import Foundation

/// A piece of store copy kept in the String Catalog: a field a store holds,
/// or a line of a screenshot's or video's caption.
///
/// The caps are the stores'. App Store Connect enforces them at submission
/// against the whole update, and the rejection names neither the field nor
/// the locale; the other stores refuse the edit. So `metadata check`
/// holds every value to them first.
public struct Field: Hashable, Sendable {
    /// What a cap counts.
    public enum Unit: String, Hashable, Sendable {
        case characters
        /// Of UTF-8.
        case bytes

        func length(of value: String) -> Int {
            switch self {
            case .characters: value.count
            case .bytes: value.utf8.count
            }
        }
    }

    /// The catalog key.
    public let key: String
    /// What App Store Connect calls it.
    public let title: String
    /// The store's cap, or nil where it names none and for a caption, which
    /// is drawn rather than uploaded.
    public let maxLength: Int?
    /// What `maxLength` counts.
    public let unit: Unit
    /// The most lines the store takes in a field that holds one item per
    /// line, or nil for any other.
    public let maxLines: Int?
    /// The store's cap on each of those lines, in characters, or nil where it
    /// names none.
    public let maxLineLength: Int?
    /// The store that holds it and caps it. A caption's is the App Store's,
    /// whose screenshots most captions are drawn on.
    public let store: Store
    /// False for fields App Store Connect keeps once, in the primary language.
    public let isTranslatable: Bool
    /// Whether the source language must have a value, its own or a
    /// fallback's.
    public let isRequired: Bool
    /// The fields whose text the store gets, the first the project has, when
    /// the catalog has none for this one.
    public let fallbacks: [Field]

    init(_ key: String, title: String, maxLength: Int?, unit: Unit = .characters, maxLines: Int? = nil, maxLineLength: Int? = nil,
         store: Store = .appStore, translatable: Bool = true, required: Bool = true, fallbacks: [Field] = []) {
        self.key = key
        self.title = title
        self.maxLength = maxLength
        self.unit = unit
        self.maxLines = maxLines
        self.maxLineLength = maxLineLength
        self.fallbacks = fallbacks
        self.store = store
        isTranslatable = translatable
        isRequired = required
    }

    /// The comment a new catalog entry gets, which Xcode's editor shows
    /// beside the key.
    public var comment: String {
        let limits = [maxLength.map { "up to \($0) \(unit.rawValue)" }, maxLines.map { "one per line, up to \($0)" },
                      maxLineLength.map { "up to \($0) characters each" }].compactMap { $0 }
        let instead = fallbacks.isEmpty ? "" : " Without a source value, \(fallbacks.map(\.key).joined(separator: " or ")) is sent."
        return ([title] + limits).joined(separator: ", ") + "." + instead
    }

    /// How `value` breaks the store's caps: `81 characters, Google Play caps
    /// Google Play short description at 80`.
    func excesses(of value: String) -> [String] {
        var excesses: [String] = []
        let length = unit.length(of: value)
        if let maxLength, length > maxLength {
            excesses.append("\(length) \(unit.rawValue), \(store.name) caps \(title) at \(maxLength)")
        }
        let lines = Self.lines(of: value)
        if let maxLines, lines.count > maxLines {
            excesses.append("\(lines.count) lines, \(store.name) caps \(title) at \(maxLines)")
        }
        if let maxLineLength {
            for line in lines where line.count > maxLineLength {
                excesses.append("\(line.count) characters in \"\(line)\", \(store.name) caps each of \(title) at \(maxLineLength)")
            }
        }
        return excesses
    }

    /// The items of a value that holds one per line, blank lines and
    /// surrounding spaces dropped.
    public static func lines(of value: String) -> [String] {
        value.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// One line of a caption: `screenshot.inbox.headline`. Only the headline
    /// is required.
    public static func caption(_ subject: CaptionSubject, _ line: Caption.Line) -> Field {
        Field("\(subject.key).\(line.rawValue)", title: "\(line.rawValue.capitalized) on \(subject.title)", maxLength: nil,
              required: line == .headline)
    }

    public static let name = Field("name", title: "App name", maxLength: 30)
    public static let subtitle = Field("subtitle", title: "Subtitle", maxLength: 30)
    public static let keywords = Field("keywords", title: "Keywords, comma-separated", maxLength: 100)
    public static let promotionalText = Field("promotionalText", title: "Promotional text", maxLength: 170)
    public static let description = Field("description", title: "Description", maxLength: 4000)
    public static let reviewNotes = Field("reviewNotes", title: "App Review notes, not translated", maxLength: 4000,
                                          translatable: false)
    public static let productReviewNote = Field("productReviewNote", title: "Every in-app product's App Review note, not translated",
                                                     maxLength: 4000, translatable: false)

    /// What's New for one version: `whatsNew.1.2`.
    public static func whatsNew(_ version: String) -> Field {
        Field(whatsNewPrefix + version, title: "What's New in \(version)", maxLength: 4000)
    }

    static let whatsNewPrefix = "whatsNew."

    /// The version a What's New key is for, or nil for any other key.
    public static func version(ofWhatsNew key: String) -> String? {
        guard key.hasPrefix(whatsNewPrefix) else { return nil }
        let version = String(key.dropFirst(whatsNewPrefix.count))
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }) else {
            return nil
        }
        return version
    }

    /// The product page's text, in App Store Connect's order.
    public static let listing: [Field] = [.name, .subtitle, .keywords, .promotionalText, .description]

    public static let playTitle = Field("play.title", title: "Google Play title", maxLength: 30, store: .googlePlay)
    public static let playShortDescription = Field("play.shortDescription", title: "Google Play short description", maxLength: 80,
                                                   store: .googlePlay)
    public static let playFullDescription = Field("play.fullDescription", title: "Google Play full description", maxLength: 4000,
                                                  store: .googlePlay)

    /// The Google Play listing's text, in the Play Console's order.
    public static let playListing: [Field] = [.playTitle, .playShortDescription, .playFullDescription]

    public static let amazonTitle = Field("amazon.title", title: "Amazon display title", maxLength: 200, store: .amazonAppstore,
                                          fallbacks: [.playTitle, .name])
    /// Amazon caps it at 1200 English or 400 Japanese characters, which are
    /// both 1200 bytes. Fire TV shows the first 200 characters.
    public static let amazonShortDescription = Field("amazon.shortDescription", title: "Amazon short description", maxLength: 1200,
                                                     unit: .bytes, store: .amazonAppstore, fallbacks: [.playShortDescription])
    /// Never the App Store's description, which links Apple's terms.
    public static let amazonLongDescription = Field("amazon.longDescription", title: "Amazon long description", maxLength: 4000,
                                                    store: .amazonAppstore, fallbacks: [.playFullDescription])
    public static let amazonFeatureBullets = Field("amazon.featureBullets", title: "Amazon product feature bullets",
                                                   maxLength: nil, maxLines: 10, store: .amazonAppstore)
    public static let amazonKeywords = Field("amazon.keywords", title: "Amazon keywords, comma-separated", maxLength: nil,
                                             store: .amazonAppstore, required: false, fallbacks: [.keywords])
    /// Amazon takes them for an update alone, and needs them to submit it.
    public static let amazonReleaseNotes = Field("amazon.releaseNotes", title: "Amazon release notes", maxLength: 4000,
                                                 store: .amazonAppstore, required: false)

    /// The Amazon listing's text, in the Developer Console's order.
    public static let amazonListing: [Field] = [.amazonTitle, .amazonShortDescription, .amazonLongDescription, .amazonFeatureBullets,
                                                .amazonKeywords, .amazonReleaseNotes]

    /// One of the names reserved for the app in Partner Center, so never
    /// another store's longer title.
    public static let microsoftTitle = Field("microsoft.title", title: "Microsoft Store title, a name reserved in Partner Center",
                                             maxLength: 255, store: .microsoftStore)
    /// Some views show the first 270 characters alone.
    public static let microsoftShortDescription = Field("microsoft.shortDescription", title: "Microsoft Store short description",
                                                        maxLength: 1000, store: .microsoftStore, required: false)
    public static let microsoftDescription = Field("microsoft.description", title: "Microsoft Store description", maxLength: 10_000,
                                                   store: .microsoftStore)
    public static let microsoftFeatures = Field("microsoft.features", title: "Microsoft Store product features", maxLength: nil,
                                                maxLines: 20, maxLineLength: 200, store: .microsoftStore, required: false)
    public static let microsoftSearchTerms = Field("microsoft.searchTerms", title: "Microsoft Store search terms", maxLength: nil,
                                                   maxLines: 7, maxLineLength: 30, store: .microsoftStore, required: false)
    public static let microsoftReleaseNotes = Field("microsoft.releaseNotes", title: "Microsoft Store what's new", maxLength: 1500,
                                                    store: .microsoftStore, required: false)

    /// The Microsoft Store listing's text, in Partner Center's order.
    public static let microsoftListing: [Field] = [.microsoftTitle, .microsoftDescription, .microsoftReleaseNotes, .microsoftFeatures,
                                                   .microsoftSearchTerms, .microsoftShortDescription]

    /// What software centers show under the app's name.
    public static let linuxSummary = Field("linux.summary", title: "Linux summary, without a period", maxLength: nil, store: .appStream)
    public static let linuxDescription = Field("linux.description", title: "Linux description", maxLength: nil, store: .appStream)
    /// The desktop entry's `GenericName`, such as "Media Player".
    public static let linuxGenericName = Field("linux.genericName", title: "Linux generic name, the kind of app a menu shows with its name",
                                               maxLength: nil, store: .appStream, required: false)

    /// The text a Linux app's AppStream metadata and desktop entry are
    /// written from, which the project does.
    public static let linuxListing: [Field] = [.linuxSummary, .linuxDescription, .linuxGenericName]

    /// The text of `store`'s listing.
    public static func listing(in store: Store) -> [Field] {
        switch store {
        case .appStore: listing
        case .googlePlay: playListing
        case .amazonAppstore: amazonListing
        case .microsoftStore: microsoftListing
        case .appStream: linuxListing
        }
    }
}
