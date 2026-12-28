import Foundation
import ProductPageKitAmazon
import ProductPageKitCore
import ProductPageKitHTTP
import ProductPageKitTestSupport
import Testing

@Suite struct AmazonCredentialsTests {
    @Test func theProfileIsReadFromTheEnvironment() throws {
        let credentials = try AmazonCredentials(environment: Environment(values: ["AMAZON_CLIENT_ID": "id", "AMAZON_CLIENT_SECRET": "secret"]))
        #expect(credentials.clientID == "id")
        #expect { try AmazonCredentials(environment: Environment(values: ["AMAZON_CLIENT_ID": "id"])) } throws: {
            "\($0)".hasPrefix("Missing AMAZON_CLIENT_ID and AMAZON_CLIENT_SECRET")
        }
    }

    @Test func aRefusedProfileSaysWhy() async {
        let api = AmazonAppstoreAPI(credentials: AmazonCredentials(clientID: "other", clientSecret: "x"), transport: FakeAmazonAppstore())
        await #expect { try await api.openEdit(appID: FakeAmazonAppstore.appID) } throws: {
            "\($0)" == "POST https://api.amazon.com/auth/o2/token -> 401: Client authentication failed"
        }
    }
}

@Suite struct AmazonEditTests {
    static let listing = AmazonListing(language: "en-US", title: "Example", shortDescription: "Short.", fullDescription: "Long.",
                                       featureBullets: ["One"], keywords: ["a", "b"])

    static var live: FakeAmazonAppstore.State {
        var state = FakeAmazonAppstore.State()
        state.listings["en-US"] = listing
        return state
    }

    func api(_ fake: FakeAmazonAppstore) -> AmazonAppstoreAPI {
        AmazonAppstoreAPI(credentials: FakeAmazonAppstore.credentials, transport: fake)
    }

    @Test func anAppHasNoEditUntilOneIsCreated() async throws {
        let fake = FakeAmazonAppstore(Self.live)
        #expect(try await api(fake).openEdit(appID: FakeAmazonAppstore.appID) == nil)
        let created = try await api(fake).createEdit(appID: FakeAmazonAppstore.appID)
        #expect(try await api(fake).openEdit(appID: FakeAmazonAppstore.appID)?.id == created.id)
        #expect(try await created.listings() == ["en-US": Self.listing])
        #expect(try await created.defaultLanguage() == "en-US")
        try await created.delete()
        #expect(fake.edit == nil)
    }

    @Test func anUpdateKeepsTheFieldsItLeavesOut() async throws {
        let fake = FakeAmazonAppstore(Self.live, open: Self.live)
        let edit = try #require(try await api(fake).openEdit(appID: FakeAmazonAppstore.appID))
        try await edit.updateListing(language: "en-US", AmazonListing(title: "Changed", recentChanges: "New."))
        var expected = Self.listing
        expected.title = "Changed"
        expected.recentChanges = "New."
        #expect(fake.edit?.state.listings["en-US"] == expected)
    }

    @Test func aLanguageWithoutAListingGetsOne() async throws {
        let fake = FakeAmazonAppstore(Self.live, open: Self.live)
        let edit = try #require(try await api(fake).openEdit(appID: FakeAmazonAppstore.appID))
        try await edit.updateListing(language: "de-DE", AmazonListing(title: "Beispiel"))
        #expect(fake.edit?.state.listings["de-DE"] == AmazonListing(language: "de-DE", title: "Beispiel"))
    }

    @Test func imagesAreReplacedInOrder() async throws {
        var open = Self.live
        open.images["en-US"] = [.fireTVScreenshots: [Data([9])], .fireTVIcon: [Data([9])]]
        let fake = FakeAmazonAppstore(Self.live, open: open)
        let edit = try #require(try await api(fake).openEdit(appID: FakeAmazonAppstore.appID))
        try await edit.replaceImages([Data([1]), Data([2])], language: "en-US", type: .fireTVScreenshots)
        try await edit.replaceImages([Data([3])], language: "en-US", type: .fireTVIcon)
        #expect(fake.edit?.state.images["en-US"] == [.fireTVScreenshots: [Data([1]), Data([2])], .fireTVIcon: [Data([3])]])
        #expect(try await edit.imageCount(language: "en-US", type: .fireTVScreenshots) == 2)
        #expect(try await edit.imageCount(language: "en-US", type: .fireTVIcon) == 1)
        #expect(try await edit.imageCount(language: "en-US", type: .largeIcon) == 0)
    }

    @Test func aSubmittedVersionIsLocked() async throws {
        var open = Self.live
        open.listings["en-US"]?.recentChanges = "New."
        open.images["en-US"] = [.tabletScreenshots: Array(repeating: Data([1]), count: 3), .fireTVScreenshots: Array(repeating: Data([1]), count: 3)]
        let fake = FakeAmazonAppstore(Self.live, open: open)
        let edit = try #require(try await api(fake).openEdit(appID: FakeAmazonAppstore.appID))
        try await edit.validate()
        try await edit.commit()
        #expect(fake.edit?.status == "REVIEW")
        await #expect { try await api(fake).openEdit(appID: FakeAmazonAppstore.appID) } throws: {
            "\($0)".hasPrefix("The app's version in the Developer Console cannot be changed now: REVIEW.")
        }
    }

    @Test func anIncompleteVersionSaysWhatIsMissing() async throws {
        let fake = FakeAmazonAppstore(Self.live, open: Self.live)
        let edit = try #require(try await api(fake).openEdit(appID: FakeAmazonAppstore.appID))
        await #expect { try await edit.validate() } throws: {
            ($0 as? StoreAPIError)?.status == 403 && "\($0)".contains("error_release_notes_incomplete en-US")
        }
    }

    @Test func anAppWithoutALiveVersionPointsToTheExport() async {
        await #expect { try await api(FakeAmazonAppstore(nil)).openEdit(appID: FakeAmazonAppstore.appID) } throws: {
            "\($0)".contains("`amazon export`")
        }
    }
}
