import Foundation

/// A set of items that show the same picture or clip.
struct DuplicateGroup: Equatable, Sendable {
    /// The copy worth keeping.
    var keep: String
    /// The other copies, suggested for deletion.
    var extras: [String]

    var all: [String] { [keep] + extras }
}

enum DuplicateFinder {
    struct Candidate: Sendable {
        var facts: AssetFacts
        var hash: ImageHash
    }

    /// Hashes within this many differing bits (of 128) count as the same image.
    static let maximumDistance = 6
    /// Buckets bigger than this come from a hash fragment shared by lots of
    /// unrelated images, so comparing everything in them would be slow and
    /// pointless.
    static let maximumBucketSize = 48

    static func groups(in candidates: [Candidate]) -> [DuplicateGroup] {
        let usable = candidates.filter { !$0.hash.isLowInformation }
        guard usable.count > 1 else { return [] }

        // Union-find over candidate indices.
        var parent = Array(0..<usable.count)
        func find(_ index: Int) -> Int {
            var root = index
            while parent[root] != root { root = parent[root] }
            var node = index
            while parent[node] != root {
                let next = parent[node]
                parent[node] = root
                node = next
            }
            return root
        }

        // Locality-sensitive banding: split each 128-bit hash into eight
        // 16-bit bands. Two hashes that differ in at most six bits must agree
        // on at least two bands, so every true pair lands in a shared bucket.
        var buckets: [UInt32: [Int]] = [:]
        for (index, candidate) in usable.enumerated() {
            for band in 0..<8 {
                let source = band < 4 ? candidate.hash.horizontal : candidate.hash.vertical
                let fragment = UInt32((source >> UInt64((band % 4) * 16)) & 0xFFFF)
                buckets[UInt32(band) << 16 | fragment, default: []].append(index)
            }
        }

        for members in buckets.values where members.count > 1 && members.count <= maximumBucketSize {
            for a in 0..<(members.count - 1) {
                for b in (a + 1)..<members.count {
                    let left = members[a], right = members[b]
                    let rootLeft = find(left), rootRight = find(right)
                    guard rootLeft != rootRight else { continue }
                    if isSamePicture(usable[left], usable[right]) {
                        parent[rootLeft] = rootRight
                    }
                }
            }
        }

        var clusters: [Int: [Int]] = [:]
        for index in usable.indices {
            clusters[find(index), default: []].append(index)
        }

        return clusters.values
            .filter { $0.count > 1 }
            .map { members -> DuplicateGroup in
                let ranked = members.map { usable[$0].facts }.sorted(by: isBetterCopy)
                return DuplicateGroup(keep: ranked[0].id, extras: ranked.dropFirst().map(\.id))
            }
            .sorted { $0.keep < $1.keep }
    }

    static func isSamePicture(_ a: Candidate, _ b: Candidate) -> Bool {
        guard a.facts.kind == b.facts.kind else { return false }
        guard a.hash.distance(to: b.hash) <= maximumDistance else { return false }
        // Same proportions (a crop is a different picture).
        guard a.facts.aspectRatio > 0, abs(a.facts.aspectRatio - b.facts.aspectRatio) < 0.02 else { return false }
        // Same orientation.
        guard (a.facts.pixelWidth >= a.facts.pixelHeight) == (b.facts.pixelWidth >= b.facts.pixelHeight) else { return false }
        if a.facts.kind == .video {
            // The hash only covers the poster frame, so the clips must also
            // run for the same time.
            guard abs(a.facts.duration - b.facts.duration) < 0.5 else { return false }
        }
        return true
    }

    /// Orders copies from most to least worth keeping: favourites first, then
    /// the sharpest, then the original (oldest), with the identifier as a
    /// stable tie-break.
    static func isBetterCopy(_ a: AssetFacts, _ b: AssetFacts) -> Bool {
        if a.isFavorite != b.isFavorite { return a.isFavorite }
        if a.megapixels != b.megapixels { return a.megapixels > b.megapixels }
        let aDate = a.creationDate ?? .distantFuture
        let bDate = b.creationDate ?? .distantFuture
        if aDate != bDate { return aDate < bDate }
        return a.id < b.id
    }
}

extension DuplicateFinder {
    /// The copies to suggest for deletion: every extra copy in each group,
    /// except ones the person kept or marked as a favourite. Whether the best
    /// copy itself was kept makes no difference: keeping it says nothing
    /// about the extra copies.
    static func extrasToSuggest(
        in groups: [DuplicateGroup],
        kept: Set<String>,
        records: [String: AnalysisRecord]
    ) -> [AssetFacts] {
        groups.flatMap { group in
            group.extras.compactMap { id -> AssetFacts? in
                guard !kept.contains(id), let facts = records[id]?.facts, !facts.isFavorite else { return nil }
                return facts
            }
        }
    }
}
