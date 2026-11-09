import XCTest
@testable import KleanCore

final class PerceptualHashTests: XCTestCase {
    func testSameImageAtDifferentSizesHashesIdentically() {
        // The same picture saved at 90 px and at 360 px.
        XCTAssertEqual(Fixture.hash(seed: 7, side: 90), Fixture.hash(seed: 7, side: 360))
    }

    func testRecompressionNoiseBarelyMovesTheHash() {
        let original = Fixture.hash(seed: 11)
        let recompressed = Fixture.hash(seed: 11, noise: 4, noiseSeed: 99)
        XCTAssertLessThanOrEqual(original.distance(to: recompressed), DuplicateFinder.maximumDistance)
    }

    func testDifferentImagesAreFarApart() {
        for seed in UInt64(1)...40 {
            let distance = Fixture.hash(seed: seed).distance(to: Fixture.hash(seed: seed + 1000))
            XCTAssertGreaterThan(distance, 20, "seeds \(seed) and \(seed + 1000) collided")
        }
    }

    func testFlatImageIsLowInformation() {
        let flat = [UInt8](repeating: 128, count: 90 * 90)
        let hash = PerceptualHash.hash(luma: flat, width: 90, height: 90)
        XCTAssertEqual(hash?.isLowInformation, true)
    }

    func testPlainGradientIsLowInformation() {
        // Bright on the left fading to dark on the right, like a clear sky.
        var gradient = [UInt8](repeating: 0, count: 90 * 90)
        for y in 0..<90 {
            for x in 0..<90 { gradient[y * 90 + x] = UInt8(250 - x * 2) }
        }
        let hash = PerceptualHash.hash(luma: gradient, width: 90, height: 90)
        XCTAssertEqual(hash?.isLowInformation, true)
    }

    func testDetailedImageIsNotLowInformation() {
        XCTAssertFalse(Fixture.hash(seed: 3).isLowInformation)
    }

    func testBitmapSmallerThanGridIsRejected() {
        XCTAssertNil(PerceptualHash.hash(luma: [1, 2, 3, 4], width: 2, height: 2))
    }

    func testBlockMeansAverageEachCell() {
        // 18 × 18 bitmap whose 2 × 2 cells hold the values 10 and 30 in a
        // checker pattern, so every cell mean must come out as exactly 20.
        var pixels = [UInt8](repeating: 0, count: 18 * 18)
        for y in 0..<18 {
            for x in 0..<18 { pixels[y * 18 + x] = (x + y) % 2 == 0 ? 10 : 30 }
        }
        let means = PerceptualHash.blockMeans(luma: pixels, width: 18, height: 18)
        XCTAssertEqual(means?.count, 81)
        XCTAssertEqual(means?.allSatisfy { $0 == 20 }, true)
    }
}
