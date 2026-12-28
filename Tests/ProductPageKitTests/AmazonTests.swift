import CoreGraphics
import Foundation
import Testing
@testable import ProductPageKit
import ProductPageKitAmazon
import ProductPageKitTestSupport

/// The sample frames, and round icons and a flat background without words.
private struct AmazonFrames: FrameTheme {
    func sources(for frame: FrameSubject) -> [FrameSource] {
        frame.platform.showsCaption ? SampleFrames().sources(for: frame) : []
    }

    func render(_ shot: FramedShot, on canvas: Canvas) throws {
        guard !shot.platform.showsCaption else { return try SampleFrames().render(shot, on: canvas) }
        #expect(shot.caption.headline.isEmpty)
        canvas.context.setFillColor(.hex(0x4F8AE8))
        canvas.context.fillEllipse(in: canvas.bounds)
    }
}

private let de = StoreLocale("de", store: "de-DE")

/// A project on Google Play and Amazon, whose Fire TV and tablet
/// screenshots are framed as Android TV's: the copy in English and German,
/// and in Danish, which Amazon does not list.
private func amazonFixture(_ published: FakeAmazonAppstore.State? = FakeAmazonAppstore.State(), open: FakeAmazonAppstore.State? = nil) throws -> Fixture {
    let fixture = try Fixture(themes: .frames)
    let shots: [Shot] = ["home", "guide", "player"]
    fixture.project.frames = AmazonFrames()
    fixture.project.locales.append(de)
    fixture.project.platforms = [.iPhone(shots: ["home"]), .androidTV(.emulator("tv"), shots: shots),
                                 .fireTV(like: .androidTV, shots: shots), .fireTablet(like: .androidTV, shots: shots),
                                 .fireTVIcon(), .fireTVBackground(), .amazonLargeIcon(), .amazonSmallIcon()]
    fixture.project.android = AndroidApp(build: [], apk: "app.apk", applicationID: "com.example.app.dev", activity: ".MainActivity")
    fixture.project.play = GooglePlay(packageName: FakeGooglePlay.packageName)
    fixture.project.amazon = AmazonAppstore(appID: FakeAmazonAppstore.appID)
    fixture.amazon = FakeAmazonAppstore(published, open: open)
    try fixture.writeCatalog()
    try fixture.updateCopy { copy in
        for (field, english, german) in [(Field.playTitle, "Example", "Beispiel"), (.playShortDescription, "Alerts that ring.", "Alarme, die klingeln."),
                                         (.playFullDescription, "Every alert rings.", "Jeder Alarm klingelt."),
                                         (.amazonFeatureBullets, "One\n\nTwo\n", "Eins\nZwei"), (.keywords, "push,pager", "push,pieper")] {
            copy.set(english, field: field, locale: fixture.en)
            copy.set(german, field: field, locale: de)
        }
    }
    return fixture
}

private let english = AmazonListing(language: "en-US", title: "Example", shortDescription: "Alerts that ring.", fullDescription: "Every alert rings.",
                                    featureBullets: ["One", "Two"], keywords: ["pager", "push"])

private func state(_ listings: AmazonListing...) -> FakeAmazonAppstore.State {
    var state = FakeAmazonAppstore.State()
    for listing in listings { state.listings[listing.language!] = listing }
    return state
}

private let asking = try! WriteOptions.parse([])

@Suite struct AmazonMetadataTests {
    func push(_ fixture: Fixture, locales: String = "", options: WriteOptions = apply) async throws {
        try await Commands.pushAmazonMetadata(fixture.session, locales: locales, options: options)
    }

    @Test func eachListingIsSavedInTheUpcomingVersionThenNothingChanges() async throws {
        let fixture = try amazonFixture(state(AmazonListing(language: "en-US", title: "Old", fullDescription: "Every alert rings.")))
        try await push(fixture)
        #expect(fixture.amazon.edit?.state.listings["en-US"] == english)
        #expect(fixture.amazon.edit?.state.listings["de-DE"]?.title == "Beispiel")
        #expect(fixture.amazon.edit?.state.listings.count == 2)
        #expect(fixture.amazon.edit?.status == "IN_PROGRESS")
        let output = fixture.console.output
        #expect(output.contains("  update  Amazon Appstore · en-US"))
        #expect(output.contains("            Amazon display title: Old → Example"))
        #expect(!output.contains("            Amazon long description: Every alert rings.\n            Amazon product feature bullets"))
        #expect(output.contains("  create  Amazon Appstore · de-DE"))
        #expect(output.hasSuffix("Saved in the app's upcoming version. Submit it in the Developer Console or with `amazon submit`."))

        try await push(fixture)
        #expect(fixture.console.output.hasSuffix("Nothing to change."))
        #expect(fixture.amazon.edit != nil, "a version that was open stays open")
    }

    @Test func aDryRunAndARefusalLeaveTheAppWithoutAVersion() async throws {
        let fixture = try amazonFixture(state(english))
        try await push(fixture, options: dryRun)
        #expect(fixture.console.output.contains("Dry run: 1 change, nothing written."))
        #expect(fixture.amazon.edit == nil)
        fixture.console = RecordingConsole(answers: ["n"])
        await #expect { try await push(fixture, options: asking) } throws: { "\($0)" == "Nothing changed." }
        #expect(fixture.amazon.edit == nil)
    }

    @Test func aFailureDiscardsAVersionThePushStartedAndKeepsAnOpenOne() async throws {
        let started = try amazonFixture(state(english))
        started.amazon.fail("PUT", "/listings/de-DE")
        await #expect(throws: (any Error).self) { try await push(started) }
        #expect(started.amazon.edit == nil)
        #expect(started.console.output.contains("The new version and every change in it are discarded."))

        let open = try amazonFixture(state(english), open: state(AmazonListing(language: "en-US", title: "Old")))
        open.amazon.fail("PUT", "/listings/de-DE")
        await #expect(throws: (any Error).self) { try await push(open) }
        #expect(open.amazon.edit?.state.listings["en-US"] == english)
        #expect(open.console.output.contains("The changes that were applied stay in the app's upcoming version."))
    }

    /// Amazon keeps keywords as a set, so another order is no difference.
    @Test func keywordsAreComparedInNoOrder() async throws {
        var reordered = english
        reordered.keywords = ["push", "pager"]
        let fixture = try amazonFixture(state(english), open: state(reordered))
        try await push(fixture, locales: "en")
        #expect(fixture.console.output.hasSuffix("Nothing to change."))
    }

    @Test func missingReleaseNotesAreAWarning() async throws {
        let fixture = try amazonFixture(state(english), open: state(english))
        try await push(fixture, locales: "en")
        #expect(fixture.console.output.contains("warning: en-US has no release notes, which Amazon asks for before it takes an update: write amazon.releaseNotes"))
        try fixture.updateCopy { $0.set("Faster.", field: .amazonReleaseNotes, locale: fixture.en) }
        fixture.console = RecordingConsole()
        try await push(fixture, locales: "en")
        #expect(!fixture.console.output.contains("release notes, which"))
        #expect(fixture.amazon.edit?.state.listings["en-US"]?.recentChanges == "Faster.")
    }

    @Test func aProjectWithoutAmazonStops() async throws {
        await #expect { try await push(try Fixture()) } throws: { "\($0)" == "The project has no Amazon listing (Project.amazon)." }
    }

    @Test func copyOverALimitStopsBeforeAnyRequest() async throws {
        let fixture = try amazonFixture(state(english))
        try fixture.updateCopy { $0.set(String(repeating: "é", count: 601), field: .amazonShortDescription, locale: fixture.en) }
        await #expect(throws: (any Error).self) { try await push(fixture) }
        #expect(fixture.amazon.requests.isEmpty)
        #expect(throws: (any Error).self) { try Commands.checkMetadata(fixture.session) }
    }
}

@Suite struct AmazonScreenshotsTests {
    func push(_ fixture: Fixture, platforms: String = "", options: WriteOptions = apply) async throws {
        try await Commands.pushAmazonScreenshots(fixture.session, platforms: platforms, locales: "", options: options)
    }

    @Test func everySlotIsFilledWithWhatAmazonTakes() async throws {
        let fixture = try amazonFixture(state(english))
        fixture.project.output = .jpeg(quality: 0.9)
        try fixture.writeCaptures()
        try await push(fixture)
        let images = try #require(fixture.amazon.edit?.state.images["en-US"])
        #expect(images.mapValues(\.count) == [.fireTVScreenshots: 3, .tabletScreenshots: 3, .fireTVIcon: 1, .fireTVBackground: 1,
                                              .largeIcon: 1, .smallIcon: 1])
        for (type, files) in images {
            for file in files { #expect(type.problems(try #require(ImageFacts(file))).isEmpty, "\(type)") }
        }
        // The icons keep what the theme left transparent.
        let icon = try CGImage.read(images[.largeIcon]![0], from: fixture.root)
        #expect(icon.alphaInfo != .none && icon.alphaInfo != .noneSkipLast && icon.alphaInfo != .noneSkipFirst)
        #expect(fixture.console.output.contains("warning: de-DE has no listing to put images in; `amazon metadata push` creates it"))
    }

    @Test func aSecondPushReplacesTheImages() async throws {
        var open = state(english)
        open.images["en-US"] = [.fireTVScreenshots: [Data([1]), Data([2])]]
        let fixture = try amazonFixture(state(english), open: open)
        try fixture.writeCaptures()
        try await push(fixture, platforms: "firetv")
        #expect(fixture.console.output.contains("  upload  Amazon Appstore · Fire TV · en-US\n            delete 2\n            upload 01_home.png, 02_guide.png, 03_player.png"))
        #expect(fixture.amazon.edit?.state.images["en-US"]?[.fireTVScreenshots]?.count == 3)
    }

    /// Fire TV's screenshots are Android TV's captures framed again.
    @Test func aCaptureOfTheOtherPlatformRedrawsTheFrame() async throws {
        let fixture = try amazonFixture(state(english))
        try fixture.writeCaptures()
        let platform = try #require(fixture.project.platform(.fireTV))
        #expect(try await Commands.frameScreenshots(fixture.session, platforms: [platform], locales: fixture.project.locales).screenshots.count == 6)
        try fixture.writeCapture(.androidTV, fixture.en, "guide", shade: 9)
        #expect(try await Commands.frameScreenshots(fixture.session, platforms: [platform], locales: fixture.project.locales).drawn == 1)
    }

    @Test func anImageAmazonWouldRefuseStopsBeforeAnyRequest() async throws {
        let fixture = try amazonFixture(state(english))
        fixture.project.frames = nil
        fixture.project.platforms = [.iPhone(shots: ["home"]), .androidTV(.emulator("tv"), shots: ["home", "guide", "player"]),
                                     .fireTablet(like: .androidPhone, shots: ["home", "guide", "player"]),
                                     .androidPhone(.emulator("phone"), shots: ["home", "guide", "player"])]
        try fixture.writeCaptures()
        // 1080 × 1920 is a tablet size on its side; the TV's captures are not a phone's.
        try await push(fixture)
        #expect(fixture.amazon.edit?.state.images["en-US"]?[.tabletScreenshots]?.count == 3)

        let wrong = try amazonFixture(state(english))
        wrong.project.frames = nil
        wrong.project.platforms = [.iPhone(shots: ["home"]), .fireTV(like: .androidPhone, shots: ["home", "guide", "player"]),
                                   .androidPhone(.emulator("phone"), shots: ["home", "guide", "player"])]
        try wrong.writeCaptures()
        await #expect { try await push(wrong) } throws: { "\($0)".contains("which Amazon Appstore does not take") }
        #expect(wrong.amazon.requests.isEmpty)
    }
}

@Suite struct AmazonStatusAndSubmitTests {
    @Test func statusReadsTheUpcomingVersionAlone() async throws {
        let none = try amazonFixture(state(english))
        try await Commands.amazonStatus(none.session)
        #expect(none.console.output == "com.example.app has no upcoming version. A push starts one.")
        #expect(none.amazon.requests == ["GET /edits"])

        var open = state(english)
        open.listings["en-US"]?.title = "Old"
        open.images["en-US"] = [.fireTVIcon: [Data([1])]]
        let fixture = try amazonFixture(state(english), open: open)
        try await Commands.amazonStatus(fixture.session)
        let output = fixture.console.output
        #expect(output.contains("  differ from the catalog: en-US (Amazon display title)"))
        #expect(output.contains("  missing: de-DE"))
        #expect(output.contains("  Fire TV icon: 1 in en-US; none in de-DE"))
        #expect(output.contains("  Fire TV: none in every language"))
        #expect(fixture.amazon.requests.allSatisfy { $0.hasPrefix("GET ") })
    }

    @Test func aCompleteVersionIsSubmittedOnceConfirmed() async throws {
        var open = state(english)
        open.listings["en-US"]?.recentChanges = "Faster."
        open.images["en-US"] = [.tabletScreenshots: Array(repeating: Data([1]), count: 3), .fireTVScreenshots: Array(repeating: Data([1]), count: 3)]
        let fixture = try amazonFixture(state(english), open: open)
        fixture.console = RecordingConsole(answers: ["n", "y"])
        await #expect(throws: (any Error).self) { try await Commands.submitAmazon(fixture.session, options: asking) }
        #expect(fixture.amazon.edit?.status == "IN_PROGRESS")
        try await Commands.submitAmazon(fixture.session, options: asking)
        #expect(fixture.amazon.edit?.status == "REVIEW")

        // Nothing can be pushed while Amazon reviews it.
        await #expect { try await Commands.pushAmazonMetadata(fixture.session, locales: "", options: apply) } throws: {
            "\($0)".hasPrefix("The app's version in the Developer Console cannot be changed now")
        }
        fixture.console = RecordingConsole()
        try await Commands.amazonStatus(fixture.session)
        #expect(fixture.console.output.contains("REVIEW"))
    }

    @Test func anIncompleteOrMissingVersionIsNotSubmitted() async throws {
        let incomplete = try amazonFixture(state(english), open: state(english))
        await #expect { try await Commands.submitAmazon(incomplete.session, options: apply) } throws: { "\($0)".contains("error_release_notes_incomplete") }
        #expect(incomplete.amazon.edit?.status == "IN_PROGRESS")
        let none = try amazonFixture(state(english))
        await #expect { try await Commands.submitAmazon(none.session, options: apply) } throws: {
            "\($0)" == "com.example.app has no upcoming version to submit."
        }
    }

    @Test func doctorWarnsOfMissingCredentialsAlone() async throws {
        let fixture = try amazonFixture(state(english))
        try? await Commands.doctor(fixture.session)
        #expect(fixture.console.output.contains("warning  Amazon credentials: Missing AMAZON_CLIENT_ID and AMAZON_CLIENT_SECRET"))
    }
}

@Suite struct AmazonExportTests {
    func files(in directory: URL) -> [String] {
        let base = directory.resolvingSymlinksInPath().path + "/"
        return (FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? [])
            .filter { !$0.hasDirectoryPath }.map { $0.resolvingSymlinksInPath().path.replacingOccurrences(of: base, with: "") }.sorted()
    }

    @Test func eachLanguageGetsItsCopyAndImagesWithoutAmazon() async throws {
        let fixture = try amazonFixture(nil)
        try fixture.writeCaptures()
        let destination = fixture.root.appending(path: "amazon")
        try await Commands.exportAmazon(fixture.session, to: destination.path)
        let language = [
            "description/display-title.txt", "description/keywords.txt", "description/long-description.txt",
            "description/product-feature-bullets.txt", "description/short-description.txt",
            "fire-tablet/large-icon.png", "fire-tablet/screenshots/01_home.png", "fire-tablet/screenshots/02_guide.png",
            "fire-tablet/screenshots/03_player.png", "fire-tablet/small-icon.png",
            "fire-tv/app-icon.png", "fire-tv/background-image.png", "fire-tv/screenshots/01_home.png",
            "fire-tv/screenshots/02_guide.png", "fire-tv/screenshots/03_player.png",
        ]
        #expect(files(in: destination) == ["de-DE", "en-US"].flatMap { name in language.map { "\(name)/\($0)" } })
        #expect(try String(contentsOf: destination.appending(path: "de-DE/description/display-title.txt"), encoding: .utf8) == "Beispiel\n")
        let icon = try #require(ImageFacts(try Data(contentsOf: destination.appending(path: "en-US/fire-tablet/large-icon.png"))))
        #expect(icon.hasAlpha && icon.size == CGSize(width: 512, height: 512))
        #expect(fixture.console.output.hasSuffix("Exported 30 files in 2 languages to \(destination.path)."))
        #expect(!fixture.console.output.contains("warning: the project has no"))
        #expect(fixture.amazon.requests.isEmpty)
    }

    /// What an earlier export left is gone, and what someone put beside it
    /// is not.
    @Test func aSecondExportReplacesItsOwnFolders() async throws {
        let fixture = try amazonFixture(nil)
        try fixture.writeCaptures()
        let destination = fixture.root.appending(path: "amazon")
        try fixture.write("old", to: "amazon/en-US/fire-tv/screenshots/09_old.png")
        try fixture.write("mine", to: "amazon/en-US/notes.txt")
        try fixture.write("other", to: "amazon/de-DE/fire-tv/screenshots/09_old.png")
        try await Commands.exportAmazon(fixture.session, to: destination.path, locales: "en")
        #expect(!files(in: destination).contains("en-US/fire-tv/screenshots/09_old.png"))
        #expect(files(in: destination).contains("en-US/notes.txt"))
        #expect(files(in: destination).contains("de-DE/fire-tv/screenshots/09_old.png"))
    }

    @Test func aLanguageWithoutItsCopyAndASlotWithoutAPlatformAreWarnings() async throws {
        let fixture = try amazonFixture(nil)
        fixture.project.platforms.removeAll { $0.kind == .fireTVBackground }
        try fixture.updateCopy { $0.set("", field: .amazonFeatureBullets, locale: de) }
        try fixture.writeCaptures()
        let destination = fixture.root.appending(path: "amazon")
        try await Commands.exportAmazon(fixture.session, to: destination.path)
        let output = fixture.console.output
        #expect(output.contains("warning: de-DE is left out: the catalog has no Amazon product feature bullets to upload in de"))
        #expect(output.contains("warning: the project has no Fire TV background, which Amazon asks for before it takes a version"))
        #expect(files(in: destination).allSatisfy { $0.hasPrefix("en-US/") })
    }
}

@Suite struct AmazonReviewTests {
    @Test func amazonHasASectionForItsCopyAndItsImages() async throws {
        let fixture = try amazonFixture(state(english))
        try fixture.writeCaptures()
        let review = Review(session: fixture.session)
        let state = try await review.state()
        let copy = try #require(state.sections.first { $0.id == "amazon-listing" })
        #expect(copy.title == "Amazon Appstore" && copy.fields == Field.amazonListing.map(\.key))
        let images = try #require(state.sections.first { $0.id == "amazon-screenshots" })
        #expect(images.strips.first { $0.id == "firetvicon" }?.captions == [[]])
        #expect(images.strips.first { $0.id == "firetv" }?.captions.first?.contains("screenshot.home.headline") == true)
        let short = try #require(state.fields.first { $0.key == "amazon.shortDescription" })
        #expect(short.unit == "bytes" && short.store == "Amazon Appstore" && short.locales == ["en", "de"])

        let across = try await review.screenshots(strip: "firetv", locale: nil, position: 0)
        #expect(across.map(\.locale) == ["en", "da", "de"])
        #expect(across.map(\.listed) == [true, false, true])
        #expect(across.map { $0.url != nil } == [true, false, true])
        #expect(across[1].problems == ["Amazon Appstore has no listing in da"])
    }
}
