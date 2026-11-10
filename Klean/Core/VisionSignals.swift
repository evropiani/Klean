import Foundation

/// One image-classification label and how confident the model was (0…1).
struct LabelScore: Codable, Equatable, Sendable {
    var id: String
    var confidence: Double

    enum CodingKeys: String, CodingKey {
        case id = "i"
        case confidence = "c"
    }
}

/// What on-device image analysis found by looking at an item's pixels.
struct VisionSignals: Codable, Equatable, Sendable {
    /// Classification labels, most confident first.
    var labels: [LabelScore] = []
    /// Whether text recognition ran. When it did not, the text fields are
    /// zero because nobody looked, not because there is no text.
    var textAnalyzed = false
    var textLineCount = 0
    var textCharacterCount = 0
    /// Fraction of the image area covered by text (0…1).
    var textCoverage: Double = 0
    /// Height of the tallest line of text as a fraction of the image height
    /// (0…1). Meme captions are big; the print on a page is small.
    var textMaxLineHeight: Double = 0
    var faceCount = 0
    /// Area of the biggest face as a fraction of the image (0…1).
    var largestFaceArea: Double = 0
    var hash: ImageHash?

    enum CodingKeys: String, CodingKey {
        case labels = "l"
        case textAnalyzed = "ta"
        case textLineCount = "tl"
        case textCharacterCount = "tc"
        case textCoverage = "tv"
        case textMaxLineHeight = "th"
        case faceCount = "fc"
        case largestFaceArea = "fa"
        case hash = "h"
    }

    func confidence(of label: String) -> Double {
        labels.first { $0.id == label }?.confidence ?? 0
    }
}

/// What the on-device Apple Intelligence model said about an item.
struct IntelligenceVerdict: Codable, Equatable, Sendable {
    /// What kind of picture it is.
    enum Kind: String, Codable, CaseIterable, Sendable {
        case photo
        case meme
        case screenshot
        case document
        case other
    }

    /// A few words describing the image, shown to the person as the reason.
    var subject: String
    var kind: Kind
    /// Title of the album the model picked, exactly as it was offered, or nil
    /// when it picked none.
    var album: String?
}
