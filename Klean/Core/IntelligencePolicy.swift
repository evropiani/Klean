import Foundation

/// How much Klean leans on the on-device Apple Intelligence model.
///
/// The model understands pictures far better than the classifier does, but
/// takes seconds per picture instead of milliseconds, so it is rationed.
enum IntelligenceMode: String, Codable, CaseIterable, Identifiable, Sendable {
    /// Never ask the model.
    case off
    /// Ask only about items the fast analysis could not settle.
    case smart
    /// Ask about every item. Best results, slowest.
    case thorough

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return "Off"
        case .smart: return "Unclear items only"
        case .thorough: return "Every item"
        }
    }
}

enum IntelligencePolicy {
    /// Whether an analysed item should be shown to the model.
    static func needsVerdict(_ record: AnalysisRecord, mode: IntelligenceMode) -> Bool {
        guard mode != .off else { return false }
        guard record.verdict == nil, !record.verdictDeclined else { return false }
        let facts = record.facts
        // iOS has already said what these are.
        if facts.isScreenshot || facts.isScreenRecording { return false }
        if mode == .thorough { return true }

        if isUncertainMeme(record) { return true }
        if facts.isSelfie { return false }
        return Classifier.bestCategory(facts: facts, signals: record.signals) == nil
    }

    /// Items whose meme score is in the grey zone come first when asking the
    /// model, because the answer decides whether they are suggested for
    /// deletion.
    static func isUncertainMeme(_ record: AnalysisRecord) -> Bool {
        let score = MemeScorer.score(facts: record.facts, signals: record.signals)
        return score >= MemeScorer.uncertainThreshold && score < MemeScorer.confidentThreshold
    }

    /// The album titles offered to the model for one item: Klean's own albums
    /// that are decided by looking at the picture, then the person's albums.
    /// Titles that mean the same album appear once, and the list is capped so
    /// the prompt stays small.
    static func albumChoices(
        enabledCategories: Set<AlbumCategory>,
        existingAlbums: [ExistingAlbum],
        includeExistingAlbums: Bool,
        limit: Int = 40
    ) -> [String] {
        // Decided from library flags or the meme verdict, not by album choice.
        let reserved: Set<AlbumCategory> = [.selfies, .screenshots, .screenRecordings, .memes]
        var choices: [String] = []
        var seen: Set<String> = []

        func add(_ title: String) {
            let key = AlbumTitle.normalize(title)
            guard !key.isEmpty, key != AlbumTitle.normalize(noAlbumChoice), !seen.contains(key) else { return }
            seen.insert(key)
            choices.append(title)
        }

        for category in AlbumCategory.allCases where enabledCategories.contains(category) && !reserved.contains(category) {
            // Offer the person's own title for the album when they have one.
            let existing = existingAlbums.first { AlbumTitle.category(matching: $0.title) == category }
            add(existing?.title ?? category.albumName)
            for title in [category.albumName] + category.aliases {
                seen.insert(AlbumTitle.normalize(title))
            }
        }

        if includeExistingAlbums {
            let byUse = existingAlbums.sorted {
                if $0.itemCount != $1.itemCount { return $0.itemCount > $1.itemCount }
                return $0.title < $1.title
            }
            for album in byUse where choices.count < limit {
                if let category = AlbumTitle.category(matching: album.title), reserved.contains(category) { continue }
                add(album.title)
            }
        }
        return Array(choices.prefix(limit))
    }

    /// The answer the model gives when no album fits.
    static let noAlbumChoice = "None"
}
