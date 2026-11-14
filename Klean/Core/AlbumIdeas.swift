import Foundation

/// A new album suggested with Apple Intelligence: one that is neither among
/// Klean's built-in albums nor one the person already has.
struct AlbumIdea: Equatable, Sendable, Identifiable {
    var title: String
    /// The image classifier's labels the album collects.
    var labels: [String]
    /// The items that would go into it, newest first.
    var assetIDs: [String]

    var id: String { AlbumTitle.normalize(title) }
}

/// One album as the language model proposed it, before it is checked.
struct AlbumProposal: Equatable, Sendable {
    var title: String
    var labels: [String]
}

/// How album ideas are made:
///
/// 1. Count what the pictures show, using the labels image analysis already
///    found (`labelCounts`). This needs no extra work per picture.
/// 2. Hand those counts to the on-device language model, which groups related
///    labels and names each group as an album (`AlbumProposal`).
/// 3. Check the answer here (`ideas`): drop names that clash with albums that
///    already exist, and work out which pictures go into each idea.
///
/// The model only ever sees label names and counts, never the pictures.
enum AlbumIdeas {
    static let maximumIdeas = 5
    /// An idea needs at least this many pictures to be worth an album.
    static let minimumItems = 3
    /// A label must be at least this confident to count.
    static let minimumConfidence = 0.35
    /// How many of the most common labels the model is told about.
    static let labelLimit = 60

    /// Labels too general to build an album around.
    static let genericLabels: Set<String> = [
        "outdoor", "interior_room", "land", "structure", "material", "liquid", "machine", "tool", "container",
        "light", "daytime", "sky", "blue_sky", "cloudy", "water", "water_body", "plant", "vegetation",
        "grass", "foliage", "tree", "people", "adult", "conveyance", "road", "street", "sidewalk", "path", "wood_natural",
        "wood_processed", "raw_glass", "textile", "media", "recreation", "art", "decoration", "housewares",
        "screenshot", "document", "printed_page", "illustrations",
    ]

    /// Names that would be confusing for an album, because the Photos app or
    /// Klean already uses them for something else.
    static let reservedTitles: Set<String> = [
        "none", "other", "others", "misc", "miscellaneous", "album", "albums", "photo", "photos", "pictures",
        "images", "unsorted", "recents", "recent", "favorites", "favourites", "videos", "hidden", "recently deleted",
        "library", "all photos",
    ].reduce(into: Set<String>()) { $0.insert(AlbumTitle.normalize($1)) }

    struct LabelCount: Equatable, Sendable {
        var label: String
        var count: Int
    }

    /// The pictures an idea may take: analysed items that are not suggested
    /// for deletion and not set aside by the caller (extra copies of
    /// duplicates, for instance). Junk should not end up in a new album.
    static func candidates(
        _ records: [AnalysisRecord],
        excluded: Set<String>,
        options: Classifier.Options
    ) -> [AnalysisRecord] {
        records.filter { record in
            guard !excluded.contains(record.facts.id), record.signals != nil else { return false }
            return Classifier.classify(record, options: options).cleanup == nil
        }
    }

    /// The labels of the given pictures, most common first. Generic labels
    /// and labels on fewer than `minimumItems` pictures are left out.
    static func labelCounts(_ candidates: [AnalysisRecord], limit: Int = labelLimit) -> [LabelCount] {
        var counts: [String: Int] = [:]
        for record in candidates {
            for label in confidentLabels(of: record) where !genericLabels.contains(label) {
                counts[label, default: 0] += 1
            }
        }
        return counts
            .filter { $0.value >= minimumItems }
            .map { LabelCount(label: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.label < $1.label }
            .prefix(limit)
            .map { $0 }
    }

    /// Titles the model is asked not to suggest: Klean's built-in albums and
    /// the person's own.
    static func takenTitles(existingAlbums: [ExistingAlbum], limit: Int = 40) -> [String] {
        var titles = AlbumCategory.allCases.map(\.albumName)
        titles += existingAlbums
            .sorted { $0.itemCount > $1.itemCount }
            .map(\.title)
            .prefix(limit)
        return titles
    }

    /// Checks the model's proposals and turns the good ones into ideas.
    static func ideas(
        from proposals: [AlbumProposal],
        candidates: [AnalysisRecord],
        existingAlbums: [ExistingAlbum]
    ) -> [AlbumIdea] {
        let taken = Set(existingAlbums.map { AlbumTitle.normalize($0.title) })
        var ideas: [AlbumIdea] = []
        var memberSets: [Set<String>] = []

        for proposal in proposals {
            guard ideas.count < maximumIdeas, let title = cleanTitle(proposal.title) else { continue }
            let key = AlbumTitle.normalize(title)
            // Not a built-in album or one of its other names, not one the
            // person has, and not suggested twice.
            if AlbumTitle.category(matching: title) != nil || taken.contains(key) || reservedTitles.contains(key) {
                continue
            }
            if ideas.contains(where: { $0.id == key }) { continue }

            var labels: [String] = []
            for label in proposal.labels where !labels.contains(label) && !genericLabels.contains(label) {
                labels.append(label)
            }
            guard !labels.isEmpty else { continue }
            let wanted = Set(labels)
            let members = candidates
                .filter { !wanted.isDisjoint(with: confidentLabels(of: $0)) }
                .map(\.facts)
                .sorted(by: AssetFacts.newestFirst)
                .map(\.id)
            guard members.count >= minimumItems else { continue }
            // Two names for the very same pictures: keep the first.
            let memberSet = Set(members)
            if memberSets.contains(memberSet) { continue }

            memberSets.append(memberSet)
            ideas.append(AlbumIdea(title: title, labels: labels, assetIDs: members))
        }
        return ideas
    }

    /// Tidies a proposed album name, or returns nil when it is unusable.
    static func cleanTitle(_ raw: String) -> String? {
        let trimSet = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters).union(.symbols)
            .subtracting(CharacterSet(charactersIn: "&"))
        let words = raw
            .trimmingCharacters(in: trimSet)
            .split(whereSeparator: { $0.isWhitespace })
        guard !words.isEmpty, words.count <= 4 else { return nil }
        var title = words.joined(separator: " ")
        guard title.count <= 30, !AlbumTitle.normalize(title).isEmpty else { return nil }
        if let first = title.first, first.isLowercase {
            title = first.uppercased() + title.dropFirst()
        }
        return title
    }

    private static func confidentLabels(of record: AnalysisRecord) -> [String] {
        (record.signals?.labels ?? [])
            .filter { $0.confidence >= minimumConfidence }
            .map(\.id)
    }
}
