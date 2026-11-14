import XCTest
@testable import KleanCore

final class UnsortedItemsTests: XCTestCase {
    private func dated(_ facts: AssetFacts, _ seconds: TimeInterval) -> AssetFacts {
        var facts = facts
        facts.creationDate = Date(timeIntervalSince1970: seconds)
        return facts
    }

    /// A small library: one photo of each kind the rules treat differently.
    private var library: [String: AnalysisRecord] {
        let records = [
            // Klean finds no album for these two.
            Sample.record(dated(Sample.cameraPhoto("chair"), 300), Sample.signals(labels: [("chair", 0.9)])),
            Sample.record(dated(Sample.cameraPhoto("blurry"), 100), Sample.signals()),
            // These have an album.
            Sample.record(dated(Sample.cameraPhoto("dog"), 200), Sample.signals(labels: [("dog", 0.9)])),
            Sample.record(dated(Sample.cameraPhoto("pizza"), 250), Sample.signals(labels: [("pizza", 0.9)])),
            // These are suggested for deletion, so they are listed there.
            Sample.record(dated(Sample.screenshot("shot"), 400)),
            Sample.record(dated(Sample.savedPost("meme"), 500), Sample.signals(captionLines: 2, textCoverage: 0.08)),
        ]
        return Dictionary(uniqueKeysWithValues: records.map { ($0.facts.id, $0) })
    }

    func testListsOnlyItemsWithNoAlbumAndNoSuggestion() {
        let ids = UnsortedItems.ids(records: library, kept: [], excluded: [], options: Classifier.Options())
        XCTAssertEqual(ids, ["chair", "blurry"])
    }

    func testNewestFirst() {
        let ids = UnsortedItems.ids(records: library, kept: [], excluded: [], options: Classifier.Options())
        XCTAssertEqual(ids.first, "chair", "taken at 300, after blurry at 100")
    }

    func testKeptItemsAreNotListedAgain() {
        let ids = UnsortedItems.ids(records: library, kept: ["chair"], excluded: [], options: Classifier.Options())
        XCTAssertEqual(ids, ["blurry"])
    }

    func testItemsAccountedForElsewhereAreLeftOut() {
        // "blurry" is already in one of the person's albums, or is an extra
        // copy listed under Duplicates.
        let ids = UnsortedItems.ids(records: library, kept: [], excluded: ["blurry"], options: Classifier.Options())
        XCTAssertEqual(ids, ["chair"])
    }

    func testSwitchingAnAlbumOffMakesItsItemsUnsorted() {
        let options = Classifier.Options(enabledCategories: Set(AlbumCategory.allCases).subtracting([.food]))
        let ids = UnsortedItems.ids(records: library, kept: [], excluded: [], options: options)
        XCTAssertEqual(ids, ["chair", "pizza", "blurry"])
    }

    func testScreenshotWithItsAlbumOffStaysASuggestionNotUnsorted() {
        // With the Screenshots album off a screenshot has no album, but it is
        // still listed under Screenshots for deletion, so not here.
        let options = Classifier.Options(enabledCategories: Set(AlbumCategory.allCases).subtracting([.screenshots]))
        let ids = UnsortedItems.ids(records: library, kept: [], excluded: [], options: options)
        XCTAssertFalse(ids.contains("shot"))
    }

    func testFavouritesAreListedSinceNothingIsTickedInAdvance() {
        var records = library
        records["chair"]?.facts.isFavorite = true
        let ids = UnsortedItems.ids(records: records, kept: [], excluded: [], options: Classifier.Options())
        XCTAssertTrue(ids.contains("chair"))
    }

    func testEmptyLibrary() {
        XCTAssertEqual(UnsortedItems.ids(records: [:], kept: [], excluded: [], options: Classifier.Options()), [])
    }
}
