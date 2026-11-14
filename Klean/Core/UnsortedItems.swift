import Foundation

/// Items Klean has analysed but could not file into any album.
///
/// These are listed so the person can go through them by hand: delete the
/// ones they don't want, or keep them so they stop being listed. An item
/// only counts as unsorted when nothing else has claimed it, so the same
/// picture never shows up in two lists.
enum UnsortedItems {
    /// - Parameters:
    ///   - records: Analysis results, by item identifier.
    ///   - kept: Items the person chose to keep; they are not listed again.
    ///   - excluded: Items to leave out because they are accounted for
    ///     elsewhere: already in one of the person's albums, or listed in
    ///     another group such as Duplicates.
    /// - Returns: Identifiers, newest first.
    static func ids(
        records: [String: AnalysisRecord],
        kept: Set<String>,
        excluded: Set<String>,
        options: Classifier.Options
    ) -> [String] {
        records
            .filter { id, record in
                guard !kept.contains(id), !excluded.contains(id) else { return false }
                let classification = Classifier.classify(record, options: options)
                // An item suggested for deletion is listed in that group.
                return classification.target == nil && classification.cleanup == nil
            }
            .map(\.value.facts)
            .sorted(by: AssetFacts.newestFirst)
            .map(\.id)
    }
}

extension AssetFacts {
    /// Orders items the way the Photos app does: newest first, with the
    /// identifier as a stable tie-break for items taken at the same moment.
    static func newestFirst(_ a: AssetFacts, _ b: AssetFacts) -> Bool {
        let aDate = a.creationDate ?? .distantPast
        let bDate = b.creationDate ?? .distantPast
        if aDate != bDate { return aDate > bDate }
        return a.id > b.id
    }
}
