import Foundation

/// Estimates how likely a picture is a meme or other image saved from a chat
/// or the web, as opposed to a photo someone took.
///
/// iOS does not label memes, so this adds up circumstantial evidence. Two
/// things have to line up for a high score: the file does not look like it
/// came from a camera, and the picture has the overlaid text memes carry.
/// Scores in the middle are deliberately left for Apple Intelligence to
/// settle when it is available.
enum MemeScorer {
    /// At or above this an item is treated as a meme.
    static let memeThreshold = 0.6
    /// At or above this it is confident enough to be pre-selected for deletion.
    static let confidentThreshold = 0.75
    /// Scores from here up to `confidentThreshold` are worth a second opinion.
    static let uncertainThreshold = 0.3
    /// Text has to be at least this tall, as a fraction of the picture's
    /// height, to count as a caption rather than print.
    static let captionLineHeight = 0.03

    static func score(facts: AssetFacts, signals: VisionSignals?) -> Double {
        // Things a meme never is.
        guard facts.kind == .photo else { return 0 }
        if facts.isScreenshot || facts.isScreenRecording || facts.isCameraMade { return 0 }

        var score = 0.0

        // Where the file came from.
        if facts.isNonCameraFormat { score += 0.25 }
        if facts.isAnimated { score += 0.2 }
        let megapixels = facts.megapixels
        if megapixels > 0 {
            if megapixels < 0.6 {
                score += 0.35
            } else if megapixels < 2.5 {
                score += 0.2
            } else if megapixels >= 8 {
                score -= 0.25
            }
        }
        if !facts.hasCameraAspectRatio { score += 0.1 }

        // What the picture shows.
        if let signals {
            // A few lines of large overlaid text are the mark of a meme. A
            // page of text is a document or an article, and so is a picture
            // where only a heading in small print could be read, so neither
            // adds anything.
            let hasCaption = signals.textAnalyzed
                && (1...10).contains(signals.textLineCount)
                && signals.textCoverage <= 0.35
                && signals.textMaxLineHeight >= captionLineHeight
            if hasCaption { score += 0.25 }
            if signals.labels.contains(where: { LabelMap.isGraphic($0.id) && $0.confidence >= 0.3 }) {
                score += 0.15
            }
            if signals.labels.contains(where: { LabelMap.category(for: $0.id) == .documents && $0.confidence >= 0.6 }) {
                score -= 0.3
            }
        }

        return min(1, max(0, score))
    }
}
