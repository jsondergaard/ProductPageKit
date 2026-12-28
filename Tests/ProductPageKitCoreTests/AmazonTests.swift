import CoreGraphics
import Foundation
import Testing
@testable import ProductPageKitCore
import ProductPageKitFrames

private let en = StoreLocale("en", store: "en-US"), da = StoreLocale("da", store: "da"), de = StoreLocale("de", store: "de-DE")

/// A theme whose Fire TV icon is drawn from no capture.
private struct IconFrames: FrameTheme {
    func sources(for frame: FrameSubject) -> [FrameSource] {
        frame.platform == .fireTVIcon ? [] : GraphicFrames().sources(for: frame)
    }

    func render(_ shot: FramedShot, on canvas: Canvas) throws {}
}

/// Android TV's captures framed again as Fire TV's.
private func amazonProject(locales: [StoreLocale] = [en, da, de]) -> Project {
    var example = playProject(locales: locales)
    example.platforms += [.androidTV(.emulator("tv"), shots: ["home", "guide", "player"]),
                          .fireTV(like: .androidTV, shots: ["guide", "home", "player"]), .fireTVIcon(), .amazonPromo(like: .featureGraphic, "featureGraphic")]
    example.frames = IconFrames()
    example.amazon = AmazonAppstore(appID: "com.example.app")
    return example
}

@Suite struct AmazonLanguageTests {
    @Test func appStoreLocalesMapToAmazonsLanguages() {
        let expected = ["en-US": "en-US", "en-GB": "en-GB", "en-AU": "en-AU", "de-DE": "de-DE", "es-ES": "es-ES", "fr-FR": "fr-FR",
                        "it": "it-IT", "ja": "ja-JP", "pt-BR": "pt-BR", "zh-Hans": "zh-CN"]
        for (store, amazon) in expected { #expect(StoreLocale("x", store: store).amazonLanguage == amazon, "\(store)") }
        #expect(StoreLocale.amazonLanguages.count == expected.count)
        #expect(da.amazonLanguage == nil)
        #expect(StoreLocale("fr-CA", store: "fr-CA").amazonLanguage == nil)
    }

    /// A locale Amazon does not list is left out; the primary one is the
    /// listing's default language, so it has to have one.
    @Test func onlyThePrimaryLocaleNeedsAnAmazonLanguage() {
        #expect(amazonProject().problems().isEmpty)
        #expect(amazonProject().locales(in: .amazonAppstore) == [en, de])
        #expect(amazonProject(locales: [da, en]).problems() == ["locale da is App Store Connect's da, which has no Amazon Appstore language"])
    }
}

@Suite struct AmazonProjectTests {
    @Test func anAmazonPlatformNeedsAnAmazonListing() {
        var example = amazonProject()
        example.amazon = nil
        #expect(example.problems() == ["the Fire TV, Fire TV icon, Amazon promotional image go to Amazon Appstore, and Project.amazon is not set"])
        example.amazon = AmazonAppstore(appID: "")
        #expect(example.problems() == ["Project.amazon names no app"])
    }

    @Test func aScreenshotSetHasThreeToTenShots() {
        var example = amazonProject()
        example.platforms = example.platforms.filter { $0.kind != .fireTV } + [.fireTV(like: .androidTV, shots: ["home", "guide"])]
        #expect(example.problems() == ["Fire TV lists 2 shots, and Amazon Appstore takes no fewer than 3"])
    }

    /// The theme and the captures are the other platform's, the size its own.
    @Test func aPlatformLikeAnotherIsFramedFromItsCaptures() {
        let example = amazonProject()
        let guide = FrameSubject("guide", on: .fireTV, list: .store)
        #expect(example.themed(guide) == FrameSubject("guide", on: .androidTV, list: .store))
        #expect(example.sources(for: guide) == [.capture("guide", on: .androidTV)])
        #expect(example.captures(on: .fireTV).isEmpty)
        #expect(example.captures(on: .androidTV).count == 3)

        var missing = example
        missing.platforms.removeAll { $0.kind == .androidTV }
        #expect(missing.problems().contains { $0.contains("Android TV") })
    }

    @Test func aPlatformCannotBeLikeOneThatIsLikeAnother() {
        var example = amazonProject()
        example.platforms.append(.fireTablet(like: .fireTV, shots: ["home", "guide", "player"]))
        #expect(example.problems().contains { $0.hasSuffix("and the Fire TV is drawn, not captured") })
    }

    /// An icon has no words, unless it is framed like a graphic that has.
    @Test func onlyAFrameWithWordsHasACaption() {
        let example = amazonProject()
        #expect(example.captionSubject(FrameSubject("fireTVIcon", on: .fireTVIcon, list: .store)) == nil)
        #expect(example.captionSubject(FrameSubject("featureGraphic", on: .amazonPromo, list: .store)) == .screenshot("featureGraphic"))
        #expect(!example.captionSubjects.contains(.screenshot("fireTVIcon")))
        var like = example
        like.platforms = like.platforms.filter { $0.kind != .fireTVIcon } + [.fireTVIcon(like: .featureGraphic, "featureGraphic")]
        #expect(like.captionSubject(FrameSubject("featureGraphic", on: .fireTVIcon, list: .store)) == .screenshot("featureGraphic"))
    }

    @Test func aSlotThatTakesPNGAloneIsPNG() {
        var example = amazonProject()
        example.output = .jpeg(quality: 0.9)
        #expect(example.output(for: .fireTVIcon) == .png)
        #expect(example.output(for: .amazonLargeIcon) == .png)
        #expect(example.output(for: .fireTV) == example.output)
    }
}

@Suite struct AmazonFieldTests {
    @Test func capsAreAmazons() {
        #expect(Field.amazonListing.allSatisfy { $0.store == .amazonAppstore && $0.isTranslatable })
        #expect(Field.amazonTitle.maxLength == 200)
        #expect(Field.amazonShortDescription.excesses(of: String(repeating: "x", count: 1200)).isEmpty)
        #expect(Field.amazonShortDescription.excesses(of: String(repeating: "あ", count: 400)).isEmpty)
        #expect(Field.amazonShortDescription.excesses(of: String(repeating: "あ", count: 401))
            == ["1203 bytes, Amazon Appstore caps Amazon short description at 1200"])
        #expect(Field.amazonLongDescription.maxLength == 4000)
        #expect(Field.amazonFeatureBullets.excesses(of: String(repeating: "a\n\n", count: 10)).isEmpty)
        #expect(Field.amazonFeatureBullets.excesses(of: String(repeating: "a\n", count: 11)).count == 1)
    }

    @Test func aCommentSaysTheLimitsAndWhatStandsIn() {
        #expect(Field.amazonTitle.comment == "Amazon display title, up to 200 characters. Without a source value, play.title or name is sent.")
        #expect(Field.amazonFeatureBullets.comment == "Amazon product feature bullets, one per line, up to 10.")
        #expect(Field.playTitle.comment == "Google Play title, up to 30 characters.")
    }

    /// Text that fits the store it is written for fits Amazon, so a
    /// fallback cannot be refused.
    @Test func aFallbackFits() {
        for field in Field.amazonListing {
            guard let cap = field.maxLength else { continue }
            for fallback in field.fallbacks {
                let bytes = field.unit == .bytes ? 4 : 1
                #expect(fallback.maxLength! * bytes <= cap, "\(fallback.key) for \(field.key)")
            }
        }
    }

    @Test func aFieldWithoutCopyFallsBackInEveryLanguage() {
        var copy = StoreCopy(project: amazonProject(), catalog: StringCatalog(sourceLanguage: "en"))
        copy.set("Play", field: .playTitle, locale: en)
        copy.set("Spiel", field: .playTitle, locale: de)
        #expect(copy.listingValue(.amazonTitle, locale: de) == "Spiel")
        copy.set("Amazon", field: .amazonTitle, locale: en)
        #expect(copy.listingValue(.amazonTitle, locale: en) == "Amazon")
        // Not another field's text in one language alone.
        #expect(copy.listingValue(.amazonTitle, locale: de) == copy.value(.amazonTitle, locale: de))
    }

    /// Google Play's fields stand in only for a project that has them.
    @Test func aProjectWithoutGooglePlayFallsBackToTheAppStore() {
        var project = amazonProject()
        project.play = nil
        var copy = StoreCopy(project: project, catalog: StringCatalog(sourceLanguage: "en"))
        copy.set("Play", field: .playTitle, locale: en)
        copy.set("Name", field: .name, locale: en)
        #expect(copy.listingValue(.amazonTitle, locale: en) == "Name")
        #expect(copy.problems().contains(.error("amazon.shortDescription is missing")))
    }

    @Test func aRequiredFieldIsMissingOnlyWithoutAFallback() {
        var copy = StoreCopy(project: amazonProject(), catalog: StringCatalog(sourceLanguage: "en"))
        #expect(copy.problems().contains(.error("amazon.title is missing")))
        copy.set("Example", field: .playTitle, locale: en)
        #expect(!copy.problems().contains(.error("amazon.title is missing")))
        #expect(copy.problems().contains(.error("amazon.featureBullets is missing")))
        #expect(!copy.problems().contains(.error("amazon.releaseNotes is missing")))
        copy.set(String(repeating: "x", count: 1201), field: .amazonShortDescription, locale: de)
        #expect(copy.problems().contains(.error("amazon.shortDescription · de: 1201 bytes, Amazon Appstore caps Amazon short description at 1200")))
    }
}

@Suite struct AmazonTranslationTests {
    /// Danish is the App Store's and Google Play's, and not Amazon's.
    @Test func onlyAmazonsLanguagesWaitForATranslation() {
        var copy = StoreCopy(project: amazonProject(), catalog: StringCatalog(sourceLanguage: "en"))
        for field in [Field.playTitle, .amazonTitle] { copy.set("Example", field: field, locale: en) }
        #expect(copy.problems().contains(.warning("play.title: not translated in da, de")))
        #expect(copy.problems().contains(.warning("amazon.title: not translated in de")))
        copy.set("Eksempel", field: .amazonTitle, locale: da)
        #expect(copy.problems().contains(.warning("amazon.title has da, which Amazon Appstore has no listing in")))
    }
}

@Suite struct AmazonImageTests {
    func facts(_ width: Int, _ height: Int, alpha: Bool = false, format: ImageFacts.Format = .png) -> ImageFacts {
        ImageFacts(size: CGSize(width: width, height: height), hasAlpha: alpha, format: format, bytes: 1000)
    }

    @Test func everySlotTakesTheCanvasItIsDrawnOn() {
        for type in AmazonImageType.allCases { #expect(type.accepts(type.canvas), "\(type)") }
        #expect(Set(Platform.Kind.allCases.compactMap(\.amazonImageType)) == Set(AmazonImageType.allCases))
    }

    @Test func aTabletScreenshotIsEitherWayUpAndATVsIsNot() {
        #expect(AmazonImageType.tabletScreenshots.accepts(CGSize(width: 1080, height: 1920)))
        #expect(AmazonImageType.tabletScreenshots.accepts(CGSize(width: 1024, height: 600)))
        #expect(!AmazonImageType.tabletScreenshots.accepts(CGSize(width: 2560, height: 1440)))
        #expect(!AmazonImageType.fireTVScreenshots.accepts(CGSize(width: 1080, height: 1920)))
    }

    @Test func theIconsAreTransparentPNGAndTheFireTVIconOpaquePNG() {
        #expect(AmazonImageType.largeIcon.problems(facts(512, 512, alpha: true)).isEmpty)
        #expect(AmazonImageType.largeIcon.problems(facts(512, 512)) == ["is a PNG without an alpha channel, and Amazon Appstore takes a transparent PNG"])
        #expect(AmazonImageType.fireTVIcon.problems(facts(1280, 720)).isEmpty)
        #expect(AmazonImageType.fireTVIcon.problems(facts(1280, 720, alpha: true)).count == 1)
        #expect(AmazonImageType.fireTVIcon.problems(facts(1280, 720, format: .jpeg)) == ["is a JPEG, and Amazon Appstore takes PNG alone"])
        #expect(AmazonImageType.fireTVBackground.problems(facts(1920, 1080, format: .jpeg)).isEmpty)
        #expect(AmazonImageType.fireTVBackground.problems(facts(1280, 720)) == ["is 1280 × 720, and Amazon Appstore takes 1920 × 1080"])
    }
}
