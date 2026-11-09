import XCTest
@testable import KleanCore

final class OrganizePlanTests: XCTestCase {
    func testTitlesCompareLoosely() {
        XCTAssertEqual(AlbumTitle.normalize("Food & Drink"), AlbumTitle.normalize("  food and  drink "))
        XCTAssertEqual(AlbumTitle.normalize("Café"), AlbumTitle.normalize("cafe"))
        XCTAssertEqual(AlbumTitle.normalize("Essen und Trinken"), AlbumTitle.normalize("Essen & Trinken"))
        XCTAssertNotEqual(AlbumTitle.normalize("Food"), AlbumTitle.normalize("Foodies"))
    }

    func testBuiltInTitlesAndAliasesResolveToTheirCategory() {
        for category in AlbumCategory.allCases {
            XCTAssertEqual(AlbumTitle.category(matching: category.albumName), category)
            for alias in category.aliases {
                XCTAssertEqual(AlbumTitle.category(matching: alias), category, "alias \(alias)")
            }
        }
        XCTAssertNil(AlbumTitle.category(matching: "Vienna 2024"))
    }

    func testNoTwoCategoriesShareATitle() {
        var seen: [String: AlbumCategory] = [:]
        for category in AlbumCategory.allCases {
            for title in [category.albumName] + category.aliases {
                let key = AlbumTitle.normalize(title)
                if let other = seen[key], other != category {
                    XCTFail("\"\(title)\" is claimed by both \(other) and \(category)")
                }
                seen[key] = category
            }
        }
    }

    func testCreatesMissingAlbumsAndReusesExistingOnes() {
        let plan = OrganizePlanner.plan(
            items: [
                ("a", .category(.pets)),
                ("b", .category(.pets)),
                ("c", .category(.food)),
                ("d", nil),
                ("e", .category(.screenshots)),
            ],
            existingAlbums: [
                ExistingAlbum(id: "album-food", title: "Food", itemCount: 40),
                ExistingAlbum(id: "album-trip", title: "Vienna 2024", itemCount: 200),
            ]
        )

        XCTAssertEqual(plan.albums.map(\.title), ["Pets & Animals", "Food", "Screenshots"])
        XCTAssertEqual(plan.albums[0].assetIDs, ["a", "b"])
        XCTAssertTrue(plan.albums[0].isNew)
        // "Food" already exists, so no "Food & Drink" album is created.
        XCTAssertEqual(plan.albums[1].existingAlbumID, "album-food")
        XCTAssertEqual(plan.albums[1].category, .food)
        XCTAssertTrue(plan.albums[2].isNew)
        XCTAssertEqual(plan.unsortedIDs, ["d"])
        XCTAssertEqual(plan.sortedItemCount, 4)
        XCTAssertEqual(plan.newAlbumCount, 2)
    }

    func testExactTitleBeatsAnAlias() {
        let plan = OrganizePlanner.plan(
            items: [("a", .category(.pets))],
            existingAlbums: [
                ExistingAlbum(id: "alias", title: "Animals", itemCount: 500),
                ExistingAlbum(id: "exact", title: "pets & animals", itemCount: 1),
            ]
        )
        XCTAssertEqual(plan.albums.first?.existingAlbumID, "exact")
        XCTAssertEqual(plan.albums.first?.title, "pets & animals")
    }

    func testOfTwoAlbumsWithTheSameTitleTheFullerOneIsUsed() {
        let plan = OrganizePlanner.plan(
            items: [("a", .category(.memes))],
            existingAlbums: [
                ExistingAlbum(id: "empty", title: "Memes", itemCount: 0),
                ExistingAlbum(id: "used", title: "memes", itemCount: 80),
            ]
        )
        XCTAssertEqual(plan.albums.first?.existingAlbumID, "used")
    }

    func testAlbumPickedByAppleIntelligenceUsesTheExistingAlbum() {
        let plan = OrganizePlanner.plan(
            items: [("a", .existing(title: "gym")), ("b", .existing(title: "Gym"))],
            existingAlbums: [ExistingAlbum(id: "album-gym", title: "Gym", itemCount: 12)]
        )
        XCTAssertEqual(plan.albums.count, 1)
        XCTAssertEqual(plan.albums[0].existingAlbumID, "album-gym")
        XCTAssertEqual(plan.albums[0].assetIDs, ["a", "b"])
        XCTAssertNil(plan.albums[0].category)
    }

    func testCategoryAndIntelligencePickForTheSameAlbumMerge() {
        // One item filed by label, one by Apple Intelligence naming the
        // person's own "Essen" album: both belong in that one album.
        let plan = OrganizePlanner.plan(
            items: [("a", .category(.food)), ("b", .existing(title: "Essen"))],
            existingAlbums: [ExistingAlbum(id: "album-essen", title: "Essen", itemCount: 5)]
        )
        XCTAssertEqual(plan.albums.count, 1)
        XCTAssertEqual(plan.albums[0].existingAlbumID, "album-essen")
        XCTAssertEqual(plan.albums[0].assetIDs, ["a", "b"])
    }

    func testEmptySelectionGivesAnEmptyPlan() {
        let plan = OrganizePlanner.plan(items: [], existingAlbums: [])
        XCTAssertEqual(plan, OrganizePlan())
    }
}
