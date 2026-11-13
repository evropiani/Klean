import Foundation

/// Everything known about one item after analysis. This is what gets cached,
/// so a later launch (or a change to the sorting rules) does not need to look
/// at the pixels again.
struct AnalysisRecord: Codable, Equatable, Sendable {
    /// Bump when the analysis itself changes and old records must be redone.
    static let currentVersion = 1

    var facts: AssetFacts
    var signals: VisionSignals?
    var verdict: IntelligenceVerdict?
    /// Apple Intelligence was asked about this item and declined to answer,
    /// so there is no point asking again.
    var verdictDeclined = false
    var version = AnalysisRecord.currentVersion

    enum CodingKeys: String, CodingKey {
        case facts = "f"
        case signals = "s"
        case verdict = "v"
        case verdictDeclined = "d"
        case version = "n"
    }
}

/// The outcome of the sorting rules for one item.
struct Classification: Equatable, Sendable {
    /// Album to file the item in, or nil to leave it alone.
    var target: AlbumTarget?
    /// How sure the rules are about `target` (0…1).
    var confidence: Double = 0
    /// Likelihood that the item is a meme (0…1).
    var memeScore: Double = 0
    /// Set when the item is suggested for deletion.
    var cleanup: CleanupReason?
    /// Whether the deletion suggestion is confident enough to pre-select.
    var isConfidentCleanup = false
}

enum Classifier {
    /// Below this, a label-based guess is not good enough to file an item.
    static let categoryThreshold = 0.5
    /// How sure the image classifier must be that a saved picture is a
    /// capture of a screen before it is treated as a received screenshot.
    static let receivedScreenshotThreshold = 0.85
    /// A picture with at least this many lines and characters of text is a
    /// page of writing.
    static let documentLineCount = 8
    static let documentCharacterCount = 200

    struct Options: Sendable {
        var enabledCategories: Set<AlbumCategory> = Set(AlbumCategory.allCases)

        init(enabledCategories: Set<AlbumCategory> = Set(AlbumCategory.allCases)) {
            self.enabledCategories = enabledCategories
        }
    }

    static func classify(_ record: AnalysisRecord, options: Options = Options()) -> Classification {
        var result = decide(record)
        // Never suggest deleting something the person marked as a favourite.
        if record.facts.isFavorite {
            result.cleanup = nil
            result.isConfidentCleanup = false
        }
        if case .category(let category)? = result.target, !options.enabledCategories.contains(category) {
            result.target = nil
            result.confidence = 0
        }
        return result
    }

    private static func decide(_ record: AnalysisRecord) -> Classification {
        let facts = record.facts
        let signals = record.signals

        // 1. Things iOS itself has already identified.
        if facts.isScreenshot {
            return Classification(target: .category(.screenshots), confidence: 1, cleanup: .screenshot, isConfidentCleanup: true)
        }
        if facts.isScreenRecording {
            return Classification(target: .category(.screenRecordings), confidence: 1, cleanup: .screenRecording, isConfidentCleanup: true)
        }

        // 2. Memes: Apple Intelligence's answer wins when there is one.
        var memeScore = MemeScorer.score(facts: facts, signals: signals)
        if let verdict = record.verdict, facts.kind == .photo {
            switch verdict.kind {
            case .meme: memeScore = max(memeScore, 0.95)
            case .photo, .document: memeScore = min(memeScore, 0.1)
            case .screenshot, .other: break
            }
        }
        if memeScore >= MemeScorer.memeThreshold {
            return Classification(
                target: .category(.memes),
                confidence: memeScore,
                memeScore: memeScore,
                cleanup: .meme,
                isConfidentCleanup: memeScore >= MemeScorer.confidentThreshold
            )
        }

        var result = Classification(memeScore: memeScore)

        // 3. Screenshots that came from someone else. iOS only flags the ones
        //    taken on this device, so these are recognised by how they look.
        //    They are suggested for deletion but never pre-selected.
        if facts.kind == .photo && !facts.isCameraMade {
            let looksLikeScreenshot = (signals?.confidence(of: LabelMap.screenshotLabel) ?? 0) >= receivedScreenshotThreshold
            let verdictKind = record.verdict?.kind
            let saysScreenshot = verdictKind == .screenshot
            let saysOtherwise = verdictKind == .photo || verdictKind == .document
            if saysScreenshot || (looksLikeScreenshot && !saysOtherwise) {
                result.target = .category(.screenshots)
                result.confidence = saysScreenshot ? 0.9 : 0.8
                result.cleanup = .screenshot
                return result
            }
        }

        // 4. An album Apple Intelligence picked from the offered list.
        if let verdict = record.verdict {
            if let album = verdict.album, !album.isEmpty {
                if let category = AlbumTitle.category(matching: album) {
                    result.target = .category(category)
                } else {
                    result.target = .existing(title: album)
                }
                result.confidence = 0.8
                return result
            }
            if verdict.kind == .document {
                result.target = .category(.documents)
                result.confidence = 0.8
                return result
            }
        }

        // 5. Selfies, straight from the library's own flag.
        if facts.isSelfie {
            result.target = .category(.selfies)
            result.confidence = 1
            return result
        }

        // 6. Whatever the image classifier saw.
        if let (category, confidence) = bestCategory(facts: facts, signals: signals) {
            result.target = .category(category)
            result.confidence = confidence
        }
        return result
    }

    /// Picks the best built-in album from the classifier labels, faces and
    /// text, or nil when nothing is convincing.
    static func bestCategory(facts: AssetFacts, signals: VisionSignals?) -> (AlbumCategory, Double)? {
        guard let signals else { return nil }

        var scores: [AlbumCategory: Double] = [:]
        for label in signals.labels {
            guard let category = LabelMap.category(for: label.id) else { continue }
            scores[category] = max(scores[category] ?? 0, label.confidence)
        }

        // Faces are better evidence of "People" than labels are.
        if signals.faceCount > 0 {
            let fromFaces = min(0.95, 0.5 + signals.largestFaceArea * 4)
            scores[.people] = max(scores[.people] ?? 0, fromFaces)
        }

        // A page of text is a document even without a label saying so. Going
        // by the amount of text rather than the area it covers, because a
        // letter with normal margins has text on well under a fifth of it.
        if signals.textAnalyzed
            && signals.textLineCount >= documentLineCount
            && signals.textCharacterCount >= documentCharacterCount {
            scores[.documents] = max(scores[.documents] ?? 0, 0.7)
        }

        // These are never decided from labels.
        for category in [AlbumCategory.selfies, .screenshots, .screenRecordings, .memes] {
            scores[category] = nil
        }

        // A specific subject (the dog, the plate of food) says more about a
        // picture than its setting, so broad categories are discounted when
        // they compete.
        let ranked = scores
            .filter { $0.value >= categoryThreshold }
            .map { (category: $0.key, score: $0.value, weighted: $0.value * weight(of: $0.key, signals: signals)) }
            .sorted {
                if $0.weighted != $1.weighted { return $0.weighted > $1.weighted }
                return $0.category.rawValue < $1.category.rawValue
            }
        guard let best = ranked.first else { return nil }
        return (best.category, best.score)
    }

    private static func weight(of category: AlbumCategory, signals: VisionSignals) -> Double {
        switch category {
        case .people:
            // A face filling a good part of the frame makes the person the
            // subject; small figures in a wide shot do not.
            return signals.largestFaceArea >= 0.04 ? 0.95 : 0.75
        case .nature, .city:
            return 0.8
        default:
            return 1
        }
    }
}
