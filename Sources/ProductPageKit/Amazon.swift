import ArgumentParser
import Foundation
import ProductPageKitAmazon
import ProductPageKitCore

/// An Amazon plan and its changes, each saved in the app's upcoming version.
typealias AmazonPlan = WritePlan<AmazonEdit>
typealias AmazonChange = WriteChange<AmazonEdit>

extension AmazonEdit: ListingEdit {
    static let store = Store.amazonAppstore
    static let defaultLanguageAdvice = "Amazon keeps the one the first version was submitted with"

    func texts() async throws -> [String: ListingText] {
        try await listings().mapValues { listing in
            let text: [Field: String?] = [
                .amazonTitle: listing.title, .amazonShortDescription: listing.shortDescription,
                .amazonLongDescription: listing.fullDescription, .amazonFeatureBullets: listing.featureBullets?.joined(separator: "\n"),
                .amazonKeywords: listing.keywords?.joined(separator: ","), .amazonReleaseNotes: listing.recentChanges,
            ]
            return ListingText(uniqueKeysWithValues: text.compactMap { field, value in value.map { (field, field.canonical($0)) } })
        }
    }

    func write(_ text: ListingText, language: String, creating: Bool) async throws {
        try await updateListing(language: language, AmazonListing(
            title: text[.amazonTitle], shortDescription: text[.amazonShortDescription], fullDescription: text[.amazonLongDescription],
            recentChanges: text[.amazonReleaseNotes], featureBullets: text[.amazonFeatureBullets].map(Field.lines(of:)),
            keywords: text[.amazonKeywords].map(Field.items(of:))))
    }
}

/// Plans `amazon screenshots push`: each Amazon platform's slot made to hold
/// exactly its framed images, in each language that has a listing. Amazon
/// gives no checksum to match a file by, so every slot is replaced.
struct AmazonImagesPlanner {
    let framed: FramedListing
    let edit: AmazonEdit

    func plan() async throws -> AmazonPlan {
        var plan = AmazonPlan()
        let listed = Set(try await edit.listings().keys)
        let slots = AmazonEdit.slots(framed.platforms, framed.locales)
        let missing = Set(slots.map(\.language)).subtracting(listed).sorted()
        if !missing.isEmpty {
            plan.warn("\(missing.joined(separator: ", ")) \(missing.count == 1 ? "has" : "have") no listing to put images in; `amazon metadata push` creates \(missing.count == 1 ? "it" : "them")")
        }
        for slot in slots where listed.contains(slot.language) {
            let images = framed.images(in: slot)
            guard !images.isEmpty else {
                plan.warn("\(slot.platform.name) lists no shots, so its \(slot.language) images are left as they are")
                continue
            }
            let held = try await edit.imageCount(language: slot.language, type: slot.type)
            plan.add(AmazonChange(action: .upload, subject: "\(Store.amazonAppstore.name) · \(slot.platform.name) · \(slot.language)",
                                  lines: (held == 0 ? [] : ["delete \(held)"]) + ["upload \(images.map(\.name).joined(separator: ", "))"]) { edit in
                try await edit.replaceImages(try images.map { try Data(contentsOf: $0.url) }, language: slot.language, type: slot.type)
            })
        }
        return plan
    }
}

/// The files of `amazon export`: each language's copy and images in folders
/// named after the Developer Console's sections and fields.
struct AmazonExport {
    let copy: StoreCopy
    let framed: FramedListing

    /// One language's folder.
    struct Language {
        let name: String
        /// Text files by path.
        var texts: [(path: String, text: String)] = []
        var images: [(source: URL, path: String)] = []
    }

    /// The languages with everything a listing needs, and what to say of
    /// the others and of the images the project does not have.
    func languages() -> (languages: [Language], warnings: [String]) {
        var languages: [Language] = []
        var warnings: [String] = []
        for locale in framed.locales {
            guard let name = locale.amazonLanguage else { continue }
            let text = ListingText(uniqueKeysWithValues: Field.amazonListing.compactMap { field in
                copy.listingValue(field, locale: locale).map { (field, $0) }
            })
            let missing = ListingPlanner<AmazonEdit>.missing(from: text)
            guard missing.isEmpty else {
                warnings.append("\(name) is left out: the catalog has no \(missing.joined(separator: ", ")) to upload in \(locale.code)")
                continue
            }
            var language = Language(name: name)
            for field in ListingPlanner<AmazonEdit>.fields(of: text) {
                language.texts.append(("\(Self.descriptionFolder)/\(Self.fileName(field))", text[field]! + "\n"))
            }
            for slot in AmazonEdit.slots(framed.platforms, [locale]) {
                for image in framed.images(in: slot) { language.images.append((image.url, Self.path(of: image, in: slot.type))) }
            }
            languages.append(language)
        }
        let drawn = Set(framed.platforms.filter { !$0.shots.isEmpty }.compactMap(\.kind.amazonImageType))
        let undrawn = Platform.Kind.allCases.filter { kind in
            kind.amazonImageType.map { $0 != .promotionalImage && !drawn.contains($0) } ?? false
        }
        if !undrawn.isEmpty {
            warnings.append("the project has no \(undrawn.map(\.name).joined(separator: ", ")), which Amazon asks for before it takes a version")
        }
        return (languages, warnings)
    }

    static let descriptionFolder = "description"
    /// The folders an export fills in a language's, and empties first, so
    /// an image that is gone from the project is gone from them.
    static let folders = [descriptionFolder] + Set(AmazonImageType.allCases.map(folder)).sorted()

    /// `long-description.txt`, after the field's name in the Console.
    static func fileName(_ field: Field) -> String {
        switch field {
        case .amazonTitle: "display-title.txt"
        case .amazonShortDescription: "short-description.txt"
        case .amazonLongDescription: "long-description.txt"
        case .amazonFeatureBullets: "product-feature-bullets.txt"
        case .amazonKeywords: "keywords.txt"
        case .amazonReleaseNotes: "release-notes.txt"
        default: preconditionFailure("\(field.key) is not a field of the Amazon listing")
        }
    }

    static func folder(_ type: AmazonImageType) -> String {
        switch type {
        case .fireTVScreenshots, .fireTVIcon, .fireTVBackground: "fire-tv"
        case .tabletScreenshots, .largeIcon, .smallIcon, .promotionalImage: "fire-tablet"
        }
    }

    /// `fire-tv/screenshots/01_guide.png`, `fire-tv/app-icon.png`.
    static func path(of image: FramedScreenshot, in type: AmazonImageType) -> String {
        let name = switch type {
        case .fireTVScreenshots, .tabletScreenshots: "screenshots/\(image.name)"
        case .fireTVIcon: "app-icon.\(image.url.pathExtension)"
        case .fireTVBackground: "background-image.\(image.url.pathExtension)"
        case .largeIcon: "large-icon.\(image.url.pathExtension)"
        case .smallIcon: "small-icon.\(image.url.pathExtension)"
        case .promotionalImage: "promotional-image.\(image.url.pathExtension)"
        }
        return "\(folder(type))/\(name)"
    }
}

extension Commands {
    /// The project's listing, or a stop when it has none.
    static func amazon(_ session: Session) throws -> AmazonAppstore {
        guard let amazon = session.project.amazon else { throw Stopped(description: "The project has no Amazon listing (Project.amazon).") }
        return amazon
    }

    /// Plans in the app's upcoming version, asks, and saves the changes in
    /// it. The version is started when there is none, and one started here
    /// is deleted again unless every change is saved, so a dry run or a
    /// refusal leaves the app as it was. Never submits it.
    static func amend(_ session: Session, options: WriteOptions,
                      plan: @Sendable (AmazonEdit) async throws -> AmazonPlan) async throws {
        let appID = try amazon(session).appID
        let api = try session.connectAmazon()
        let open = try await api.openEdit(appID: appID)
        let edit = if let open { open } else { try await api.createEdit(appID: appID) }
        do {
            let plan = try await plan(edit)
            guard try session.confirm(plan, options: options) else {
                if open == nil { try await edit.delete() }
                return
            }
            do {
                try await session.apply(plan, to: edit)
            } catch {
                session.console.print(open == nil
                    ? "The new version and every change in it are discarded."
                    : "The changes that were applied stay in the app's upcoming version.")
                throw error
            }
        } catch {
            if open == nil { try? await edit.delete() }
            throw error
        }
        session.console.print("Saved in the app's upcoming version. Submit it in the Developer Console or with `amazon submit`.")
    }

    static func pushAmazonMetadata(_ session: Session, locales: String, options: WriteOptions) async throws {
        try session.checkProject()
        let copy = try session.copy()
        try copy.problems().check()
        let locales = try session.locales(locales)
        try await amend(session, options: options) { edit in
            let planner = ListingPlanner(copy: copy, locales: locales, edit: edit)
            var plan = try await planner.plan()
            let remote = try await edit.texts()
            let unnoted = locales.filter { locale in
                guard let current = locale.amazonLanguage.flatMap({ remote[$0] }) else { return false }
                return (planner.wanted(locale)[.amazonReleaseNotes] ?? current[.amazonReleaseNotes] ?? "").isEmpty
            }.compactMap(\.amazonLanguage)
            if !unnoted.isEmpty {
                plan.warn("\(unnoted.joined(separator: ", ")) \(unnoted.count == 1 ? "has" : "have") no release notes, which Amazon asks for before it takes an update: write \(Field.amazonReleaseNotes.key)")
            }
            return plan
        }
    }

    /// Frames, then makes each image slot hold exactly the framed images.
    static func pushAmazonScreenshots(_ session: Session, platforms: String, locales: String, options: WriteOptions) async throws {
        try session.checkProject()
        _ = try amazon(session)
        let framed = try await frameListing(session, platforms: platforms, locales: locales, store: .amazonAppstore)
        try await amend(session, options: options) { edit in try await AmazonImagesPlanner(framed: framed, edit: edit).plan() }
    }

    /// Prints which languages of the upcoming version differ from the
    /// catalog, and how many images each slot holds. Writes nothing, so an
    /// app without an upcoming version shows nothing: the API reads a
    /// listing in one alone.
    static func amazonStatus(_ session: Session) async throws {
        try session.checkProject()
        let appID = try amazon(session).appID
        let copy = try session.copy()
        let edit: AmazonEdit?
        do {
            edit = try await session.connectAmazon().openEdit(appID: appID)
        } catch let locked as AmazonVersionLocked {
            session.console.print("\(locked)")
            return
        }
        guard let edit else {
            session.console.print("\(appID) has no upcoming version. A push starts one.")
            return
        }
        session.console.print("\(appID), upcoming version not submitted, default language \(try await edit.defaultLanguage() ?? "not set")")
        try await ListingPlanner(copy: copy, locales: session.project.locales, edit: edit).printStatus(session.console)
    }

    /// Has Amazon check the upcoming version, asks, and submits it for
    /// review.
    static func submitAmazon(_ session: Session, options: WriteOptions) async throws {
        try session.checkProject()
        let appID = try amazon(session).appID
        guard let edit = try await session.connectAmazon().openEdit(appID: appID) else {
            throw Stopped(description: "\(appID) has no upcoming version to submit.")
        }
        try await edit.validate()
        let plan = AmazonPlan(changes: [AmazonChange(
            action: .submit, subject: "\(appID)'s upcoming version",
            lines: ["everything in it, the app's builds included; nothing can change it until Amazon has reviewed it"]
        ) { edit in try await edit.commit() }])
        guard try session.confirm(plan, options: options) else { return }
        try await session.apply(plan, to: edit)
        session.console.print("Submitted. Amazon reviews the version before it goes live.")
    }

    /// Frames, then writes each language's copy and images to
    /// `<directory>/<language>/`, for uploading in the Developer Console: the
    /// way to publish a first version, which the API does not take. A
    /// relative `directory` is inside `base`.
    static func exportAmazon(_ session: Session, to directory: String, locales: String = "",
                             from base: String = FileManager.default.currentDirectoryPath) async throws {
        try session.checkProject()
        _ = try amazon(session)
        let copy = try session.copy()
        try copy.problems().check()
        let framed = try await frameListing(session, locales: locales, store: .amazonAppstore)
        let (languages, warnings) = AmazonExport(copy: copy, framed: framed).languages()
        for warning in warnings { session.warn(warning) }
        guard !languages.isEmpty else { throw Stopped(description: "No locale has a complete Amazon listing.") }
        let destination = destination(directory, from: base)
        for language in languages {
            let folder = destination.appending(path: language.name)
            for name in AmazonExport.folders { try? FileManager.default.removeItem(at: folder.appending(path: name)) }
            try Self.copy(language.images, to: folder)
            for (path, text) in language.texts {
                let file = folder.appending(path: path)
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data(text.utf8).write(to: file)
            }
        }
        let count = languages.map { $0.texts.count + $0.images.count }.reduce(0, +)
        session.console.print("Exported \(counted(count, "file")) in \(counted(languages.count, "language")) to \(destination.path).")
    }
}

// MARK: - Command line

struct AmazonCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "amazon", abstract: "The Amazon Appstore listing.",
                                                    subcommands: [Metadata.self, Screenshots.self, Status.self, Submit.self, Export.self])

    struct Metadata: AsyncParsableCommand {
        static let configuration = CommandConfiguration(commandName: "metadata", abstract: "The listing's text, from the String Catalog.",
                                                        subcommands: [Push.self])

        struct Push: AsyncParsableCommand {
            static let configuration = CommandConfiguration(
                abstract: "Make each language's text in the app's upcoming version match the catalog's amazon. copy. Never submits."
            )
            @OptionGroup var locales: LocaleFlag
            @OptionGroup var options: WriteOptions

            func run() async throws {
                try await Commands.pushAmazonMetadata(try Session.get(), locales: locales.locales, options: options)
            }
        }
    }

    struct Screenshots: AsyncParsableCommand {
        static let configuration = CommandConfiguration(commandName: "screenshots", abstract: "The listing's screenshots, icons and graphics.",
                                                        subcommands: [Push.self])

        struct Push: AsyncParsableCommand {
            static let configuration = CommandConfiguration(
                abstract: "Frame, then replace each image slot of the app's upcoming version with the framed images. Never submits."
            )
            @OptionGroup var platforms: PlatformFlag
            @OptionGroup var locales: LocaleFlag
            @OptionGroup var options: WriteOptions

            func run() async throws {
                try await Commands.pushAmazonScreenshots(try Session.get(), platforms: platforms.platforms, locales: locales.locales,
                                                         options: options)
            }
        }
    }

    struct Status: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Show which listings of the app's upcoming version differ from the catalog, and the images each slot holds. Writes nothing."
        )

        func run() async throws { try await Commands.amazonStatus(try Session.get()) }
    }

    struct Submit: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Submit the app's upcoming version for Amazon's review.")
        @OptionGroup var options: WriteOptions

        func run() async throws { try await Commands.submitAmazon(try Session.get(), options: options) }
    }

    struct Export: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Frame, then write each language's text and images to folders laid out as the Developer Console asks for them. No network."
        )
        @Argument(help: "The directory to write into.") var directory: String
        @OptionGroup var locales: LocaleFlag

        func run() async throws { try await Commands.exportAmazon(try Session.get(), to: directory, locales: locales.locales) }
    }
}
