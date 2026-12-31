import Foundation
import ProductPageKitASC
import ProductPageKitCore

/// A language's listing text by catalog field, without the fields that have
/// no value.
typealias ListingText = [Field: String]

/// A store's draft of an app's listing, which a push to any store but the
/// App Store writes to.
protocol ListingEdit: Sendable {
    associatedtype Slot: ImageSlot & Hashable

    static var store: Store { get }
    /// What to do about a default language that is not the primary locale's.
    static var defaultLanguageAdvice: String { get }

    func defaultLanguage() async throws -> String?
    /// Every language's listing text, by language.
    func texts() async throws -> [String: ListingText]
    /// Writes the fields `text` holds, leaving an existing listing's others
    /// as they are.
    func write(_ text: ListingText, language: String, creating: Bool) async throws
    func imageCount(language: String, type: Slot) async throws -> Int
}

/// One language of an image slot, and the platform whose images it holds.
struct LocalizedSlot<Slot: ImageSlot>: Sendable {
    let platform: Platform
    let type: Slot
    let locale: StoreLocale
    let language: String
}

extension ListingEdit {
    /// The store's slots among `platforms`, each in every one of `locales`
    /// the store has a language for.
    static func slots(_ platforms: [Platform], _ locales: [StoreLocale]) -> [LocalizedSlot<Slot>] {
        platforms.compactMap { platform in (platform.kind.slot as? Slot).map { (platform, $0) } }.flatMap { platform, type in
            locales.compactMap { locale in
                locale.language(in: store).map { LocalizedSlot(platform: platform, type: type, locale: locale, language: $0) }
            }
        }
    }
}

extension Field {
    /// `value` as a store gives it back, for one that keeps a list or a set
    /// rather than the text.
    func canonical(_ value: String) -> String {
        switch self {
        case .amazonFeatureBullets, .microsoftFeatures, .microsoftSearchTerms: Field.lines(of: value).joined(separator: "\n")
        case .amazonKeywords: Set(Self.items(of: value)).sorted().joined(separator: ", ")
        default: value
        }
    }

    /// The items of a comma-separated value.
    static func items(of value: String) -> [String] {
        value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}

/// Plans `metadata push` for a store with a listing per language: each
/// locale's made to hold the catalog's copy.
struct ListingPlanner<Edit: ListingEdit> {
    let copy: StoreCopy
    let locales: [StoreLocale]
    let edit: Edit

    var project: Project { copy.project }
    private var store: Store { Edit.store }

    /// The catalog's text for a locale.
    func wanted(_ locale: StoreLocale) -> ListingText {
        ListingText(uniqueKeysWithValues: Field.listing(in: store).compactMap { field in
            copy.listingValue(field, locale: locale).map { (field, field.canonical($0)) }
        })
    }

    func plan() async throws -> WritePlan<Edit> {
        var plan = WritePlan<Edit>()
        let remote = try await edit.texts()
        if let primary = project.primaryLocale.language(in: store), let fallback = try await edit.defaultLanguage(), fallback != primary {
            plan.warn("the listing's default language is \(fallback), and the primary locale is \(store.name)'s \(primary); \(Edit.defaultLanguageAdvice)")
        }
        let configured = Set(project.locales.compactMap { $0.language(in: store) })
        let unknown = remote.keys.filter { !configured.contains($0) }.sorted()
        if !unknown.isEmpty {
            plan.warn("\(store.name) lists \(unknown.joined(separator: ", ")), which no configured locale is; left as \(unknown.count == 1 ? "it is" : "they are")")
        }
        for locale in locales {
            guard let language = locale.language(in: store) else { continue }
            let wanted = wanted(locale)
            let subject = "\(store.name) · \(language)"
            let current = remote[language]
            if current == nil {
                let missing = Self.missing(from: wanted)
                guard missing.isEmpty else {
                    plan.warn("\(subject) has no listing, and the catalog has no \(missing.joined(separator: ", ")) to upload in \(locale.code), so it is not created")
                    continue
                }
            }
            let changed = Self.changed(wanted, from: current ?? [:])
            guard !changed.isEmpty else { continue }
            plan.add(WriteChange(action: current == nil ? .create : .update, subject: subject,
                                 fields: Self.fields(of: changed).map { FieldChange(name: $0.title, old: current?[$0], new: changed[$0]!) }) { edit in
                try await edit.write(changed, language: language, creating: current == nil)
            })
        }
        return plan
    }

    /// The names of the fields a listing needs that `text` lacks.
    static func missing(from text: ListingText) -> [String] {
        Field.listing(in: Edit.store).filter { $0.isRequired && text[$0] == nil }.map(\.title)
    }

    /// The fields of `wanted` that differ from `current`.
    static func changed(_ wanted: ListingText, from current: ListingText) -> ListingText {
        wanted.filter { current[$0.key] != $0.value }
    }

    /// The fields `text` holds, in the listing's order.
    static func fields(of text: ListingText) -> [Field] {
        Field.listing(in: Edit.store).filter { text[$0] != nil }
    }

    /// Prints which languages' listings differ from the catalog, and how
    /// many images each slot holds.
    func printStatus(_ console: any Console) async throws {
        let remote = try await edit.texts()
        var differing: [String] = []
        var missing: [String] = []
        for locale in locales {
            guard let language = locale.language(in: store) else { continue }
            guard let current = remote[language] else {
                missing.append(language)
                continue
            }
            let fields = Self.fields(of: Self.changed(wanted(locale), from: current)).map(\.title)
            if !fields.isEmpty { differing.append("\(language) (\(fields.joined(separator: ", ")))") }
        }
        console.print("Listings: \(counted(remote.count, "language"))")
        console.print("  " + (differing.isEmpty ? "every one matches the catalog" : "differ from the catalog: \(differing.joined(separator: ", "))"))
        if !missing.isEmpty { console.print("  missing: \(missing.joined(separator: ", "))") }
        let platforms = project.platforms(in: store)
        guard !platforms.isEmpty else { return }
        console.print("Images:")
        for platform in platforms {
            let slots = Edit.slots([platform], locales)
            let edit = edit
            let counts = try await slots.concurrentMap(width: Session.concurrentChanges) { slot in
                remote[slot.language] == nil ? 0 : try await edit.imageCount(language: slot.language, type: slot.type)
            }
            let groups = Dictionary(grouping: zip(slots, counts), by: \.1).sorted { $0.key > $1.key }.map { count, held in
                "\(count == 0 ? "none" : "\(count)") in \(held.count == slots.count ? "every language" : held.map(\.0.language).joined(separator: ", "))"
            }
            console.print("  \(platform.name): \(groups.joined(separator: "; "))")
        }
    }
}

/// The framed images of a store's listing, and what they were framed for.
struct FramedListing: Sendable {
    let platforms: [Platform]
    let locales: [StoreLocale]
    let screenshots: [FramedScreenshot]

    /// A slot's images, in order.
    func images<Slot>(in slot: LocalizedSlot<Slot>) -> [FramedScreenshot] {
        screenshots.of(.store, on: slot.platform.kind, in: slot.locale)
    }

    /// The slots a push to a store fills only where a language has a listing,
    /// each with its images. `plan` warns of the languages without one and of
    /// the platforms without shots.
    /// - Parameter push: the command that creates listings.
    func filled<Edit: ListingEdit>(listed: Set<String>, push: String,
                                   plan: inout WritePlan<Edit>) -> [(slot: LocalizedSlot<Edit.Slot>, images: [FramedScreenshot])] {
        let slots = Edit.slots(platforms, locales)
        let missing = Set(slots.map(\.language)).subtracting(listed).sorted()
        if !missing.isEmpty {
            plan.warn("\(missing.joined(separator: ", ")) \(missing.count == 1 ? "has" : "have") no listing to put images in; `\(push)` creates \(missing.count == 1 ? "it" : "them")")
        }
        return slots.filter { listed.contains($0.language) }.compactMap { slot in
            let images = images(in: slot)
            guard !images.isEmpty else {
                plan.warn("\(slot.platform.name) lists no shots, so its \(slot.language) images are left as they are")
                return nil
            }
            return (slot, images)
        }
    }

    /// Why the store would refuse each image, so a push stops before it
    /// reads anything.
    func problems() throws -> [String] {
        try screenshots.flatMap { screenshot -> [String] in
            guard let slot = screenshot.platform.kind.slot else { return [] }
            let label = "\(screenshot.platform.name) \(screenshot.name) in \(screenshot.locale.code)"
            guard let facts = ImageFacts(try Data(contentsOf: screenshot.url)) else { return ["\(label) is not an image"] }
            return slot.problems(facts).map { "\(label) \($0)" }
        }
    }
}

extension Commands {
    /// Frames the images of `store`'s listing on the platforms and in the
    /// locales the flags name, and stops on one the store would refuse.
    static func frameListing(_ session: Session, platforms: String = "", locales: String, store: Store) async throws -> FramedListing {
        let platforms = try session.platforms(platforms, in: store)
        let locales = try session.locales(locales)
        let framed = FramedListing(platforms: platforms, locales: locales, screenshots: try await frameScreenshots(
            session, platforms: platforms, locales: locales, lists: { $0 == .store }).screenshots)
        let problems = try framed.problems()
        guard problems.isEmpty else {
            throw Stopped(description: "\(store.name) would refuse these:\n" + problems.map { "  \($0)" }.joined(separator: "\n"))
        }
        return framed
    }
}
