import XCTest
@testable import KleanCore

final class IntelligencePolicyTests: XCTestCase {
    private let clearDog = Sample.record(Sample.cameraPhoto(), Sample.signals(labels: [("dog", 0.9)]))
    private let unclear = Sample.record(Sample.cameraPhoto(), Sample.signals(labels: [("chair", 0.9)]))
    private let maybeMeme = Sample.record(Sample.savedMeme(), Sample.signals(captionLines: 2, textCoverage: 0.08))

    func testOffNeverAsks() {
        for record in [clearDog, unclear, maybeMeme] {
            XCTAssertFalse(IntelligencePolicy.needsVerdict(record, mode: .off))
        }
    }

    func testSmartAsksOnlyAboutUnsettledItems() {
        XCTAssertFalse(IntelligencePolicy.needsVerdict(clearDog, mode: .smart))
        XCTAssertTrue(IntelligencePolicy.needsVerdict(unclear, mode: .smart))
        XCTAssertTrue(IntelligencePolicy.needsVerdict(maybeMeme, mode: .smart))
    }

    func testThoroughAsksAboutEverythingExceptWhatIOSAlreadyLabelled() {
        XCTAssertTrue(IntelligencePolicy.needsVerdict(clearDog, mode: .thorough))
        XCTAssertFalse(IntelligencePolicy.needsVerdict(Sample.record(Sample.screenshot()), mode: .thorough))
        XCTAssertFalse(IntelligencePolicy.needsVerdict(Sample.record(Sample.screenRecording()), mode: .thorough))
    }

    func testNeverAsksTwice() {
        var answered = unclear
        answered.verdict = IntelligenceVerdict(subject: "a chair", kind: .photo, album: nil)
        XCTAssertFalse(IntelligencePolicy.needsVerdict(answered, mode: .thorough))

        var declined = unclear
        declined.verdictDeclined = true
        XCTAssertFalse(IntelligencePolicy.needsVerdict(declined, mode: .thorough))
    }

    func testConfidentMemeNeedsNoSecondOpinionInSmartMode() {
        let meme = Sample.record(Sample.savedPost(), Sample.signals(captionLines: 2, textCoverage: 0.08))
        XCTAssertFalse(IntelligencePolicy.isUncertainMeme(meme))
        XCTAssertTrue(IntelligencePolicy.isUncertainMeme(maybeMeme))
    }

    func testAlbumChoicesOfferBuiltInsThenThePersonsAlbums() {
        let choices = IntelligencePolicy.albumChoices(
            enabledCategories: Set(AlbumCategory.allCases),
            existingAlbums: [
                ExistingAlbum(id: "1", title: "Gym", itemCount: 30),
                ExistingAlbum(id: "2", title: "Essen", itemCount: 12),
                ExistingAlbum(id: "3", title: "Vienna 2024", itemCount: 200),
                ExistingAlbum(id: "4", title: "Screenshots", itemCount: 900),
                ExistingAlbum(id: "5", title: "none", itemCount: 1),
            ],
            includeExistingAlbums: true
        )

        // The person's own name for the food album replaces the built-in one.
        XCTAssertTrue(choices.contains("Essen"))
        XCTAssertFalse(choices.contains("Food & Drink"))
        // Their other albums follow, most used first.
        XCTAssertEqual(Array(choices.suffix(2)), ["Vienna 2024", "Gym"])
        // Albums decided without looking at the picture are never offered,
        // nor is one whose title would be mistaken for "no album".
        for title in ["Screenshots", "Screen Recordings", "Memes", "Selfies", "none"] {
            XCTAssertFalse(choices.contains(title), title)
        }
        XCTAssertEqual(Set(choices.map(AlbumTitle.normalize)).count, choices.count, "no album offered twice")
    }

    func testAlbumChoicesRespectSettings() {
        let albums = [ExistingAlbum(id: "1", title: "Gym", itemCount: 30)]
        let withoutExisting = IntelligencePolicy.albumChoices(
            enabledCategories: [.food, .pets], existingAlbums: albums, includeExistingAlbums: false
        )
        XCTAssertEqual(withoutExisting, ["Pets & Animals", "Food & Drink"])

        let many = (0..<100).map { ExistingAlbum(id: "\($0)", title: "Trip \($0)", itemCount: $0) }
        let capped = IntelligencePolicy.albumChoices(
            enabledCategories: Set(AlbumCategory.allCases), existingAlbums: many, includeExistingAlbums: true, limit: 20
        )
        XCTAssertEqual(capped.count, 20)
    }
}
