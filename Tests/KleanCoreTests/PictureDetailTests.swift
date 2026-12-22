import XCTest
@testable import KleanCore

final class PictureDetailTests: XCTestCase {
    private let side = PictureDetail.sampleSide

    /// A colourful "photo": 16 × 16 patches of random colours, optionally
    /// with noise on every pixel to stand in for compression.
    private func pixels(seed: UInt64, noise: Int = 0, noiseSeed: UInt64 = 1) -> [UInt8] {
        var generator = SeededGenerator(seed: seed)
        let patches = (0..<(16 * 16 * 3)).map { _ in Int.random(in: 30...225, using: &generator) }
        var noiseGenerator = SeededGenerator(seed: noiseSeed)
        var pixels = [UInt8](repeating: 255, count: side * side * 4)
        for y in 0..<side {
            for x in 0..<side {
                let patch = (y * 16 / side * 16 + x * 16 / side) * 3
                for channel in 0..<3 {
                    var value = patches[patch + channel]
                    if noise > 0 { value += Int.random(in: -noise...noise, using: &noiseGenerator) }
                    pixels[(y * side + x) * 4 + channel] = UInt8(max(0, min(255, value)))
                }
            }
        }
        return pixels
    }

    private func detail(_ pixels: [UInt8]...) -> PictureDetail {
        PictureDetail(frames: pixels.map { PictureDetail.frame(rgbx: $0)! })
    }

    /// Paints a square over a picture.
    private func painted(_ pixels: [UInt8], x: Int, y: Int, size: Int, colour: [UInt8]) -> [UInt8] {
        var pixels = pixels
        for row in y..<(y + size) {
            for column in x..<(x + size) {
                for channel in 0..<3 { pixels[(row * side + column) * 4 + channel] = colour[channel] }
            }
        }
        return pixels
    }

    func testOneFrameHasTheExpectedSize() {
        let detail = detail(pixels(seed: 1))
        XCTAssertEqual(detail.frameCount, 1)
        XCTAssertEqual(detail.frames.count, PictureDetail.bytesPerFrame)
        XCTAssertNil(PictureDetail.frame(rgbx: [1, 2, 3, 4]))
    }

    func testBrightnessAndColourAreAverages() {
        // Pure red: 0.299 of full brightness, no blue, a lot of red.
        var red = [UInt8](repeating: 0, count: side * side * 4)
        for index in stride(from: 0, to: red.count, by: 4) { red[index] = 255 }
        let frame = PictureDetail.frame(rgbx: red)!
        XCTAssertTrue(frame[0..<(64 * 64)].allSatisfy { $0 == 76 })
        XCTAssertTrue(frame[(64 * 64)..<(64 * 64 + 64)].allSatisfy { $0 == 85 })
        XCTAssertTrue(frame[(64 * 64 + 64)...].allSatisfy { $0 == 255 })
    }

    func testACompressedCopyIsTheSame() {
        for seed in UInt64(1)...10 {
            let original = detail(pixels(seed: seed))
            let copy = detail(pixels(seed: seed, noise: 10, noiseSeed: seed + 50))
            XCTAssertEqual(original.likeness(to: copy), .same)
            XCTAssertEqual(copy.likeness(to: original), .same)
        }
    }

    func testASmallChangeIsNotTheSame() {
        // A spot 5% as wide and high as the picture: somebody's face.
        let before = pixels(seed: 3)
        for (x, y) in [(20, 30), (120, 100), (200, 210)] {
            let after = painted(before, x: x, y: y, size: 13, colour: [250, 250, 250])
            XCTAssertEqual(detail(before).likeness(to: detail(after)), .similar)
        }
    }

    func testABlackAndWhiteVersionIsNotTheSame() {
        let colour = pixels(seed: 4)
        var grey = colour
        for index in stride(from: 0, to: grey.count, by: 4) {
            let value = 0.299 * Double(grey[index]) + 0.587 * Double(grey[index + 1]) + 0.114 * Double(grey[index + 2])
            for channel in 0..<3 { grey[index + channel] = UInt8(value.rounded()) }
        }
        XCTAssertEqual(detail(colour).likeness(to: detail(grey)), .similar)
    }

    func testAnotherPictureIsDifferent() {
        XCTAssertEqual(detail(pixels(seed: 5)).likeness(to: detail(pixels(seed: 6))), .different)
    }

    func testVideosNeedTheirMiddleToo() {
        let start = pixels(seed: 7), middle = pixels(seed: 8), other = pixels(seed: 9)
        XCTAssertEqual(detail(start, middle).likeness(to: detail(start, middle), framesNeeded: 2), .same)
        // Two recordings that only begin the same.
        XCTAssertEqual(detail(start, middle).likeness(to: detail(start, other), framesNeeded: 2), .different)
        // No middle to compare: alike, as far as anyone can tell.
        XCTAssertEqual(detail(start, middle).likeness(to: detail(start), framesNeeded: 2), .similar)
    }

    // MARK: - Groups

    private func facts(_ list: [AssetFacts]) -> [String: AssetFacts] {
        Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0) })
    }

    func testOnlyTrueCopiesAreCertain() {
        let picture = pixels(seed: 20)
        let group = DuplicateGroup(keep: "best", extras: ["copy", "blinked", "unknown", "other"])
        let refined = DuplicateFinder.refine(
            group,
            facts: facts(group.all.map { Sample.forwardedPhoto($0) }),
            details: [
                "best": detail(picture),
                "copy": detail(pixels(seed: 20, noise: 6)),
                "blinked": detail(painted(picture, x: 100, y: 80, size: 14, colour: [10, 10, 10])),
                "other": detail(pixels(seed: 21)),
            ]
        )
        XCTAssertEqual(refined, [DuplicateGroup(keep: "best", extras: ["copy", "blinked", "unknown"], certain: ["copy"])])
    }

    func testWhatIsLeftIsLookedAtAgain() {
        // Two pairs whose rough fingerprints ran together.
        let refined = DuplicateFinder.refine(
            DuplicateGroup(keep: "a", extras: ["b", "a2", "b2"]),
            facts: facts(["a", "b", "a2", "b2"].map { Sample.forwardedPhoto($0) }),
            details: [
                "a": detail(pixels(seed: 30)), "a2": detail(pixels(seed: 30, noise: 4)),
                "b": detail(pixels(seed: 31)), "b2": detail(pixels(seed: 31, noise: 4)),
            ]
        )
        XCTAssertEqual(refined, [
            DuplicateGroup(keep: "a", extras: ["a2"], certain: ["a2"]),
            DuplicateGroup(keep: "b", extras: ["b2"], certain: ["b2"]),
        ])
    }

    func testDifferentPicturesLeaveNoGroup() {
        let refined = DuplicateFinder.refine(
            DuplicateGroup(keep: "a", extras: ["b"]),
            facts: facts([Sample.forwardedPhoto("a"), Sample.forwardedPhoto("b")]),
            details: ["a": detail(pixels(seed: 40)), "b": detail(pixels(seed: 41))]
        )
        XCTAssertEqual(refined, [])
    }

    func testAVideoWithOneFrameIsNeverCertain() {
        let start = pixels(seed: 50), middle = pixels(seed: 51)
        let videos = facts([Sample.video("a"), Sample.video("b")])
        let group = DuplicateGroup(keep: "a", extras: ["b"])
        let one = DuplicateFinder.refine(group, facts: videos, details: ["a": detail(start), "b": detail(start)])
        XCTAssertEqual(one, [DuplicateGroup(keep: "a", extras: ["b"])])
        let two = DuplicateFinder.refine(group, facts: videos, details: ["a": detail(start, middle), "b": detail(start, middle)])
        XCTAssertEqual(two.first?.certain, ["b"])
    }

    func testSavedDetailsReadBackTheSame() throws {
        var saved = detail(pixels(seed: 60))
        saved.editedAt = Date(timeIntervalSinceReferenceDate: 788_123_456.789)
        let data = try PropertyListEncoder().encode(["a": saved])
        let read = try PropertyListDecoder().decode([String: PictureDetail].self, from: data)
        XCTAssertEqual(read["a"]?.frames, saved.frames)
        XCTAssertTrue(AssetFacts.isSameEdit(read["a"]?.editedAt, saved.editedAt))
    }
}

final class EditedItemsTests: XCTestCase {
    private func isSame(_ facts: AssetFacts, width: Int? = nil, duration: Double? = nil, editedAt: Date?) -> Bool {
        facts.isSameVersion(
            width: width ?? facts.pixelWidth, height: facts.pixelHeight,
            duration: duration ?? facts.duration, editedAt: editedAt
        )
    }

    func testEditsAreNoticed() {
        let day = Date(timeIntervalSinceReferenceDate: 800_000_000)
        var photo = Sample.cameraPhoto()
        XCTAssertTrue(isSame(photo, editedAt: nil))
        XCTAssertFalse(isSame(photo, editedAt: day), "edited for the first time")
        photo.editedAt = day
        XCTAssertTrue(isSame(photo, editedAt: day))
        XCTAssertFalse(isSame(photo, editedAt: day.addingTimeInterval(60)), "edited again")
        XCTAssertFalse(isSame(photo, editedAt: nil), "back to the original")
        XCTAssertFalse(isSame(photo, width: 3000, editedAt: day), "cropped")
        XCTAssertFalse(isSame(Sample.video(duration: 12), duration: 8, editedAt: nil), "trimmed")
    }

    func testResultsFromBeforeStillReadAndDatesSurviveSaving() throws {
        // As Klean 0.4.0 saved it, without the date of the last edit.
        let old = #"{"f":{"id":"a","kind":"photo","pixelWidth":10,"pixelHeight":20,"duration":0,"isScreenshot":false,"isScreenRecording":false,"isSelfie":false,"isFavorite":true,"hasLocation":false,"hasCameraTraits":false,"isAnimated":false},"d":false,"n":1}"#
        let record = try JSONDecoder().decode(AnalysisRecord.self, from: Data(old.utf8))
        XCTAssertNil(record.facts.editedAt)
        XCTAssertTrue(record.facts.isFavorite)

        var facts = Sample.cameraPhoto()
        let date = Date(timeIntervalSinceReferenceDate: 788_123_456.123456)
        facts.editedAt = date
        let saved = try JSONEncoder().encode(Sample.record(facts))
        let read = try JSONDecoder().decode(AnalysisRecord.self, from: saved)
        XCTAssertTrue(isSame(read.facts, editedAt: date))
    }
}
