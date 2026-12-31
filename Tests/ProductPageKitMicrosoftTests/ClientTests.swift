import Foundation
import ProductPageKitCore
import ProductPageKitHTTP
@testable import ProductPageKitMicrosoft
import ProductPageKitTestSupport
import Testing

private let storeID = FakeMicrosoftStore.storeID

private func api(_ fake: FakeMicrosoftStore) -> MicrosoftStoreAPI {
    MicrosoftStoreAPI(credentials: FakeMicrosoftStore.credentials, transport: fake, pause: { _ in })
}

@Suite struct MicrosoftCredentialsTests {
    @Test func theRegistrationIsReadFromTheEnvironment() throws {
        let values = ["MICROSOFT_TENANT_ID": "tenant", "MICROSOFT_CLIENT_ID": "id", "MICROSOFT_CLIENT_SECRET": "secret"]
        #expect(try MicrosoftCredentials(environment: Environment(values: values)).clientID == "id")
        for variable in values.keys {
            #expect(throws: MissingMicrosoftCredentials.self) { try MicrosoftCredentials(environment: Environment(values: values.filter { $0.key != variable })) }
        }
    }

    @Test func aRefusedRegistrationSaysWhy() async {
        let api = MicrosoftStoreAPI(credentials: MicrosoftCredentials(tenantID: "tenant", clientID: "other", clientSecret: "x"), transport: FakeMicrosoftStore())
        await #expect { try await api.submissions(storeID: storeID) } throws: { "\($0)".hasSuffix("401: Invalid client secret") }
    }
}

@Suite struct MicrosoftSubmissionTests {
    @Test func aSubmissionIsSentBackWithEverythingItCameWith() async throws {
        let fake = FakeMicrosoftStore(["en-us": FakeMicrosoftStore.listing(["title": .string("Old"), "copyrightAndTrademarkInfo": .string("©")])])
        #expect(try await api(fake).submissions(storeID: storeID).pending == nil)
        var submission = try await api(fake).createSubmission(storeID: storeID)
        let before = submission.document
        try await api(fake).update(submission)
        #expect(fake.submission?.document == before)

        submission.write([.microsoftTitle: "New", .microsoftFeatures: "One\n\n Two "], language: "en-us")
        try await api(fake).update(submission)
        let listing = fake.submission?.document["listings"]?["en-us"]?["baseListing"]
        #expect(listing?["title"] == .string("New"))
        #expect(listing?["features"] == .array([.string("One"), .string("Two")]))
        #expect(listing?["copyrightAndTrademarkInfo"] == .string("©"))
        #expect(fake.submission?.document["pricing"] == before["pricing"])
        #expect(fake.submission?.text("en-us") == [.microsoftTitle: "New", .microsoftFeatures: "One\nTwo"])
    }

    @Test func aListingIsFoundWhateverItsCase() throws {
        var submission = try MicrosoftSubmission(.object(["id": .string("1"), "listings": .object(["en-US": FakeMicrosoftStore.listing(["title": .string("A")])])]),
                                                 storeID: storeID)
        submission.write([.microsoftTitle: "B"], language: "en-us")
        #expect(submission.languages == ["en-us"])
        #expect(submission.text("en-us") == [.microsoftTitle: "B"])
    }

    @Test func replacedImagesAreMarkedAndOnesThatWaitedAreDropped() throws {
        var submission = try MicrosoftSubmission(.object(["id": .string("1"), "listings": .object(["en-us": FakeMicrosoftStore.listing([:], images: [
            ("old.png", "Screenshot", "Uploaded"), ("waiting.png", "Screenshot", "PendingUpload"), ("tile.png", "Icon", "Uploaded"),
        ])])]), storeID: storeID)
        submission.replaceImages(["en-us/a.png", "en-us/b.png"], language: "en-us", type: .screenshots)
        #expect(submission.images("en-us", .screenshots) == ["en-us/a.png", "en-us/b.png"])
        #expect(submission.images("en-us", .icon) == ["tile.png"])
        #expect(submission.pendingImages == ["en-us/a.png", "en-us/b.png"])
        let statuses = submission.document["listings"]?["en-us"]?["baseListing"]?["images"]?.array?.map { $0["fileStatus"]?.string }
        #expect(statuses == ["PendingDelete", "Uploaded", "PendingUpload", "PendingUpload"])
    }

    @Test func anUnknownAppAndASubmissionMadeInPartnerCenterSayWhatToDo() async throws {
        let fake = FakeMicrosoftStore()
        await #expect(throws: MicrosoftAppUnavailable.self) { try await api(fake).submissions(storeID: "other") }
        let submission = try await api(fake).createSubmission(storeID: storeID)
        fake.fail("PUT", "/submissions/2", status: 409)
        await #expect { try await api(fake).update(submission) } throws: { "\($0)".contains("can only be finished there") }
    }

    @Test func handingInWaitsForMicrosoftToTakeIt() async throws {
        let fake = FakeMicrosoftStore()
        let submission = try await api(fake).createSubmission(storeID: storeID)
        #expect(try await api(fake).commit(submission) == "PreProcessing")
        #expect(fake.submission?.isWithMicrosoft == true)

        let refused = FakeMicrosoftStore()
        refused.refusal = "a.png is not in the archive"
        let incomplete = try await api(refused).createSubmission(storeID: storeID)
        await #expect { try await api(refused).commit(incomplete) } throws: {
            "\($0)" == "The Microsoft Store did not take the submission:\n  MissingFiles: a.png is not in the archive"
        }
    }
}

@Suite struct BlobUploadTests {
    @Test func anArchiveIsPutInBlocksAndPutTogetherInOrder() async throws {
        let fake = FakeMicrosoftStore()
        let submission = try await api(fake).createSubmission(storeID: storeID)
        let archive = Data((0..<(BlobUpload.blockSize * 2 + 5)).map { UInt8(truncatingIfNeeded: $0 / 1021) })
        try await api(fake).upload(archive, for: submission)
        #expect(fake.archive == archive)
        #expect(fake.requests.filter { $0.contains("comp=block&") }.count == 3)
    }

    @Test func aRefusedUploadDoesNotTellItsPermission() async throws {
        let fake = FakeMicrosoftStore()
        let submission = try await api(fake).createSubmission(storeID: storeID)
        fake.fail("PUT", "comp=block", status: 403)
        await #expect { try await api(fake).upload(Data([1]), for: submission) } throws: {
            "\($0)" == "PUT /ingestion/2 -> 403: scripted failure"
        }
    }
}
