import XCTest
@testable import KleanCore

final class MemeScorerTests: XCTestCase {
    private let caption = Sample.signals(captionLines: 2, textCoverage: 0.08)

    func testCameraPhotoIsNeverAMemeEvenWithTextInIt() {
        // A Live Photo of a street sign.
        XCTAssertEqual(MemeScorer.score(facts: Sample.cameraPhoto(), signals: caption), 0)
    }

    func testScreenshotsSelfiesAndVideosAreNotScored() {
        XCTAssertEqual(MemeScorer.score(facts: Sample.screenshot(), signals: caption), 0)
        XCTAssertEqual(MemeScorer.score(facts: Sample.video(), signals: caption), 0)
        var selfie = Sample.forwardedPhoto()
        selfie.isSelfie = true
        XCTAssertEqual(MemeScorer.score(facts: selfie, signals: caption), 0)
    }

    func testSavedPostWithCaptionIsAConfidentMeme() {
        let score = MemeScorer.score(facts: Sample.savedPost(), signals: caption)
        XCTAssertGreaterThanOrEqual(score, MemeScorer.confidentThreshold)
    }

    func testTinyCaptionedImageIsAMemeButNotPreselected() {
        // Very likely a meme, but a small picture with a line of text could
        // also be a saved ticket or contact card, so it is listed without
        // being ticked for deletion.
        var reaction = Sample.savedMeme()
        reaction.pixelWidth = 500
        reaction.pixelHeight = 480
        let score = MemeScorer.score(facts: reaction, signals: caption)
        XCTAssertGreaterThanOrEqual(score, MemeScorer.memeThreshold)
        XCTAssertLessThan(score, MemeScorer.confidentThreshold)
    }

    func testChatMemeAsJPEGIsLeftForASecondOpinion() {
        // Small and captioned, but a plain JPEG: likely a meme, not certain.
        let score = MemeScorer.score(facts: Sample.savedMeme(), signals: caption)
        XCTAssertGreaterThanOrEqual(score, MemeScorer.uncertainThreshold)
        XCTAssertLessThan(score, MemeScorer.confidentThreshold)
    }

    func testForwardedFamilyPhotoIsNotAMeme() {
        let people = Sample.signals(labels: [("people", 0.9)], faces: 3, faceArea: 0.05)
        let score = MemeScorer.score(facts: Sample.forwardedPhoto(), signals: people)
        XCTAssertLessThan(score, MemeScorer.uncertainThreshold)
    }

    func testForwardedPhotoOfALetterIsNotAMeme() {
        let letter = Sample.signals(labels: [("document", 0.9)], captionLines: 30, textCoverage: 0.5)
        let score = MemeScorer.score(facts: Sample.forwardedPhoto(), signals: letter)
        XCTAssertLessThan(score, MemeScorer.uncertainThreshold)
    }

    func testSavedPageOfTextIsNotAMeme() {
        // A PNG of an article: not from a camera, but a wall of text is a
        // document, not a meme.
        var page = Sample.savedPost()
        page.pixelWidth = 1000
        page.pixelHeight = 1400
        let article = Sample.signals(captionLines: 40, textCoverage: 0.6)
        XCTAssertLessThan(MemeScorer.score(facts: page, signals: article), MemeScorer.memeThreshold)
        XCTAssertEqual(Classifier.classify(Sample.record(page, article)).target, .category(.documents))
    }

    func testHeadingInSmallPrintIsNotACaption() {
        // What the simulator check caught: a saved letter whose body text was
        // too small to read, leaving three short lines that looked like a
        // caption. Print that small is not a meme caption.
        var page = Sample.savedPost()
        page.pixelWidth = 1000
        page.pixelHeight = 1400
        let heading = Sample.signals(captionLines: 3, textCoverage: 0.017, lineHeight: 0.02)
        let score = MemeScorer.score(facts: page, signals: heading)
        XCTAssertLessThan(score, MemeScorer.memeThreshold)
        XCTAssertNil(Classifier.classify(Sample.record(page, heading)).cleanup)

        // The same picture with a real caption is still a meme.
        let caption = Sample.signals(captionLines: 3, textCoverage: 0.1, lineHeight: 0.09)
        XCTAssertGreaterThanOrEqual(MemeScorer.score(facts: page, signals: caption), MemeScorer.confidentThreshold)
    }

    func testFullResolutionJPEGWithTextIsNotAMeme() {
        // An older camera or an export that lost its metadata: still 12 MP.
        var export = Sample.forwardedPhoto()
        export.pixelWidth = 4032
        export.pixelHeight = 3024
        let score = MemeScorer.score(facts: export, signals: caption)
        XCTAssertLessThan(score, MemeScorer.uncertainThreshold)
    }

    func testScoreStaysWithinBounds() {
        var gif = Sample.savedPost()
        gif.isAnimated = true
        gif.pixelWidth = 300
        gif.pixelHeight = 250
        gif.typeIdentifier = "com.compuserve.gif"
        let busy = Sample.signals(labels: [("cartoon", 0.9)], captionLines: 2, textCoverage: 0.1)
        XCTAssertEqual(MemeScorer.score(facts: gif, signals: busy), 1)
        XCTAssertEqual(MemeScorer.score(facts: Sample.forwardedPhoto(), signals: nil), 0.2, accuracy: 0.0001)
    }
}
