import XCTest
@testable import KleanCore

final class DuplicateFinderTests: XCTestCase {
    private func candidate(_ facts: AssetFacts, seed: UInt64, noise: Int = 0, noiseSeed: UInt64 = 1) -> DuplicateFinder.Candidate {
        DuplicateFinder.Candidate(facts: facts, hash: Fixture.hash(seed: seed, noise: noise, noiseSeed: noiseSeed))
    }

    func testFindsCopySavedAtLowerResolution() {
        var original = Sample.cameraPhoto("original")
        original.creationDate = Date(timeIntervalSince1970: 1_000)
        var copy = Sample.forwardedPhoto("copy")
        copy.creationDate = Date(timeIntervalSince1970: 2_000)
        let unrelated = Sample.cameraPhoto("unrelated")

        let groups = DuplicateFinder.groups(in: [
            candidate(copy, seed: 5, noise: 4, noiseSeed: 42),
            candidate(unrelated, seed: 900),
            candidate(original, seed: 5),
        ])

        XCTAssertEqual(groups, [DuplicateGroup(keep: "original", extras: ["copy"])])
    }

    func testKeepsTheFavouriteEvenWhenItIsSmaller() {
        let large = Sample.cameraPhoto("large")
        var small = Sample.forwardedPhoto("small")
        small.isFavorite = true

        let groups = DuplicateFinder.groups(in: [candidate(large, seed: 8), candidate(small, seed: 8)])

        XCTAssertEqual(groups.first?.keep, "small")
        XCTAssertEqual(groups.first?.extras, ["large"])
    }

    func testThreeCopiesFormOneGroup() {
        let groups = DuplicateFinder.groups(in: [
            candidate(Sample.forwardedPhoto("a"), seed: 21),
            candidate(Sample.forwardedPhoto("b"), seed: 21),
            candidate(Sample.forwardedPhoto("c"), seed: 21),
        ])
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(Set(groups[0].all), ["a", "b", "c"])
    }

    func testDifferentPicturesAreNotGrouped() {
        let candidates = (UInt64(0)..<200).map { candidate(Sample.cameraPhoto("p\($0)"), seed: $0 + 1) }
        XCTAssertEqual(DuplicateFinder.groups(in: candidates), [])
    }

    func testCropIsNotADuplicate() {
        // Same hash, but one is 4:3 and the other is square.
        var square = Sample.forwardedPhoto("square")
        square.pixelWidth = 1200
        let groups = DuplicateFinder.groups(in: [
            candidate(Sample.forwardedPhoto("full"), seed: 30),
            candidate(square, seed: 30),
        ])
        XCTAssertEqual(groups, [])
    }

    func testPhotoAndVideoWithSameFrameAreNotGrouped() {
        var still = Sample.cameraPhoto("still")
        still.pixelWidth = 3840
        still.pixelHeight = 2160
        let groups = DuplicateFinder.groups(in: [
            candidate(still, seed: 31),
            candidate(Sample.video("clip"), seed: 31),
        ])
        XCTAssertEqual(groups, [])
    }

    func testVideosNeedMatchingLength() {
        let same = DuplicateFinder.groups(in: [
            candidate(Sample.video("a", duration: 12), seed: 40),
            candidate(Sample.video("b", duration: 12.2), seed: 40),
        ])
        XCTAssertEqual(same.count, 1)

        let different = DuplicateFinder.groups(in: [
            candidate(Sample.video("a", duration: 12), seed: 40),
            candidate(Sample.video("b", duration: 45), seed: 40),
        ])
        XCTAssertEqual(different, [])
    }

    func testBlankImagesAreNeverGrouped() {
        let blank = ImageHash(horizontal: 0, vertical: 0)
        let groups = DuplicateFinder.groups(in: [
            DuplicateFinder.Candidate(facts: Sample.forwardedPhoto("a"), hash: blank),
            DuplicateFinder.Candidate(facts: Sample.forwardedPhoto("b"), hash: blank),
        ])
        XCTAssertEqual(groups, [])
    }

    func testKeepingTheBestCopyStillSuggestsTheExtras() {
        // What the simulator check caught: keeping the original from the
        // Unsorted list made its extra copy vanish from Duplicates.
        let records = [
            "original": Sample.record(Sample.cameraPhoto("original")),
            "copy": Sample.record(Sample.forwardedPhoto("copy")),
        ]
        let groups = [DuplicateGroup(keep: "original", extras: ["copy"])]
        let suggested = DuplicateFinder.extrasToSuggest(in: groups, kept: ["original"], records: records)
        XCTAssertEqual(suggested.map(\.id), ["copy"])
    }

    func testKeptAndFavouriteExtrasAreNotSuggested() {
        var favourite = Sample.forwardedPhoto("favourite")
        favourite.isFavorite = true
        let records = [
            "original": Sample.record(Sample.cameraPhoto("original")),
            "kept": Sample.record(Sample.forwardedPhoto("kept")),
            "favourite": Sample.record(favourite),
            "plain": Sample.record(Sample.forwardedPhoto("plain")),
        ]
        let groups = [DuplicateGroup(keep: "original", extras: ["kept", "favourite", "plain"])]
        let suggested = DuplicateFinder.extrasToSuggest(in: groups, kept: ["kept"], records: records)
        XCTAssertEqual(suggested.map(\.id), ["plain"])
    }

    func testHandlesALargeLibraryQuickly() {
        // 20,000 distinct pictures plus 50 planted duplicate pairs.
        var candidates = (UInt64(0)..<20_000).map { candidate(Sample.cameraPhoto("p\($0)"), seed: $0 + 1) }
        for index in UInt64(0)..<50 {
            candidates.append(candidate(Sample.forwardedPhoto("dup\(index)"), seed: index * 37 + 1, noise: 3, noiseSeed: index))
        }
        let start = Date()
        let groups = DuplicateFinder.groups(in: candidates)
        let elapsed = Date().timeIntervalSince(start)

        // Camera photos and forwarded copies are both 4:3 landscape, so every
        // planted pair should be found.
        XCTAssertEqual(groups.count, 50)
        XCTAssertTrue(groups.allSatisfy { $0.extras.count == 1 && $0.extras[0].hasPrefix("dup") })
        XCTAssertLessThan(elapsed, 20, "grouping took \(elapsed) s")
    }
}
