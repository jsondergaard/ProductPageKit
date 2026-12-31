import CoreGraphics
import Foundation
import Testing
@testable import ProductPageKitCore

private let en = StoreLocale("en", store: "en-US"), da = StoreLocale("da", store: "da"), nb = StoreLocale("nb", store: "no")

private func microsoftProject(_ command: CaptureCommand = CaptureCommand(run: "capture"), shots: [Shot] = ["home", "guide"]) -> Project {
    var example = playProject(locales: [en, da])
    example.platforms.append(.windows(command, shots: shots))
    example.microsoft = MicrosoftStore(storeID: "9NBLGGH4R315")
    return example
}

@Suite struct MicrosoftProjectTests {
    @Test func appStoreLocalesMapToMicrosoftsLanguages() {
        #expect(en.microsoftLanguage == "en-us")
        #expect(da.microsoftLanguage == "da-dk")
        #expect(nb.microsoftLanguage == "nb-no")
        #expect(StoreLocale("pa", store: "pa-IN").microsoftLanguage == "pa-in")
        #expect(Set(StoreLocale.microsoftLanguages.values).count == StoreLocale.microsoftLanguages.count)
        #expect(StoreLocale.microsoftLanguages.values.allSatisfy { $0 == $0.lowercased() })
    }

    @Test func aWindowsPlatformNeedsAMicrosoftListingAndACommand() {
        #expect(microsoftProject().problems().isEmpty)
        var example = microsoftProject()
        example.microsoft = nil
        #expect(example.problems() == ["the Windows goes to Microsoft Store, and Project.microsoft is not set"])
        example.microsoft = MicrosoftStore(storeID: nil)
        #expect(example.problems() == [])
        example.microsoft = MicrosoftStore(storeID: "")
        #expect(example.problems() == ["Project.microsoft names no Store ID"])
        #expect(microsoftProject(CaptureCommand(run: "")).problems() == ["Windows names no command that captures it"])
    }

    @Test func aCommandTakesNoComponents() {
        var example = microsoftProject()
        example.renders = [Render("card", .component(Component("card"), on: .windows))]
        #expect(example.problems() == ["the Windows is captured by a command, which takes scenes, and a component is asked of it"])
    }

    /// Microsoft asks for screenshots without added words, so none are asked
    /// of the translators.
    @Test func windowsScreenshotsHaveNoCaption() {
        #expect(!microsoftProject().captionSubjects.contains(.screenshot("guide")))
    }

    @Test func aSlotTakesMicrosoftsSizes() {
        #expect(MicrosoftImageType.screenshots.accepts(CGSize(width: 1920, height: 1080)))
        #expect(MicrosoftImageType.screenshots.accepts(CGSize(width: 768, height: 1366)))
        #expect(!MicrosoftImageType.screenshots.accepts(CGSize(width: 1280, height: 800)))
        #expect(!MicrosoftImageType.screenshots.accepts(CGSize(width: 3840, height: 2400)))
        #expect(MicrosoftImageType.icon.accepts(CGSize(width: 300, height: 300)))
        #expect(!MicrosoftImageType.icon.accepts(CGSize(width: 512, height: 512)))
    }

    @Test func aRequestNamesEveryFileOfEveryLocale() throws {
        let example = microsoftProject(shots: ["home", Shot("guide", variant: "week")])
        let platform = try #require(example.platform(.windows))
        let request = CaptureCommand.Request(platform, size: CGSize(width: 1920, height: 1080), appearance: .dark, filesPort: 8721,
                                             locales: [(en, platform.shots), (nb, ["home"])])
        #expect(request.platform == "windows" && request.width == 1920 && request.appearance == "dark")
        #expect(request.locales.map(\.code) == ["en", "nb"])
        #expect(request.locales[0].scenes.map(\.file) == platform.shots.map { platform.fileName(for: $0) + ".png" })
        #expect(request.locales[0].scenes[1].variant == "week")
        #expect(try JSONDecoder().decode(CaptureCommand.Request.self, from: JSONEncoder().encode(request)) == request)
    }
}

@Suite struct MicrosoftFieldTests {
    @Test func capsAreMicrosofts() {
        #expect(Field.microsoftListing.allSatisfy { $0.store == .microsoftStore && $0.isTranslatable })
        #expect(Field.microsoftSearchTerms.excesses(of: "television\niptv").isEmpty)
        #expect(Field.microsoftSearchTerms.excesses(of: String(repeating: "a\n", count: 8)).count == 1)
        let long = String(repeating: "x", count: 31)
        #expect(Field.microsoftSearchTerms.excesses(of: "tv\n\(long)")
            == ["31 characters in \"\(long)\", Microsoft Store caps each of Microsoft Store search terms at 30"])
        #expect(Field.microsoftFeatures.comment == "Microsoft Store product features, one per line, up to 20, up to 200 characters each.")
    }

    @Test func onlyTheTitleAndTheDescriptionAreRequired() {
        #expect(Field.microsoftListing.filter(\.isRequired) == [.microsoftTitle, .microsoftDescription])
    }
}
