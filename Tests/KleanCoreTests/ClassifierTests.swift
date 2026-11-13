import XCTest
@testable import KleanCore

final class ClassifierTests: XCTestCase {
    private func classify(_ facts: AssetFacts, _ signals: VisionSignals? = nil, verdict: IntelligenceVerdict? = nil) -> Classification {
        Classifier.classify(Sample.record(facts, signals, verdict: verdict))
    }

    // MARK: What iOS already knows

    func testScreenshotGoesToScreenshotsAndIsSuggestedForDeletion() {
        let result = classify(Sample.screenshot())
        XCTAssertEqual(result.target, .category(.screenshots))
        XCTAssertEqual(result.cleanup, .screenshot)
        XCTAssertTrue(result.isConfidentCleanup)
    }

    func testScreenRecordingGoesToScreenRecordings() {
        let result = classify(Sample.screenRecording())
        XCTAssertEqual(result.target, .category(.screenRecordings))
        XCTAssertEqual(result.cleanup, .screenRecording)
    }

    func testFavouriteScreenshotIsSortedButNeverSuggestedForDeletion() {
        var favourite = Sample.screenshot()
        favourite.isFavorite = true
        let result = classify(favourite)
        XCTAssertEqual(result.target, .category(.screenshots))
        XCTAssertNil(result.cleanup)
        XCTAssertFalse(result.isConfidentCleanup)
    }

    func testSelfieGoesToSelfies() {
        var selfie = Sample.cameraPhoto()
        selfie.isSelfie = true
        let result = classify(selfie, Sample.signals(labels: [("people", 0.9)], faces: 1, faceArea: 0.3))
        XCTAssertEqual(result.target, .category(.selfies))
        XCTAssertNil(result.cleanup)
    }

    // MARK: Memes

    func testConfidentMemeIsSortedAndPreselected() {
        let result = classify(Sample.savedPost(), Sample.signals(captionLines: 2, textCoverage: 0.08))
        XCTAssertEqual(result.target, .category(.memes))
        XCTAssertEqual(result.cleanup, .meme)
        XCTAssertTrue(result.isConfidentCleanup)
    }

    func testAppleIntelligenceCanConfirmAnUncertainMeme() {
        let facts = Sample.savedMeme()
        let signals = Sample.signals(captionLines: 2, textCoverage: 0.08)
        XCTAssertNil(classify(facts, signals).cleanup, "not confident enough on its own")

        let verdict = IntelligenceVerdict(subject: "cat with a caption", kind: .meme, album: nil)
        let confirmed = classify(facts, signals, verdict: verdict)
        XCTAssertEqual(confirmed.target, .category(.memes))
        XCTAssertEqual(confirmed.cleanup, .meme)
        XCTAssertTrue(confirmed.isConfidentCleanup)
    }

    func testAppleIntelligenceCanOverruleALikelyMeme() {
        // Looks like a meme by the numbers, but the model says it is a photo.
        let facts = Sample.savedPost()
        let signals = Sample.signals(labels: [("dog", 0.9)], captionLines: 2, textCoverage: 0.08)
        let verdict = IntelligenceVerdict(subject: "a dog on a sofa", kind: .photo, album: nil)
        let result = classify(facts, signals, verdict: verdict)
        XCTAssertNil(result.cleanup)
        XCTAssertEqual(result.target, .category(.pets))
    }

    // MARK: Screenshots from other people

    func testReceivedScreenshotIsFiledAndSuggestedButNotPreselected() {
        // Saved from a chat, so iOS did not flag it, but it plainly shows a
        // phone screen. Full of text, so not a meme by the numbers.
        var received = Sample.forwardedPhoto()
        received.pixelWidth = 1179
        received.pixelHeight = 2556
        let signals = Sample.signals(labels: [("screenshot", 0.95)], captionLines: 25, textCoverage: 0.4)
        let result = classify(received, signals)
        XCTAssertEqual(result.target, .category(.screenshots))
        XCTAssertEqual(result.cleanup, .screenshot)
        XCTAssertFalse(result.isConfidentCleanup)
    }

    func testCameraPhotoOfAScreenIsNotAScreenshot() {
        // A Live Photo of a laptop display.
        let result = classify(Sample.cameraPhoto(), Sample.signals(labels: [("screenshot", 0.95)]))
        XCTAssertNotEqual(result.target, .category(.screenshots))
        XCTAssertNil(result.cleanup)
    }

    func testAppleIntelligenceCanClearALookalikeScreenshot() {
        let signals = Sample.signals(labels: [("screenshot", 0.95), ("document", 0.7)], captionLines: 25, textCoverage: 0.4)
        let verdict = IntelligenceVerdict(subject: "a scanned letter", kind: .document, album: nil)
        let result = classify(Sample.forwardedPhoto(), signals, verdict: verdict)
        XCTAssertEqual(result.target, .category(.documents))
        XCTAssertNil(result.cleanup)
    }

    func testAppleIntelligenceCanSpotAScreenshotTheClassifierMissed() {
        let verdict = IntelligenceVerdict(subject: "a chat conversation", kind: .screenshot, album: nil)
        let result = classify(Sample.forwardedPhoto(), Sample.signals(), verdict: verdict)
        XCTAssertEqual(result.target, .category(.screenshots))
        XCTAssertEqual(result.cleanup, .screenshot)
        XCTAssertFalse(result.isConfidentCleanup)
    }

    // MARK: Albums

    func testPicksTheSubjectOverTheSetting() {
        // A dog in a park: both labels are strong, the dog wins.
        let result = classify(Sample.cameraPhoto(), Sample.signals(labels: [("park", 0.9), ("dog", 0.85), ("animal", 0.9)]))
        XCTAssertEqual(result.target, .category(.pets))
    }

    func testCloseUpFaceMakesItAPeoplePhoto() {
        let result = classify(Sample.cameraPhoto(), Sample.signals(labels: [("beach", 0.7)], faces: 2, faceArea: 0.12))
        XCTAssertEqual(result.target, .category(.people))
    }

    func testTinyFiguresInALandscapeStayALandscape() {
        let result = classify(Sample.cameraPhoto(), Sample.signals(labels: [("mountain", 0.95)], faces: 1, faceArea: 0.004))
        XCTAssertEqual(result.target, .category(.nature))
    }

    func testFoodDocumentsVehiclesAndEvents() {
        XCTAssertEqual(classify(Sample.cameraPhoto(), Sample.signals(labels: [("pizza", 0.9)])).target, .category(.food))
        XCTAssertEqual(classify(Sample.cameraPhoto(), Sample.signals(labels: [("receipt", 0.8)])).target, .category(.documents))
        XCTAssertEqual(classify(Sample.cameraPhoto(), Sample.signals(labels: [("car", 0.8)])).target, .category(.vehicles))
        XCTAssertEqual(classify(Sample.cameraPhoto(), Sample.signals(labels: [("fireworks", 0.8)])).target, .category(.events))
    }

    func testPageOfTextWithoutLabelsIsADocument() {
        let result = classify(Sample.forwardedPhoto(), Sample.signals(captionLines: 30, textCoverage: 0.5))
        XCTAssertEqual(result.target, .category(.documents))
        XCTAssertNil(result.cleanup)
    }

    func testSavedLetterWithNormalMarginsIsADocument() {
        // The numbers the simulator measured for the test letter: 18 lines
        // and 990 characters, but text on only 17% of the page.
        var page = Sample.savedPost()
        page.pixelWidth = 1000
        page.pixelHeight = 1400
        let letter = Sample.signals(captionLines: 18, characters: 990, textCoverage: 0.17, lineHeight: 0.025)
        let result = classify(page, letter)
        XCTAssertEqual(result.target, .category(.documents))
        XCTAssertNil(result.cleanup)
    }

    func testAFewWordsOfTextDoNotMakeADocument() {
        // A saved picture with a street sign and a shop name in it.
        let result = classify(Sample.forwardedPhoto(), Sample.signals(captionLines: 9, characters: 60, textCoverage: 0.05, lineHeight: 0.02))
        XCTAssertNil(result.target)
    }

    func testVideoIsSortedByItsPosterFrame() {
        let result = classify(Sample.video(), Sample.signals(labels: [("cat", 0.9)]))
        XCTAssertEqual(result.target, .category(.pets))
        XCTAssertNil(result.cleanup)
    }

    func testWeakLabelsLeaveTheItemUnsorted() {
        let result = classify(Sample.cameraPhoto(), Sample.signals(labels: [("pizza", 0.3), ("mountain", 0.2)]))
        XCTAssertNil(result.target)
    }

    func testUnanalysedOrdinaryPhotoIsLeftAlone() {
        let result = classify(Sample.cameraPhoto())
        XCTAssertNil(result.target)
        XCTAssertNil(result.cleanup)
    }

    // MARK: Apple Intelligence album picks

    func testAlbumPickedByAppleIntelligenceWins() {
        let verdict = IntelligenceVerdict(subject: "people lifting weights", kind: .photo, album: "Gym")
        let result = classify(Sample.cameraPhoto(), Sample.signals(labels: [("people", 0.9)], faces: 1, faceArea: 0.1), verdict: verdict)
        XCTAssertEqual(result.target, .existing(title: "Gym"))
    }

    func testAlbumPickNamingABuiltInAlbumMapsToIt() {
        let verdict = IntelligenceVerdict(subject: "a bowl of ramen", kind: .photo, album: "Food & Drink")
        XCTAssertEqual(classify(Sample.cameraPhoto(), nil, verdict: verdict).target, .category(.food))
    }

    // MARK: Options

    func testDisabledCategoryIsNotUsed() {
        let record = Sample.record(Sample.cameraPhoto(), Sample.signals(labels: [("pizza", 0.9)]))
        let options = Classifier.Options(enabledCategories: Set(AlbumCategory.allCases).subtracting([.food]))
        XCTAssertNil(Classifier.classify(record, options: options).target)
    }

    func testDisablingAnAlbumDoesNotHideTheDeletionSuggestion() {
        let options = Classifier.Options(enabledCategories: Set(AlbumCategory.allCases).subtracting([.screenshots]))
        let result = Classifier.classify(Sample.record(Sample.screenshot()), options: options)
        XCTAssertNil(result.target)
        XCTAssertEqual(result.cleanup, .screenshot)
    }

    // MARK: Cache format

    func testRecordSurvivesEncoding() throws {
        let record = Sample.record(
            Sample.savedMeme(),
            Sample.signals(labels: [("cat", 0.7)], captionLines: 2, textCoverage: 0.1, hash: Fixture.hash(seed: 1)),
            verdict: IntelligenceVerdict(subject: "cat", kind: .meme, album: "Memes")
        )
        let data = try JSONEncoder().encode(["id": record])
        XCTAssertEqual(try JSONDecoder().decode([String: AnalysisRecord].self, from: data), ["id": record])
    }
}
