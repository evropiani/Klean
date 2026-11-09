import Foundation

enum AlbumTitle {
    /// Reduces a title to a form where "Food & Drink", "food and drink" and
    /// " Food  &  Drink " all compare equal.
    static func normalize(_ title: String) -> String {
        let folded = title
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
            .replacingOccurrences(of: "&", with: " and ")
            .replacingOccurrences(of: " und ", with: " and ")
        return folded
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .joined(separator: " ")
    }

    private static let categoriesByNormalizedTitle: [String: AlbumCategory] = {
        var map: [String: AlbumCategory] = [:]
        for category in AlbumCategory.allCases {
            for title in [category.albumName] + category.aliases {
                map[normalize(title)] = category
            }
        }
        return map
    }()

    /// The built-in album a title refers to, if any.
    static func category(matching title: String) -> AlbumCategory? {
        categoriesByNormalizedTitle[normalize(title)]
    }
}

/// An album that already exists in the photo library.
struct ExistingAlbum: Equatable, Sendable, Identifiable {
    var id: String
    var title: String
    var itemCount: Int = 0
}

/// One album in a sorting plan, with the items that would go into it.
struct PlannedAlbum: Equatable, Sendable, Identifiable {
    /// Title of the album items go into: the existing album's own title when
    /// one is reused, otherwise the title of the album to create.
    var title: String
    /// Identifier of the album being reused; nil means it will be created.
    var existingAlbumID: String?
    /// The built-in album this corresponds to, if any.
    var category: AlbumCategory?
    var assetIDs: [String]

    var id: String { AlbumTitle.normalize(title) }
    var isNew: Bool { existingAlbumID == nil }
}

/// What sorting a set of items would do, for review before anything changes.
struct OrganizePlan: Equatable, Sendable {
    var albums: [PlannedAlbum] = []
    /// Items the rules could not place; they are left where they are.
    var unsortedIDs: [String] = []

    var sortedItemCount: Int { albums.reduce(0) { $0 + $1.assetIDs.count } }
    var newAlbumCount: Int { albums.filter(\.isNew).count }
}

enum OrganizePlanner {
    /// Groups items by destination album and decides, for each destination,
    /// whether an existing album can be reused or a new one is needed.
    ///
    /// - Parameters:
    ///   - items: Item identifiers with their classification target, in the
    ///     order they should appear inside albums.
    ///   - existingAlbums: The albums the person already has.
    static func plan(items: [(id: String, target: AlbumTarget?)], existingAlbums: [ExistingAlbum]) -> OrganizePlan {
        // Normalised title → album. When two albums share a title, keep the
        // one with more items; it is the one the person actually uses.
        var albumsByTitle: [String: ExistingAlbum] = [:]
        for album in existingAlbums {
            let key = AlbumTitle.normalize(album.title)
            guard !key.isEmpty else { continue }
            if let current = albumsByTitle[key], current.itemCount >= album.itemCount { continue }
            albumsByTitle[key] = album
        }

        var plan = OrganizePlan()
        var indexByKey: [String: Int] = [:]

        for item in items {
            guard let target = item.target else {
                plan.unsortedIDs.append(item.id)
                continue
            }
            let destination = resolve(target, albumsByTitle: albumsByTitle)
            let key = AlbumTitle.normalize(destination.title)
            if let index = indexByKey[key] {
                plan.albums[index].assetIDs.append(item.id)
            } else {
                indexByKey[key] = plan.albums.count
                plan.albums.append(PlannedAlbum(
                    title: destination.title,
                    existingAlbumID: destination.existingAlbumID,
                    category: destination.category,
                    assetIDs: [item.id]
                ))
            }
        }

        // Biggest albums first; titles break ties so the order is stable.
        plan.albums.sort {
            if $0.assetIDs.count != $1.assetIDs.count { return $0.assetIDs.count > $1.assetIDs.count }
            return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
        return plan
    }

    private static func resolve(
        _ target: AlbumTarget,
        albumsByTitle: [String: ExistingAlbum]
    ) -> (title: String, existingAlbumID: String?, category: AlbumCategory?) {
        switch target {
        case .category(let category):
            // Prefer an album with the exact built-in title, then any alias.
            for title in [category.albumName] + category.aliases {
                if let album = albumsByTitle[AlbumTitle.normalize(title)] {
                    return (album.title, album.id, category)
                }
            }
            return (category.albumName, nil, category)
        case .existing(let title):
            if let album = albumsByTitle[AlbumTitle.normalize(title)] {
                return (album.title, album.id, AlbumTitle.category(matching: title))
            }
            // The album has gone since the item was analysed; recreate it.
            return (title, nil, AlbumTitle.category(matching: title))
        }
    }
}
