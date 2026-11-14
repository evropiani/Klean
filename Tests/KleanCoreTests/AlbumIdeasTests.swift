import XCTest
@testable import KleanCore

final class AlbumIdeasTests: XCTestCase {
    /// A camera photo showing the given labels, taken at `time`.
    private func photo(_ id: String, _ labels: [String], at time: TimeInterval = 0, confidence: Double = 0.8) -> AnalysisRecord {
        var facts = Sample.cameraPhoto(id)
        facts.creationDate = Date(timeIntervalSince1970: time)
        return Sample.record(facts, Sample.signals(labels: labels.map { ($0, confidence) }))
    }

    private var library: [AnalysisRecord] {
        [
            photo("g1", ["guitar", "outdoor"], at: 1),
            photo("g2", ["guitar"], at: 2),
            photo("g3", ["piano"], at: 3),
            photo("g4", ["drum"], at: 4),
            photo("c1", ["chess"], at: 5),
            photo("c2", ["chess", "board_game"], at: 6),
            photo("c3", ["board_game"], at: 7),
            photo("l1", ["laptop"], at: 8),
            photo("o1", ["outdoor"], at: 9),
            photo("o2", ["outdoor"], at: 10),
            photo("o3", ["outdoor"], at: 11),
        ]
    }

    // MARK: Label counts

    func testCountsLabelsMostCommonFirstAndDropsGenericAndRareOnes() {
        let counts = AlbumIdeas.labelCounts(library + [photo("g5", ["guitar"]), photo("c4", ["chess"]), photo("c5", ["chess"])])
        // "outdoor" is generic; laptop, piano and drum appear fewer than three times.
        XCTAssertEqual(counts, [
            AlbumIdeas.LabelCount(label: "chess", count: 4),
            AlbumIdeas.LabelCount(label: "guitar", count: 3),
        ])
    }

    func testWeakLabelsAreNotCounted() {
        let weak = (0..<5).map { photo("w\($0)", ["guitar"], confidence: 0.3) }
        XCTAssertEqual(AlbumIdeas.labelCounts(weak), [])
    }

    func testCandidatesLeaveOutJunkAndExcludedItems() {
        let meme = Sample.record(Sample.savedPost("meme"), Sample.signals(labels: [("guitar", 0.9)], captionLines: 2, textCoverage: 0.08))
        let shot = Sample.record(Sample.screenshot("shot"))
        let records = [photo("keep", ["guitar"]), photo("extra", ["guitar"]), meme, shot]
        let ids = AlbumIdeas.candidates(records, excluded: ["extra"], options: Classifier.Options()).map(\.facts.id)
        XCTAssertEqual(ids, ["keep"])
    }

    // MARK: Checking proposals

    func testGroupsPicturesByTheProposedLabels() {
        let ideas = AlbumIdeas.ideas(
            from: [
                AlbumProposal(title: "Music", labels: ["guitar", "piano", "drum"]),
                AlbumProposal(title: "Game Night", labels: ["chess", "board_game"]),
            ],
            candidates: library,
            existingAlbums: []
        )
        XCTAssertEqual(ideas.map(\.title), ["Music", "Game Night"])
        XCTAssertEqual(ideas[0].assetIDs, ["g4", "g3", "g2", "g1"], "newest first")
        XCTAssertEqual(ideas[1].assetIDs, ["c3", "c2", "c1"], "c2 has both labels but is listed once")
    }

    func testRejectsNamesThatAlreadyExist() {
        let proposals = [
            AlbumProposal(title: "Food & Drink", labels: ["guitar"]),   // built-in
            AlbumProposal(title: "animals", labels: ["guitar"]),        // another name for a built-in
            AlbumProposal(title: "Konzerte", labels: ["guitar"]),       // the person's own album
            AlbumProposal(title: "Favorites", labels: ["guitar"]),      // used by the Photos app
            AlbumProposal(title: "Music", labels: ["guitar", "piano"]),
        ]
        let ideas = AlbumIdeas.ideas(
            from: proposals,
            candidates: library,
            existingAlbums: [ExistingAlbum(id: "a", title: "Konzerte", itemCount: 9)]
        )
        XCTAssertEqual(ideas.map(\.title), ["Music"])
    }

    func testDropsIdeasWithTooFewPictures() {
        let ideas = AlbumIdeas.ideas(from: [AlbumProposal(title: "Work", labels: ["laptop"])], candidates: library, existingAlbums: [])
        XCTAssertEqual(ideas, [])
    }

    func testDropsGenericLabelsSoTheyCannotSweepInEverything() {
        let ideas = AlbumIdeas.ideas(
            from: [AlbumProposal(title: "Outside", labels: ["outdoor"])],
            candidates: library,
            existingAlbums: []
        )
        XCTAssertEqual(ideas, [])
    }

    func testSameNameOrSamePicturesIsSuggestedOnce() {
        let ideas = AlbumIdeas.ideas(
            from: [
                AlbumProposal(title: "Music", labels: ["guitar", "piano", "drum"]),
                AlbumProposal(title: "music", labels: ["chess"]),
                AlbumProposal(title: "Instruments", labels: ["drum", "piano", "guitar"]),
            ],
            candidates: library,
            existingAlbums: []
        )
        XCTAssertEqual(ideas.map(\.title), ["Music"])
    }

    func testAtMostFiveIdeas() {
        let many = (0..<6).flatMap { group in (0..<3).map { photo("p\(group)-\($0)", ["label\(group)"]) } }
        let proposals = (0..<6).map { AlbumProposal(title: "Idea \($0)", labels: ["label\($0)"]) }
        XCTAssertEqual(AlbumIdeas.ideas(from: proposals, candidates: many, existingAlbums: []).count, 5)
    }

    // MARK: Names

    func testTidiesNames() {
        XCTAssertEqual(AlbumIdeas.cleanTitle("  \"game night\".  "), "Game night")
        XCTAssertEqual(AlbumIdeas.cleanTitle("Rock  &  Roll"), "Rock & Roll")
        XCTAssertEqual(AlbumIdeas.cleanTitle("Concerts"), "Concerts")
        XCTAssertNil(AlbumIdeas.cleanTitle(""))
        XCTAssertNil(AlbumIdeas.cleanTitle("   ...  "))
        XCTAssertNil(AlbumIdeas.cleanTitle("Photos of things that I took on holiday last year"))
    }

    func testTakenTitlesListBuiltInsThenTheMostUsedOwnAlbums() {
        let titles = AlbumIdeas.takenTitles(
            existingAlbums: [ExistingAlbum(id: "1", title: "Small", itemCount: 1), ExistingAlbum(id: "2", title: "Big", itemCount: 90)],
            limit: 1
        )
        XCTAssertEqual(Array(titles.prefix(AlbumCategory.allCases.count)), AlbumCategory.allCases.map(\.albumName))
        XCTAssertEqual(titles.last, "Big")
        XCTAssertEqual(titles.count, AlbumCategory.allCases.count + 1)
    }

    func testEveryGenericLabelIsARealClassifierLabel() {
        XCTAssertTrue(AlbumIdeas.genericLabels.isSubset(of: Set(VisionTaxonomy.identifiers)))
    }
}
