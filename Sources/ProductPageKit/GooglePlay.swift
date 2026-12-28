import ArgumentParser
import CryptoKit
import Foundation
import ProductPageKitASC
import ProductPageKitCore
import ProductPageKitPlay

/// A Google Play plan and its changes, each made in the push's edit.
typealias PlayPlan = WritePlan<PlayEdit>
typealias PlayChange = WriteChange<PlayEdit>

extension PlayEdit: ListingEdit {
    static let store = Store.googlePlay
    static let defaultLanguageAdvice = "change it in the Play Console"

    func texts() async throws -> [String: ListingText] {
        Dictionary(try await listings().map { listing in
            let text: [Field: String?] = [.playTitle: listing.title, .playShortDescription: listing.shortDescription,
                                          .playFullDescription: listing.fullDescription]
            return (listing.language, text.compactMapValues { $0 })
        }) { first, _ in first }
    }

    func write(_ text: ListingText, language: String, creating: Bool) async throws {
        if creating {
            try await putListing(PlayListing(language: language, title: text[.playTitle], shortDescription: text[.playShortDescription],
                                             fullDescription: text[.playFullDescription]))
        } else {
            try await patchListing(language: language, PlayListing.Text(title: text[.playTitle], shortDescription: text[.playShortDescription],
                                                                        fullDescription: text[.playFullDescription]))
        }
    }

    func imageCount(language: String, type: PlayImageType) async throws -> Int {
        try await images(language: language, type: type).count
    }
}

/// A framed image to upload to Google Play, read once.
struct PlayFile: Sendable {
    let name: String
    let data: Data
    let sha256: String
    let contentType: String

    init(_ screenshot: FramedScreenshot) throws {
        name = screenshot.name
        data = try Data(contentsOf: screenshot.url)
        sha256 = SHA256.hash(data: data).hex
        contentType = screenshot.url.pathExtension == "png" ? "image/png" : "image/jpeg"
    }
}

/// What an image slot needs to hold exactly the local files, in order.
/// Google Play shows a slot in upload order and cannot reorder it, so the
/// images that already match the files from the start are kept, and every
/// image after the first difference is deleted and uploaded again.
struct PlaySlotSync: Sendable {
    let local: [PlayFile]
    let kept: Int
    let delete: [PlayImage]

    var upload: ArraySlice<PlayFile> { local[kept...] }
    var isEmpty: Bool { delete.isEmpty && upload.isEmpty }

    init(local: [PlayFile], remote: [PlayImage]) {
        self.local = local
        kept = zip(local, remote).prefix { $0.sha256 == $1.sha256 }.count
        delete = Array(remote[kept...])
    }

    var lines: [String] {
        var lines: [String] = []
        if !delete.isEmpty { lines.append("delete \(delete.count)" + (kept == 0 ? "" : " after the first \(kept)")) }
        if !upload.isEmpty { lines.append("upload \(upload.map(\.name).joined(separator: ", "))") }
        lines.append("keep \(kept)")
        return lines
    }

    func apply(_ edit: PlayEdit, language: String, type: PlayImageType) async throws {
        for image in delete { try await edit.deleteImage(image, language: language, type: type) }
        for file in upload { try await edit.upload(file.data, contentType: file.contentType, language: language, type: type) }
    }
}

/// Plans `play screenshots push`: each Google Play platform's slot made to
/// hold exactly its framed images, in each locale.
struct PlayImagesPlanner {
    let framed: FramedListing
    let edit: PlayEdit

    func plan() async throws -> PlayPlan {
        var plan = PlayPlan()
        let slots = PlayEdit.slots(framed.platforms, framed.locales)
        let edit = edit
        let remote = try await slots.concurrentMap(width: Session.concurrentChanges) { slot in
            try await edit.images(language: slot.language, type: slot.type)
        }
        for (slot, remote) in zip(slots, remote) {
            let files = try framed.images(in: slot).map(PlayFile.init)
            guard !files.isEmpty else {
                plan.warn("\(slot.platform.name) lists no shots, so its \(slot.language) images are left as they are")
                continue
            }
            let sync = PlaySlotSync(local: files, remote: remote)
            guard !sync.isEmpty else { continue }
            plan.add(PlayChange(action: .upload, subject: "Google Play · \(slot.platform.name) · \(slot.language)", lines: sync.lines,
                                concurrent: true) { edit in
                try await sync.apply(edit, language: slot.language, type: slot.type)
            })
        }
        return plan
    }
}

extension Commands {
    /// The project's listing, or a stop when it has none.
    static func play(_ session: Session) throws -> GooglePlay {
        guard let play = session.project.play else { throw Stopped(description: "The project has no Google Play listing (Project.play).") }
        return play
    }

    /// Opens an edit, plans in it, asks, applies, and commits. An edit that
    /// is not committed, because there is nothing to change, the run is dry,
    /// the plan is refused or a change failed, is deleted, so nothing it
    /// held reaches the listing.
    static func publish(_ session: Session, options: WriteOptions,
                        plan: @Sendable (PlayEdit) async throws -> PlayPlan) async throws {
        let play = try play(session)
        let edit = try await session.connectPlay().edit(packageName: play.packageName)
        do {
            let plan = try await plan(edit)
            guard try session.confirm(plan, options: options) else {
                try await edit.delete()
                return
            }
            do {
                try await session.apply(plan, to: edit)
            } catch {
                session.console.print("Nothing was committed: the edit and every change in it are discarded.")
                throw error
            }
            try await edit.commit(sendForReview: play.sendsForReview)
        } catch {
            try? await edit.delete()
            throw error
        }
        session.console.print(play.sendsForReview
            ? "Committed. Google Play reviews the changes before they go live."
            : "Committed. Send the changes for review from the Play Console's Publishing overview.")
    }

    static func pushPlayMetadata(_ session: Session, locales: String, options: WriteOptions) async throws {
        try session.checkProject()
        let copy = try session.copy()
        try copy.problems().check()
        let locales = try session.locales(locales)
        try await publish(session, options: options) { edit in
            try await ListingPlanner(copy: copy, locales: locales, edit: edit).plan()
        }
    }

    /// Frames, then makes each image slot hold exactly the framed images.
    static func pushPlayScreenshots(_ session: Session, platforms: String, locales: String, options: WriteOptions) async throws {
        try session.checkProject()
        _ = try play(session)
        let framed = try await frameListing(session, platforms: platforms, locales: locales, store: .googlePlay)
        try await publish(session, options: options) { edit in try await PlayImagesPlanner(framed: framed, edit: edit).plan() }
    }

    /// Prints the tracks' releases, which languages' listings differ from
    /// the catalog, and how many images each slot holds. Writes nothing.
    static func playStatus(_ session: Session) async throws {
        try session.checkProject()
        let play = try play(session)
        let copy = try session.copy()
        let edit = try await session.connectPlay().edit(packageName: play.packageName)
        do {
            try await printStatus(session, copy: copy, edit: edit)
        } catch {
            try? await edit.delete()
            throw error
        }
        try await edit.delete()
    }

    private static func printStatus(_ session: Session, copy: StoreCopy, edit: PlayEdit) async throws {
        let console = session.console
        console.print("\(edit.packageName), default language \(try await edit.defaultLanguage() ?? "not set")")
        console.print("Tracks:")
        for track in try await edit.tracks() {
            let releases = (track.releases ?? []).map { release in
                let codes = (release.versionCodes ?? []).joined(separator: ", ")
                let share = release.userFraction.map { " to \(Int(($0 * 100).rounded()))%" } ?? ""
                return "\(release.name ?? "unnamed") (\(codes)) \(release.status ?? "")\(share)"
            }
            console.print("  \(track.track.padding(toLength: 12, withPad: " ", startingAt: 0))\(releases.isEmpty ? "no releases" : releases.joined(separator: "; "))")
        }
        try await ListingPlanner(copy: copy, locales: session.project.locales, edit: edit).printStatus(console)
    }
}

// MARK: - Command line

struct PlayCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "play", abstract: "The Google Play listing.",
                                                    subcommands: [Metadata.self, Screenshots.self, Status.self])

    struct Metadata: AsyncParsableCommand {
        static let configuration = CommandConfiguration(commandName: "metadata", abstract: "The listing's text, from the String Catalog.",
                                                        subcommands: [Push.self])

        struct Push: AsyncParsableCommand {
            static let configuration = CommandConfiguration(
                abstract: "Make each language's title, short and full description match the catalog's play. copy, in one edit."
            )
            @OptionGroup var locales: LocaleFlag
            @OptionGroup var options: WriteOptions

            func run() async throws {
                try await Commands.pushPlayMetadata(try Session.get(), locales: locales.locales, options: options)
            }
        }
    }

    struct Screenshots: AsyncParsableCommand {
        static let configuration = CommandConfiguration(commandName: "screenshots", abstract: "The listing's screenshots and graphics.",
                                                        subcommands: [Push.self])

        struct Push: AsyncParsableCommand {
            static let configuration = CommandConfiguration(
                abstract: "Frame, then make each image slot hold exactly the framed images, uploading from the first that changed, in one edit."
            )
            @OptionGroup var platforms: PlatformFlag
            @OptionGroup var locales: LocaleFlag
            @OptionGroup var options: WriteOptions

            func run() async throws {
                try await Commands.pushPlayScreenshots(try Session.get(), platforms: platforms.platforms, locales: locales.locales,
                                                       options: options)
            }
        }
    }

    struct Status: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Show the tracks' releases, which listings differ from the catalog, and the images each slot holds. Writes nothing."
        )

        func run() async throws { try await Commands.playStatus(try Session.get()) }
    }
}
