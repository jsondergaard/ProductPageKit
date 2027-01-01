import CoreGraphics
import Testing
@testable import ProductPageKitCore

private func linuxProject(_ command: CaptureCommand = CaptureCommand(run: "capture")) -> Project {
    var example = playProject(locales: [StoreLocale("en", store: "en-US"), StoreLocale("gu", store: "gu-IN")])
    example.platforms.append(.linux(command, shots: ["home", "guide"]))
    return example
}

@Suite struct AppStreamTests {
    @Test func aLinuxPlatformNeedsNoStoreToBeListed() {
        let example = linuxProject()
        #expect(example.problems() == [])
        #expect(example.isListed(in: .appStream) && !playProject().isListed(in: .appStream))
        #expect(example.platforms(in: .appStream).map(\.id) == ["linux"])
        #expect(example.storePlatforms == playProject().storePlatforms)
        #expect(linuxProject(CaptureCommand(run: "")).problems() == ["Linux names no command that captures it"])
    }

    /// The project writes its metadata from them, so they are kept and
    /// checked as any store's text is.
    @Test func itsTextIsTheCatalogs() {
        #expect(Field.listing(in: .appStream).map(\.key) == ["linux.summary", "linux.description", "linux.genericName"])
        let copy = StoreCopy(project: linuxProject(), catalog: StringCatalog(sourceLanguage: "en"))
        #expect(copy.field("linux.summary") == .linuxSummary)
        #expect(StoreCopy(project: playProject(), catalog: StringCatalog(sourceLanguage: "en")).field("linux.summary") == nil)
    }

    /// Software centers show whichever language the project has pictures in.
    @Test func everyLocaleIsListed() {
        let example = linuxProject()
        #expect(example.locales(in: .appStream) == example.locales)
    }

    @Test func itsScreenshotsArePNGWithoutCaptions() {
        let example = linuxProject()
        #expect(!example.captionSubjects.contains(.screenshot("guide")))
        #expect(example.output(for: .linux) == .png)
        #expect(Platform.Kind.linux.accepts(CGSize(width: 1000, height: 700)))
        #expect(!Platform.Kind.linux.accepts(.zero))
    }
}
