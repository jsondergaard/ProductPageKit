import ArgumentParser
import Foundation
import ProductPageKitCore
import ProductPageKitMicrosoft

/// A Microsoft Store plan and its changes, saved together in the app's
/// pending submission.
typealias MicrosoftPlan = WritePlan<MicrosoftEdit>
typealias MicrosoftChange = WriteChange<MicrosoftEdit>

/// A submission being changed. The API takes one whole, so every change is
/// made here and reaches Partner Center with `save`.
actor MicrosoftEdit: ListingEdit {
    static let store = Store.microsoftStore
    static let defaultLanguageAdvice = "Partner Center has no default language to change"

    private(set) var submission: MicrosoftSubmission
    /// The images it waits for, by their paths in the archive.
    private let folder: URL
    private var hasNewImages = false

    init(_ submission: MicrosoftSubmission, images folder: URL) {
        self.submission = submission
        self.folder = folder
    }

    /// The Microsoft Store shows a customer whose language has no listing
    /// one it picks.
    func defaultLanguage() -> String? { nil }

    func texts() -> [String: ListingText] {
        Dictionary(uniqueKeysWithValues: submission.languages.map { ($0, submission.text($0)) })
    }

    func write(_ text: ListingText, language: String, creating: Bool) {
        submission.write(text, language: language)
    }

    func images(language: String, type: MicrosoftImageType) -> [String] { submission.images(language, type) }

    func imageCount(language: String, type: MicrosoftImageType) -> Int { submission.images(language, type).count }

    /// Puts `images` where `save` finds them. Those the submission has
    /// already are kept too: it may wait for them still.
    func keep(_ images: [MicrosoftImage]) throws {
        try Commands.copy(images.map { ($0.source, $0.path) }, to: folder)
    }

    /// Makes a slot hold exactly `images`, which are kept, in order.
    func replaceImages(_ images: [MicrosoftImage], language: String, type: MicrosoftImageType) {
        submission.replaceImages(images.map(\.path), language: language, type: type)
        hasNewImages = true
    }

    /// Saves the submission. Its images go first, all it waits for in one
    /// archive, since one sent replaces the last: a save that stops between
    /// the two is planned again by the next push.
    func save(to api: MicrosoftStoreAPI, console: any Console) async throws {
        if hasNewImages {
            let pending = submission.pendingImages
            let missing = pending.filter { !FileManager.default.fileExists(atPath: folder.appending(path: $0).path) }
            guard missing.isEmpty else {
                let languages = Set(missing.compactMap { $0.split(separator: "/").first.map(String.init) }).sorted()
                throw Stopped(description: "The submission waits for images another Mac pushed in \(languages.joined(separator: ", ")). Push the screenshots of those languages too.")
            }
            let archive = FileManager.default.temporaryDirectory.appending(path: "ProductPageKit-\(UUID().uuidString).zip")
            defer { try? FileManager.default.removeItem(at: archive) }
            // Stored: a PNG does not get smaller.
            _ = try await Shell.run("/usr/bin/zip", ["-q", "-0", "-X", archive.path] + pending, in: folder)
            let data = try Data(contentsOf: archive, options: .mappedIfSafe)
            console.print("Uploading \(counted(pending.count, "image")), \(Commands.format(Int64(data.count)))")
            try await api.upload(data, for: submission)
            try prune(keeping: Set(pending))
        }
        try await api.update(submission)
    }

    /// Removes the images of earlier pushes that nothing waits for.
    private func prune(keeping pending: Set<String>) throws {
        for path in try FileManager.default.subpathsOfDirectory(atPath: folder.path) where path.hasSuffix(".png") && !pending.contains(path) {
            try FileManager.default.removeItem(at: folder.appending(path: path))
        }
    }
}

/// A framed image and its path in the archive: `en-us/Screenshot/01_home-9f2c….png`,
/// which changes with the image, so one the Store has is not sent again.
struct MicrosoftImage: Sendable {
    let source: URL
    let path: String

    init(_ screenshot: FramedScreenshot, language: String, type: MicrosoftImageType) {
        source = screenshot.url
        let name = screenshot.name as NSString
        // A framed file is named after everything it is drawn from.
        let key = screenshot.url.deletingPathExtension().lastPathComponent.prefix(12)
        path = "\(language)/\(type.rawValue)/\(name.deletingPathExtension)-\(key).\(name.pathExtension)"
    }
}

/// Plans `microsoft screenshots push`: each Microsoft Store platform's slot
/// made to hold exactly its framed images, in each language that has a
/// listing.
struct MicrosoftImagesPlanner {
    let framed: FramedListing
    let edit: MicrosoftEdit

    func plan() async throws -> MicrosoftPlan {
        var plan = MicrosoftPlan()
        for (slot, screenshots) in framed.filled(listed: Set(await edit.texts().keys), push: "microsoft metadata push", plan: &plan) {
            let images = screenshots.map { MicrosoftImage($0, language: slot.language, type: slot.type) }
            try await edit.keep(images)
            let held = await edit.images(language: slot.language, type: slot.type)
            guard held != images.map(\.path) else { continue }
            plan.add(MicrosoftChange(
                action: .upload, subject: "\(Store.microsoftStore.name) · \(slot.platform.name) · \(slot.language)",
                lines: (held.isEmpty ? [] : ["delete \(held.count)"]) + ["upload \(screenshots.map(\.name).joined(separator: ", "))"]) { edit in
                    await edit.replaceImages(images, language: slot.language, type: slot.type)
                })
        }
        return plan
    }
}

/// The file Partner Center's Export listing saves, with a row per field and
/// a column per language, which Import listings reads back.
struct MicrosoftListingsFile {
    private var rows: [[String]]

    init(_ text: String) throws {
        rows = try CSV.rows(text)
        guard let header = rows.first, header.starts(with: ["Field", "ID", "Type"]) else {
            throw Stopped(description: "That is not the file Partner Center's Export listing saves: its first row does not start with Field, ID and Type.")
        }
    }

    var text: String { CSV.text(rows) }

    /// Sets `field` in `language`. Returns whether the file has the field.
    mutating func set(_ value: String, field: String, language: String) -> Bool {
        guard let row = rows.firstIndex(where: { $0.first == field }) else { return false }
        let column = rows[0].firstIndex { $0.lowercased() == language } ?? rows[0].count
        if column == rows[0].count { rows[0].append(language) }
        rows[row] += Array(repeating: "", count: max(0, column + 1 - rows[row].count))
        rows[row][column] = value
        return true
    }

    /// The rows a listing's text fills, in order: one for a field, or one
    /// for each of its lines.
    static func cells(_ text: ListingText) -> [(field: String, value: String)] {
        let single: [(Field, String)] = [(.microsoftTitle, "Title"), (.microsoftDescription, "Description"),
                                         (.microsoftReleaseNotes, "ReleaseNotes"), (.microsoftShortDescription, "ShortDescription")]
        let numbered: [(Field, String)] = [(.microsoftFeatures, "Feature"), (.microsoftSearchTerms, "SearchTerm")]
        return single.compactMap { field, name in text[field].map { (name, $0) } }
            + numbered.flatMap { field, name in
                Field.lines(of: text[field] ?? "").enumerated().map { ("\(name)\($0 + 1)", $1) }
            }
    }

    /// The row an image fills.
    static func field(of type: MicrosoftImageType, at index: Int) -> String {
        switch type {
        case .screenshots: "DesktopScreenshot\(index + 1)"
        case .icon: "StoreLogo300x300"
        }
    }
}

/// Comma-separated values, as spreadsheets write them.
enum CSV {
    static func rows(_ text: String) throws -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], cell = "", isQuoted = false
        // `\r\n` is one character.
        var characters = text.drop { $0 == "\u{FEFF}" }[...]
        while let character = characters.popFirst() {
            switch character {
            case "\"" where isQuoted && characters.first == "\"":
                characters.removeFirst()
                cell.append("\"")
            case "\"": isQuoted.toggle()
            case "," where !isQuoted:
                row.append(cell)
                cell = ""
            case _ where character.isNewline && !isQuoted:
                rows.append(row + [cell])
                (row, cell) = ([], "")
            default: cell.append(character)
            }
        }
        guard !isQuoted else { throw Stopped(description: "The file ends inside a quoted value.") }
        if !row.isEmpty || !cell.isEmpty { rows.append(row + [cell]) }
        return rows
    }

    /// `rows`, each as long as the longest, with the mark that tells a
    /// spreadsheet it is UTF-8.
    static func text(_ rows: [[String]]) -> String {
        let width = rows.map(\.count).max() ?? 0
        return "\u{FEFF}" + rows.map { row in
            (row + Array(repeating: "", count: width - row.count)).map(quoted).joined(separator: ",") + "\r\n"
        }.joined()
    }

    private static func quoted(_ cell: String) -> String {
        guard cell.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline }) else { return cell }
        return "\"" + cell.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

extension Commands {
    /// The project's listing, or a stop when it has none.
    @discardableResult
    static func microsoft(_ session: Session) throws -> MicrosoftStore {
        guard let microsoft = session.project.microsoft else {
            throw Stopped(description: "The project has no Microsoft Store listing (Project.microsoft).")
        }
        return microsoft
    }

    /// The Store ID its API knows the listing by, or a stop before the app has one.
    private static func storeID(_ session: Session) throws -> String {
        guard let storeID = try microsoft(session).storeID else {
            throw Stopped(description: "Project.microsoft names no Store ID, which Partner Center gives the app with its name. `microsoft export` works without one.")
        }
        return storeID
    }

    /// The app's pending submission, or else its published one, and whether
    /// it is pending.
    private static func latest(_ api: MicrosoftStoreAPI, _ storeID: String) async throws -> (submission: MicrosoftSubmission, isPending: Bool) {
        let submissions = try await api.submissions(storeID: storeID)
        guard let id = submissions.pending ?? submissions.published else {
            throw Stopped(description: "\(storeID) has no submission yet. The first is made in Partner Center, with its age ratings; `microsoft export` writes its listings to import there.")
        }
        return (try await api.submission(id, storeID: storeID), submissions.pending != nil)
    }

    /// Plans against the app's pending submission, or the published one when
    /// it has none, asks, and saves the changes in the pending one, started
    /// from the published one if need be. One started here is deleted again
    /// unless everything is saved. Never submits it.
    static func revise(_ session: Session, options: WriteOptions,
                       plan: @Sendable (MicrosoftEdit) async throws -> MicrosoftPlan) async throws {
        let storeID = try storeID(session)
        let api = try session.connectMicrosoft()
        let (submission, isPending) = try await latest(api, storeID)
        guard !isPending || !submission.isWithMicrosoft else {
            throw Stopped(description: "The app's submission is with Microsoft (\(submission.status)). Wait until it is published, or cancel it in Partner Center.")
        }
        let images = session.cache.microsoftImages
        let plan = try await plan(MicrosoftEdit(submission, images: images))
        guard try session.confirm(plan, options: options) else { return }
        let target = isPending ? submission : try await api.createSubmission(storeID: storeID)
        do {
            let edit = MicrosoftEdit(target, images: images)
            try await session.apply(plan, to: edit)
            try await edit.save(to: api, console: session.console)
        } catch {
            if !isPending { try? await api.delete(target) }
            session.console.print("Nothing is saved in Partner Center.")
            throw error
        }
        session.console.print("Saved in the app's pending submission. Hand it in with `microsoft submit`; one edited in Partner Center has to be finished there.")
    }

    static func pushMicrosoftMetadata(_ session: Session, locales: String, options: WriteOptions) async throws {
        try session.checkProject()
        let copy = try session.copy()
        try copy.problems().check()
        let locales = try session.locales(locales)
        try await revise(session, options: options) { edit in try await ListingPlanner(copy: copy, locales: locales, edit: edit).plan() }
    }

    /// Frames, then makes each image slot hold exactly the framed images.
    static func pushMicrosoftScreenshots(_ session: Session, platforms: String, locales: String, options: WriteOptions) async throws {
        try session.checkProject()
        try microsoft(session)
        let framed = try await frameListing(session, platforms: platforms, locales: locales, store: .microsoftStore)
        try await revise(session, options: options) { edit in try await MicrosoftImagesPlanner(framed: framed, edit: edit).plan() }
    }

    /// Prints where the app's latest submission is, which of its languages
    /// differ from the catalog, and how many images each slot holds. Writes
    /// nothing.
    static func microsoftStatus(_ session: Session) async throws {
        try session.checkProject()
        let storeID = try storeID(session)
        let copy = try session.copy()
        let (submission, isPending) = try await latest(try session.connectMicrosoft(), storeID)
        session.console.print("\(storeID), \(isPending ? "pending submission, \(submission.status)" : "published; a push starts a new submission")")
        try await ListingPlanner(copy: copy, locales: session.project.locales, edit: MicrosoftEdit(submission, images: session.cache.microsoftImages))
            .printStatus(session.console)
    }

    /// Asks, and hands the pending submission in for certification.
    static func submitMicrosoft(_ session: Session, options: WriteOptions) async throws {
        try session.checkProject()
        let storeID = try storeID(session)
        let api = try session.connectMicrosoft()
        let (submission, isPending) = try await latest(api, storeID)
        guard isPending else { throw Stopped(description: "\(storeID) has no pending submission to hand in.") }
        guard !submission.isWithMicrosoft else { throw Stopped(description: "The submission is with Microsoft already (\(submission.status)).") }
        let plan = WritePlan<MicrosoftStoreAPI>(changes: [WriteChange(
            action: .submit, subject: "\(storeID)'s pending submission",
            lines: ["everything in it, the app's packages included; nothing can change it while Microsoft certifies it"]
        ) { api in _ = try await api.commit(submission) }])
        guard try session.confirm(plan, options: options) else { return }
        try await session.apply(plan, to: api)
        session.console.print("Handed in. Microsoft certifies it before it goes live; `microsoft status` says how far it is.")
    }

    /// Frames, then writes a folder that Partner Center's Import listings
    /// takes: `exported`, the file its Export listing saved, with each
    /// language's copy, and the images it names. It is the way to fill a
    /// first submission, which the API does not take. Relative paths are
    /// inside `base`.
    static func exportMicrosoft(_ session: Session, listings exported: String, to directory: String, locales: String = "",
                                from base: String = FileManager.default.currentDirectoryPath) async throws {
        try session.checkProject()
        try microsoft(session)
        let copy = try session.copy()
        try copy.problems().check()
        var file = try MicrosoftListingsFile(String(contentsOf: destination(exported, from: base), encoding: .utf8))
        let framed = try await frameListing(session, locales: locales, store: .microsoftStore)
        let folder = destination(directory, from: base)
        var images: [(source: URL, path: String)] = []
        var languages: [String] = []
        var unknown: Set<String> = []
        for locale in framed.locales {
            guard let language = locale.microsoftLanguage else { continue }
            let text = ListingText(uniqueKeysWithValues: Field.microsoftListing.compactMap { field in
                copy.listingValue(field, locale: locale).map { (field, $0) }
            })
            let missing = ListingPlanner<MicrosoftEdit>.missing(from: text)
            guard missing.isEmpty else {
                session.warn("\(language) is left out: the catalog has no \(missing.joined(separator: ", ")) to upload in \(locale.code)")
                continue
            }
            var cells = MicrosoftListingsFile.cells(text)
            for slot in MicrosoftEdit.slots(framed.platforms, [locale]) {
                for (index, image) in framed.images(in: slot).enumerated() {
                    let path = "\(language)/\(slot.type == .icon ? "icon-" : "")\(image.name)"
                    images.append((image.url, path))
                    // The import wants the folder's own name in front.
                    cells.append((MicrosoftListingsFile.field(of: slot.type, at: index), "\(folder.lastPathComponent)/\(path)"))
                }
            }
            for (field, value) in cells where !file.set(value, field: field, language: language) { unknown.insert(field) }
            languages.append(language)
        }
        guard !languages.isEmpty else { throw Stopped(description: "No locale has a complete Microsoft Store listing.") }
        if !unknown.isEmpty {
            session.warn("the exported file has no \(unknown.sorted().joined(separator: ", ")), so \(unknown.count == 1 ? "it is" : "they are") left out")
        }
        for language in languages { try? FileManager.default.removeItem(at: folder.appending(path: language)) }
        try Self.copy(images, to: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(file.text.utf8).write(to: folder.appending(path: "listings.csv"))
        session.console.print("Wrote \(counted(languages.count, "listing")) and \(counted(images.count, "image")) to \(folder.path). In Partner Center, choose Import listings, then Import folder.")
    }
}

// MARK: - Command line

struct MicrosoftCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "microsoft", abstract: "The Microsoft Store listing.",
                                                    subcommands: [Metadata.self, Screenshots.self, Status.self, Submit.self, Export.self])

    struct Metadata: AsyncParsableCommand {
        static let configuration = CommandConfiguration(commandName: "metadata", abstract: "The listing's text, from the String Catalog.",
                                                        subcommands: [Push.self])

        struct Push: AsyncParsableCommand {
            static let configuration = CommandConfiguration(
                abstract: "Make each language's text in the app's pending submission match the catalog's microsoft. copy. Never submits."
            )
            @OptionGroup var locales: LocaleFlag
            @OptionGroup var options: WriteOptions

            func run() async throws {
                try await Commands.pushMicrosoftMetadata(try Session.get(), locales: locales.locales, options: options)
            }
        }
    }

    struct Screenshots: AsyncParsableCommand {
        static let configuration = CommandConfiguration(commandName: "screenshots", abstract: "The listing's screenshots and icon.",
                                                        subcommands: [Push.self])

        struct Push: AsyncParsableCommand {
            static let configuration = CommandConfiguration(
                abstract: "Frame, then make each image slot of the app's pending submission hold the framed images. Never submits."
            )
            @OptionGroup var platforms: PlatformFlag
            @OptionGroup var locales: LocaleFlag
            @OptionGroup var options: WriteOptions

            func run() async throws {
                try await Commands.pushMicrosoftScreenshots(try Session.get(), platforms: platforms.platforms, locales: locales.locales,
                                                            options: options)
            }
        }
    }

    struct Status: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Show where the app's latest submission is, which of its listings differ from the catalog, and the images each slot holds. Writes nothing."
        )

        func run() async throws { try await Commands.microsoftStatus(try Session.get()) }
    }

    struct Submit: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Hand the app's pending submission in for certification.")
        @OptionGroup var options: WriteOptions

        func run() async throws { try await Commands.submitMicrosoft(try Session.get(), options: options) }
    }

    struct Export: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Frame, then write a folder for Partner Center's Import listings, from the file its Export listing saved. No network."
        )
        @Argument(help: "The .csv file Partner Center's Export listing saved.") var listings: String
        @Argument(help: "The directory to write into.") var directory: String
        @OptionGroup var locales: LocaleFlag

        func run() async throws {
            try await Commands.exportMicrosoft(try Session.get(), listings: listings, to: directory, locales: locales.locales)
        }
    }
}
