import XCTest
@testable import KleanCore

final class LabelMapTests: XCTestCase {
    func testCommonLabels() {
        XCTAssertEqual(LabelMap.category(for: "dog"), .pets)
        XCTAssertEqual(LabelMap.category(for: "retriever"), .pets)
        XCTAssertEqual(LabelMap.category(for: "sushi"), .food)
        XCTAssertEqual(LabelMap.category(for: "sunset_sunrise"), .nature)
        XCTAssertEqual(LabelMap.category(for: "skyscraper"), .city)
        XCTAssertEqual(LabelMap.category(for: "sportscar"), .vehicles)
        XCTAssertEqual(LabelMap.category(for: "receipt"), .documents)
        XCTAssertEqual(LabelMap.category(for: "fireworks"), .events)
        XCTAssertEqual(LabelMap.category(for: "people"), .people)
        XCTAssertEqual(LabelMap.category(for: "yoga"), .sports)
    }

    func testLabelsAreCaseInsensitive() {
        XCTAssertEqual(LabelMap.category(for: "Dog"), .pets)
    }

    func testCompoundLabelsGoByTheirMeaningNotTheirWords() {
        XCTAssertEqual(LabelMap.category(for: "hotdog"), .food)
        XCTAssertEqual(LabelMap.category(for: "fried_chicken"), .food)
        XCTAssertEqual(LabelMap.category(for: "adult_cat"), .pets)
        XCTAssertEqual(LabelMap.category(for: "bernese_mountain"), .pets)
        XCTAssertEqual(LabelMap.category(for: "christmas_tree"), .events)
        XCTAssertEqual(LabelMap.category(for: "birthday_cake"), .events)
        XCTAssertEqual(LabelMap.category(for: "rice_field"), .nature)
        XCTAssertEqual(LabelMap.category(for: "sunflower_seeds"), .food)
        XCTAssertNil(LabelMap.category(for: "computer_mouse"))
        XCTAssertNil(LabelMap.category(for: "car_seat"))
        XCTAssertNil(LabelMap.category(for: "train_toy"))
    }

    func testIncidentalObjectsAreIgnored() {
        for label in ["outdoor", "interior_room", "furniture", "chair", "clothing", "tool", "structure", "something_unheard_of"] {
            XCTAssertNil(LabelMap.category(for: label), label)
        }
    }

    func testEveryListedLabelIsARealClassifierLabel() {
        // Guards against typos: a misspelt label would silently never match.
        let real = Set(VisionTaxonomy.identifiers)
        XCTAssertEqual(real.count, 1303)
        let unknown = LabelMap.allMappings.keys.filter { !real.contains($0) }.sorted()
        XCTAssertEqual(unknown, [])
        XCTAssertTrue(LabelMap.graphicLabels.isSubset(of: real))
        XCTAssertTrue(real.contains(LabelMap.screenshotLabel))
    }

    func testLabelsNeverMapToAlbumsDecidedByMetadata() {
        // Screenshots, screen recordings, selfies and memes are decided from
        // library flags and the meme score, never from this table.
        let reserved: Set<AlbumCategory> = [.screenshots, .screenRecordings, .selfies, .memes]
        let offenders = LabelMap.allMappings.filter { reserved.contains($0.value) }.keys.sorted()
        XCTAssertEqual(offenders, [])
    }

    func testEveryLabelDrivenAlbumHasLabels() {
        let used = Set(LabelMap.allMappings.values)
        for category in [AlbumCategory.people, .pets, .food, .nature, .city, .vehicles, .sports, .events, .documents] {
            XCTAssertTrue(used.contains(category), "\(category) has no labels")
        }
    }

    func testAboutHalfOfAllLabelsAreUsed() {
        // A sanity check on coverage: far fewer would mean most photos never
        // get an album; far more would mean incidental objects are deciding.
        let share = Double(LabelMap.allMappings.count) / Double(VisionTaxonomy.identifiers.count)
        XCTAssertGreaterThan(share, 0.5)
        XCTAssertLessThan(share, 0.75)
    }

    func testGraphicLabels() {
        XCTAssertTrue(LabelMap.isGraphic("illustrations"))
        XCTAssertTrue(LabelMap.isGraphic("screenshot"))
        XCTAssertFalse(LabelMap.isGraphic("dog"))
    }
}
