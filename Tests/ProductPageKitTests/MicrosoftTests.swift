import CoreGraphics
import Foundation
import Testing
@testable import ProductPageKit
import ProductPageKitMicrosoft
import ProductPageKitRunner
import ProductPageKitTestSupport

/// Windows' captures as they are, and a round icon.
private struct WindowFrames: FrameTheme {
    func sources(for frame: FrameSubject) -> [FrameSource] {
        switch frame.platform {
        case .microsoftIcon: []
        case .windows: [.capture(frame.shot, on: .windows)]
        default: SampleFrames().sources(for: frame)
        }
    }

    func render(_ shot: FramedShot, on canvas: Canvas) throws {
        guard shot.platform == .windows || shot.platform == .microsoftIcon else { return try SampleFrames().render(shot, on: canvas) }
        #expect(shot.caption.headline.isEmpty)
        if shot.platform == .windows {
            canvas.context.draw(try shot.capture, in: canvas.bounds)
        } else {
            canvas.context.setFillColor(.hex(0x4F8AE8))
            canvas.context.fillEllipse(in: canvas.bounds)
        }
    }
}

private let english: [String: JSONValue] = ["title": .string("Example"), "description": .string("Every alert rings.")]

/// A project with a Microsoft Store listing in English and Danish.
private func microsoftFixture(_ store: FakeMicrosoftStore = FakeMicrosoftStore(["en-us": FakeMicrosoftStore.listing(english)])) throws -> Fixture {
    let fixture = try Fixture(themes: .frames)
    fixture.project.frames = WindowFrames()
    fixture.project.platforms = [.iPhone(shots: ["home"]), .windows(CaptureCommand(run: "sh capture.sh"), shots: ["home", "guide"]), .microsoftIcon()]
    fixture.project.microsoft = MicrosoftStore(storeID: FakeMicrosoftStore.storeID)
    fixture.microsoft = store
    try fixture.writeCatalog()
    try fixture.updateCopy { copy in
        for (field, english, danish) in [(Field.microsoftTitle, "Example", "Eksempel"),
                                         (.microsoftDescription, "Every alert rings.", "Hver alarm ringer."),
                                         (.microsoftFeatures, "One, \"loud\"\n\nTwo\n", "En\nTo")] {
            copy.set(english, field: field, locale: fixture.en)
            copy.set(danish, field: field, locale: fixture.da)
        }
    }
    return fixture
}

private let asking = try! WriteOptions.parse([])

/// The names in a ZIP's directory, as `unzip` reads them.
private func names(inArchive data: Data, _ fixture: Fixture) async throws -> [String] {
    try fixture.write(data, to: "sent.zip")
    let list = try await Shell.run("/usr/bin/unzip", ["-Z1", "sent.zip"], in: fixture.root)
    return String(decoding: list, as: UTF8.self).split(separator: "\n").map(String.init).sorted()
}

@Suite struct MicrosoftMetadataTests {
    func push(_ fixture: Fixture, options: WriteOptions = apply) async throws {
        try await Commands.pushMicrosoftMetadata(fixture.session, locales: "", options: options)
    }

    @Test func eachListingIsSavedInANewSubmissionThenNothingChanges() async throws {
        let fixture = try microsoftFixture()
        try await push(fixture)
        let submission = try #require(fixture.microsoft.submission)
        #expect(submission.text("en-us")[.microsoftFeatures] == "One, \"loud\"\nTwo")
        #expect(submission.text("da-dk") == [.microsoftTitle: "Eksempel", .microsoftDescription: "Hver alarm ringer.", .microsoftFeatures: "En\nTo"])
        #expect(submission.document["pricing"]?["priceId"] == .string("Free"))
        #expect(submission.status == "PendingCommit", "nothing is handed in")
        let output = fixture.console.output
        #expect(output.contains("  update  Microsoft Store · en-us"))
        #expect(output.contains("  create  Microsoft Store · da-dk"))
        #expect(output.contains("Saved in the app's pending submission."))

        try await push(fixture)
        #expect(fixture.console.output.hasSuffix("Nothing to change."))
        #expect(fixture.microsoft.requests.filter { $0.hasPrefix("POST") }.count == 1)
    }

    /// The plan is made from what is published, so looking makes nothing.
    @Test func aDryRunAndARefusalStartNoSubmission() async throws {
        let fixture = try microsoftFixture()
        try await push(fixture, options: dryRun)
        fixture.console = RecordingConsole(answers: ["n"])
        await #expect(throws: (any Error).self) { try await push(fixture, options: asking) }
        #expect(fixture.microsoft.requests.allSatisfy { $0.hasPrefix("GET") })
    }

    @Test func aFailureDeletesASubmissionThePushStartedAndKeepsAnOpenOne() async throws {
        let started = try microsoftFixture()
        started.microsoft.fail("PUT", "/submissions/2")
        await #expect(throws: (any Error).self) { try await push(started) }
        #expect(started.microsoft.submission == nil)
        #expect(started.console.output.contains("Nothing is saved in Partner Center."))

        let open = try microsoftFixture(FakeMicrosoftStore(pending: (["en-us": FakeMicrosoftStore.listing(["title": .string("Old")])], "PendingCommit")))
        open.microsoft.fail("PUT", "/submissions/2")
        await #expect(throws: (any Error).self) { try await push(open) }
        #expect(open.microsoft.submission?.text("en-us") == [.microsoftTitle: "Old"])
    }

    @Test func aSubmissionWithMicrosoftAndAnAppWithoutOneStop() async throws {
        let certified = try microsoftFixture(FakeMicrosoftStore(pending: ([:], "Certification")))
        await #expect { try await push(certified) } throws: { "\($0)".hasPrefix("The app's submission is with Microsoft (Certification).") }
        let new = try microsoftFixture(FakeMicrosoftStore(nil))
        await #expect { try await push(new) } throws: { "\($0)".contains("The first is made in Partner Center") }
        await #expect { try await push(try Fixture()) } throws: { "\($0)" == "The project has no Microsoft Store listing (Project.microsoft)." }
    }

    @Test func anAppWithoutAStoreIDIsNotPushed() async throws {
        let fixture = try microsoftFixture()
        fixture.project.microsoft = MicrosoftStore(storeID: nil)
        await #expect(throws: Stopped.self) { try await push(fixture) }
        #expect(fixture.microsoft.submission == nil)
    }

    @Test func copyOverALimitStopsBeforeAnyRequest() async throws {
        let fixture = try microsoftFixture()
        try fixture.updateCopy { $0.set(String(repeating: "x", count: 31), field: .microsoftSearchTerms, locale: fixture.en) }
        await #expect(throws: (any Error).self) { try await push(fixture) }
        #expect(fixture.microsoft.requests.isEmpty)
    }
}

@Suite struct MicrosoftScreenshotsTests {
    func push(_ fixture: Fixture, locales: String = "", options: WriteOptions = apply) async throws {
        try await Commands.pushMicrosoftScreenshots(fixture.session, platforms: "", locales: locales, options: options)
    }

    @Test func theImagesGoInOneArchiveBeforeTheSubmissionNamesThem() async throws {
        let fixture = try microsoftFixture(FakeMicrosoftStore(["en-us": FakeMicrosoftStore.listing(english, images: [("old.png", "Screenshot", "Uploaded")])]))
        try fixture.writeCaptures()
        try await push(fixture)
        let submission = try #require(fixture.microsoft.submission)
        let screenshots = submission.images("en-us", .screenshots)
        #expect(screenshots.count == 2 && screenshots[0].hasPrefix("en-us/Screenshot/01_home-") && screenshots[1].hasPrefix("en-us/Screenshot/02_guide-"))
        #expect(submission.images("en-us", .icon).count == 1)
        let archive = try #require(fixture.microsoft.archive)
        #expect(try await names(inArchive: archive, fixture) == submission.pendingImages.sorted())
        let writes = fixture.microsoft.requests.filter { !$0.hasPrefix("GET") }
        #expect(writes.last?.hasSuffix("/submissions/2") == true)
        #expect(writes.dropLast().last?.contains("comp=blocklist") == true)
        #expect(fixture.console.output.contains("warning: da-dk has no listing to put images in; `microsoft metadata push` creates it"))
        #expect(fixture.console.output.contains("            delete 1\n            upload 01_home.png, 02_guide.png"))

        try await push(fixture)
        #expect(fixture.console.output.hasSuffix("Nothing to change."))
    }

    /// An archive replaces the last, so a second push sends the images the
    /// submission still waits for along with its own.
    @Test func aSecondPushSendsEverythingTheSubmissionWaitsFor() async throws {
        let listings = ["en-us": FakeMicrosoftStore.listing(english), "da-dk": FakeMicrosoftStore.listing(english)]
        let fixture = try microsoftFixture(FakeMicrosoftStore(listings))
        try fixture.writeCaptures()
        try await push(fixture, locales: "en")
        try await push(fixture, locales: "da")
        let submission = try #require(fixture.microsoft.submission)
        #expect(submission.pendingImages.count == 6)
        #expect(try await names(inArchive: try #require(fixture.microsoft.archive), fixture) == submission.pendingImages.sorted())

        // On another Mac, whose cache has none of them.
        try FileManager.default.removeItem(at: fixture.cache.microsoftImages)
        try fixture.writeCapture(.windows, fixture.da, "home", shade: 7)
        await #expect { try await push(fixture, locales: "da") } throws: {
            "\($0)" == "The submission waits for images another Mac pushed in en-us. Push the screenshots of those languages too."
        }
    }
}

@Suite struct MicrosoftStatusAndSubmitTests {
    @Test func statusReadsAndSubmitHandsIn() async throws {
        let fixture = try microsoftFixture()
        try await Commands.microsoftStatus(fixture.session)
        #expect(fixture.console.output.contains("\(FakeMicrosoftStore.storeID), published; a push starts a new submission"))
        await #expect { try await Commands.submitMicrosoft(fixture.session, options: apply) } throws: { "\($0)".contains("no pending submission") }

        try await Commands.pushMicrosoftMetadata(fixture.session, locales: "", options: apply)
        try await Commands.submitMicrosoft(fixture.session, options: dryRun)
        #expect(fixture.microsoft.submission?.isWithMicrosoft == false)
        try await Commands.submitMicrosoft(fixture.session, options: apply)
        #expect(fixture.microsoft.submission?.status == "PreProcessing")
        await #expect { try await Commands.submitMicrosoft(fixture.session, options: apply) } throws: { "\($0)".contains("with Microsoft already") }
    }
}

@Suite struct MicrosoftExportTests {
    static let exported = """
        \u{FEFF}Field,ID,Type,default,en-us\r
        Description,2,Text,,"Old, with a ""quote""
        and a line"\r
        ReleaseNotes,3,Text,,\r
        Title,4,Text,,Old\r
        ShortTitle,5,Text,,Kept\r
        Feature1,700,Text,,\r
        Feature2,701,Text,,\r
        DesktopScreenshot1,100,Relative path (or URL to file in Partner Center),,\r
        DesktopScreenshot2,101,Relative path (or URL to file in Partner Center),,\r

        """

    @Test func theExportedFileIsFilledAndItsImagesPutBesideIt() async throws {
        let fixture = try microsoftFixture()
        try fixture.writeCaptures()
        try fixture.write(Self.exported, to: "exported.csv")
        try await Commands.exportMicrosoft(fixture.session, listings: "exported.csv", to: "out/listing", from: fixture.root.path)
        let rows = try CSV.rows(fixture.read("out/listing/listings.csv"))
        #expect(rows[0] == ["Field", "ID", "Type", "default", "en-us", "da-dk"])
        #expect(rows[1] == ["Description", "2", "Text", "", "Every alert rings.", "Hver alarm ringer."])
        #expect(rows[4] == ["ShortTitle", "5", "Text", "", "Kept", ""])
        #expect(rows[5][4] == "One, \"loud\"" && rows[6][5] == "To")
        #expect(rows[7][4] == "listing/en-us/01_home.png")
        for path in [rows[7][4], rows[7][5], rows[8][4], rows[8][5]] {
            #expect(FileManager.default.fileExists(atPath: fixture.root.appending(path: "out/\(path)").path))
        }
        #expect(fixture.console.output.contains("warning: the exported file has no StoreLogo300x300, so it is left out"))
        #expect(fixture.microsoft.requests.isEmpty)
    }

    @Test func anotherFileIsRefused() async throws {
        let fixture = try microsoftFixture()
        try fixture.write("a,b\n", to: "other.csv")
        await #expect { try await Commands.exportMicrosoft(fixture.session, listings: "other.csv", to: "out", from: fixture.root.path) } throws: {
            "\($0)".hasPrefix("That is not the file Partner Center's Export listing saves")
        }
    }

    @Test func valuesAreReadAsTheyWereWritten() throws {
        let rows = [["a", "b, c", "d \"e\"", "f\ng"], ["1", "", "", ""]]
        #expect(try CSV.rows(CSV.text(rows)) == rows)
        #expect(throws: Stopped.self) { try CSV.rows("a,\"b") }
    }
}

/// A platform captured by the project's own command: a script that copies
/// pictures made here into place.
@Suite struct CommandCaptureTests {
    func fixture(size: CGSize = CGSize(width: 1920, height: 1080)) throws -> Fixture {
        let fixture = try microsoftFixture()
        fixture.project.platforms[1] = .windows(CaptureCommand(run: "sh capture.sh", version: "cat version"), shots: ["home", "guide"])
        try fixture.write("one", to: "version")
        try fixture.write("echo run >> runs\ncp \"$PRODUCTPAGE_REQUEST\" request.json\ncp -R taken/. \"$PRODUCTPAGE_CAPTURES\"\n", to: "capture.sh")
        for (index, locale) in fixture.project.locales.enumerated() {
            for (place, shot) in ["home", "guide"].enumerated() {
                try fixture.write(picture(index * 2 + place, size: size), to: "taken/\(locale.code)/0\(place + 1)_\(shot).png")
            }
        }
        return fixture
    }

    /// Bars whose places tell one picture from another.
    func picture(_ number: Int, size: CGSize) throws -> Data {
        let canvas = Canvas(size: size)
        canvas.context.setFillColor(.hex(0x101418))
        canvas.context.fill(canvas.bounds)
        canvas.context.setFillColor(.hex(0xE84F8A))
        for bar in 0...(number + 1) { canvas.context.fill(CGRect(x: 100 + bar * 260 + number * 40, y: 80 + number * 120, width: 180, height: 400)) }
        return try ImageFormat.png.encode(canvas.image())
    }

    func capture(_ fixture: Fixture, force: Bool = false) async throws -> CaptureReport {
        try #require(try await Commands.captureScreenshots(fixture.session, platforms: "windows", locales: "", shots: "", workers: nil, force: force,
                                                           dryRun: false))
    }

    @Test func oneRunTakesEverySceneAndTheNextNothingUntilTheAppChanges() async throws {
        let fixture = try fixture()
        #expect(try await capture(fixture).shots.count == 4)
        let request = try JSONDecoder().decode(CaptureCommand.Request.self, from: Data(fixture.read("request.json").utf8))
        #expect(request.width == 1920 && request.height == 1080)
        #expect(request.locales.map(\.code) == ["en", "da"])
        #expect(request.locales[0].scenes.map(\.file) == ["01_home.png", "02_guide.png"])
        let platform = try #require(fixture.project.platform(.windows))
        #expect(try Data(contentsOf: fixture.cache.capture(platform, fixture.da, "guide")) == Data(contentsOf: fixture.root.appending(path: "taken/da/02_guide.png")))

        let second = try await capture(fixture)
        #expect(second.shots.isEmpty && second.unchanged == 4)
        #expect(try fixture.read("runs") == "run\n")
        try fixture.write("two", to: "version")
        #expect(try await capture(fixture).shots.count == 4)
    }

    @Test func aMissingPictureAndOneOfAnotherSizeAreErrors() async throws {
        let missing = try fixture()
        try FileManager.default.removeItem(at: missing.root.appending(path: "taken/da/02_guide.png"))
        await #expect { try await capture(missing) } throws: { "\($0)".hasPrefix("`sh capture.sh` left no capture of guide in da.") }
        let small = try fixture(size: CGSize(width: 1280, height: 800))
        await #expect { try await capture(small) } throws: { "\($0)" == "The capture of home in en is 1280 × 800, and 1920 × 1080 was asked for." }
    }
}
